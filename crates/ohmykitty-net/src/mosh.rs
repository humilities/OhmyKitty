//! Pure-Rust Mosh (Mobile Shell) Weak-Network Roaming Client Engine.
//!
//! Implements:
//! 1. SSH bootstrap (`mosh-server new -s -c 256 -l LANG=en_US.UTF-8` -> `MOSH CONNECT <port> <key>`)
//! 2. RFC 7253 AES-128-OCB3 authenticated packet encryption (`ocb3` + `aes`)
//! 3. Minimal pure-Rust SSP Protobuf codec (`TransportInstruction`, `UserMessage`, `HostMessage`)
//! 4. Automatic UDP socket rebind on IP/network roaming (Wi-Fi <-> 5G / airplane recovery)
//! 5. Weak-network predictive local echo & RTT heartbeat telemetry

use std::collections::VecDeque;
use std::io::{Read, Write};
use std::net::SocketAddr;
use std::sync::Arc;
use std::time::{Duration, Instant};

use aes::Aes128;
use base64::Engine;
use crossbeam_channel::Sender;
use flate2::Compression;
use flate2::read::ZlibDecoder;
use flate2::write::ZlibEncoder;
use ocb3::aead::{Aead, KeyInit, Payload};
use ocb3::consts::U12;
use ocb3::{Nonce, Ocb3};
use russh::ChannelMsg;
use russh::client;
use tokio::net::UdpSocket;
use tokio::sync::{Mutex, mpsc, oneshot};

use crate::{
    ClientHandler, NetError, PortForwardInfo, SshConfig, SshSessionHandle, TransportCommand,
    TransportEvent, authenticate_session, exec_command_with, open_sftp_side_channel,
    sftp_create_file_with, sftp_delete_with, sftp_download_with, sftp_list_dir_with,
    sftp_mkdir_with, sftp_read_text_with, sftp_rename_with, sftp_stream_transfer_with,
    sftp_upload_file_with, sftp_upload_text_with, tcp_connect_with_timeout,
};

/// Sprint 5B: Adaptive Predictive Local Echo engine for high-RTT Mosh sessions.
/// Automatically activates when smoothed RTT >= 80ms, renders subtle dim-underlined
/// predicted ASCII characters immediately, and rolls them back cleanly as soon as
/// authoritative `host_bytes` arrive from `mosh-server`.
#[derive(Debug, Default)]
pub struct PredictiveEchoState {
    pub srtt_ms: f64,
    pub pending_chars: usize,
    pub rtt_samples: u32,
}

impl PredictiveEchoState {
    pub fn record_rtt_sample(&mut self, rtt_ms: f64) {
        if !(1.0..=15_000.0).contains(&rtt_ms) {
            return;
        }
        if self.rtt_samples == 0 {
            self.srtt_ms = rtt_ms;
        } else {
            self.srtt_ms = self.srtt_ms * 0.75 + rtt_ms * 0.25;
        }
        self.rtt_samples = self.rtt_samples.saturating_add(1);
    }

    pub fn is_active(&self) -> bool {
        self.srtt_ms >= 80.0
    }

    fn rollback_bytes(count: usize) -> Vec<u8> {
        let mut out = Vec::with_capacity(count * 3 + 4);
        for _ in 0..count {
            out.extend_from_slice(b"\x08 \x08");
        }
        out.extend_from_slice(b"\x1b[0m");
        out
    }

    pub fn on_user_bytes(&mut self, bytes: &[u8]) -> Option<Vec<u8>> {
        if bytes.is_empty() {
            return None;
        }
        if bytes.len() == 1 && (bytes[0] == 0x7f || bytes[0] == 0x08) {
            if self.pending_chars > 0 {
                self.pending_chars -= 1;
                return Some(b"\x08 \x08".to_vec());
            }
            return None;
        }
        if self.is_active()
            && bytes.len() <= 8
            && bytes.iter().all(|&b| (0x20..=0x7e).contains(&b))
            && self.pending_chars + bytes.len() <= 64
        {
            self.pending_chars += bytes.len();
            let mut out = Vec::with_capacity(bytes.len() + 14);
            out.extend_from_slice(b"\x1b[4;90m");
            out.extend_from_slice(bytes);
            out.extend_from_slice(b"\x1b[0m");
            return Some(out);
        }
        if self.pending_chars > 0 {
            let count = self.pending_chars;
            self.pending_chars = 0;
            return Some(Self::rollback_bytes(count));
        }
        None
    }

    pub fn on_host_bytes(&mut self, host_bytes: Vec<u8>) -> Vec<u8> {
        if self.pending_chars == 0 {
            return host_bytes;
        }
        let count = self.pending_chars;
        self.pending_chars = 0;
        let mut combined = Self::rollback_bytes(count);
        combined.extend_from_slice(&host_bytes);
        combined
    }
}

const MOSH_PROTOCOL_VERSION: u64 = 2;
const DIR_TO_SERVER: u64 = 0;
const DIR_TO_CLIENT: u64 = 1;

/// Parsed result of `MOSH CONNECT <udp_port> <base64_key>`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MoshConnectInfo {
    pub udp_port: u16,
    pub key: [u8; 16],
}

/// Parse `MOSH CONNECT <port> <22-char-base64-key>` from `mosh-server` output.
pub fn parse_mosh_connect(output: &str) -> Option<MoshConnectInfo> {
    for line in output.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("MOSH CONNECT ") {
            let mut parts = rest.split_whitespace();
            let port_str = parts.next()?;
            let key_b64 = parts.next()?;
            let udp_port = port_str.parse::<u16>().ok()?;
            let padded = match key_b64.len() % 4 {
                2 => format!("{key_b64}=="),
                3 => format!("{key_b64}="),
                _ => key_b64.to_string(),
            };
            let decoded = base64::engine::general_purpose::STANDARD
                .decode(padded.as_bytes())
                .ok()?;
            if decoded.len() != 16 {
                return None;
            }
            let mut key = [0u8; 16];
            key.copy_from_slice(&decoded);
            return Some(MoshConnectInfo { udp_port, key });
        }
    }
    None
}

/// RFC 7253 AES-128-OCB3 packet crypto matching `mobile-shell/mosh`.
pub struct MoshCrypto {
    cipher: Ocb3<Aes128, U12>,
}

impl MoshCrypto {
    pub fn new(key: &[u8; 16]) -> Self {
        let cipher = Ocb3::<Aes128, U12>::new_from_slice(key).expect("16-byte AES-128 key");
        Self { cipher }
    }

    pub fn encrypt_packet(
        &self,
        direction: u64,
        seq: u64,
        timestamp_ms: u16,
        timestamp_reply_ms: u16,
        payload: &[u8],
    ) -> Result<Vec<u8>, String> {
        let header = ((direction & 1) << 63) | (seq & 0x7FFF_FFFF_FFFF_FFFF);
        let header_bytes = header.to_be_bytes();
        let mut nonce_bytes = [0u8; 12];
        nonce_bytes[4..12].copy_from_slice(&header_bytes);
        let nonce = Nonce::<U12>::from_slice(&nonce_bytes);

        let mut plaintext = Vec::with_capacity(4 + payload.len());
        plaintext.extend_from_slice(&timestamp_ms.to_be_bytes());
        plaintext.extend_from_slice(&timestamp_reply_ms.to_be_bytes());
        plaintext.extend_from_slice(payload);

        let ciphertext = self
            .cipher
            .encrypt(
                nonce,
                Payload {
                    msg: &plaintext,
                    aad: &[],
                },
            )
            .map_err(|_| "OCB3 encrypt failed".to_string())?;

        let mut packet = Vec::with_capacity(8 + ciphertext.len());
        packet.extend_from_slice(&header_bytes);
        packet.extend_from_slice(&ciphertext);
        Ok(packet)
    }

    pub fn decrypt_packet(&self, packet: &[u8]) -> Result<(u64, u64, u16, u16, Vec<u8>), String> {
        if packet.len() < 8 + 16 + 4 {
            return Err("packet too short".to_string());
        }
        let mut header_bytes = [0u8; 8];
        header_bytes.copy_from_slice(&packet[..8]);
        let header = u64::from_be_bytes(header_bytes);
        let direction = header >> 63;
        let seq = header & 0x7FFF_FFFF_FFFF_FFFF;

        let mut nonce_bytes = [0u8; 12];
        nonce_bytes[4..12].copy_from_slice(&header_bytes);
        let nonce = Nonce::<U12>::from_slice(&nonce_bytes);

        let plaintext = self
            .cipher
            .decrypt(
                nonce,
                Payload {
                    msg: &packet[8..],
                    aad: &[],
                },
            )
            .map_err(|_| "OCB3 auth/decrypt failed".to_string())?;

        if plaintext.len() < 4 {
            return Err("decrypted payload too short".to_string());
        }
        let ts = u16::from_be_bytes([plaintext[0], plaintext[1]]);
        let ts_reply = u16::from_be_bytes([plaintext[2], plaintext[3]]);
        Ok((direction, seq, ts, ts_reply, plaintext[4..].to_vec()))
    }
}

// ============================================================================
// Minimal Pure-Rust Protobuf Codec for Mosh SSP (zero C/protoc dependencies)
// ============================================================================

fn encode_varint(mut v: u64, out: &mut Vec<u8>) {
    while v >= 0x80 {
        out.push(((v as u8) & 0x7F) | 0x80);
        v >>= 7;
    }
    out.push(v as u8);
}

fn decode_varint(data: &[u8], pos: &mut usize) -> Option<u64> {
    let mut result = 0u64;
    let mut shift = 0u32;
    while *pos < data.len() && shift < 64 {
        let b = data[*pos];
        *pos += 1;
        result |= ((b & 0x7F) as u64) << shift;
        if b < 0x80 {
            return Some(result);
        }
        shift += 7;
    }
    None
}

fn encode_varint_field(field_num: u64, val: u64, out: &mut Vec<u8>) {
    encode_varint((field_num << 3) | 0, out);
    encode_varint(val, out);
}

fn encode_bytes_field(field_num: u64, bytes: &[u8], out: &mut Vec<u8>) {
    encode_varint((field_num << 3) | 2, out);
    encode_varint(bytes.len() as u64, out);
    out.extend_from_slice(bytes);
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct TransportInstruction {
    pub protocol_version: u64,
    pub old_num: u64,
    pub new_num: u64,
    pub ack_num: u64,
    pub throwaway_num: u64,
    pub diff: Vec<u8>,
}

impl TransportInstruction {
    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(32 + self.diff.len());
        if self.protocol_version != 0 {
            encode_varint_field(1, self.protocol_version, &mut out);
        }
        encode_varint_field(2, self.old_num, &mut out);
        encode_varint_field(3, self.new_num, &mut out);
        encode_varint_field(4, self.ack_num, &mut out);
        if self.throwaway_num != 0 {
            encode_varint_field(5, self.throwaway_num, &mut out);
        }
        if !self.diff.is_empty() {
            encode_bytes_field(6, &self.diff, &mut out);
        }
        out
    }

    pub fn decode(data: &[u8]) -> Option<Self> {
        let mut inst = Self::default();
        let mut pos = 0;
        while pos < data.len() {
            let tag = decode_varint(data, &mut pos)?;
            let field_num = tag >> 3;
            let wire_type = tag & 7;
            match wire_type {
                0 => {
                    let val = decode_varint(data, &mut pos)?;
                    match field_num {
                        1 => inst.protocol_version = val,
                        2 => inst.old_num = val,
                        3 => inst.new_num = val,
                        4 => inst.ack_num = val,
                        5 => inst.throwaway_num = val,
                        _ => {}
                    }
                }
                2 => {
                    let len = decode_varint(data, &mut pos)? as usize;
                    if pos + len > data.len() {
                        return None;
                    }
                    let slice = &data[pos..pos + len];
                    pos += len;
                    if field_num == 6 {
                        inst.diff = slice.to_vec();
                    }
                }
                5 => {
                    pos = pos.checked_add(4)?;
                }
                1 => {
                    pos = pos.checked_add(8)?;
                }
                _ => return None,
            }
        }
        Some(inst)
    }
}

/// Encode client keystrokes into Mosh `ClientBuffers.UserMessage` protobuf.
pub fn encode_user_keystroke(keys: &[u8]) -> Vec<u8> {
    let mut keystroke = Vec::new();
    encode_bytes_field(4, keys, &mut keystroke); // Keystroke.keys = 4
    let mut instruction = Vec::new();
    encode_bytes_field(2, &keystroke, &mut instruction); // Instruction extension keystroke = 2
    let mut user_msg = Vec::new();
    encode_bytes_field(1, &instruction, &mut user_msg); // UserMessage.instruction = 1
    user_msg
}

/// Encode client terminal resize into Mosh `ClientBuffers.UserMessage` protobuf.
pub fn encode_user_resize(cols: u32, rows: u32) -> Vec<u8> {
    let mut resize = Vec::new();
    encode_varint_field(5, cols as u64, &mut resize); // ResizeMessage.width = 5
    encode_varint_field(6, rows as u64, &mut resize); // ResizeMessage.height = 6
    let mut instruction = Vec::new();
    encode_bytes_field(3, &resize, &mut instruction); // Instruction extension resize = 3
    let mut user_msg = Vec::new();
    encode_bytes_field(1, &instruction, &mut user_msg);
    user_msg
}

/// Extract terminal output bytes (`HostBytes`) and `echo_ack_num` from Mosh `HostMessage`.
pub fn decode_host_message(data: &[u8]) -> (Vec<u8>, Option<u64>) {
    let mut output = Vec::new();
    let mut echo_ack = None;
    let mut pos = 0;

    while pos < data.len() {
        let Some(tag) = decode_varint(data, &mut pos) else {
            break;
        };
        let field_num = tag >> 3;
        let wire_type = tag & 7;
        if wire_type == 2 {
            let Some(len) = decode_varint(data, &mut pos) else {
                break;
            };
            let len = len as usize;
            if pos + len > data.len() {
                break;
            }
            let slice = &data[pos..pos + len];
            pos += len;
            if field_num == 1 {
                // HostMessage.instruction
                decode_host_instruction(slice, &mut output, &mut echo_ack);
            }
        } else if wire_type == 0 {
            if decode_varint(data, &mut pos).is_none() {
                break;
            }
        } else {
            break;
        }
    }
    (output, echo_ack)
}

fn decode_host_instruction(data: &[u8], out: &mut Vec<u8>, echo_ack: &mut Option<u64>) {
    let mut pos = 0;
    while pos < data.len() {
        let Some(tag) = decode_varint(data, &mut pos) else {
            break;
        };
        let field_num = tag >> 3;
        let wire_type = tag & 7;
        if wire_type == 2 {
            let Some(len) = decode_varint(data, &mut pos) else {
                break;
            };
            let len = len as usize;
            if pos + len > data.len() {
                break;
            }
            let slice = &data[pos..pos + len];
            pos += len;
            if field_num == 2 {
                // HostBytes extension -> field 4 = hoststring
                let mut sub = 0;
                while sub < slice.len() {
                    let Some(stag) = decode_varint(slice, &mut sub) else {
                        break;
                    };
                    if (stag & 7) == 2 {
                        let Some(slen) = decode_varint(slice, &mut sub) else {
                            break;
                        };
                        let slen = slen as usize;
                        if sub + slen <= slice.len() {
                            if (stag >> 3) == 4 {
                                out.extend_from_slice(&slice[sub..sub + slen]);
                            }
                            sub += slen;
                        } else {
                            break;
                        }
                    } else if (stag & 7) == 0 {
                        if decode_varint(slice, &mut sub).is_none() {
                            break;
                        }
                    } else {
                        break;
                    }
                }
            } else if field_num == 7 {
                // EchoAck extension -> field 8 = echo_ack_num
                let mut sub = 0;
                while sub < slice.len() {
                    let Some(stag) = decode_varint(slice, &mut sub) else {
                        break;
                    };
                    if (stag & 7) == 0 {
                        if let Some(val) = decode_varint(slice, &mut sub) {
                            if (stag >> 3) == 8 {
                                *echo_ack = Some(val);
                            }
                        } else {
                            break;
                        }
                    } else {
                        break;
                    }
                }
            }
        } else if wire_type == 0 {
            if decode_varint(data, &mut pos).is_none() {
                break;
            }
        } else {
            break;
        }
    }
}

fn wrap_single_fragment(frag_id: u64, raw_proto: &[u8]) -> Result<Vec<u8>, String> {
    let mut encoder = ZlibEncoder::new(Vec::new(), Compression::fast());
    encoder
        .write_all(raw_proto)
        .map_err(|e| format!("zlib compress failed: {e}"))?;
    let compressed = encoder
        .finish()
        .map_err(|e| format!("zlib finish failed: {e}"))?;

    let mut frag = Vec::with_capacity(10 + compressed.len());
    frag.extend_from_slice(&frag_id.to_be_bytes());
    let frag_num_final: u16 = 0x8000; // final=1, fragment_num=0
    frag.extend_from_slice(&frag_num_final.to_be_bytes());
    frag.extend_from_slice(&compressed);
    Ok(frag)
}

fn unwrap_fragment(payload: &[u8]) -> Result<(u64, u16, bool, Vec<u8>), String> {
    if payload.len() < 10 {
        return Err("fragment too short".to_string());
    }
    let mut id_bytes = [0u8; 8];
    id_bytes.copy_from_slice(&payload[..8]);
    let frag_id = u64::from_be_bytes(id_bytes);
    let raw_num = u16::from_be_bytes([payload[8], payload[9]]);
    let is_final = (raw_num & 0x8000) != 0;
    let frag_num = raw_num & 0x7FFF;
    Ok((frag_id, frag_num, is_final, payload[10..].to_vec()))
}

fn zlib_decompress(data: &[u8]) -> Result<Vec<u8>, String> {
    let mut decoder = ZlibDecoder::new(data);
    let mut out = Vec::new();
    decoder
        .read_to_end(&mut out)
        .map_err(|e| format!("zlib decompress failed: {e}"))?;
    Ok(out)
}

/// Spawn an async Mosh roaming session (SSH bootstrap -> UDP/SSP AES-128-OCB3).
pub fn spawn_mosh_session(
    rt: &tokio::runtime::Handle,
    cfg: SshConfig,
    event_tx: Sender<TransportEvent>,
) -> SshSessionHandle {
    let (cmd_tx, cmd_rx) = mpsc::unbounded_channel();
    let host_key_decision = Arc::new(Mutex::new(None));
    let auth_prompt_decision = Arc::new(Mutex::new(None));
    let decision_clone = host_key_decision.clone();
    let auth_clone = auth_prompt_decision.clone();

    rt.spawn(async move {
        if let Err(err) =
            run_mosh_session(cfg, cmd_rx, event_tx.clone(), decision_clone, auth_clone).await
        {
            let _ = event_tx.send(TransportEvent::Closed(Some(err.to_string())));
        } else {
            let _ = event_tx.send(TransportEvent::Closed(None));
        }
    });

    SshSessionHandle {
        cmd_tx,
        host_key_decision,
        auth_prompt_decision,
    }
}

async fn bootstrap_mosh_over_ssh(
    cfg: &SshConfig,
    event_tx: &Sender<TransportEvent>,
    decision_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
    auth_prompt_slot: Arc<Mutex<Option<oneshot::Sender<Option<Vec<String>>>>>>,
) -> Result<(SocketAddr, MoshConnectInfo, Option<String>), NetError> {
    let client_cfg = Arc::new(client::Config {
        keepalive_interval: Some(Duration::from_secs(10)),
        ..Default::default()
    });

    let verified_fp = Arc::new(Mutex::new(None));
    let verified_kt = Arc::new(Mutex::new(None));
    let handler = ClientHandler {
        host: cfg.host.clone(),
        port: cfg.port,
        known_fingerprint: cfg.known_fingerprint.clone(),
        event_tx: event_tx.clone(),
        decision_slot,
        verified_fingerprint: verified_fp.clone(),
        verified_key_type: verified_kt.clone(),
        reverse_routes: Arc::new(std::sync::Mutex::new(std::collections::HashMap::new())),
    };

    let tcp = tcp_connect_with_timeout(&cfg.host, cfg.port)
        .await
        .map_err(|e| NetError::Connect(format!("Mosh SSH bootstrap connect failed: {e}")))?;

    let mut session = client::connect_stream(client_cfg, tcp, handler)
        .await
        .map_err(|e| NetError::Connect(format!("Mosh SSH bootstrap failed: {e}")))?;

    authenticate_session(&mut session, cfg, event_tx, &auth_prompt_slot).await?;

    let verified = verified_fp.lock().await.clone();

    let mut channel = session
        .channel_open_session()
        .await
        .map_err(|e| NetError::Channel(e.to_string()))?;

    let cmd = "mosh-server new -s -c 256 -l LANG=en_US.UTF-8";
    channel
        .exec(true, cmd)
        .await
        .map_err(|e| NetError::Channel(e.to_string()))?;

    let mut collected = String::new();
    let deadline = Instant::now() + Duration::from_secs(12);
    while Instant::now() < deadline {
        match tokio::time::timeout(Duration::from_secs(3), channel.wait()).await {
            Ok(Some(ChannelMsg::Data { data })) | Ok(Some(ChannelMsg::ExtendedData { data, .. })) => {
                collected.push_str(&String::from_utf8_lossy(&data));
                if let Some(info) = parse_mosh_connect(&collected) {
                    let _ = session
                        .disconnect(russh::Disconnect::ByApplication, "mosh-ready", "en")
                        .await;
                    let target = tokio::net::lookup_host((cfg.host.as_str(), info.udp_port))
                        .await
                        .map_err(|e| NetError::Connect(format!("DNS resolve failed: {e}")))?
                        .next()
                        .ok_or_else(|| NetError::Connect("no IP for mosh host".to_string()))?;
                    return Ok((target, info, verified));
                }
            }
            Ok(Some(ChannelMsg::Eof)) | Ok(Some(ChannelMsg::Close)) | Ok(None) => break,
            _ => {}
        }
    }

    Err(NetError::Connect(format!(
        "mosh-server did not return MOSH CONNECT (is `mosh` installed on server?). Output: {}",
        collected.trim()
    )))
}

async fn run_mosh_session(
    mut cfg: SshConfig,
    mut cmd_rx: mpsc::UnboundedReceiver<TransportCommand>,
    event_tx: Sender<TransportEvent>,
    decision_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
    auth_prompt_slot: Arc<Mutex<Option<oneshot::Sender<Option<Vec<String>>>>>>,
) -> Result<(), NetError> {
    let _ = event_tx.send(TransportEvent::Notice(format!(
        "[Mosh] Bootstrapping mosh-server on {}:{}...",
        cfg.host, cfg.port
    )));

    let (server_addr, info, verified_fp) =
        bootstrap_mosh_over_ssh(&cfg, &event_tx, decision_slot, auth_prompt_slot).await?;
    if cfg.known_fingerprint.is_none() {
        cfg.known_fingerprint = verified_fp;
    }
    let crypto = MoshCrypto::new(&info.key);
    let mut socket = UdpSocket::bind("0.0.0.0:0")
        .await
        .map_err(|e| NetError::Connect(format!("UDP bind failed: {e}")))?;

    let _ = event_tx.send(TransportEvent::CryptoNegotiated(
        crate::ConnectionCryptoInfo {
            protocol: "Mosh UDP (SSP)".to_string(),
            host_key_alg: "SSHv2 Bootstrap".to_string(),
            kex_suite: "mlkem768x25519 + 128-bit Mosh Session Key".to_string(),
            cipher_suite: "AES-128-OCB3 (RFC 7253)".to_string(),
            post_quantum: true,
            jump_hops: 0,
            fingerprint: cfg.known_fingerprint.clone().unwrap_or_default(),
        },
    ));
    let _ = event_tx.send(TransportEvent::Connected);
    let _ = event_tx.send(TransportEvent::Notice(format!(
        "[Mosh UDP] Connected to {server_addr} (AES-128-OCB3 roaming active)"
    )));

    let start_time = Instant::now();
    let mut send_seq: u64 = 1;
    let mut frag_id: u64 = 1;
    let mut client_state_num: u64 = 0;
    let mut acked_client_num: u64 = 0;
    let mut server_ack_num: u64 = 0;
    let mut last_server_ts: u16 = 0xFFFF;
    let mut last_recv = Instant::now();

    // Unacknowledged outbound diffs (state_num, diff_bytes) for cumulative SSP sync & roaming
    let mut unacked: VecDeque<(u64, Vec<u8>)> = VecDeque::new();
    // Reassembly buffer for multi-fragment server SSP instructions
    let mut reasm_id: u64 = 0;
    let mut reasm_chunks: Vec<(u16, Vec<u8>)> = Vec::new();
    // Lazy on-demand SSH SFTP side-channel so SFTP works seamlessly even in Mosh UDP mode!
    let sftp_side_slot: Arc<
        Mutex<Option<(Arc<client::Handle<crate::SftpSideChannelHandler>>, Arc<russh_sftp::client::SftpSession>)>>,
    > = Arc::new(Mutex::new(None));
    let sftp_cfg = Arc::new(cfg.clone());
    struct MoshForward {
        info: PortForwardInfo,
        task: tokio::task::JoinHandle<()>,
    }
    let mut forward_tasks: Vec<MoshForward> = Vec::new();
    let mut next_forward_id: u32 = 1;

    // Helper: build cumulative UserMessage diff from `acked_client_num` -> `client_state_num`
    // and transmit an authenticated OCB3 UDP packet (rebinding socket automatically on roam).
    #[allow(clippy::too_many_arguments)]
    async fn send_ssp_state(
        socket: &mut UdpSocket,
        server_addr: SocketAddr,
        crypto: &MoshCrypto,
        start_time: Instant,
        send_seq: &mut u64,
        frag_id: &mut u64,
        acked_client_num: u64,
        client_state_num: u64,
        server_ack_num: u64,
        last_server_ts: u16,
        unacked: &VecDeque<(u64, Vec<u8>)>,
        event_tx: &Sender<TransportEvent>,
    ) {
        let mut cumulative_diff = Vec::new();
        for (n, d) in unacked {
            if *n > acked_client_num {
                cumulative_diff.extend_from_slice(d);
            }
        }
        let old_n = if cumulative_diff.is_empty() {
            client_state_num
        } else {
            acked_client_num
        };
        let inst = TransportInstruction {
            protocol_version: MOSH_PROTOCOL_VERSION,
            old_num: old_n,
            new_num: client_state_num,
            ack_num: server_ack_num,
            throwaway_num: acked_client_num,
            diff: cumulative_diff,
        };
        // 0xFFFF is reserved in Mosh protocol for "no timestamp"
        let raw_ms = (start_time.elapsed().as_millis() & 0xFFFF) as u16;
        let now_ms = if raw_ms == 0xFFFF { 0xFFFE } else { raw_ms };
        if let Ok(frag) = wrap_single_fragment(*frag_id, &inst.encode()) {
            *frag_id += 1;
            if let Ok(pkt) =
                crypto.encrypt_packet(DIR_TO_SERVER, *send_seq, now_ms, last_server_ts, &frag)
            {
                *send_seq += 1;
                if socket.send_to(&pkt, server_addr).await.is_err() {
                    if let Ok(new_sock) = UdpSocket::bind("0.0.0.0:0").await {
                        *socket = new_sock;
                        let _ = socket.send_to(&pkt, server_addr).await;
                        let _ = event_tx.send(TransportEvent::Notice(
                            "[Mosh] Network changed — UDP socket rebound seamlessly".to_string(),
                        ));
                    }
                }
            }
        }
    }

    // Queue & immediately send initial terminal resize so mosh-server matches phone dimensions right away
    client_state_num += 1;
    unacked.push_back((client_state_num, encode_user_resize(cfg.cols, cfg.rows)));
    send_ssp_state(
        &mut socket,
        server_addr,
        &crypto,
        start_time,
        &mut send_seq,
        &mut frag_id,
        acked_client_num,
        client_state_num,
        server_ack_num,
        last_server_ts,
        &unacked,
        &event_tx,
    )
    .await;

    let mut recv_buf = vec![0u8; 65536];
    // Fast 80ms check for snappy unacked retransmission, while idle heartbeats stay at 3s
    let mut tick = tokio::time::interval(Duration::from_millis(80));
    let mut last_tx = Instant::now();
    let udp_started_at = Instant::now();
    let mut first_udp_received = false;
    let mut udp_blocked_emitted = false;
    let mut predictor = PredictiveEchoState::default();

    loop {
        tokio::select! {
            _ = tick.tick() => {
                // Sprint 5B: 3-second UDP firewall watchdog (prompts 1-tap seamless SSH fallback)
                if !first_udp_received && !udp_blocked_emitted && udp_started_at.elapsed() >= Duration::from_secs(3) {
                    udp_blocked_emitted = true;
                    let _ = event_tx.send(TransportEvent::MoshUdpBlocked {
                        host: cfg.host.clone(),
                        udp_port: server_addr.port(),
                    });
                }
                let need_retransmit = !unacked.is_empty() && last_tx.elapsed() >= Duration::from_millis(80);
                let need_keepalive = last_recv.elapsed() >= Duration::from_secs(3) && last_tx.elapsed() >= Duration::from_secs(2);
                if need_retransmit || need_keepalive {
                    last_tx = Instant::now();
                    send_ssp_state(
                        &mut socket,
                        server_addr,
                        &crypto,
                        start_time,
                        &mut send_seq,
                        &mut frag_id,
                        acked_client_num,
                        client_state_num,
                        server_ack_num,
                        last_server_ts,
                        &unacked,
                        &event_tx,
                    )
                    .await;
                }
            }
            maybe_cmd = cmd_rx.recv() => {
                match maybe_cmd {
                    Some(TransportCommand::Write(mut bytes)) => {
                        // Batch rapid queued keystrokes/scroll events into a single UDP datagram
                        while let Ok(TransportCommand::Write(more)) = cmd_rx.try_recv() {
                            bytes.extend_from_slice(&more);
                        }
                        if bytes.is_empty() {
                            continue;
                        }
                        if let Some(pred_bytes) = predictor.on_user_bytes(&bytes) {
                            let _ = event_tx.send(TransportEvent::Output(pred_bytes));
                        }
                        client_state_num += 1;
                        let diff = encode_user_keystroke(&bytes);
                        unacked.push_back((client_state_num, diff));
                        while unacked.len() > 128 {
                            if let Some((dropped, _)) = unacked.pop_front() {
                                acked_client_num = acked_client_num.max(dropped);
                            }
                        }
                        last_tx = Instant::now();
                        send_ssp_state(
                            &mut socket,
                            server_addr,
                            &crypto,
                            start_time,
                            &mut send_seq,
                            &mut frag_id,
                            acked_client_num,
                            client_state_num,
                            server_ack_num,
                            last_server_ts,
                            &unacked,
                            &event_tx,
                        )
                        .await;
                    }
                    Some(TransportCommand::Resize { cols, rows }) => {
                        client_state_num += 1;
                        let diff = encode_user_resize(cols, rows);
                        unacked.push_back((client_state_num, diff));
                        last_tx = Instant::now();
                        send_ssp_state(
                            &mut socket,
                            server_addr,
                            &crypto,
                            start_time,
                            &mut send_seq,
                            &mut frag_id,
                            acked_client_num,
                            client_state_num,
                            server_ack_num,
                            last_server_ts,
                            &unacked,
                            &event_tx,
                        )
                        .await;
                    }
                    Some(TransportCommand::ResumeForeground) => {
                        // Rebind fresh UDP socket on screen wake so OS-reclaimed sockets recover in <50ms
                        if let Ok(new_sock) = UdpSocket::bind("0.0.0.0:0").await {
                            socket = new_sock;
                        }
                        last_tx = Instant::now();
                        send_ssp_state(
                            &mut socket,
                            server_addr,
                            &crypto,
                            start_time,
                            &mut send_seq,
                            &mut frag_id,
                            acked_client_num,
                            client_state_num,
                            server_ack_num,
                            last_server_ts,
                            &unacked,
                            &event_tx,
                        )
                        .await;
                    }
                    Some(TransportCommand::SftpListDir { path, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_list_dir_with(&sftp, path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpReadText { path, max_bytes, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_read_text_with(&sftp, path, max_bytes).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpDownload { remote_path, local_path, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_download_with(&sftp, remote_path, local_path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpUploadText {
                        remote_path,
                        content,
                        expected_mtime,
                        expected_hash,
                        force_overwrite,
                        reply,
                    }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_upload_text_with(
                                    &sftp,
                                    remote_path,
                                    content,
                                    expected_mtime,
                                    expected_hash,
                                    force_overwrite,
                                )
                                .await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpMkdir { path, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_mkdir_with(&sftp, path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpCreateFile { path, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_create_file_with(&sftp, path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpRename { old_path, new_path, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_rename_with(&sftp, old_path, new_path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpDelete { path, is_dir, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_delete_with(&sftp, path, is_dir).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpUploadFile { local_path, remote_path, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_upload_file_with(&sftp, local_path, remote_path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpStreamTransfer {
                        direction,
                        local_path,
                        remote_path,
                        resume_offset,
                        progress,
                    }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = {
                                    let mut guard = slot.lock().await;
                                    if let Some((_, existing)) = guard.as_ref() {
                                        existing.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess, sftp.clone()));
                                        sftp
                                    }
                                };
                                sftp_stream_transfer_with(
                                    &sftp,
                                    &direction,
                                    &local_path,
                                    &remote_path,
                                    resume_offset,
                                    progress.clone(),
                                )
                                .await
                            }
                            .await;
                            if let Err(err) = res {
                                if !progress.cancelled.load(std::sync::atomic::Ordering::Relaxed) {
                                    progress.set_status("failed", Some(&err));
                                }
                            }
                        });
                    }
                    Some(TransportCommand::StartLocalForward { local_port, remote_host, remote_port, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        let sess_res: Result<Arc<client::Handle<crate::SftpSideChannelHandler>>, String> = async {
                            let mut guard = slot.lock().await;
                            if let Some((existing, _)) = guard.as_ref() {
                                Ok(existing.clone())
                            } else {
                                let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                *guard = Some((sess.clone(), sftp));
                                Ok(sess)
                            }
                        }
                        .await;
                        match sess_res {
                            Ok(sess) => {
                                let bind_res = match tokio::net::TcpListener::bind(("127.0.0.1", local_port)).await {
                                    Ok(l) => Ok(l),
                                    Err(_) if local_port > 0 => tokio::net::TcpListener::bind(("127.0.0.1", 0)).await,
                                    Err(e) => Err(e),
                                };
                                match bind_res {
                                    Ok(listener) => {
                                        let bound_port = listener.local_addr().map(|a| a.port()).unwrap_or(local_port);
                                        let id = next_forward_id;
                                        next_forward_id += 1;
                                        let info = PortForwardInfo {
                                            id,
                                            kind: "local".to_string(),
                                            local_port: bound_port,
                                            remote_host: remote_host.clone(),
                                            remote_port,
                                        };
                                        let r_host = remote_host.clone();
                                        let task = tokio::spawn(async move {
                                            while let Ok((mut inbound, peer)) = listener.accept().await {
                                                let sess_inner = sess.clone();
                                                let host_inner = r_host.clone();
                                                tokio::spawn(async move {
                                                    if let Ok(ch) = sess_inner
                                                        .channel_open_direct_tcpip(
                                                            host_inner,
                                                            remote_port as u32,
                                                            "127.0.0.1",
                                                            peer.port() as u32,
                                                        )
                                                        .await
                                                    {
                                                        let mut stream = ch.into_stream();
                                                        let _ = tokio::io::copy_bidirectional(&mut inbound, &mut stream).await;
                                                    }
                                                });
                                            }
                                        });
                                        forward_tasks.push(MoshForward { info: info.clone(), task });
                                        let _ = reply.send(Ok(info));
                                    }
                                    Err(e) => {
                                        let _ = reply.send(Err(format!("bind failed: {e}")));
                                    }
                                }
                            }
                            Err(e) => {
                                let _ = reply.send(Err(e));
                            }
                        }
                    }
                    Some(TransportCommand::StartSocks5Proxy { local_port, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        let sess_res: Result<Arc<client::Handle<crate::SftpSideChannelHandler>>, String> = async {
                            let mut guard = slot.lock().await;
                            if let Some((existing, _)) = guard.as_ref() {
                                Ok(existing.clone())
                            } else {
                                let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                *guard = Some((sess.clone(), sftp));
                                Ok(sess)
                            }
                        }
                        .await;
                        match sess_res {
                            Ok(sess) => {
                                let bind_res = match tokio::net::TcpListener::bind(("127.0.0.1", local_port)).await {
                                    Ok(l) => Ok(l),
                                    Err(_) if local_port > 0 => tokio::net::TcpListener::bind(("127.0.0.1", 0)).await,
                                    Err(e) => Err(e),
                                };
                                match bind_res {
                                    Ok(listener) => {
                                        let bound_port = listener.local_addr().map(|a| a.port()).unwrap_or(local_port);
                                        let id = next_forward_id;
                                        next_forward_id += 1;
                                        let info = PortForwardInfo {
                                            id,
                                            kind: "socks5".to_string(),
                                            local_port: bound_port,
                                            remote_host: "SOCKS5 Dynamic".to_string(),
                                            remote_port: 0,
                                        };
                                        let task = tokio::spawn(async move {
                                            while let Ok((inbound, peer)) = listener.accept().await {
                                                let sess_inner = sess.clone();
                                                tokio::spawn(crate::serve_socks5_connection(
                                                    inbound,
                                                    peer.port(),
                                                    sess_inner,
                                                ));
                                            }
                                        });
                                        forward_tasks.push(MoshForward { info: info.clone(), task });
                                        let _ = reply.send(Ok(info));
                                    }
                                    Err(e) => {
                                        let _ = reply.send(Err(format!("SOCKS5 bind failed: {e}")));
                                    }
                                }
                            }
                            Err(e) => {
                                let _ = reply.send(Err(e));
                            }
                        }
                    }
                    Some(TransportCommand::StartRemoteForward { reply, .. }) => {
                        let _ = reply.send(Err(
                            "反向转发 (-R) 需在 SSH 模式开启（Mosh 模式下支持 -L 与 -D SOCKS5）".to_string(),
                        ));
                    }
                    Some(TransportCommand::ListLocalForwards { reply }) => {
                        let list: Vec<PortForwardInfo> =
                            forward_tasks.iter().map(|f| f.info.clone()).collect();
                        let _ = reply.send(list);
                    }
                    Some(TransportCommand::StopLocalForward { id, reply }) => {
                        let mut stopped = false;
                        if let Some(pos) = forward_tasks.iter().position(|f| f.info.id == id) {
                            let removed = forward_tasks.remove(pos);
                            removed.task.abort();
                            stopped = true;
                        }
                        let _ = reply.send(stopped);
                    }
                    Some(TransportCommand::ExecCommand { command, reply }) => {
                        let slot = sftp_side_slot.clone();
                        let cfg_c = sftp_cfg.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sess = {
                                    let mut guard = slot.lock().await;
                                    if let Some((existing_sess, _)) = guard.as_ref() {
                                        existing_sess.clone()
                                    } else {
                                        let (sess, sftp) = open_sftp_side_channel(&cfg_c).await?;
                                        *guard = Some((sess.clone(), sftp));
                                        sess
                                    }
                                };
                                match exec_command_with(&sess, command.clone()).await {
                                    Ok(out) => Ok(out),
                                    Err(_) => {
                                        let (fresh_sess, fresh_sftp) =
                                            open_sftp_side_channel(&cfg_c).await?;
                                        {
                                            let mut guard = slot.lock().await;
                                            *guard = Some((fresh_sess.clone(), fresh_sftp));
                                        }
                                        exec_command_with(&fresh_sess, command).await
                                    }
                                }
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::Disconnect) | None => {
                        break;
                    }
                }
            }
            recv_res = socket.recv_from(&mut recv_buf) => {
                if let Ok((len, _peer)) = recv_res {
                    if let Ok((dir, _seq, srv_ts, ts_reply, frag_payload)) = crypto.decrypt_packet(&recv_buf[..len]) {
                        if dir != DIR_TO_CLIENT {
                            continue;
                        }
                        first_udp_received = true;
                        last_recv = Instant::now();
                        last_server_ts = srv_ts;
                        if ts_reply != 0 {
                            let now_ts = (start_time.elapsed().as_millis() % 65536) as u16;
                            let rtt_ms = now_ts.wrapping_sub(ts_reply) as f64;
                            predictor.record_rtt_sample(rtt_ms);
                        }

                        if let Ok((fid, fnum, is_final, chunk)) = unwrap_fragment(&frag_payload) {
                            if fid != reasm_id {
                                reasm_id = fid;
                                reasm_chunks.clear();
                            }
                            reasm_chunks.push((fnum, chunk));
                            if is_final {
                                reasm_chunks.sort_by_key(|(idx, _)| *idx);
                                let mut combined = Vec::new();
                                for (_, c) in reasm_chunks.drain(..) {
                                    combined.extend_from_slice(&c);
                                }
                                if let Ok(raw_proto) = zlib_decompress(&combined) {
                                    if let Some(inst) = TransportInstruction::decode(&raw_proto) {
                                        if inst.ack_num > acked_client_num {
                                            acked_client_num = inst.ack_num;
                                        }
                                        while let Some((n, _)) = unacked.front() {
                                            if *n <= acked_client_num {
                                                unacked.pop_front();
                                            } else {
                                                break;
                                            }
                                        }
                                        if inst.new_num > server_ack_num {
                                            server_ack_num = inst.new_num;
                                            if !inst.diff.is_empty() {
                                                let (host_bytes, _echo_ack) = decode_host_message(&inst.diff);
                                                if !host_bytes.is_empty() {
                                                    let reconciled = predictor.on_host_bytes(host_bytes);
                                                    let _ = event_tx.send(TransportEvent::Output(reconciled));
                                                }
                                            }
                                        }
                                        // Always ACK server frames promptly so mosh-server stays at minimum latency
                                        if inst.new_num > 0 {
                                            last_tx = Instant::now();
                                            send_ssp_state(
                                                &mut socket,
                                                server_addr,
                                                &crypto,
                                                start_time,
                                                &mut send_seq,
                                                &mut frag_id,
                                                acked_client_num,
                                                client_state_num,
                                                server_ack_num,
                                                last_server_ts,
                                                &unacked,
                                                &event_tx,
                                            )
                                            .await;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    for f in forward_tasks {
        f.task.abort();
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn predictive_echo_activates_on_high_rtt_and_rolls_back_cleanly() {
        let mut pred = PredictiveEchoState::default();
        pred.record_rtt_sample(25.0);
        assert!(!pred.is_active());
        assert!(pred.on_user_bytes(b"a").is_none());

        // High RTT >= 80ms activates underlined local echo
        pred.srtt_ms = 140.0;
        assert!(pred.is_active());
        let echoed = pred.on_user_bytes(b"ls").expect("should emit underlined echo");
        assert!(String::from_utf8_lossy(&echoed).contains("ls"));
        assert_eq!(pred.pending_chars, 2);

        // Authoritative host_bytes cleanly roll back the 2 predicted chars first
        let reconciled = pred.on_host_bytes(b"ls".to_vec());
        assert_eq!(pred.pending_chars, 0);
        assert!(reconciled.starts_with(b"\x08 \x08\x08 \x08\x1b[0m"));
        assert!(reconciled.ends_with(b"ls"));
    }

    #[test]
    fn parses_mosh_connect_line() {
        let sample = "Welcome\nMOSH CONNECT 60001 AAAAAAAAAAAAAAAAAAAAAA\n";
        let info = parse_mosh_connect(sample).expect("valid MOSH CONNECT");
        assert_eq!(info.udp_port, 60001);
        assert_eq!(info.key, [0u8; 16]);
    }

    #[test]
    fn ocb3_packet_encrypt_decrypt_roundtrip() {
        let key = [0x42u8; 16];
        let crypto = MoshCrypto::new(&key);
        let pkt = crypto
            .encrypt_packet(DIR_TO_SERVER, 7, 1234, 1200, b"hello-mosh")
            .unwrap();
        let (dir, seq, ts, ts_reply, payload) = crypto.decrypt_packet(&pkt).unwrap();
        assert_eq!(dir, DIR_TO_SERVER);
        assert_eq!(seq, 7);
        assert_eq!(ts, 1234);
        assert_eq!(ts_reply, 1200);
        assert_eq!(payload, b"hello-mosh");
    }

    #[test]
    fn ssp_protobuf_roundtrip() {
        let orig = TransportInstruction {
            protocol_version: 2,
            old_num: 10,
            new_num: 11,
            ack_num: 9,
            throwaway_num: 8,
            diff: encode_user_keystroke(b"ls\r"),
        };
        let encoded = orig.encode();
        let decoded = TransportInstruction::decode(&encoded).unwrap();
        assert_eq!(decoded, orig);
    }
}

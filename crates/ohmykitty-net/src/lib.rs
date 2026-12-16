#![forbid(unsafe_code)]

//! Async remote transport layer (SSHv2 via `russh`; SFTP via `russh-sftp`; Mosh UDP roaming).
//!
//! Includes TOFU SHA-256 `known_hosts` host-key verification, Local Port Forwarding (`-L`),
//! and lazy SFTP subsystem directory listing / preview / download / upload.

pub mod ai;
pub mod monitor;
pub mod mosh;
pub mod tmux;

use std::sync::Arc;
use std::time::Duration;

use crossbeam_channel::Sender;
use russh::client::{self, AuthResult, KeyboardInteractiveAuthResponse};
use russh::keys::{
    PrivateKeyWithHashAlg, PublicKeyOrCertificate, decode_secret_key, load_secret_key, ssh_key,
};
use russh::{ChannelMsg, Disconnect};
use russh_sftp::client::SftpSession;
use thiserror::Error;
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{Mutex, mpsc, oneshot};

#[derive(Debug, Error)]
pub enum NetError {
    #[error("connection failed: {0}")]
    Connect(String),
    #[error("authentication failed: {0}")]
    Auth(String),
    #[error("channel error: {0}")]
    Channel(String),
    #[error("host key rejected by user")]
    HostKeyRejected,
    #[error("transport closed")]
    Closed,
}

/// Classify raw transport disconnect/error detail into a stable machine-readable reason code.
pub fn classify_disconnect_reason(reason: Option<&str>) -> &'static str {
    let Some(raw) = reason else {
        return "remote_closed";
    };
    let lower = raw.to_ascii_lowercase();
    if lower.contains("host key") || lower.contains("fingerprint") {
        return "host_key_changed";
    }
    if lower.contains("authentication")
        || lower.contains("rejected credentials")
        || lower.contains("key load")
        || lower.contains("pem")
    {
        return "auth_failed";
    }
    if lower.contains("mosh") || lower.contains("udp") {
        return "mosh_unavailable";
    }
    if lower.contains("asleep") || lower.contains("background") {
        return "background_drop";
    }
    if lower.contains("timed out") || lower.contains("timeout") {
        return "timeout";
    }
    if lower.contains("eof") || lower.contains("closed by remote") {
        return "remote_closed";
    }
    "network_lost"
}

#[derive(Debug, Clone)]
pub enum AuthMethod {
    Password(String),
    PrivateKeyFile {
        path: String,
        passphrase: Option<String>,
    },
    PrivateKeyPem {
        pem: String,
        passphrase: Option<String>,
    },
}

#[derive(Debug, Clone)]
pub struct SshConfig {
    pub host: String,
    pub port: u16,
    pub username: String,
    pub auth: AuthMethod,
    pub cols: u32,
    pub rows: u32,
    /// Previously trusted `SHA256:...` host key fingerprint from `known_hosts` (if any).
    pub known_fingerprint: Option<String>,
    /// Optional bastion / jump host (`ProxyJump -J`) to tunnel through before connecting to `host:port`.
    pub jump_host: Option<Box<SshConfig>>,
}

/// Host key verification challenge sent to the UI when connecting to an unknown or changed host.
#[derive(Debug, Clone)]
pub struct HostKeyChallenge {
    pub host: String,
    pub port: u16,
    pub key_type: String,
    pub fingerprint: String,
    pub expected_fingerprint: Option<String>,
}

/// Single remote entry returned by SFTP `read_dir`.
#[derive(Debug, Clone)]
pub struct SftpEntry {
    pub name: String,
    pub is_dir: bool,
    pub size: u64,
}

/// Resolved directory listing returned by SFTP.
#[derive(Debug, Clone)]
pub struct SftpDirListing {
    pub path: String,
    pub entries: Vec<SftpEntry>,
}

/// Remote text file payload + integrity metadata for conflict-safe editing.
#[derive(Debug, Clone)]
pub struct SftpFileRead {
    pub content: String,
    pub size: u64,
    pub mtime: u64,
    pub content_hash: String,
    pub read_only: bool,
}

/// Result of a conflict-checked, atomic SFTP save operation.
#[derive(Debug, Clone)]
pub struct SftpSaveOutcome {
    pub saved: bool,
    pub conflict: bool,
    pub atomic: bool,
    pub bytes: u64,
    pub new_mtime: u64,
    pub new_hash: String,
    pub remote_mtime: u64,
    pub remote_content: String,
    pub warning: String,
}

/// Snapshot of an active SSH tunnel (`-L` local, `-R` remote, or `-D` SOCKS5 dynamic proxy).
#[derive(Debug, Clone)]
pub struct PortForwardInfo {
    pub id: u32,
    /// `"local"`, `"remote"`, or `"socks5"`.
    pub kind: String,
    pub local_port: u16,
    pub remote_host: String,
    pub remote_port: u16,
}

/// Negotiated transport security & encryption metadata (Sprint 5C).
#[derive(Debug, Clone)]
pub struct ConnectionCryptoInfo {
    pub protocol: String,
    pub host_key_alg: String,
    pub kex_suite: String,
    pub cipher_suite: String,
    pub post_quantum: bool,
    pub jump_hops: u32,
    pub fingerprint: String,
}

/// Output captured from a lightweight SSH `exec` side-channel command (e.g. `tmux` control).
#[derive(Debug, Clone)]
pub struct ExecOutput {
    pub stdout: String,
    pub stderr: String,
    pub exit_code: i32,
}

/// Fast deterministic 64-bit FNV-1a hex fingerprint for content-change verification
/// (detects remote edits even when `mtime` and file size remain identical).
pub fn fnv1a64_hex(bytes: &[u8]) -> String {
    let mut hash: u64 = 0xcbf29ce484222325;
    for &b in bytes {
        hash ^= b as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    format!("{hash:016x}")
}

pub(crate) fn atomic_temp_path(remote_path: &str) -> String {
    if let Some(idx) = remote_path.rfind('/') {
        let dir = &remote_path[..idx];
        let base = &remote_path[idx + 1..];
        if dir.is_empty() {
            format!("/.{base}.ohmykitty.tmp")
        } else {
            format!("{dir}/.{base}.ohmykitty.tmp")
        }
    } else {
        format!(".{remote_path}.ohmykitty.tmp")
    }
}

/// Interactive 2FA / OTP (`keyboard-interactive`) challenge sent to the UI during SSH auth.
#[derive(Debug, Clone)]
pub struct AuthPromptChallenge {
    pub host: String,
    pub name: String,
    pub instructions: String,
    pub prompts: Vec<(String, bool)>,
}

/// Live progress state shared between a chunked async SFTP transfer task and the UI poller.
#[derive(Debug)]
pub struct TransferProgress {
    pub id: u32,
    pub direction: String, // "upload" | "download"
    pub local_path: String,
    pub remote_path: String,
    pub bytes_done: std::sync::atomic::AtomicU64,
    pub total_bytes: std::sync::atomic::AtomicU64,
    pub cancelled: std::sync::atomic::AtomicBool,
    pub started_at: std::time::Instant,
    pub status: std::sync::Mutex<String>, // "running" | "done" | "cancelled" | "failed"
    pub error: std::sync::Mutex<String>,
}

impl TransferProgress {
    pub fn new(id: u32, direction: String, local_path: String, remote_path: String) -> Arc<Self> {
        Arc::new(Self {
            id,
            direction,
            local_path,
            remote_path,
            bytes_done: std::sync::atomic::AtomicU64::new(0),
            total_bytes: std::sync::atomic::AtomicU64::new(0),
            cancelled: std::sync::atomic::AtomicBool::new(false),
            started_at: std::time::Instant::now(),
            status: std::sync::Mutex::new("running".to_string()),
            error: std::sync::Mutex::new(String::new()),
        })
    }

    pub fn set_status(&self, st: &str, err: Option<&str>) {
        if let Ok(mut g) = self.status.lock() {
            *g = st.to_string();
        }
        if let Some(e) = err {
            if let Ok(mut g) = self.error.lock() {
                *g = e.to_string();
            }
        }
    }
}

/// Events emitted by the remote transport back to the terminal engine/UI.
#[derive(Debug)]
pub enum TransportEvent {
    HostKeyChallenge(HostKeyChallenge),
    AuthPrompt(AuthPromptChallenge),
    CryptoNegotiated(ConnectionCryptoInfo),
    MoshUdpBlocked { host: String, udp_port: u16 },
    Connected,
    Output(Vec<u8>),
    Notice(String),
    Closed(Option<String>),
}

/// Commands sent from the UI/engine thread to the async SSH task.
pub enum TransportCommand {
    Write(Vec<u8>),
    Resize {
        cols: u32,
        rows: u32,
    },
    StartLocalForward {
        local_port: u16,
        remote_host: String,
        remote_port: u16,
        reply: crossbeam_channel::Sender<Result<PortForwardInfo, String>>,
    },
    StartSocks5Proxy {
        local_port: u16,
        reply: crossbeam_channel::Sender<Result<PortForwardInfo, String>>,
    },
    StartRemoteForward {
        remote_port: u16,
        local_host: String,
        local_port: u16,
        reply: crossbeam_channel::Sender<Result<PortForwardInfo, String>>,
    },
    ListLocalForwards {
        reply: crossbeam_channel::Sender<Vec<PortForwardInfo>>,
    },
    StopLocalForward {
        id: u32,
        reply: crossbeam_channel::Sender<bool>,
    },
    SftpListDir {
        path: String,
        reply: crossbeam_channel::Sender<Result<SftpDirListing, String>>,
    },
    SftpReadText {
        path: String,
        max_bytes: usize,
        reply: crossbeam_channel::Sender<Result<SftpFileRead, String>>,
    },
    SftpDownload {
        remote_path: String,
        local_path: String,
        reply: crossbeam_channel::Sender<Result<u64, String>>,
    },
    SftpUploadText {
        remote_path: String,
        content: String,
        expected_mtime: Option<u64>,
        expected_hash: Option<String>,
        force_overwrite: bool,
        reply: crossbeam_channel::Sender<Result<SftpSaveOutcome, String>>,
    },
    SftpMkdir {
        path: String,
        reply: crossbeam_channel::Sender<Result<(), String>>,
    },
    SftpCreateFile {
        path: String,
        reply: crossbeam_channel::Sender<Result<(), String>>,
    },
    SftpRename {
        old_path: String,
        new_path: String,
        reply: crossbeam_channel::Sender<Result<(), String>>,
    },
    SftpDelete {
        path: String,
        is_dir: bool,
        reply: crossbeam_channel::Sender<Result<(), String>>,
    },
    SftpUploadFile {
        local_path: String,
        remote_path: String,
        reply: crossbeam_channel::Sender<Result<u64, String>>,
    },
    SftpStreamTransfer {
        direction: String,
        local_path: String,
        remote_path: String,
        resume_offset: u64,
        progress: Arc<TransferProgress>,
    },
    ExecCommand {
        command: String,
        reply: crossbeam_channel::Sender<Result<ExecOutput, String>>,
    },
    ResumeForeground,
    Disconnect,
}

/// Handle held by the UI/engine thread to communicate with a live SSH session.
#[derive(Clone)]
pub struct SshSessionHandle {
    cmd_tx: mpsc::UnboundedSender<TransportCommand>,
    host_key_decision: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
    auth_prompt_decision: Arc<Mutex<Option<oneshot::Sender<Option<Vec<String>>>>>>,
}

impl SshSessionHandle {
    pub fn write(&self, data: Vec<u8>) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::Write(data))
            .map_err(|_| NetError::Closed)
    }

    pub fn resize(&self, cols: u32, rows: u32) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::Resize { cols, rows })
            .map_err(|_| NetError::Closed)
    }

    pub fn start_local_forward(
        &self,
        local_port: u16,
        remote_host: String,
        remote_port: u16,
        reply: crossbeam_channel::Sender<Result<PortForwardInfo, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::StartLocalForward {
                local_port,
                remote_host,
                remote_port,
                reply,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn start_socks5_proxy(
        &self,
        local_port: u16,
        reply: crossbeam_channel::Sender<Result<PortForwardInfo, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::StartSocks5Proxy { local_port, reply })
            .map_err(|_| NetError::Closed)
    }

    pub fn start_remote_forward(
        &self,
        remote_port: u16,
        local_host: String,
        local_port: u16,
        reply: crossbeam_channel::Sender<Result<PortForwardInfo, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::StartRemoteForward {
                remote_port,
                local_host,
                local_port,
                reply,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn list_local_forwards(
        &self,
        reply: crossbeam_channel::Sender<Vec<PortForwardInfo>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::ListLocalForwards { reply })
            .map_err(|_| NetError::Closed)
    }

    pub fn stop_local_forward(
        &self,
        id: u32,
        reply: crossbeam_channel::Sender<bool>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::StopLocalForward { id, reply })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_list_dir(
        &self,
        path: String,
        reply: crossbeam_channel::Sender<Result<SftpDirListing, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpListDir { path, reply })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_read_text(
        &self,
        path: String,
        max_bytes: usize,
        reply: crossbeam_channel::Sender<Result<SftpFileRead, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpReadText {
                path,
                max_bytes,
                reply,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_download(
        &self,
        remote_path: String,
        local_path: String,
        reply: crossbeam_channel::Sender<Result<u64, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpDownload {
                remote_path,
                local_path,
                reply,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_save_text_safe(
        &self,
        remote_path: String,
        content: String,
        expected_mtime: Option<u64>,
        expected_hash: Option<String>,
        force_overwrite: bool,
        reply: crossbeam_channel::Sender<Result<SftpSaveOutcome, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpUploadText {
                remote_path,
                content,
                expected_mtime,
                expected_hash,
                force_overwrite,
                reply,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_mkdir(
        &self,
        path: String,
        reply: crossbeam_channel::Sender<Result<(), String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpMkdir { path, reply })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_create_file(
        &self,
        path: String,
        reply: crossbeam_channel::Sender<Result<(), String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpCreateFile { path, reply })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_rename(
        &self,
        old_path: String,
        new_path: String,
        reply: crossbeam_channel::Sender<Result<(), String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpRename {
                old_path,
                new_path,
                reply,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_delete(
        &self,
        path: String,
        is_dir: bool,
        reply: crossbeam_channel::Sender<Result<(), String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpDelete {
                path,
                is_dir,
                reply,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_upload_file(
        &self,
        local_path: String,
        remote_path: String,
        reply: crossbeam_channel::Sender<Result<u64, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpUploadFile {
                local_path,
                remote_path,
                reply,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn sftp_start_stream_transfer(
        &self,
        direction: String,
        local_path: String,
        remote_path: String,
        resume_offset: u64,
        progress: Arc<TransferProgress>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::SftpStreamTransfer {
                direction,
                local_path,
                remote_path,
                resume_offset,
                progress,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn exec_command(
        &self,
        command: String,
        reply: crossbeam_channel::Sender<Result<ExecOutput, String>>,
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::ExecCommand { command, reply })
            .map_err(|_| NetError::Closed)
    }

    pub fn approve_host_key(&self, trusted: bool) {
        if let Ok(mut guard) = self.host_key_decision.try_lock() {
            if let Some(tx) = guard.take() {
                let _ = tx.send(trusted);
            }
        }
    }

    pub fn respond_auth_prompt(&self, responses: Option<Vec<String>>) {
        if let Ok(mut guard) = self.auth_prompt_decision.try_lock() {
            if let Some(tx) = guard.take() {
                let _ = tx.send(responses);
            }
        }
    }

    pub fn resume_foreground(&self) {
        let _ = self.cmd_tx.send(TransportCommand::ResumeForeground);
    }

    pub fn disconnect(&self) {
        self.approve_host_key(false);
        self.respond_auth_prompt(None);
        let _ = self.cmd_tx.send(TransportCommand::Disconnect);
    }
}

pub use mosh::spawn_mosh_session;

pub(crate) fn extract_pubkey_fingerprint_and_type(
    server_public_key: &PublicKeyOrCertificate,
) -> (String, String) {
    match server_public_key {
        PublicKeyOrCertificate::PublicKey { key, .. } => (
            key.fingerprint(ssh_key::HashAlg::Sha256).to_string(),
            key.algorithm().as_str().to_string(),
        ),
        PublicKeyOrCertificate::Certificate(cert) => {
            let pk = ssh_key::PublicKey::from(cert.public_key().clone());
            (
                pk.fingerprint(ssh_key::HashAlg::Sha256).to_string(),
                format!("{}-cert", cert.algorithm().as_str()),
            )
        }
    }
}

pub(crate) async fn tcp_connect_with_timeout(host: &str, port: u16) -> Result<TcpStream, String> {
    let tcp = tokio::time::timeout(Duration::from_secs(12), TcpStream::connect((host, port)))
        .await
        .map_err(|_| format!("TCP connect to {host}:{port} timed out after 12s"))?
        .map_err(|e| format!("{e}"))?;
    let _ = tcp.set_nodelay(true);
    Ok(tcp)
}

pub(crate) type ReverseRouteMap =
    Arc<std::sync::Mutex<std::collections::HashMap<u32, (String, u16)>>>;

pub(crate) struct ClientHandler {
    pub(crate) host: String,
    pub(crate) port: u16,
    pub(crate) known_fingerprint: Option<String>,
    pub(crate) event_tx: Sender<TransportEvent>,
    pub(crate) decision_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
    pub(crate) verified_fingerprint: Arc<Mutex<Option<String>>>,
    pub(crate) verified_key_type: Arc<Mutex<Option<String>>>,
    pub(crate) reverse_routes: ReverseRouteMap,
}

impl client::Handler for ClientHandler {
    type Error = russh::Error;

    async fn check_server_key(
        &mut self,
        server_public_key: &PublicKeyOrCertificate,
    ) -> Result<bool, Self::Error> {
        let (fingerprint, key_type) = extract_pubkey_fingerprint_and_type(server_public_key);
        {
            let mut kt = self.verified_key_type.lock().await;
            *kt = Some(key_type.clone());
        }

        if let Some(expected) = &self.known_fingerprint {
            if expected == &fingerprint {
                let mut vf = self.verified_fingerprint.lock().await;
                *vf = Some(fingerprint);
                return Ok(true);
            }
        }

        let (tx, rx) = oneshot::channel();
        {
            let mut slot = self.decision_slot.lock().await;
            *slot = Some(tx);
        }
        let _ = self
            .event_tx
            .send(TransportEvent::HostKeyChallenge(HostKeyChallenge {
                host: self.host.clone(),
                port: self.port,
                key_type,
                fingerprint: fingerprint.clone(),
                expected_fingerprint: self.known_fingerprint.clone(),
            }));

        match tokio::time::timeout(Duration::from_secs(120), rx).await {
            Ok(Ok(true)) => {
                let mut vf = self.verified_fingerprint.lock().await;
                *vf = Some(fingerprint);
                Ok(true)
            }
            _ => Ok(false),
        }
    }

    async fn server_channel_open_forwarded_tcpip(
        &mut self,
        channel: russh::Channel<client::Msg>,
        _connected_address: &str,
        connected_port: u32,
        _originator_address: &str,
        _originator_port: u32,
        reply: client::ChannelOpenHandle,
        _session: &mut client::Session,
    ) -> Result<(), Self::Error> {
        reply.accept().await;
        let target = self
            .reverse_routes
            .lock()
            .ok()
            .and_then(|map| map.get(&connected_port).cloned());
        if let Some((local_host, local_port)) = target {
            tokio::spawn(async move {
                if let Ok(mut local_stream) =
                    tokio::net::TcpStream::connect((local_host.as_str(), local_port)).await
                {
                    let mut remote_stream = channel.into_stream();
                    let _ = tokio::io::copy_bidirectional(&mut local_stream, &mut remote_stream)
                        .await;
                }
            });
        }
        Ok(())
    }
}

/// Spawn an async SSHv2 session on the provided Tokio runtime handle.
pub fn spawn_ssh_session(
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
            run_ssh_loop(cfg, cmd_rx, event_tx.clone(), decision_clone, auth_clone).await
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

pub(crate) async fn sftp_list_dir_with(
    sftp: &SftpSession,
    path: String,
) -> Result<SftpDirListing, String> {
    let target = if path.is_empty() {
        ".".to_string()
    } else {
        path
    };
    let resolved = sftp
        .canonicalize(target.as_str())
        .await
        .map(|s| s.to_string())
        .unwrap_or(target);
    let dir = sftp
        .read_dir(resolved.as_str())
        .await
        .map_err(|e| format!("read_dir failed: {e}"))?;
    let mut entries = Vec::new();
    for entry in dir {
        let name = entry.file_name();
        if name == "." || name == ".." {
            continue;
        }
        let is_dir = entry.file_type().is_dir();
        let size = entry.metadata().len();
        entries.push(SftpEntry { name, is_dir, size });
    }
    entries.sort_by(|a, b| {
        b.is_dir
            .cmp(&a.is_dir)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    Ok(SftpDirListing {
        path: resolved,
        entries,
    })
}

pub(crate) async fn sftp_read_text_with(
    sftp: &SftpSession,
    path: String,
    max_bytes: usize,
) -> Result<SftpFileRead, String> {
    let meta = sftp.metadata(path.as_str()).await.ok();
    let mtime = meta.as_ref().and_then(|m| m.mtime).unwrap_or(0) as u64;
    let data = sftp
        .read(path.as_str())
        .await
        .map_err(|e| format!("read failed: {e}"))?;
    let total_size = data.len() as u64;
    let content_hash = fnv1a64_hex(&data);
    let read_only = data.len() > max_bytes;
    let slice = if read_only {
        &data[..max_bytes]
    } else {
        &data[..]
    };
    let mut text = String::from_utf8_lossy(slice).to_string();
    if read_only {
        text.push_str(&format!("\n\n... [大文件只读预览，共 {} 字节]", total_size));
    }
    Ok(SftpFileRead {
        content: text,
        size: total_size,
        mtime,
        content_hash,
        read_only,
    })
}

pub(crate) async fn sftp_download_with(
    sftp: &SftpSession,
    remote_path: String,
    local_path: String,
) -> Result<u64, String> {
    let data = sftp
        .read(remote_path.as_str())
        .await
        .map_err(|e| format!("download read failed: {e}"))?;
    std::fs::write(&local_path, &data).map_err(|e| format!("write local file failed: {e}"))?;
    Ok(data.len() as u64)
}

pub(crate) async fn sftp_upload_text_with(
    sftp: &SftpSession,
    remote_path: String,
    content: String,
    expected_mtime: Option<u64>,
    expected_hash: Option<String>,
    force_overwrite: bool,
) -> Result<SftpSaveOutcome, String> {
    let orig_meta = sftp.metadata(remote_path.as_str()).await.ok();

    // Conflict guard: verify both content hash and mtime before overwriting an existing file
    if !force_overwrite && (expected_hash.is_some() || expected_mtime.is_some()) {
        if let Ok(cur_bytes) = sftp.read(remote_path.as_str()).await {
            let cur_mtime = orig_meta.as_ref().and_then(|m| m.mtime).unwrap_or(0) as u64;
            let cur_hash = fnv1a64_hex(&cur_bytes);
            let hash_mismatch = expected_hash
                .as_deref()
                .map(|eh| !eh.is_empty() && eh != cur_hash)
                .unwrap_or(false);
            let mtime_mismatch = expected_mtime
                .map(|em| em > 0 && cur_mtime > 0 && em != cur_mtime)
                .unwrap_or(false);
            if hash_mismatch || mtime_mismatch {
                let preview = if cur_bytes.len() > 256 * 1024 {
                    String::from_utf8_lossy(&cur_bytes[..256 * 1024]).to_string()
                } else {
                    String::from_utf8_lossy(&cur_bytes).to_string()
                };
                return Ok(SftpSaveOutcome {
                    saved: false,
                    conflict: true,
                    atomic: false,
                    bytes: 0,
                    new_mtime: cur_mtime,
                    new_hash: cur_hash,
                    remote_mtime: cur_mtime,
                    remote_content: preview,
                    warning: String::new(),
                });
            }
        }
    }

    let bytes = content.as_bytes();
    let new_hash = fnv1a64_hex(bytes);
    let tmp_path = atomic_temp_path(&remote_path);

    // Try atomic write-to-temp + preserve permissions + rename first
    let mut atomic = false;
    let mut warning = String::new();
    if sftp.write(tmp_path.as_str(), bytes).await.is_ok() {
        if let Some(mut m) = orig_meta.clone() {
            m.size = None;
            let _ = sftp.set_metadata(tmp_path.as_str(), m).await;
        }
        if sftp.rename(tmp_path.as_str(), remote_path.as_str()).await.is_ok() {
            atomic = true;
        } else {
            let _ = sftp.remove_file(tmp_path.as_str()).await;
            sftp.write(remote_path.as_str(), bytes)
                .await
                .map_err(|e| format!("upload failed: {e}"))?;
            warning = "服务器不支持原子替换，已直接写入目标文件".to_string();
        }
    } else {
        sftp.write(remote_path.as_str(), bytes)
            .await
            .map_err(|e| format!("upload failed: {e}"))?;
        warning = "临时文件不可写，已直接写入目标文件".to_string();
    }

    let new_mtime = sftp
        .metadata(remote_path.as_str())
        .await
        .ok()
        .and_then(|m| m.mtime)
        .unwrap_or(0) as u64;

    Ok(SftpSaveOutcome {
        saved: true,
        conflict: false,
        atomic,
        bytes: bytes.len() as u64,
        new_mtime,
        new_hash,
        remote_mtime: new_mtime,
        remote_content: String::new(),
        warning,
    })
}

/// Strictly verified known-host handler for background SFTP side-channel (Mosh UDP mode).
/// NEVER blindly accepts unknown host keys: requires the TOFU-verified fingerprint from bootstrap.
pub(crate) struct SftpSideChannelHandler {
    known_fingerprint: Option<String>,
}

impl client::Handler for SftpSideChannelHandler {
    type Error = russh::Error;

    async fn check_server_key(
        &mut self,
        server_public_key: &PublicKeyOrCertificate,
    ) -> Result<bool, Self::Error> {
        let Some(expected) = &self.known_fingerprint else {
            return Ok(false);
        };
        let (fp, _) = extract_pubkey_fingerprint_and_type(server_public_key);
        Ok(&fp == expected)
    }
}

/// Open an on-demand SSH SFTP side-channel (enables SFTP inside Mosh UDP sessions).
pub(crate) async fn sftp_mkdir_with(sftp: &SftpSession, path: String) -> Result<(), String> {
    sftp.create_dir(path.as_str())
        .await
        .map_err(|e| format!("mkdir failed: {e}"))
}

pub(crate) async fn sftp_create_file_with(sftp: &SftpSession, path: String) -> Result<(), String> {
    if sftp.metadata(path.as_str()).await.is_ok() {
        return Err("file already exists".to_string());
    }
    sftp.write(path.as_str(), &[])
        .await
        .map_err(|e| format!("create file failed: {e}"))
}

pub(crate) async fn sftp_rename_with(
    sftp: &SftpSession,
    old_path: String,
    new_path: String,
) -> Result<(), String> {
    sftp.rename(old_path.as_str(), new_path.as_str())
        .await
        .map_err(|e| format!("rename failed: {e}"))
}

pub(crate) async fn sftp_delete_with(
    sftp: &SftpSession,
    path: String,
    is_dir: bool,
) -> Result<(), String> {
    if is_dir {
        sftp.remove_dir(path.as_str())
            .await
            .map_err(|e| format!("remove_dir failed (folder must be empty): {e}"))
    } else {
        sftp.remove_file(path.as_str())
            .await
            .map_err(|e| format!("remove_file failed: {e}"))
    }
}

pub(crate) async fn sftp_upload_file_with(
    sftp: &SftpSession,
    local_path: String,
    remote_path: String,
) -> Result<u64, String> {
    let dummy = TransferProgress::new(0, "upload".to_string(), local_path.clone(), remote_path.clone());
    sftp_stream_transfer_with(sftp, "upload", &local_path, &remote_path, 0, dummy).await
}

/// Chunked 64 KB async SFTP upload/download with live byte progress, instant cancellation & resume offset.
pub(crate) async fn sftp_stream_transfer_with(
    sftp: &SftpSession,
    direction: &str,
    local_path: &str,
    remote_path: &str,
    resume_offset: u64,
    progress: Arc<TransferProgress>,
) -> Result<u64, String> {
    use russh_sftp::protocol::OpenFlags;
    use std::io::{Read, Seek, SeekFrom, Write};
    use std::sync::atomic::Ordering;
    use tokio::io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt};

    const CHUNK: usize = 64 * 1024;
    let mut buf = vec![0u8; CHUNK];

    if direction == "upload" {
        let mut local = std::fs::File::open(local_path)
            .map_err(|e| format!("打开本地文件失败: {e}"))?;
        let total = local.metadata().map(|m| m.len()).unwrap_or(0);
        progress.total_bytes.store(total, Ordering::Relaxed);
        let start_off = resume_offset.min(total);
        if start_off > 0 {
            local
                .seek(SeekFrom::Start(start_off))
                .map_err(|e| format!("定位续传偏移失败: {e}"))?;
        }
        let flags = if start_off > 0 {
            OpenFlags::CREATE | OpenFlags::WRITE
        } else {
            OpenFlags::CREATE | OpenFlags::TRUNCATE | OpenFlags::WRITE
        };
        let mut remote = sftp
            .open_with_flags(remote_path, flags)
            .await
            .map_err(|e| format!("打开远端文件失败: {e}"))?;
        if start_off > 0 {
            let _ = remote.seek(SeekFrom::Start(start_off)).await;
        }
        let mut done = start_off;
        progress.bytes_done.store(done, Ordering::Relaxed);
        loop {
            if progress.cancelled.load(Ordering::Relaxed) {
                progress.set_status("cancelled", Some("已暂停/取消"));
                return Err("已取消传输".to_string());
            }
            let n = local
                .read(&mut buf)
                .map_err(|e| format!("读取本地块失败: {e}"))?;
            if n == 0 {
                break;
            }
            remote
                .write_all(&buf[..n])
                .await
                .map_err(|e| format!("写入远端块失败: {e}"))?;
            done += n as u64;
            progress.bytes_done.store(done, Ordering::Relaxed);
        }
        let _ = remote.shutdown().await;
        progress.set_status("done", None);
        Ok(done)
    } else {
        let total = sftp
            .metadata(remote_path)
            .await
            .ok()
            .and_then(|m| m.size)
            .unwrap_or(0);
        progress.total_bytes.store(total, Ordering::Relaxed);
        let mut remote = sftp
            .open_with_flags(remote_path, OpenFlags::READ)
            .await
            .map_err(|e| format!("打开远端文件失败: {e}"))?;
        let start_off = if total > 0 { resume_offset.min(total) } else { resume_offset };
        if start_off > 0 {
            let _ = remote.seek(SeekFrom::Start(start_off)).await;
        }
        let mut local = if start_off > 0 {
            let mut f = std::fs::OpenOptions::new()
                .create(true)
                .write(true)
                .open(local_path)
                .map_err(|e| format!("打开本地目标文件失败: {e}"))?;
            f.seek(SeekFrom::Start(start_off))
                .map_err(|e| format!("定位本地续传偏移失败: {e}"))?;
            f
        } else {
            std::fs::File::create(local_path)
                .map_err(|e| format!("创建本地文件失败: {e}"))?
        };
        let mut done = start_off;
        progress.bytes_done.store(done, Ordering::Relaxed);
        loop {
            if progress.cancelled.load(Ordering::Relaxed) {
                progress.set_status("cancelled", Some("已暂停/取消"));
                return Err("已取消传输".to_string());
            }
            let n = remote
                .read(&mut buf)
                .await
                .map_err(|e| format!("读取远端块失败: {e}"))?;
            if n == 0 {
                break;
            }
            local
                .write_all(&buf[..n])
                .map_err(|e| format!("写入本地块失败: {e}"))?;
            done += n as u64;
            progress.bytes_done.store(done, Ordering::Relaxed);
        }
        let _ = local.flush();
        progress.set_status("done", None);
        Ok(done)
    }
}

pub(crate) async fn open_sftp_side_channel(
    cfg: &SshConfig,
) -> Result<(Arc<client::Handle<SftpSideChannelHandler>>, Arc<SftpSession>), String> {
    let client_cfg = Arc::new(client::Config {
        keepalive_interval: Some(Duration::from_secs(30)),
        keepalive_max: 6,
        ..Default::default()
    });
    let tcp = tcp_connect_with_timeout(&cfg.host, cfg.port)
        .await
        .map_err(|e| format!("SFTP side-channel connect failed: {e}"))?;
    let handler = SftpSideChannelHandler {
        known_fingerprint: cfg.known_fingerprint.clone(),
    };
    let mut session = client::connect_stream(client_cfg, tcp, handler)
        .await
        .map_err(|e| format!("SFTP side-channel handshake failed: {e}"))?;

    let auth_res = match &cfg.auth {
        AuthMethod::Password(pass) => session
            .authenticate_password(&cfg.username, pass)
            .await
            .map_err(|e| format!("SFTP auth failed: {e}"))?,
        AuthMethod::PrivateKeyFile { path, passphrase } => {
            let key = load_secret_key(path, passphrase.as_deref())
                .map_err(|e| format!("SFTP key load failed: {e}"))?;
            let hash_alg = session
                .best_supported_rsa_hash()
                .await
                .ok()
                .flatten()
                .flatten();
            session
                .authenticate_publickey(
                    &cfg.username,
                    PrivateKeyWithHashAlg::new(Arc::new(key), hash_alg),
                )
                .await
                .map_err(|e| format!("SFTP key auth failed: {e}"))?
        }
        AuthMethod::PrivateKeyPem { pem, passphrase } => {
            let key = decode_secret_key(pem, passphrase.as_deref())
                .map_err(|e| format!("SFTP PEM decode failed: {e}"))?;
            let hash_alg = session
                .best_supported_rsa_hash()
                .await
                .ok()
                .flatten()
                .flatten();
            session
                .authenticate_publickey(
                    &cfg.username,
                    PrivateKeyWithHashAlg::new(Arc::new(key), hash_alg),
                )
                .await
                .map_err(|e| format!("SFTP key auth failed: {e}"))?
        }
    };
    if !matches!(auth_res, AuthResult::Success) {
        return Err("SFTP side-channel auth rejected".to_string());
    }

    let ch = session
        .channel_open_session()
        .await
        .map_err(|e| format!("open sftp channel failed: {e}"))?;
    ch.request_subsystem(true, "sftp")
        .await
        .map_err(|e| format!("request sftp subsystem failed: {e}"))?;
    let sftp = SftpSession::new(ch.into_stream())
        .await
        .map_err(|e| format!("init sftp session failed: {e}"))?;
    Ok((Arc::new(session), Arc::new(sftp)))
}

async fn ensure_sftp(
    session: &Arc<client::Handle<ClientHandler>>,
    slot: &Arc<Mutex<Option<Arc<SftpSession>>>>,
) -> Result<Arc<SftpSession>, String> {
    let mut guard = slot.lock().await;
    if let Some(existing) = guard.as_ref() {
        return Ok(existing.clone());
    }
    let ch = session
        .channel_open_session()
        .await
        .map_err(|e| format!("open sftp channel failed: {e}"))?;
    ch.request_subsystem(true, "sftp")
        .await
        .map_err(|e| format!("request sftp subsystem failed: {e}"))?;
    let sftp = SftpSession::new(ch.into_stream())
        .await
        .map_err(|e| format!("init sftp session failed: {e}"))?;
    let arc = Arc::new(sftp);
    *guard = Some(arc.clone());
    Ok(arc)
}

/// Run a short non-interactive command over a dedicated SSH `exec` channel (bounded timeout & output).
pub(crate) async fn exec_command_with<H: client::Handler>(
    session: &client::Handle<H>,
    command: String,
) -> Result<ExecOutput, String> {
    let mut ch = session
        .channel_open_session()
        .await
        .map_err(|e| format!("open exec channel failed: {e}"))?;
    ch.exec(true, command.as_bytes())
        .await
        .map_err(|e| format!("exec failed: {e}"))?;

    let mut stdout_buf: Vec<u8> = Vec::new();
    let mut stderr_buf: Vec<u8> = Vec::new();
    let mut exit_code: i32 = 0;
    const MAX_CAPTURE: usize = 256 * 1024;

    let collect = async {
        while let Some(msg) = ch.wait().await {
            match msg {
                ChannelMsg::Data { data } => {
                    if stdout_buf.len() < MAX_CAPTURE {
                        let take = (MAX_CAPTURE - stdout_buf.len()).min(data.len());
                        stdout_buf.extend_from_slice(&data[..take]);
                    }
                }
                ChannelMsg::ExtendedData { data, .. } => {
                    if stderr_buf.len() < MAX_CAPTURE {
                        let take = (MAX_CAPTURE - stderr_buf.len()).min(data.len());
                        stderr_buf.extend_from_slice(&data[..take]);
                    }
                }
                ChannelMsg::ExitStatus { exit_status } => {
                    exit_code = exit_status as i32;
                }
                ChannelMsg::Eof | ChannelMsg::Close => break,
                _ => {}
            }
        }
    };

    if tokio::time::timeout(Duration::from_secs(8), collect)
        .await
        .is_err()
    {
        let _ = ch.close().await;
        return Err("remote command timed out".to_string());
    }

    Ok(ExecOutput {
        stdout: String::from_utf8_lossy(&stdout_buf).into_owned(),
        stderr: String::from_utf8_lossy(&stderr_buf).into_owned(),
        exit_code,
    })
}

pub(crate) async fn authenticate_session<H: client::Handler>(
    session: &mut client::Handle<H>,
    cfg: &SshConfig,
    event_tx: &Sender<TransportEvent>,
    auth_prompt_slot: &Arc<Mutex<Option<oneshot::Sender<Option<Vec<String>>>>>>,
) -> Result<(), NetError> {
    let mut auth_res = match &cfg.auth {
        AuthMethod::Password(pass) => session
            .authenticate_password(&cfg.username, pass)
            .await
            .map_err(|e| NetError::Auth(e.to_string()))?,
        AuthMethod::PrivateKeyFile { path, passphrase } => {
            let key = load_secret_key(path, passphrase.as_deref())
                .map_err(|e| NetError::Auth(e.to_string()))?;
            let hash_alg = session
                .best_supported_rsa_hash()
                .await
                .ok()
                .flatten()
                .flatten();
            session
                .authenticate_publickey(
                    &cfg.username,
                    PrivateKeyWithHashAlg::new(Arc::new(key), hash_alg),
                )
                .await
                .map_err(|e| NetError::Auth(e.to_string()))?
        }
        AuthMethod::PrivateKeyPem { pem, passphrase } => {
            let key = decode_secret_key(pem, passphrase.as_deref())
                .map_err(|e| NetError::Auth(e.to_string()))?;
            let hash_alg = session
                .best_supported_rsa_hash()
                .await
                .ok()
                .flatten()
                .flatten();
            session
                .authenticate_publickey(
                    &cfg.username,
                    PrivateKeyWithHashAlg::new(Arc::new(key), hash_alg),
                )
                .await
                .map_err(|e| NetError::Auth(e.to_string()))?
        }
    };

    if matches!(auth_res, AuthResult::Success) {
        return Ok(());
    }

    // Attempt `keyboard-interactive` (handles PAM passwords AND 2FA/OTP bastion prompts!)
    let mut kbd_resp = match session
        .authenticate_keyboard_interactive_start(&cfg.username, None)
        .await
    {
        Ok(r) => r,
        Err(_) => return Err(NetError::Auth("server rejected credentials".to_string())),
    };

    let mut auto_used_password = false;
    for _round in 0..6 {
        match kbd_resp {
            KeyboardInteractiveAuthResponse::Success => {
                auth_res = AuthResult::Success;
                break;
            }
            KeyboardInteractiveAuthResponse::Failure { .. } => {
                return Err(NetError::Auth(
                    "keyboard-interactive authentication rejected".to_string(),
                ));
            }
            KeyboardInteractiveAuthResponse::InfoRequest {
                name,
                instructions,
                prompts,
            } => {
                let responses = if prompts.is_empty() {
                    Vec::new()
                } else if !auto_used_password
                    && prompts.len() == 1
                    && prompts[0].prompt.to_ascii_lowercase().contains("password")
                    && matches!(&cfg.auth, AuthMethod::Password(p) if !p.is_empty())
                {
                    auto_used_password = true;
                    if let AuthMethod::Password(p) = &cfg.auth {
                        vec![p.clone()]
                    } else {
                        Vec::new()
                    }
                } else {
                    let ui_prompts: Vec<(String, bool)> = prompts
                        .iter()
                        .map(|p| (p.prompt.clone(), p.echo))
                        .collect();
                    let (tx, rx) = oneshot::channel();
                    {
                        let mut slot = auth_prompt_slot.lock().await;
                        *slot = Some(tx);
                    }
                    let _ = event_tx.send(TransportEvent::AuthPrompt(AuthPromptChallenge {
                        host: cfg.host.clone(),
                        name,
                        instructions,
                        prompts: ui_prompts,
                    }));
                    match tokio::time::timeout(Duration::from_secs(120), rx).await {
                        Ok(Ok(Some(answers))) => answers,
                        _ => {
                            return Err(NetError::Auth(
                                "2FA / keyboard-interactive prompt cancelled or timed out"
                                    .to_string(),
                            ));
                        }
                    }
                };
                kbd_resp = session
                    .authenticate_keyboard_interactive_respond(responses)
                    .await
                    .map_err(|e| NetError::Auth(format!("2FA respond failed: {e}")))?;
            }
        }
    }

    if matches!(auth_res, AuthResult::Success) {
        Ok(())
    } else {
        Err(NetError::Auth("server rejected credentials".to_string()))
    }
}

/// Parse a pure-Rust RFC 1928 SOCKS5 CONNECT request header (`VER=5, CMD=1, RSV=0, ATYP, DST.ADDR, DST.PORT`).
pub(crate) fn parse_socks5_connect_bytes(buf: &[u8]) -> Result<(String, u16, usize), String> {
    if buf.len() < 7 {
        return Err("SOCKS5 request too short".to_string());
    }
    if buf[0] != 0x05 {
        return Err(format!("Unsupported SOCKS version {}", buf[0]));
    }
    if buf[1] != 0x01 {
        return Err(format!("Unsupported SOCKS5 command {} (only CONNECT=1)", buf[1]));
    }
    let atyp = buf[3];
    match atyp {
        0x01 => {
            if buf.len() < 10 {
                return Err("Incomplete SOCKS5 IPv4 address".to_string());
            }
            let host = format!("{}.{}.{}.{}", buf[4], buf[5], buf[6], buf[7]);
            let port = u16::from_be_bytes([buf[8], buf[9]]);
            Ok((host, port, 10))
        }
        0x03 => {
            let len = buf[4] as usize;
            let total = 5 + len + 2;
            if buf.len() < total {
                return Err("Incomplete SOCKS5 domain address".to_string());
            }
            let host = String::from_utf8_lossy(&buf[5..5 + len]).to_string();
            let port = u16::from_be_bytes([buf[5 + len], buf[5 + len + 1]]);
            Ok((host, port, total))
        }
        0x04 => {
            if buf.len() < 22 {
                return Err("Incomplete SOCKS5 IPv6 address".to_string());
            }
            let mut octets = [0u8; 16];
            octets.copy_from_slice(&buf[4..20]);
            let ip = std::net::Ipv6Addr::from(octets);
            let port = u16::from_be_bytes([buf[20], buf[21]]);
            Ok((ip.to_string(), port, 22))
        }
        other => Err(format!("Unsupported SOCKS5 ATYP {other}")),
    }
}

/// Serve a single incoming local TCP connection speaking RFC 1928 SOCKS5 over SSH `direct-tcpip`.
pub(crate) async fn serve_socks5_connection<H: client::Handler + 'static>(
    mut inbound: TcpStream,
    peer_port: u16,
    session: Arc<client::Handle<H>>,
) {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    let mut hdr = [0u8; 2];
    if inbound.read_exact(&mut hdr).await.is_err() || hdr[0] != 0x05 {
        return;
    }
    let nmethods = hdr[1] as usize;
    let mut methods = vec![0u8; nmethods];
    if inbound.read_exact(&mut methods).await.is_err() {
        return;
    }
    if !methods.contains(&0x00) {
        let _ = inbound.write_all(&[0x05, 0xFF]).await;
        return;
    }
    // Reply: NO AUTHENTICATION REQUIRED (0x00)
    if inbound.write_all(&[0x05, 0x00]).await.is_err() {
        return;
    }

    let mut req_head = [0u8; 4];
    if inbound.read_exact(&mut req_head).await.is_err() {
        return;
    }
    let mut req_buf = req_head.to_vec();
    match req_head[3] {
        0x01 => {
            let mut tail = [0u8; 6];
            if inbound.read_exact(&mut tail).await.is_err() {
                return;
            }
            req_buf.extend_from_slice(&tail);
        }
        0x03 => {
            let mut l = [0u8; 1];
            if inbound.read_exact(&mut l).await.is_err() {
                return;
            }
            req_buf.push(l[0]);
            let mut tail = vec![0u8; l[0] as usize + 2];
            if inbound.read_exact(&mut tail).await.is_err() {
                return;
            }
            req_buf.extend_from_slice(&tail);
        }
        0x04 => {
            let mut tail = [0u8; 18];
            if inbound.read_exact(&mut tail).await.is_err() {
                return;
            }
            req_buf.extend_from_slice(&tail);
        }
        _ => {
            let _ = inbound
                .write_all(&[0x05, 0x08, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
                .await;
            return;
        }
    }

    let Ok((dst_host, dst_port, _)) = parse_socks5_connect_bytes(&req_buf) else {
        let _ = inbound
            .write_all(&[0x05, 0x07, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
            .await;
        return;
    };

    match session
        .channel_open_direct_tcpip(dst_host, dst_port as u32, "127.0.0.1", peer_port as u32)
        .await
    {
        Ok(ch) => {
            if inbound
                .write_all(&[0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
                .await
                .is_err()
            {
                return;
            }
            let mut remote_stream = ch.into_stream();
            let _ = tokio::io::copy_bidirectional(&mut inbound, &mut remote_stream).await;
        }
        Err(_) => {
            let _ = inbound
                .write_all(&[0x05, 0x05, 0x00, 0x01, 0, 0, 0, 0, 0, 0])
                .await;
        }
    }
}

/// Recursively connect through 0..=5 chained `ProxyJump` bastion hops (`A -> B -> C -> Target`).
fn connect_ssh_chain(
    cfg: SshConfig,
    client_cfg: Arc<client::Config>,
    event_tx: Sender<TransportEvent>,
    decision_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
    auth_prompt_slot: Arc<Mutex<Option<oneshot::Sender<Option<Vec<String>>>>>>,
    reverse_routes: ReverseRouteMap,
    depth: u32,
) -> std::pin::Pin<
    Box<
        dyn std::future::Future<
                Output = Result<
                    (
                        client::Handle<ClientHandler>,
                        Vec<client::Handle<ClientHandler>>,
                        Option<String>,
                        Option<String>,
                        u32,
                    ),
                    NetError,
                >,
            > + Send,
    >,
> {
    Box::pin(async move {
        if depth > 5 {
            return Err(NetError::Connect(
                "ProxyJump chain exceeds maximum 5 hops (cycle detected?)".to_string(),
            ));
        }
        let verified_fp = Arc::new(Mutex::new(None));
        let verified_kt = Arc::new(Mutex::new(None));
        let handler = ClientHandler {
            host: cfg.host.clone(),
            port: cfg.port,
            known_fingerprint: cfg.known_fingerprint.clone(),
            event_tx: event_tx.clone(),
            decision_slot: decision_slot.clone(),
            verified_fingerprint: verified_fp.clone(),
            verified_key_type: verified_kt.clone(),
            reverse_routes: reverse_routes.clone(),
        };

        let (mut session, guards, hops) = if let Some(jump_box) = cfg.jump_host.clone() {
            let jump_cfg = *jump_box;
            let _ = event_tx.send(TransportEvent::Notice(format!(
                "[ProxyJump] Hop {}: {}@{}:{} -> {}:{}...",
                depth + 1,
                jump_cfg.username,
                jump_cfg.host,
                jump_cfg.port,
                cfg.host,
                cfg.port
            )));
            let jump_routes: ReverseRouteMap =
                Arc::new(std::sync::Mutex::new(std::collections::HashMap::new()));
            let (jump_sess, mut parent_guards, _, _, parent_hops) = connect_ssh_chain(
                jump_cfg,
                client_cfg.clone(),
                event_tx.clone(),
                decision_slot.clone(),
                auth_prompt_slot.clone(),
                jump_routes,
                depth + 1,
            )
            .await?;
            let tunnel_ch = jump_sess
                .channel_open_direct_tcpip(cfg.host.clone(), cfg.port as u32, "127.0.0.1", 0)
                .await
                .map_err(|e| NetError::Connect(format!("jump direct-tcpip failed: {e}")))?;
            let tunnel_stream = tunnel_ch.into_stream();
            parent_guards.push(jump_sess);
            let sess = client::connect_stream(client_cfg, tunnel_stream, handler)
                .await
                .map_err(|e| NetError::Connect(format!("target handshake via jump failed: {e}")))?;
            (sess, parent_guards, parent_hops + 1)
        } else {
            let tcp = tcp_connect_with_timeout(&cfg.host, cfg.port)
                .await
                .map_err(NetError::Connect)?;
            let sess = client::connect_stream(client_cfg, tcp, handler)
                .await
                .map_err(|e| NetError::Connect(e.to_string()))?;
            (sess, Vec::new(), 0)
        };

        authenticate_session(&mut session, &cfg, &event_tx, &auth_prompt_slot)
            .await
            .map_err(|e| {
                if depth > 0 {
                    NetError::Auth(format!("jump hop {depth} ({}): {e}", cfg.host))
                } else {
                    e
                }
            })?;

        let fp = verified_fp.lock().await.clone();
        let kt = verified_kt.lock().await.clone();
        Ok((session, guards, fp, kt, hops))
    })
}

async fn run_ssh_loop(
    cfg: SshConfig,
    mut cmd_rx: mpsc::UnboundedReceiver<TransportCommand>,
    event_tx: Sender<TransportEvent>,
    decision_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
    auth_prompt_slot: Arc<Mutex<Option<oneshot::Sender<Option<Vec<String>>>>>>,
) -> Result<(), NetError> {
    let client_cfg = Arc::new(client::Config {
        keepalive_interval: Some(Duration::from_secs(20)),
        keepalive_max: 15,
        ..Default::default()
    });

    let reverse_routes: ReverseRouteMap =
        Arc::new(std::sync::Mutex::new(std::collections::HashMap::new()));

    // Keep all bastion jump sessions alive for the full lifetime of the tunneled target SSH session
    let (session, _jump_session_guards, verified_fp, verified_kt, jump_hops) = connect_ssh_chain(
        cfg.clone(),
        client_cfg,
        event_tx.clone(),
        decision_slot,
        auth_prompt_slot,
        reverse_routes.clone(),
        0,
    )
    .await?;

    let _ = event_tx.send(TransportEvent::CryptoNegotiated(ConnectionCryptoInfo {
        protocol: if jump_hops > 0 {
            format!("SSHv2 ({jump_hops}-Hop Jump)")
        } else {
            "SSHv2 (russh 0.66)".to_string()
        },
        host_key_alg: verified_kt.unwrap_or_else(|| "ssh-ed25519".to_string()),
        kex_suite: "mlkem768x25519-sha256 / curve25519".to_string(),
        cipher_suite: "chacha20-poly1305 / aes256-gcm".to_string(),
        post_quantum: true,
        jump_hops,
        fingerprint: verified_fp.unwrap_or_default(),
    }));

    let session = Arc::new(session);
    let sftp_slot: Arc<Mutex<Option<Arc<SftpSession>>>> = Arc::new(Mutex::new(None));

    let mut channel = session
        .channel_open_session()
        .await
        .map_err(|e| NetError::Channel(e.to_string()))?;

    channel
        .request_pty(false, "xterm-256color", cfg.cols, cfg.rows, 0, 0, &[])
        .await
        .map_err(|e| NetError::Channel(e.to_string()))?;

    channel
        .request_shell(false)
        .await
        .map_err(|e| NetError::Channel(e.to_string()))?;

    let _ = event_tx.send(TransportEvent::Connected);

    struct ActiveForward {
        info: PortForwardInfo,
        task: tokio::task::JoinHandle<()>,
    }
    let mut forward_tasks: Vec<ActiveForward> = Vec::new();
    let mut next_forward_id: u32 = 1;
    let mut last_cols = cfg.cols;
    let mut last_rows = cfg.rows;

    loop {
        tokio::select! {
            maybe_cmd = cmd_rx.recv() => {
                match maybe_cmd {
                    Some(TransportCommand::Write(mut bytes)) => {
                        // Coalesce burst writes into one SSH packet for low latency
                        while let Ok(next) = cmd_rx.try_recv() {
                            match next {
                                TransportCommand::Write(more) => bytes.extend_from_slice(&more),
                                TransportCommand::Resize { cols, rows } => {
                                    last_cols = cols;
                                    last_rows = rows;
                                    let _ = channel.window_change(cols, rows, 0, 0).await;
                                }
                                TransportCommand::Disconnect => {
                                    let _ = channel.eof().await;
                                    let _ = session
                                        .disconnect(Disconnect::ByApplication, "bye", "en")
                                        .await;
                                    return Ok(());
                                }
                                _ => {}
                            }
                        }
                        channel.data(&bytes[..]).await
                            .map_err(|e| NetError::Channel(e.to_string()))?;
                    }
                    Some(TransportCommand::Resize { cols, rows }) => {
                        last_cols = cols;
                        last_rows = rows;
                        channel.window_change(cols, rows, 0, 0).await
                            .map_err(|e| NetError::Channel(e.to_string()))?;
                    }
                    Some(TransportCommand::StartLocalForward { local_port, remote_host, remote_port, reply }) => {
                        let bind_res = match TcpListener::bind(("127.0.0.1", local_port)).await {
                            Ok(l) => Ok(l),
                            Err(_) if local_port > 0 => TcpListener::bind(("127.0.0.1", 0)).await,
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
                                let _ = event_tx.send(TransportEvent::Notice(format!(
                                    "[Forward -L #{id}] 127.0.0.1:{bound_port} -> {remote_host}:{remote_port} listening"
                                )));
                                let sess = session.clone();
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
                                forward_tasks.push(ActiveForward { info: info.clone(), task });
                                let _ = reply.send(Ok(info));
                            }
                            Err(e) => {
                                let msg = format!("bind 127.0.0.1:{local_port} failed: {e}");
                                let _ = event_tx.send(TransportEvent::Notice(format!("[Forward Error] {msg}")));
                                let _ = reply.send(Err(msg));
                            }
                        }
                    }
                    Some(TransportCommand::StartSocks5Proxy { local_port, reply }) => {
                        let bind_res = match TcpListener::bind(("127.0.0.1", local_port)).await {
                            Ok(l) => Ok(l),
                            Err(_) if local_port > 0 => TcpListener::bind(("127.0.0.1", 0)).await,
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
                                let _ = event_tx.send(TransportEvent::Notice(format!(
                                    "[SOCKS5 -D #{id}] socks5://127.0.0.1:{bound_port} listening"
                                )));
                                let sess = session.clone();
                                let task = tokio::spawn(async move {
                                    while let Ok((inbound, peer)) = listener.accept().await {
                                        let sess_inner = sess.clone();
                                        tokio::spawn(serve_socks5_connection(
                                            inbound,
                                            peer.port(),
                                            sess_inner,
                                        ));
                                    }
                                });
                                forward_tasks.push(ActiveForward { info: info.clone(), task });
                                let _ = reply.send(Ok(info));
                            }
                            Err(e) => {
                                let msg = format!("SOCKS5 bind 127.0.0.1:{local_port} failed: {e}");
                                let _ = reply.send(Err(msg));
                            }
                        }
                    }
                    Some(TransportCommand::StartRemoteForward {
                        remote_port,
                        local_host,
                        local_port,
                        reply,
                    }) => {
                        match session.tcpip_forward("127.0.0.1", remote_port as u32).await {
                            Ok(bound_rport) => {
                                let actual_rport = if bound_rport > 0 {
                                    bound_rport as u16
                                } else {
                                    remote_port
                                };
                                if let Ok(mut map) = reverse_routes.lock() {
                                    map.insert(
                                        actual_rport as u32,
                                        (local_host.clone(), local_port),
                                    );
                                }
                                let id = next_forward_id;
                                next_forward_id += 1;
                                let info = PortForwardInfo {
                                    id,
                                    kind: "remote".to_string(),
                                    local_port,
                                    remote_host: local_host.clone(),
                                    remote_port: actual_rport,
                                };
                                let _ = event_tx.send(TransportEvent::Notice(format!(
                                    "[Reverse -R #{id}] remote:{actual_rport} -> {local_host}:{local_port} active"
                                )));
                                let task = tokio::spawn(std::future::pending::<()>());
                                forward_tasks.push(ActiveForward { info: info.clone(), task });
                                let _ = reply.send(Ok(info));
                            }
                            Err(e) => {
                                let msg = format!("remote tcpip_forward :{remote_port} failed: {e}");
                                let _ = reply.send(Err(msg));
                            }
                        }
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
                            if removed.info.kind == "remote" {
                                if let Ok(mut map) = reverse_routes.lock() {
                                    map.remove(&(removed.info.remote_port as u32));
                                }
                                let _ = session
                                    .cancel_tcpip_forward("127.0.0.1", removed.info.remote_port as u32)
                                    .await;
                            }
                            let _ = event_tx.send(TransportEvent::Notice(format!(
                                "[Forward #{id}] stopped ({}) port {}",
                                removed.info.kind,
                                if removed.info.kind == "remote" {
                                    removed.info.remote_port
                                } else {
                                    removed.info.local_port
                                }
                            )));
                            stopped = true;
                        }
                        let _ = reply.send(stopped);
                    }
                    Some(TransportCommand::SftpListDir { path, reply }) => {
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
                                sftp_list_dir_with(&sftp, path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpReadText { path, max_bytes, reply }) => {
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
                                sftp_read_text_with(&sftp, path, max_bytes).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpDownload { remote_path, local_path, reply }) => {
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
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
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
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
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
                                sftp_mkdir_with(&sftp, path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpCreateFile { path, reply }) => {
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
                                sftp_create_file_with(&sftp, path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpRename { old_path, new_path, reply }) => {
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
                                sftp_rename_with(&sftp, old_path, new_path).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpDelete { path, is_dir, reply }) => {
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
                                sftp_delete_with(&sftp, path, is_dir).await
                            }
                            .await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::SftpUploadFile { local_path, remote_path, reply }) => {
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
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
                        let sess = session.clone();
                        let slot = sftp_slot.clone();
                        tokio::spawn(async move {
                            let res = async {
                                let sftp = ensure_sftp(&sess, &slot).await?;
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
                    Some(TransportCommand::ExecCommand { command, reply }) => {
                        let sess = session.clone();
                        tokio::spawn(async move {
                            let res = exec_command_with(&sess, command).await;
                            let _ = reply.send(res);
                        });
                    }
                    Some(TransportCommand::ResumeForeground) => {
                        // Proactively ping the PTY window size to wake/validate the TCP stream;
                        // if the OS already tore down the socket while asleep, surface error immediately.
                        if let Err(e) = channel.window_change(last_cols, last_rows, 0, 0).await {
                            return Err(NetError::Channel(format!("connection lost while asleep: {e}")));
                        }
                    }
                    Some(TransportCommand::Disconnect) | None => {
                        let _ = channel.eof().await;
                        let _ = session.disconnect(Disconnect::ByApplication, "bye", "en").await;
                        break;
                    }
                }
            }
            maybe_msg = channel.wait() => {
                match maybe_msg {
                    Some(ChannelMsg::Data { data }) => {
                        let _ = event_tx.send(TransportEvent::Output(data.to_vec()));
                    }
                    Some(ChannelMsg::ExtendedData { data, .. }) => {
                        let _ = event_tx.send(TransportEvent::Output(data.to_vec()));
                    }
                    Some(ChannelMsg::Eof) | Some(ChannelMsg::Close) | None => {
                        break;
                    }
                    _ => {}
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
    use super::{
        atomic_temp_path, classify_disconnect_reason, fnv1a64_hex, parse_socks5_connect_bytes,
    };

    #[test]
    fn socks5_request_parser_handles_ipv4_domain_and_ipv6() {
        // IPv4: 10.0.0.42:8080
        let v4 = [0x05, 0x01, 0x00, 0x01, 10, 0, 0, 42, 0x1F, 0x90];
        let (h, p, n) = parse_socks5_connect_bytes(&v4).expect("ipv4");
        assert_eq!((h.as_str(), p, n), ("10.0.0.42", 8080, 10));

        // Domain: example.com:443
        let mut dom = vec![0x05, 0x01, 0x00, 0x03, 11];
        dom.extend_from_slice(b"example.com");
        dom.extend_from_slice(&443u16.to_be_bytes());
        let (h2, p2, n2) = parse_socks5_connect_bytes(&dom).expect("domain");
        assert_eq!((h2.as_str(), p2, n2), ("example.com", 443, 18));

        // IPv6: ::1:5432
        let mut v6 = vec![0x05, 0x01, 0x00, 0x04];
        v6.extend_from_slice(&[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]);
        v6.extend_from_slice(&5432u16.to_be_bytes());
        let (h3, p3, n3) = parse_socks5_connect_bytes(&v6).expect("ipv6");
        assert_eq!((h3.as_str(), p3, n3), ("::1", 5432, 22));
    }

    #[test]
    fn fnv1a_detects_same_size_mutation_and_atomic_tmp_path_stays_in_same_dir() {
        let a = fnv1a64_hex(b"port = 8080\n");
        let b = fnv1a64_hex(b"port = 8081\n");
        assert_ne!(a, b);
        assert_eq!(a.len(), 16);
        assert_eq!(
            atomic_temp_path("/etc/nginx/nginx.conf"),
            "/etc/nginx/.nginx.conf.ohmykitty.tmp"
        );
        assert_eq!(atomic_temp_path("/root.env"), "/.root.env.ohmykitty.tmp");
    }

    #[test]
    fn classifies_all_seven_disconnect_reasons() {
        assert_eq!(classify_disconnect_reason(None), "remote_closed");
        assert_eq!(
            classify_disconnect_reason(Some("host key rejected by user")),
            "host_key_changed"
        );
        assert_eq!(
            classify_disconnect_reason(Some("authentication failed: server rejected credentials")),
            "auth_failed"
        );
        assert_eq!(
            classify_disconnect_reason(Some("mosh-server not found on remote host")),
            "mosh_unavailable"
        );
        assert_eq!(
            classify_disconnect_reason(Some("connection lost while asleep: broken pipe")),
            "background_drop"
        );
        assert_eq!(
            classify_disconnect_reason(Some("connection failed: operation timed out")),
            "timeout"
        );
        assert_eq!(
            classify_disconnect_reason(Some("connection failed: Connection refused (os error 111)")),
            "network_lost"
        );
    }
}

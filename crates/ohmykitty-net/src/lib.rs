//! Async remote transport layer (SSHv2 via `russh`; Mosh UDP/SSP planned for v1.1).
//!
//! Includes TOFU SHA-256 `known_hosts` host-key verification and Local Port Forwarding (`-L`).

use std::sync::Arc;
use std::time::Duration;

use crossbeam_channel::Sender;
use russh::client::{self, AuthResult};
use russh::keys::{PrivateKeyWithHashAlg, decode_secret_key, load_secret_key, ssh_key};
use russh::{ChannelMsg, Disconnect};
use thiserror::Error;
use tokio::net::TcpListener;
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

/// Events emitted by the remote transport back to the terminal engine/UI.
#[derive(Debug)]
pub enum TransportEvent {
    HostKeyChallenge(HostKeyChallenge),
    Connected,
    Output(Vec<u8>),
    Notice(String),
    Closed(Option<String>),
}

/// Commands sent from the UI/engine thread to the async SSH task.
#[derive(Debug)]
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
    },
    Disconnect,
}

/// Handle held by the UI/engine thread to communicate with a live SSH session.
#[derive(Clone)]
pub struct SshSessionHandle {
    cmd_tx: mpsc::UnboundedSender<TransportCommand>,
    host_key_decision: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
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
    ) -> Result<(), NetError> {
        self.cmd_tx
            .send(TransportCommand::StartLocalForward {
                local_port,
                remote_host,
                remote_port,
            })
            .map_err(|_| NetError::Closed)
    }

    pub fn approve_host_key(&self, trusted: bool) {
        if let Ok(mut guard) = self.host_key_decision.try_lock() {
            if let Some(tx) = guard.take() {
                let _ = tx.send(trusted);
            }
        }
    }

    pub fn disconnect(&self) {
        self.approve_host_key(false);
        let _ = self.cmd_tx.send(TransportCommand::Disconnect);
    }
}

struct ClientHandler {
    host: String,
    port: u16,
    known_fingerprint: Option<String>,
    event_tx: Sender<TransportEvent>,
    decision_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
}

impl client::Handler for ClientHandler {
    type Error = russh::Error;

    async fn check_server_key(
        &mut self,
        server_public_key: &ssh_key::PublicKey,
    ) -> Result<bool, Self::Error> {
        let fingerprint = server_public_key
            .fingerprint(ssh_key::HashAlg::Sha256)
            .to_string();
        let key_type = server_public_key.algorithm().as_str().to_string();

        if let Some(expected) = &self.known_fingerprint {
            if expected == &fingerprint {
                return Ok(true);
            }
        }

        // Unknown or changed host key -> pause handshake and prompt user (TOFU)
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
                fingerprint,
                expected_fingerprint: self.known_fingerprint.clone(),
            }));

        match tokio::time::timeout(Duration::from_secs(120), rx).await {
            Ok(Ok(true)) => Ok(true),
            _ => Ok(false),
        }
    }
}

/// Spawn an async SSHv2 session on the provided Tokio runtime handle.
/// Returns a non-blocking [`SshSessionHandle`] immediately while connection proceeds in background.
pub fn spawn_ssh_session(
    rt: &tokio::runtime::Handle,
    cfg: SshConfig,
    event_tx: Sender<TransportEvent>,
) -> SshSessionHandle {
    let (cmd_tx, cmd_rx) = mpsc::unbounded_channel();
    let host_key_decision = Arc::new(Mutex::new(None));
    let decision_clone = host_key_decision.clone();

    rt.spawn(async move {
        if let Err(err) = run_ssh_loop(cfg, cmd_rx, event_tx.clone(), decision_clone).await {
            let _ = event_tx.send(TransportEvent::Closed(Some(err.to_string())));
        } else {
            let _ = event_tx.send(TransportEvent::Closed(None));
        }
    });

    SshSessionHandle {
        cmd_tx,
        host_key_decision,
    }
}

async fn run_ssh_loop(
    cfg: SshConfig,
    mut cmd_rx: mpsc::UnboundedReceiver<TransportCommand>,
    event_tx: Sender<TransportEvent>,
    decision_slot: Arc<Mutex<Option<oneshot::Sender<bool>>>>,
) -> Result<(), NetError> {
    let client_cfg = Arc::new(client::Config {
        keepalive_interval: Some(Duration::from_secs(15)),
        keepalive_max: 3,
        ..Default::default()
    });

    let handler = ClientHandler {
        host: cfg.host.clone(),
        port: cfg.port,
        known_fingerprint: cfg.known_fingerprint.clone(),
        event_tx: event_tx.clone(),
        decision_slot,
    };

    let addr = (cfg.host.as_str(), cfg.port);
    let mut session = client::connect(client_cfg, addr, handler)
        .await
        .map_err(|e| NetError::Connect(e.to_string()))?;

    let auth_res = match &cfg.auth {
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

    if !matches!(auth_res, AuthResult::Success) {
        return Err(NetError::Auth("server rejected credentials".to_string()));
    }

    let session = Arc::new(session);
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

    let mut forward_tasks: Vec<tokio::task::JoinHandle<()>> = Vec::new();

    loop {
        tokio::select! {
            maybe_cmd = cmd_rx.recv() => {
                match maybe_cmd {
                    Some(TransportCommand::Write(bytes)) => {
                        channel.data(&bytes[..]).await
                            .map_err(|e| NetError::Channel(e.to_string()))?;
                    }
                    Some(TransportCommand::Resize { cols, rows }) => {
                        channel.window_change(cols, rows, 0, 0).await
                            .map_err(|e| NetError::Channel(e.to_string()))?;
                    }
                    Some(TransportCommand::StartLocalForward { local_port, remote_host, remote_port }) => {
                        match TcpListener::bind(("127.0.0.1", local_port)).await {
                            Ok(listener) => {
                                let _ = event_tx.send(TransportEvent::Notice(format!(
                                    "[Forward] 127.0.0.1:{local_port} -> {remote_host}:{remote_port} listening"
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
                                forward_tasks.push(task);
                            }
                            Err(e) => {
                                let _ = event_tx.send(TransportEvent::Notice(format!(
                                    "[Forward Error] bind 127.0.0.1:{local_port}: {e}"
                                )));
                            }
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

    for t in forward_tasks {
        t.abort();
    }

    Ok(())
}

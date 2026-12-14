//! Async remote transport layer (SSHv2 via `russh`; Mosh UDP/SSP planned for v1.1).

use std::sync::Arc;
use std::time::Duration;

use crossbeam_channel::Sender;
use russh::client::{self, AuthResult};
use russh::keys::{PrivateKeyWithHashAlg, decode_secret_key, load_secret_key, ssh_key};
use russh::{ChannelMsg, Disconnect};
use thiserror::Error;
use tokio::sync::mpsc;

#[derive(Debug, Error)]
pub enum NetError {
    #[error("connection failed: {0}")]
    Connect(String),
    #[error("authentication failed: {0}")]
    Auth(String),
    #[error("channel error: {0}")]
    Channel(String),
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
}

/// Events emitted by the remote transport back to the terminal engine/UI.
#[derive(Debug)]
pub enum TransportEvent {
    Connected,
    Output(Vec<u8>),
    Closed(Option<String>),
}

/// Commands sent from the UI/engine thread to the async SSH task.
#[derive(Debug)]
pub enum TransportCommand {
    Write(Vec<u8>),
    Resize { cols: u32, rows: u32 },
    Disconnect,
}

/// Handle held by the UI/engine thread to communicate with a live SSH session.
#[derive(Clone)]
pub struct SshSessionHandle {
    cmd_tx: mpsc::UnboundedSender<TransportCommand>,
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

    pub fn disconnect(&self) {
        let _ = self.cmd_tx.send(TransportCommand::Disconnect);
    }
}

struct ClientHandler;

impl client::Handler for ClientHandler {
    type Error = russh::Error;

    async fn check_server_key(
        &mut self,
        _server_public_key: &ssh_key::PublicKey,
    ) -> Result<bool, Self::Error> {
        // TODO(security): verify against known_hosts / prompt TOFU fingerprint in UI.
        Ok(true)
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
    rt.spawn(async move {
        if let Err(err) = run_ssh_loop(cfg, cmd_rx, event_tx.clone()).await {
            let _ = event_tx.send(TransportEvent::Closed(Some(err.to_string())));
        } else {
            let _ = event_tx.send(TransportEvent::Closed(None));
        }
    });
    SshSessionHandle { cmd_tx }
}

async fn run_ssh_loop(
    cfg: SshConfig,
    mut cmd_rx: mpsc::UnboundedReceiver<TransportCommand>,
    event_tx: Sender<TransportEvent>,
) -> Result<(), NetError> {
    let client_cfg = Arc::new(client::Config {
        keepalive_interval: Some(Duration::from_secs(15)),
        keepalive_max: 3,
        ..Default::default()
    });

    let addr = (cfg.host.as_str(), cfg.port);
    let mut session = client::connect(client_cfg, addr, ClientHandler)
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

    Ok(())
}

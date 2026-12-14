//! Async remote transport layer (SSHv2 via `russh`; Mosh UDP/SSP planned for v1.1).

use thiserror::Error;

#[derive(Debug, Error)]
pub enum NetError {
    #[error("connection failed: {0}")]
    Connect(String),
    #[error("authentication failed: {0}")]
    Auth(String),
    #[error("transport closed")]
    Closed,
}

#[derive(Debug, Clone)]
pub enum AuthMethod {
    Password(String),
    PrivateKeyPem { pem: String, passphrase: Option<String> },
}

#[derive(Debug, Clone)]
pub struct SshConfig {
    pub host: String,
    pub port: u16,
    pub username: String,
    pub auth: AuthMethod,
}

/// Placeholder handle validating `russh` linkage during Milestone 1.1.
pub struct SshClientConfig {
    pub inner: russh::client::Config,
}

impl Default for SshClientConfig {
    fn default() -> Self {
        Self {
            inner: russh::client::Config::default(),
        }
    }
}

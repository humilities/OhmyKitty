//! Platform-agnostic terminal session controller combining VT, Net, and Render layers.

use ohmykitty_net::SshClientConfig;
use ohmykitty_render::GlRenderer;
use ohmykitty_vt::{AlacrittyBackend, GridSnapshot, TerminalBackend, TerminalSize};

pub const ENGINE_VERSION: &str = env!("CARGO_PKG_VERSION");

pub struct SessionEngine {
    vt: Box<dyn TerminalBackend>,
    renderer: GlRenderer,
    _ssh_cfg: SshClientConfig,
}

impl SessionEngine {
    pub fn new(cols: usize, rows: usize) -> Self {
        let size = TerminalSize { cols, rows };
        Self {
            vt: Box::new(AlacrittyBackend::new(size)),
            renderer: GlRenderer::new(),
            _ssh_cfg: SshClientConfig::default(),
        }
    }

    pub fn feed_output(&mut self, bytes: &[u8]) {
        self.vt.advance_bytes(bytes);
    }

    pub fn resize(&mut self, cols: usize, rows: usize) {
        self.vt.resize(TerminalSize { cols, rows });
    }

    pub fn take_snapshot(&mut self) -> GridSnapshot {
        self.vt.take_snapshot()
    }

    pub fn renderer(&self) -> &GlRenderer {
        &self.renderer
    }
}

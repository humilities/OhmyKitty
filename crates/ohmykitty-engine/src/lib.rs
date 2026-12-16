#![forbid(unsafe_code)]

//! Platform-agnostic terminal session controller combining VT, Net, and Render layers.

pub use ohmykitty_net::{
    AuthMethod, AuthPromptChallenge, ConnectionCryptoInfo, ExecOutput, HostKeyChallenge,
    PortForwardInfo, SftpDirListing, SftpEntry, SftpFileRead, SftpSaveOutcome, SshConfig,
    SshSessionHandle, TransferProgress, TransportEvent, ai, classify_disconnect_reason, monitor,
    spawn_mosh_session, spawn_ssh_session, tmux,
};
pub use ohmykitty_render::{BUNDLED_JETBRAINS_MONO, FontCollection, FontMetrics, GlRenderer};
pub use ohmykitty_vt::search::{CommandBlockItem, extract_command_blocks};
pub use ohmykitty_vt::{
    AlacrittyBackend, ColorPalette, CompileError, DetectedEntity, DetectedPath, GridSnapshot,
    InlineImage, KeyModifiers, OmkOp, OmkProgram, OscExtensionEvent, Rgb, SearchHighlightSpan,
    SearchSummary, SelectionRange, TerminalBackend, TerminalSize, compile_omk,
    detect_entity_at_col, detect_path_at_col, encode_key_csi_u, encode_paste_bytes,
    encode_special_key, parse_local_dev_url, resolve_remote_path,
};

pub const ENGINE_VERSION: &str = env!("CARGO_PKG_VERSION");

pub struct SessionEngine {
    vt: Box<dyn TerminalBackend>,
    renderer: GlRenderer,
}

impl SessionEngine {
    pub fn new(cols: usize, rows: usize) -> Self {
        let size = TerminalSize { cols, rows };
        Self {
            vt: Box::new(AlacrittyBackend::new(size)),
            renderer: GlRenderer::new(),
        }
    }

    pub fn feed_output(&mut self, bytes: &[u8]) {
        self.vt.advance_bytes(bytes);
    }

    pub fn resize(&mut self, cols: usize, rows: usize) {
        self.vt.resize(TerminalSize { cols, rows });
    }

    pub fn scroll_display(&mut self, delta: i32) {
        self.vt.scroll_display(delta);
    }

    pub fn scroll_to_bottom(&mut self) {
        self.vt.scroll_to_bottom();
    }

    pub fn set_theme(&mut self, name: &str) {
        self.vt.set_palette(ColorPalette::by_name(name));
    }

    pub fn apply_kitty_conf(&mut self, conf: &str) {
        self.vt.set_palette(ColorPalette::parse_kitty_conf(conf));
    }

    pub fn app_cursor_mode(&self) -> bool {
        self.vt.app_cursor_mode()
    }

    pub fn mouse_mode(&self) -> bool {
        self.vt.mouse_mode()
    }

    pub fn alt_screen(&self) -> bool {
        self.vt.alt_screen()
    }

    pub fn bracketed_paste_mode(&self) -> bool {
        self.vt.bracketed_paste_mode()
    }

    pub fn take_osc_events(&mut self) -> Vec<OscExtensionEvent> {
        self.vt.take_osc_events()
    }

    pub fn add_marker(&mut self, pattern: String) {
        self.vt.add_marker(pattern);
    }

    pub fn clear_markers(&mut self) {
        self.vt.clear_markers();
    }

    pub fn search_scrollback(&mut self, query: &str, use_regex: bool, case_sensitive: bool) -> SearchSummary {
        self.vt.search_scrollback(query, use_regex, case_sensitive)
    }

    pub fn search_step(&mut self, forward: bool) -> SearchSummary {
        self.vt.search_step(forward)
    }

    pub fn close_search(&mut self) {
        self.vt.close_search();
    }

    pub fn search_state_info(&self) -> (bool, String, bool, bool, SearchSummary) {
        self.vt.search_state_info()
    }

    pub fn search_matching_lines(
        &self,
        query: &str,
        use_regex: bool,
        case_sensitive: bool,
        max_lines: usize,
    ) -> Result<Vec<String>, String> {
        self.vt
            .search_matching_lines(query, use_regex, case_sensitive, max_lines)
    }

    pub fn recent_logical_lines(&self, max_lines: usize) -> Vec<String> {
        self.vt.recent_logical_lines(max_lines)
    }

    pub fn unread_output_lines(&self) -> usize {
        self.vt.unread_output_lines()
    }

    pub fn display_offset(&self) -> usize {
        self.vt.display_offset()
    }

    pub fn is_dirty(&self) -> bool {
        self.vt.is_dirty()
    }

    pub fn take_snapshot(&mut self) -> GridSnapshot {
        self.vt.take_snapshot()
    }

    pub fn renderer(&self) -> &GlRenderer {
        &self.renderer
    }

    pub fn renderer_mut(&mut self) -> &mut GlRenderer {
        &mut self.renderer
    }
}

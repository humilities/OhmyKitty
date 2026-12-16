//! HarmonyOS NEXT NAPI + XComponent + EGL/GLES3 bridge for OhmyKitty.
//!
//! Full feature set:
//! - Multi-Tab sessions with Kitty-style Horizontal/Vertical Split Panes
//! - Async `russh` SSHv2 PTY + TOFU `known_hosts` + Local Port Forwarding (`-L`) + SFTP
//! - Pure-Rust Mosh weak-network roaming engine (UDP/SSP + AES-128-OCB3 + predictive echo)
//! - GPU Free-Selection text copy + URL tap-to-open hit-testing
//! - Kitty Graphics/Keyboard protocols, 5 built-in themes + `kitty.conf` import
//! - JetBrainsMono Nerd Font rounded Starship prompt + NDK hardware keyboard

mod egl;
mod key_handler;
mod local_shell;

use std::ffi::c_void;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use crossbeam_channel::{Receiver, Select, Sender, unbounded};
use glow::HasContext;
use napi_derive_ohos::{module_exports, napi};
use napi_ohos::bindgen_prelude::Object;
use napi_ohos::Env;
use ohmykitty_engine::{
    AuthMethod, BUNDLED_JETBRAINS_MONO, ConnectionCryptoInfo, ENGINE_VERSION, ExecOutput,
    FontCollection, HostKeyChallenge, OmkOp, OscExtensionEvent, PortForwardInfo, SelectionRange,
    SessionEngine, SftpDirListing, SftpFileRead, SftpSaveOutcome, SshConfig, SshSessionHandle,
    TransferProgress, TransportEvent, ai, classify_disconnect_reason, compile_omk,
    detect_entity_at_col, detect_path_at_col, encode_paste_bytes, extract_command_blocks, monitor,
    parse_local_dev_url, resolve_remote_path, spawn_mosh_session, spawn_ssh_session, tmux,
    DetectedEntity,
};
use ohos_xcomponent_binding::{KeyEventData, WindowRaw, XComponent, XComponentRaw};

use crate::egl::OhosEglContext;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum SplitMode {
    None,
    /// Two panes stacked top / bottom (great on portrait phones).
    Horizontal,
    /// Two panes side-by-side left / right (great on foldables / landscape / tablets).
    Vertical,
}

#[derive(Debug, Clone, Copy)]
struct PaneRect {
    x: u32,
    y: u32,
    w: u32,
    h: u32,
}

enum EngineMsg {
    SurfaceCreated {
        window_ptr: usize,
        width: u32,
        height: u32,
    },
    SurfaceChanged {
        width: u32,
        height: u32,
    },
    SurfaceDestroyed,
    SendInput(Vec<u8>),
    SendPaste {
        text: String,
        broadcast_all: bool,
    },
    SendEditorPayload {
        tab_id: u32,
        pane_idx: usize,
        text: String,
        append_enter: bool,
        use_bracketed: bool,
        reply: Sender<bool>,
    },
    SetPaneProd(bool),
    SetBroadcast(bool),
    AppBackground,
    ConnectRemote {
        host: String,
        port: u16,
        username: String,
        auth: AuthMethod,
        known_fingerprint: Option<String>,
        use_mosh: bool,
        jump_host: Option<Box<SshConfig>>,
    },
    ApproveHostKey(bool),
    RespondAuthPrompt(Option<Vec<String>>),
    StartLocalForward {
        local_port: u16,
        remote_host: String,
        remote_port: u16,
        reply: Sender<Result<PortForwardInfo, String>>,
    },
    StartSocks5Proxy {
        local_port: u16,
        reply: Sender<Result<PortForwardInfo, String>>,
    },
    StartRemoteForward {
        remote_port: u16,
        local_host: String,
        local_port: u16,
        reply: Sender<Result<PortForwardInfo, String>>,
    },
    GetCryptoInfo(Sender<Option<ConnectionCryptoInfo>>),
    ListLocalForwards(Sender<Vec<PortForwardInfo>>),
    StopLocalForward {
        id: u32,
        reply: Sender<bool>,
    },
    DisconnectSsh,
    ReturnToLocal,
    GetActiveGridSize(Sender<String>),
    ResumeForeground,
    SetFontSize(f32),
    SetBottomInset(u32),
    KittyShortcut(key_handler::KittyShortcut),
    RunOmk {
        source: String,
        reply: Option<Sender<String>>,
    },
    ScrollLines(i32),
    ScrollToBottom,
    SearchQuery {
        query: String,
        use_regex: bool,
        case_sensitive: bool,
        reply: Sender<String>,
    },
    SearchStep {
        forward: bool,
        reply: Sender<String>,
    },
    SearchClose,
    GetPaneSearchState(Sender<String>),
    SearchFilterLines {
        query: String,
        use_regex: bool,
        case_sensitive: bool,
        reply: Sender<String>,
    },
    GetRecentLines {
        max_lines: usize,
        reply: Sender<String>,
    },
    GetCommandBlocks {
        max_blocks: usize,
        reply: Sender<String>,
    },
    ScrollLinesAt {
        x_px: f32,
        y_px: f32,
        delta: i32,
    },
    MouseTap {
        x_px: f32,
        y_px: f32,
        double_click: bool,
        reply: Sender<bool>,
    },
    SetTheme(String),
    ApplyKittyConf(String),
    DemoKittyImage,
    CreateTab(u32),
    SwitchTab(u32),
    CloseTab(u32),
    SplitPane {
        vertical: bool,
    },
    SetSplitRatio(f32),
    RefreshSplitPanes,
    CloseSplit,
    FocusPaneAt {
        x_px: f32,
        y_px: f32,
        reply: Sender<bool>,
    },
    StartSelection {
        x_px: f32,
        y_px: f32,
        reply: Sender<bool>,
    },
    UpdateSelection {
        x_px: f32,
        y_px: f32,
    },
    FinishSelection(Sender<String>),
    ClearSelection,
    DetectUrlAt {
        x_px: f32,
        y_px: f32,
        reply: Sender<String>,
    },
    DetectTargetAt {
        x_px: f32,
        y_px: f32,
        reply: Sender<String>,
    },
    GetActiveCwd(Sender<String>),
    CopyVisibleText(Sender<String>),
    SftpListDir {
        path: String,
        reply: Sender<Result<SftpDirListing, String>>,
    },
    SftpReadText {
        path: String,
        reply: Sender<Result<SftpFileRead, String>>,
    },
    SftpDownload {
        remote_path: String,
        local_path: String,
        reply: Sender<Result<u64, String>>,
    },
    SftpUploadText {
        remote_path: String,
        content: String,
        expected_mtime: Option<u64>,
        expected_hash: Option<String>,
        force_overwrite: bool,
        reply: Sender<Result<SftpSaveOutcome, String>>,
    },
    SftpMkdir {
        path: String,
        reply: Sender<Result<(), String>>,
    },
    SftpCreateFile {
        path: String,
        reply: Sender<Result<(), String>>,
    },
    SftpRename {
        old_path: String,
        new_path: String,
        reply: Sender<Result<(), String>>,
    },
    SftpDelete {
        path: String,
        is_dir: bool,
        reply: Sender<Result<(), String>>,
    },
    SftpUploadFile {
        local_path: String,
        remote_path: String,
        reply: Sender<Result<u64, String>>,
    },
    SftpStartTransfer {
        direction: String,
        local_path: String,
        remote_path: String,
        resume_offset: u64,
        progress: Arc<TransferProgress>,
        reply: Sender<Result<(), String>>,
    },
    ExecRemote {
        command: String,
        reply: Sender<Result<ExecOutput, String>>,
    },
    SwapSplitPanes(Sender<bool>),
    SetSafePadding {
        top_px: u32,
        left_px: u32,
        right_px: u32,
    },
    RunFontBenchmark,
    GetPerfStats(Sender<String>),
}

static ENGINE_TX: OnceLock<Sender<EngineMsg>> = OnceLock::new();
static NEXT_TAB_ID: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(2);
static ACTIVE_PANE_IDX: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
static PENDING_CHALLENGE: OnceLock<Mutex<Option<HostKeyChallenge>>> = OnceLock::new();
static HOST_EVENTS: OnceLock<Mutex<Vec<String>>> = OnceLock::new();

fn sync_active_pane(pane_idx: usize) {
    ACTIVE_PANE_IDX.store(pane_idx as u32, std::sync::atomic::Ordering::Relaxed);
    push_host_event(format!("{{\"type\":\"pane\",\"index\":{pane_idx}}}"));
}

fn pending_challenge() -> &'static Mutex<Option<HostKeyChallenge>> {
    PENDING_CHALLENGE.get_or_init(|| Mutex::new(None))
}

fn push_host_event(json: String) {
    let q = HOST_EVENTS.get_or_init(|| Mutex::new(Vec::new()));
    if let Ok(mut guard) = q.lock() {
        if guard.len() < 32 {
            guard.push(json);
        }
    }
}

fn emit_split_sync(mode: SplitMode, ratio: f32) {
    let m = match mode {
        SplitMode::None => "none",
        SplitMode::Vertical => "h",
        SplitMode::Horizontal => "v",
    };
    push_host_event(format!(
        "{{\"type\":\"split\",\"mode\":\"{m}\",\"ratio\":{ratio:.3}}}"
    ));
}

fn emit_broadcast_sync(active: bool, count: usize, skipped_prod: usize) {
    push_host_event(format!(
        "{{\"type\":\"broadcast\",\"active\":{active},\"count\":{count},\"skippedProd\":{skipped_prod}}}"
    ));
}

fn engine_tx() -> &'static Sender<EngineMsg> {
    ENGINE_TX.get_or_init(|| {
        let (tx, rx) = unbounded();
        std::thread::Builder::new()
            .name("ohmykitty-render".to_string())
            .spawn(move || run_render_thread(rx))
            .expect("failed to spawn ohmykitty render thread");
        tx
    })
}

fn char_display_width(ch: char) -> usize {
    if ch.is_ascii() {
        1
    } else if ch.len_utf8() >= 3 {
        2
    } else {
        1
    }
}

enum LocalAction {
    SetTheme(String),
    SetFontDelta(f32),
    SetFontAbsolute(f32),
    Split { vertical: bool },
    CloseSplit,
    ResetSplitRatio,
    NewTab,
    NextTab,
    PrevTab,
    CloseActiveTab,
    SetBroadcast(bool),
    RunOmkOps(Vec<OmkOp>),
}

struct PaneState {
    label_id: u32,
    engine: SessionEngine,
    ssh_handle: Option<SshSessionHandle>,
    net_rx: Option<Receiver<TransportEvent>>,
    is_prod: bool,
    remote_ever_connected: bool,
    remote_use_mosh: bool,
    offline_hold: bool,
    remote_cwd: String,
    crypto_info: Option<ConnectionCryptoInfo>,
    last_cols: usize,
    last_rows: usize,
    banner_seeded: bool,
    show_banner: bool,
    selection: Option<SelectionRange>,
    local_cwd: PathBuf,
    local_chars: Vec<char>,
    local_cursor: usize,
    local_history: Vec<String>,
    local_transcript: Vec<String>,
    history_idx: usize,
    tab_prefix: String,
    tab_matches: Vec<String>,
    tab_cycle_idx: usize,
}

impl PaneState {
    fn new(label_id: u32, cols: usize, rows: usize, theme: &str, custom_conf: &Option<String>) -> Self {
        let mut engine = SessionEngine::new(cols, rows);
        if let Some(conf) = custom_conf {
            engine.apply_kitty_conf(conf);
        } else {
            engine.set_theme(theme);
        }
        let local_cwd = std::env::current_dir().unwrap_or_else(|_| PathBuf::from("/"));
        Self {
            label_id,
            engine,
            ssh_handle: None,
            net_rx: None,
            is_prod: false,
            remote_ever_connected: false,
            remote_use_mosh: false,
            offline_hold: false,
            remote_cwd: String::new(),
            crypto_info: None,
            last_cols: cols,
            last_rows: rows,
            banner_seeded: false,
            show_banner: true,
            selection: None,
            local_cwd,
            local_chars: Vec::new(),
            local_cursor: 0,
            local_history: Vec::new(),
            local_transcript: Vec::new(),
            history_idx: 0,
            tab_prefix: String::new(),
            tab_matches: Vec::new(),
            tab_cycle_idx: 0,
        }
    }

    fn update_grid(&mut self, rect_w: u32, rect_h: u32, fonts: &Option<FontCollection>) {
        if let Some(fc) = fonts {
            let (cols, rows) = self.engine.renderer().grid_size_for_viewport(
                rect_w,
                rect_h,
                fc.metrics(),
            );
            if cols != self.last_cols || rows != self.last_rows {
                self.last_cols = cols;
                self.last_rows = rows;
                self.engine.resize(cols, rows);
                if let Some(h) = &self.ssh_handle {
                    let _ = h.resize(cols as u32, rows as u32);
                }
            }
        }
    }

    fn pixel_to_cell_checked(
        &self,
        local_x: f32,
        local_y: f32,
        fonts: &Option<FontCollection>,
    ) -> Option<(usize, usize)> {
        let fc = fonts.as_ref()?;
        let m = fc.metrics();
        let pad = self.engine.renderer().padding_px();
        if local_x < pad || local_y < pad || m.cell_width <= 0.0 || m.cell_height <= 0.0 {
            return None;
        }
        let col = ((local_x - pad) / m.cell_width).floor() as usize;
        let row = ((local_y - pad) / m.cell_height).floor() as usize;
        if col >= self.last_cols || row >= self.last_rows {
            return None;
        }
        Some((col, row))
    }

    /// Return a snapped `(col, row)` only if the touched cell (or an immediately
    /// adjacent cell within ±1 column on the same row) actually holds visible text.
    /// Prevents long-pressing empty black terminal areas from starting a selection.
    fn find_text_cell_near(&mut self, col: usize, row: usize) -> Option<(usize, usize)> {
        let snap = self.engine.take_snapshot();
        if row >= snap.size.rows || col >= snap.size.cols {
            return None;
        }
        let mut occupied = vec![false; snap.size.cols];
        for cell in &snap.cells {
            if cell.row == row && cell.col < snap.size.cols {
                if cell.wide_spacer
                    || (!cell.ch.is_whitespace() && !cell.ch.is_control() && cell.ch != '\0')
                {
                    occupied[cell.col] = true;
                }
            }
        }
        if occupied[col] {
            return Some((col, row));
        }
        if col > 0 && occupied[col - 1] {
            return Some((col - 1, row));
        }
        if col + 1 < snap.size.cols && occupied[col + 1] {
            return Some((col + 1, row));
        }
        None
    }

    fn pixel_to_cell(
        &self,
        local_x: f32,
        local_y: f32,
        fonts: &Option<FontCollection>,
    ) -> (usize, usize) {
        let Some(fc) = fonts else {
            return (0, 0);
        };
        let m = fc.metrics();
        let pad = self.engine.renderer().padding_px();
        let col = ((local_x - pad).max(0.0) / m.cell_width).floor() as usize;
        let row = ((local_y - pad).max(0.0) / m.cell_height).floor() as usize;
        (
            col.min(self.last_cols.saturating_sub(1)),
            row.min(self.last_rows.saturating_sub(1)),
        )
    }

    fn extract_selected_text(&mut self) -> String {
        let Some(sel) = self.selection else {
            return String::new();
        };
        let snap = self.engine.take_snapshot();
        let mut lines: Vec<Vec<char>> = vec![vec![' '; snap.size.cols]; snap.size.rows];
        for cell in &snap.cells {
            if cell.row < snap.size.rows && cell.col < snap.size.cols && !cell.wide_spacer {
                lines[cell.row][cell.col] = cell.ch;
            }
        }
        let ((sc, sr), (ec, er)) = sel.normalized();
        let mut out = String::new();
        for r in sr..=er.min(snap.size.rows.saturating_sub(1)) {
            let c_start = if r == sr { sc } else { 0 };
            let c_end = if r == er {
                ec.min(snap.size.cols.saturating_sub(1))
            } else {
                snap.size.cols.saturating_sub(1)
            };
            if c_start <= c_end {
                let row_str: String = lines[r][c_start..=c_end].iter().collect();
                out.push_str(row_str.trim_end());
            }
            if r < er {
                out.push('\n');
            }
        }
        out.trim().to_string()
    }

    fn detect_url_at_cell(&mut self, col: usize, row: usize) -> String {
        let snap = self.engine.take_snapshot();
        if row >= snap.size.rows {
            return String::new();
        }
        let mut line: Vec<char> = vec![' '; snap.size.cols];
        for cell in &snap.cells {
            if cell.row == row && cell.col < snap.size.cols && !cell.wide_spacer {
                line[cell.col] = cell.ch;
            }
        }
        let row_str: String = line.into_iter().collect();
        // Scan tokens on this line and check if `col` falls within an http(s):// URL
        let mut idx = 0usize;
        let chars: Vec<char> = row_str.chars().collect();
        while idx < chars.len() {
            while idx < chars.len() && chars[idx].is_whitespace() {
                idx += 1;
            }
            let start = idx;
            while idx < chars.len() && !chars[idx].is_whitespace() {
                idx += 1;
            }
            if start <= col && col < idx {
                let token: String = chars[start..idx].iter().collect();
                if let Some(pos) = token
                    .find("https://")
                    .or_else(|| token.find("http://"))
                {
                    let trimmed = token[pos..]
                        .trim_end_matches(|c: char| {
                            matches!(c, '.' | ',' | ';' | ':' | ')' | ']' | '}' | '\'' | '"')
                        })
                        .to_string();
                    if trimmed.len() > 10 {
                        return trimmed;
                    }
                }
            }
        }
        String::new()
    }

    fn detect_target_at_cell(&mut self, col: usize, row: usize) -> String {
        let url = self.detect_url_at_cell(col, row);
        if !url.is_empty() {
            if let Some((port, path)) = parse_local_dev_url(&url) {
                return format!(
                    "{{\"kind\":\"dev_url\",\"url\":\"{}\",\"port\":{},\"path\":\"{}\"}}",
                    json_escape(&url),
                    port,
                    json_escape(&path)
                );
            }
            return format!("{{\"kind\":\"url\",\"url\":\"{}\"}}", json_escape(&url));
        }
        let snap = self.engine.take_snapshot();
        if row >= snap.size.rows {
            return String::new();
        }
        let mut line: Vec<char> = vec![' '; snap.size.cols];
        for cell in &snap.cells {
            if cell.row == row && cell.col < snap.size.cols && !cell.wide_spacer {
                line[cell.col] = cell.ch;
            }
        }
        let row_str: String = line.into_iter().collect();
        if let Some(hit) = detect_path_at_col(&row_str, col) {
            let resolved = resolve_remote_path(&hit.path, &self.remote_cwd);
            let line_num = hit.line.unwrap_or(0);
            let col_num = hit.col.unwrap_or(0);
            return format!(
                "{{\"kind\":\"path\",\"path\":\"{}\",\"resolvedPath\":\"{}\",\"line\":{},\"col\":{}}}",
                json_escape(&hit.path),
                json_escape(&resolved),
                line_num,
                col_num
            );
        }
        if let Some(ent) = detect_entity_at_col(&row_str, col) {
            return match ent {
                DetectedEntity::IpPort { ip, port } => format!(
                    "{{\"kind\":\"ip_port\",\"ip\":\"{}\",\"port\":{}}}",
                    json_escape(&ip),
                    port.unwrap_or(0)
                ),
                DetectedEntity::GitCommit(sha) => format!(
                    "{{\"kind\":\"git_commit\",\"value\":\"{}\"}}",
                    json_escape(&sha)
                ),
                DetectedEntity::ColorHex(hex) => format!(
                    "{{\"kind\":\"color_hex\",\"value\":\"{}\"}}",
                    json_escape(&hex)
                ),
                DetectedEntity::JsonSnippet(raw_json) => format!(
                    "{{\"kind\":\"json\",\"value\":\"{}\"}}",
                    json_escape(&raw_json)
                ),
            };
        }
        String::new()
    }

    fn redraw_local_line(&mut self) {
        let prompt = "\r\x1b[K \x1b[38;2;203;166;247m\u{f060d}\x1b[0m ";
        let line_str: String = self.local_chars.iter().collect();
        let tail_cols: usize = self.local_chars[self.local_cursor..]
            .iter()
            .map(|&c| char_display_width(c))
            .sum();
        let mut seq = format!("{prompt}{line_str}");
        if tail_cols > 0 {
            seq.push_str(&format!("\x1b[{tail_cols}D"));
        }
        self.engine.feed_output(seq.as_bytes());
    }

    /// Deterministically re-render the local pane cleanly from its transcript for the
    /// exact new column/row dimensions (guarantees zero duplicate or wrapped prompts!).
    fn refresh_after_resize(&mut self) {
        if let Some(h) = &self.ssh_handle {
            let _ = h.resize(self.last_cols as u32, self.last_rows as u32);
            return;
        }
        if !self.banner_seeded {
            return;
        }
        self.engine.scroll_to_bottom();
        let mut seq = String::from("\x1b[2J\x1b[3J\x1b[H");
        if self.show_banner {
            seq.push_str(&format_welcome_header(self.last_cols, self.label_id));
        }
        for entry in &self.local_transcript {
            seq.push_str(entry);
        }
        seq.push_str(&format_starship_prompt(self.last_cols, self.label_id));

        let line_str: String = self.local_chars.iter().collect();
        let tail_cols: usize = self.local_chars[self.local_cursor..]
            .iter()
            .map(|&c| char_display_width(c))
            .sum();
        seq.push_str(&line_str);
        if tail_cols > 0 {
            seq.push_str(&format!("\x1b[{tail_cols}D"));
        }
        self.engine.feed_output(seq.as_bytes());
    }

    fn record_local_output(&mut self, cmd_line: &str, body: &str) {
        let entry = format!(
            "\x1b[38;2;147;153;178m\u{f060d} {cmd_line}\x1b[0m\r\n{body}\r\n"
        );
        self.local_transcript.push(entry);
        if self.local_transcript.len() > 24 {
            self.local_transcript.remove(0);
        }
    }

    fn reset_tab_completion(&mut self) {
        self.tab_prefix.clear();
        self.tab_matches.clear();
        self.tab_cycle_idx = 0;
    }

    fn perform_tab_completion(&mut self) {
        // Repeated Tab: cycle smoothly through active candidates
        if !self.tab_matches.is_empty() {
            let pick = self.tab_matches[self.tab_cycle_idx % self.tab_matches.len()].clone();
            self.tab_cycle_idx = (self.tab_cycle_idx + 1) % self.tab_matches.len();
            let full = if self.tab_prefix.is_empty() {
                pick
            } else {
                format!("{}{pick}", self.tab_prefix)
            };
            self.local_chars = full.chars().collect();
            self.local_cursor = self.local_chars.len();
            self.redraw_local_line();
            return;
        }

        let input: String = self.local_chars.iter().collect();
        let (base_prefix, word, matches): (String, String, Vec<String>) =
            if let Some(sp) = input.find(' ') {
                let cmd = input[..sp].trim();
                let arg = input[sp + 1..].trim_start();
                let cands = local_shell::subcommand_candidates(cmd, arg, &self.local_cwd);
                (format!("{cmd} "), arg.to_string(), cands)
            } else {
                let cands = local_shell::ALL_COMMANDS
                    .iter()
                    .filter(|c| c.starts_with(input.as_str()))
                    .map(|s| (*s).to_string())
                    .collect();
                (String::new(), input.clone(), cands)
            };

        if matches.is_empty() {
            return;
        }

        if matches.len() == 1 {
            let m = &matches[0];
            let trailing_space =
                if base_prefix.is_empty() && local_shell::ARG_COMMANDS.contains(&m.as_str()) {
                    " "
                } else {
                    ""
                };
            let full = format!("{base_prefix}{m}{trailing_space}");
            self.local_chars = full.chars().collect();
            self.local_cursor = self.local_chars.len();
            self.redraw_local_line();
            return;
        }

        // Compute longest common prefix across all matches
        let mut lcp = matches[0].clone();
        for m in &matches[1..] {
            let common_len = lcp
                .chars()
                .zip(m.chars())
                .take_while(|(a, b)| a == b)
                .map(|(a, _)| a.len_utf8())
                .sum();
            lcp.truncate(common_len);
        }

        if lcp.len() > word.len() {
            let full = format!("{base_prefix}{lcp}");
            self.local_chars = full.chars().collect();
            self.local_cursor = self.local_chars.len();
            self.redraw_local_line();
            return;
        }

        // Ambiguous prefix: print clean candidate list and enable cycling on next Tab
        self.tab_prefix = base_prefix;
        self.tab_matches = matches.clone();
        self.tab_cycle_idx = 0;
        let list = matches.join("  ");
        let cur: String = self.local_chars.iter().collect();
        let out = format!(
            "\r\n\x1b[38;2;148;226;213m{list}\x1b[0m\r\n \x1b[38;2;203;166;247m\u{f060d}\x1b[0m {cur}"
        );
        self.engine.feed_output(out.as_bytes());
    }

    fn handle_local_input(&mut self, bytes: &[u8], meta: &FastfetchMeta<'_>) -> Option<LocalAction> {
        if bytes != b"\t" {
            self.reset_tab_completion();
        }
        if bytes == b"\x03" {
            self.local_chars.clear();
            self.local_cursor = 0;
            self.history_idx = self.local_history.len();
            let out = format!(
                "^C\r\n{}",
                format_starship_prompt(self.last_cols, self.label_id)
            );
            self.engine.feed_output(out.as_bytes());
            return None;
        }
        if bytes == b"\x0c" {
            self.local_chars.clear();
            self.local_cursor = 0;
            self.selection = None;
            self.show_banner = false;
            self.local_transcript.clear();
            self.engine.scroll_to_bottom();
            let out = format!(
                "\x1b[2J\x1b[3J\x1b[H{}",
                format_starship_prompt(self.last_cols, self.label_id)
            );
            self.engine.feed_output(out.as_bytes());
            return None;
        }
        if bytes == b"\x1b[D" || bytes == b"\x1bOD" {
            if self.local_cursor > 0 {
                self.local_cursor -= 1;
                let w = char_display_width(self.local_chars[self.local_cursor]);
                self.engine.feed_output(format!("\x1b[{w}D").as_bytes());
            }
            return None;
        }
        if bytes == b"\x1b[C" || bytes == b"\x1bOC" {
            if self.local_cursor < self.local_chars.len() {
                let w = char_display_width(self.local_chars[self.local_cursor]);
                self.local_cursor += 1;
                self.engine.feed_output(format!("\x1b[{w}C").as_bytes());
            }
            return None;
        }
        if bytes == b"\x1b[A" || bytes == b"\x1bOA" {
            if self.history_idx > 0 {
                self.history_idx -= 1;
                self.local_chars = self.local_history[self.history_idx].chars().collect();
                self.local_cursor = self.local_chars.len();
                self.redraw_local_line();
            }
            return None;
        }
        if bytes == b"\x1b[B" || bytes == b"\x1bOB" {
            if self.history_idx < self.local_history.len() {
                self.history_idx += 1;
                if self.history_idx == self.local_history.len() {
                    self.local_chars.clear();
                } else {
                    self.local_chars = self.local_history[self.history_idx].chars().collect();
                }
                self.local_cursor = self.local_chars.len();
                self.redraw_local_line();
            }
            return None;
        }
        if bytes == b"\x1b[H" {
            self.local_cursor = 0;
            self.redraw_local_line();
            return None;
        }
        if bytes == b"\x1b[F" {
            self.local_cursor = self.local_chars.len();
            self.redraw_local_line();
            return None;
        }
        if bytes == b"\t" {
            self.perform_tab_completion();
            return None;
        }
        if bytes == b"\x7f" || bytes == b"\x08" {
            if self.local_cursor > 0 {
                self.local_cursor -= 1;
                self.local_chars.remove(self.local_cursor);
                self.redraw_local_line();
            }
            return None;
        }
        if bytes == b"\x1b[3~" {
            if self.local_cursor < self.local_chars.len() {
                self.local_chars.remove(self.local_cursor);
                self.redraw_local_line();
            }
            return None;
        }
        if bytes == b"\r" || bytes == b"\n" {
            let cmd: String = self.local_chars.iter().collect();
            let trimmed = cmd.trim().to_string();
            if !trimmed.is_empty() {
                self.local_history.push(trimmed.clone());
                if self.local_history.len() > 64 {
                    self.local_history.remove(0);
                }
            }
            self.history_idx = self.local_history.len();
            self.local_chars.clear();
            self.local_cursor = 0;

            let mut parts = trimmed.splitn(2, char::is_whitespace);
            let head = parts.next().unwrap_or("");
            let rest = parts.next().unwrap_or("").trim();
            let arg = rest.split_whitespace().next().unwrap_or("");

            match head {
                "" => {
                    let out = format!(
                        "\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "clear" | "cls" => {
                    self.selection = None;
                    self.show_banner = false;
                    self.local_transcript.clear();
                    self.engine.scroll_to_bottom();
                    let out = format!(
                        "\x1b[2J\x1b[3J\x1b[H{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "help" => {
                    let body = "\x1b[38;2;203;166;247mDocs:\x1b[0m   man ohmykitty | man ssh | man mosh | man ai | man sftp | man tmux | man omk | man keys | man harmony\r\n\
                                \x1b[38;2;137;180;250mFiles:\x1b[0m  ls | ll | pwd | cd | cat | echo\r\n\
                                \x1b[38;2;148;226;213mNet:\x1b[0m    ping | dig | nslookup | ip\r\n\
                                \x1b[38;2;249;226;175mTools:\x1b[0m  calc | base64 | uuid | cal | date | env | history | whoami | uptime\r\n\
                                \x1b[38;2;166;227;161mKitty:\x1b[0m  fastfetch | theme | split | font | tab | mark | broadcast | @ | omk | kitty | img\r\n\
                                \x1b[38;2;166;173;200mRepo:\x1b[0m   https://github.com/humilities/OhmyKitty\r\n";
                    self.record_local_output(&trimmed, body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "man" => {
                    let body = local_shell::cmd_man(rest, ENGINE_VERSION);
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "mark" => {
                    let body = if rest.is_empty() {
                        "Usage: mark <pattern|clear> (GPU highlights matches in real time)\r\n"
                            .to_string()
                    } else if arg == "clear" || arg == "off" {
                        self.engine.clear_markers();
                        "\x1b[38;2;148;226;213mMarkers cleared.\x1b[0m\r\n".to_string()
                    } else {
                        self.engine.add_marker(rest.to_string());
                        format!(
                            "\x1b[38;2;250;179;135mGPU Marker active:\x1b[0m '{rest}' (use 'mark clear' to remove)\r\n"
                        )
                    };
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "broadcast" => {
                    let on = match arg {
                        "on" | "1" | "true" => Some(true),
                        "off" | "0" | "false" => Some(false),
                        _ => None,
                    };
                    if let Some(enabled) = on {
                        let body = format!(
                            "\x1b[38;2;245;194;231mBroadcast mode:\x1b[0m {}\r\n",
                            if enabled { "ON (typing goes to ALL panes)" } else { "OFF" }
                        );
                        self.record_local_output(&trimmed, &body);
                        let out = format!(
                            "\r\n{body}\r\n{}",
                            format_starship_prompt(self.last_cols, self.label_id)
                        );
                        self.engine.feed_output(out.as_bytes());
                        return Some(LocalAction::SetBroadcast(enabled));
                    }
                    let body = "Usage: broadcast <on|off>\r\n";
                    self.record_local_output(&trimmed, body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "@" => {
                    if rest.is_empty() {
                        let body = "Usage: @ <omk-stmt> (e.g. @ theme dracula; split h 0.4; mark ERROR)\r\n";
                        self.record_local_output(&trimmed, body);
                        let out = format!(
                            "\r\n{body}\r\n{}",
                            format_starship_prompt(self.last_cols, self.label_id)
                        );
                        self.engine.feed_output(out.as_bytes());
                    } else {
                        match compile_omk(rest) {
                            Ok(prog) => {
                                let body = format!(
                                    "\x1b[38;2;166;227;161mOMK @ executed:\x1b[0m {} op(s) in {} µs\r\n",
                                    prog.ops.len(),
                                    prog.compile_micros
                                );
                                self.record_local_output(&trimmed, &body);
                                let out = format!(
                                    "\r\n{body}\r\n{}",
                                    format_starship_prompt(self.last_cols, self.label_id)
                                );
                                self.engine.feed_output(out.as_bytes());
                                return Some(LocalAction::RunOmkOps(prog.ops));
                            }
                            Err(e) => {
                                let body = format!(
                                    "\x1b[38;2;243;139;168mOMK compile error:\x1b[0m {e}\r\n"
                                );
                                self.record_local_output(&trimmed, &body);
                                let out = format!(
                                    "\r\n{body}\r\n{}",
                                    format_starship_prompt(self.last_cols, self.label_id)
                                );
                                self.engine.feed_output(out.as_bytes());
                            }
                        }
                    }
                }
                "omk" => {
                    let mut sub_parts = rest.splitn(2, char::is_whitespace);
                    let sub = sub_parts.next().unwrap_or("");
                    let script_body = sub_parts.next().unwrap_or("").trim();
                    match sub {
                        "demo" => {
                            let demo_src = r#"
                                let t = "tokyo-night"
                                macro workspace {
                                  theme $t
                                  split h 0.45
                                  mark "OhmyKitty"
                                  send 0 "fastfetch"
                                  send 1 "cal"
                                  notify "OMK-IR Workspace Ready!"
                                }
                                run workspace
                            "#;
                            if let Ok(prog) = compile_omk(demo_src) {
                                let dis = prog.disassemble();
                                self.record_local_output(&trimmed, &dis);
                                let out = format!(
                                    "\r\n\x1b[38;2;203;166;247m{dis}\x1b[0m\r\n{}",
                                    format_starship_prompt(self.last_cols, self.label_id)
                                );
                                self.engine.feed_output(out.as_bytes());
                                return Some(LocalAction::RunOmkOps(prog.ops));
                            }
                        }
                        "run" => match compile_omk(script_body) {
                            Ok(prog) => {
                                let body = format!(
                                    "\x1b[38;2;166;227;161mOMK-IR ran {} ops\x1b[0m (compiled in {} µs)\r\n",
                                    prog.ops.len(),
                                    prog.compile_micros
                                );
                                self.record_local_output(&trimmed, &body);
                                let out = format!(
                                    "\r\n{body}\r\n{}",
                                    format_starship_prompt(self.last_cols, self.label_id)
                                );
                                self.engine.feed_output(out.as_bytes());
                                return Some(LocalAction::RunOmkOps(prog.ops));
                            }
                            Err(e) => {
                                let body = format!(
                                    "\x1b[38;2;243;139;168mOMK compile error:\x1b[0m {e}\r\n"
                                );
                                self.record_local_output(&trimmed, &body);
                                let out = format!(
                                    "\r\n{body}\r\n{}",
                                    format_starship_prompt(self.last_cols, self.label_id)
                                );
                                self.engine.feed_output(out.as_bytes());
                            }
                        },
                        "disasm" => match compile_omk(script_body) {
                            Ok(prog) => {
                                let dis = prog.disassemble();
                                self.record_local_output(&trimmed, &dis);
                                let out = format!(
                                    "\r\n\x1b[38;2;148;226;213m{dis}\x1b[0m\r\n{}",
                                    format_starship_prompt(self.last_cols, self.label_id)
                                );
                                self.engine.feed_output(out.as_bytes());
                            }
                            Err(e) => {
                                let body = format!(
                                    "\x1b[38;2;243;139;168mOMK compile error:\x1b[0m {e}\r\n"
                                );
                                self.record_local_output(&trimmed, &body);
                                let out = format!(
                                    "\r\n{body}\r\n{}",
                                    format_starship_prompt(self.last_cols, self.label_id)
                                );
                                self.engine.feed_output(out.as_bytes());
                            }
                        },
                        _ => {
                            let body = concat!(
                                "\x1b[1;38;2;203;166;247mOMK-IR Compiled Bytecode DSL\x1b[0m\r\n",
                                "  omk demo                  Run compiled multi-pane showcase\r\n",
                                "  omk run <script>          Compile & execute inline script\r\n",
                                "  omk disasm <script>       Show flat bytecode + µs timing\r\n",
                                "  @ <stmt>                  Quick Kitty remote-control alias\r\n",
                                "\x1b[38;2;148;226;213mOps:\x1b[0m let | macro/run/repeat | theme | split | font | mark | broadcast | send | notify | copy\r\n",
                                "\x1b[38;2;166;173;200mRemote SSH/Mosh:\x1b[0m printf '\\x1b]7770;theme dracula; mark ERROR\\x1b\\\\'\r\n"
                            );
                            self.record_local_output(&trimmed, body);
                            let out = format!(
                                "\r\n{body}\r\n{}",
                                format_starship_prompt(self.last_cols, self.label_id)
                            );
                            self.engine.feed_output(out.as_bytes());
                        }
                    }
                }
                "ls" | "ll" => {
                    let long = head == "ll" || rest.contains("-l");
                    let body = local_shell::cmd_ls(&self.local_cwd, arg, long);
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "pwd" => {
                    let body = format!("{}\r\n", self.local_cwd.display());
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "cd" => {
                    let target = local_shell::resolve_path(&self.local_cwd, rest);
                    let body = if target.is_dir() {
                        self.local_cwd = target;
                        format!(
                            "\x1b[38;2;147;153;178m{}\x1b[0m\r\n",
                            self.local_cwd.display()
                        )
                    } else {
                        format!(
                            "\x1b[38;2;243;139;168mcd:\x1b[0m no such directory: {rest}\r\n"
                        )
                    };
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "cat" => {
                    let body = local_shell::cmd_cat(&self.local_cwd, rest);
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "echo" => {
                    let body = local_shell::cmd_echo(rest, &self.local_cwd, ENGINE_VERSION);
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "whoami" | "id" => {
                    let uid = unsafe { libc::getuid() };
                    let body = if head == "id" {
                        format!("uid={uid}(ohmykitty) gid={uid}(ohmykitty) groups=harmony-sandbox\r\n")
                    } else {
                        "ohmykitty\r\n".to_string()
                    };
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "env" => {
                    let body = format!(
                        "USER=ohmykitty\r\nTERM=xterm-kitty\r\nCOLORTERM=truecolor\r\nLANG=en_US.UTF-8\r\nOHMYKITTY_VERSION={ENGINE_VERSION}\r\nTHEME={}\r\nPWD={}\r\n",
                        meta.theme,
                        self.local_cwd.display()
                    );
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "history" => {
                    let mut body = String::new();
                    for (idx, item) in self.local_history.iter().enumerate() {
                        body.push_str(&format!(
                            "\x1b[38;2;147;153;178m{:>3}\x1b[0m  {item}\r\n",
                            idx + 1
                        ));
                    }
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "uptime" => {
                    let body = format!(
                        "up {} · {} tab(s) · grid {}x{}\r\n",
                        format_uptime(meta.uptime_secs),
                        meta.tab_count,
                        self.last_cols,
                        self.last_rows
                    );
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "cal" => {
                    let body = local_shell::cmd_cal();
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "ping" => {
                    let body = local_shell::cmd_ping(arg);
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "dig" | "nslookup" => {
                    let body = local_shell::cmd_dig(arg);
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "ip" | "ifconfig" => {
                    let body = local_shell::cmd_ip();
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "base64" => {
                    let body = local_shell::cmd_base64(rest);
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "uuid" => {
                    let body = local_shell::cmd_uuid();
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "calc" => {
                    let body = local_shell::cmd_calc(rest);
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "kitty" | "keys" => {
                    let body = match arg {
                        "version" => format!(
                            "OhmyKitty v{ENGINE_VERSION} · Kitty Graphics + CSI-u + Splits\r\n"
                        ),
                        "themes" => "\x1b[38;2;203;166;247mThemes:\x1b[0m catppuccin | dracula | tokyo-night | nord | gruvbox\r\nUse: theme <name>\r\n".to_string(),
                        "img" => {
                            let apc = build_demo_kitty_apc();
                            self.engine.feed_output(apc.as_bytes());
                            String::new()
                        }
                        _ => concat!(
                            "\x1b[1;38;2;203;166;247mKitty Shortcuts (BT Keyboard · Ctrl+Shift+...)\x1b[0m\r\n",
                            "  \x1b[38;2;137;180;250mT / W\x1b[0m         New tab / Close pane or tab\r\n",
                            "  \x1b[38;2;137;180;250m← / →\x1b[0m         Previous / Next tab\r\n",
                            "  \x1b[38;2;137;180;250mEnter / L\x1b[0m     Split pane / Cycle layout\r\n",
                            "  \x1b[38;2;137;180;250m+ / - / BS\x1b[0m    Font size + / - / Reset\r\n",
                            "  \x1b[38;2;137;180;250m↑ / ↓ / Home\x1b[0m  Scrollback up / down / top\r\n",
                            "\x1b[1;38;2;148;226;213mKitty CLI Commands (TAB autocomplete)\x1b[0m\r\n",
                            "  theme <name>  split <h|v|off|reset>\r\n",
                            "  font <+|-|px> tab <new|next|prev|close>\r\n"
                        )
                        .to_string(),
                    };
                    if !body.is_empty() {
                        self.record_local_output(&trimmed, &body);
                    }
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "theme" => {
                    let valid = ["catppuccin", "dracula", "tokyo-night", "nord", "gruvbox"];
                    if valid.contains(&arg) {
                        let body = format!("\x1b[38;2;166;227;161mTheme switched -> {arg}\x1b[0m\r\n");
                        self.record_local_output(&trimmed, &body);
                        let out = format!(
                            "\r\n{body}\r\n{}",
                            format_starship_prompt(self.last_cols, self.label_id)
                        );
                        self.engine.feed_output(out.as_bytes());
                        return Some(LocalAction::SetTheme(arg.to_string()));
                    }
                    let body = "Usage: theme <catppuccin|dracula|tokyo-night|nord|gruvbox>\r\n";
                    self.record_local_output(&trimmed, body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "font" => {
                    let action = match arg {
                        "+" | "up" => Some(LocalAction::SetFontDelta(3.0)),
                        "-" | "down" => Some(LocalAction::SetFontDelta(-3.0)),
                        "reset" => Some(LocalAction::SetFontAbsolute(36.0)),
                        n => n
                            .parse::<f32>()
                            .ok()
                            .map(|v| LocalAction::SetFontAbsolute(v.clamp(22.0, 64.0))),
                    };
                    if let Some(act) = action {
                        let body = format!("\x1b[38;2;166;227;161mFont updated ({arg})\x1b[0m\r\n");
                        self.record_local_output(&trimmed, &body);
                        let out = format!(
                            "\r\n{body}\r\n{}",
                            format_starship_prompt(self.last_cols, self.label_id)
                        );
                        self.engine.feed_output(out.as_bytes());
                        return Some(act);
                    }
                    let body = "Usage: font <+|-|reset|22..64>\r\n";
                    self.record_local_output(&trimmed, body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "split" => {
                    let action = match arg {
                        "h" | "lr" => Some(LocalAction::Split { vertical: true }),
                        "v" | "tb" => Some(LocalAction::Split { vertical: false }),
                        "off" | "close" | "single" => Some(LocalAction::CloseSplit),
                        "reset" => Some(LocalAction::ResetSplitRatio),
                        _ => None,
                    };
                    if let Some(act) = action {
                        let out = format!(
                            "\r\n{}",
                            format_starship_prompt(self.last_cols, self.label_id)
                        );
                        self.engine.feed_output(out.as_bytes());
                        return Some(act);
                    }
                    let body = "Usage: split <h|v|off|reset>\r\n";
                    self.record_local_output(&trimmed, body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "tab" => {
                    let action = match arg {
                        "new" => Some(LocalAction::NewTab),
                        "next" => Some(LocalAction::NextTab),
                        "prev" => Some(LocalAction::PrevTab),
                        "close" => Some(LocalAction::CloseActiveTab),
                        _ => None,
                    };
                    if let Some(act) = action {
                        let out = format!(
                            "\r\n{}",
                            format_starship_prompt(self.last_cols, self.label_id)
                        );
                        self.engine.feed_output(out.as_bytes());
                        return Some(act);
                    }
                    let body = "Usage: tab <new|next|prev|close>\r\n";
                    self.record_local_output(&trimmed, body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "fastfetch" | "neofetch" | "ff" => {
                    let ff = format_fastfetch(self.last_cols, self.last_rows, meta);
                    self.record_local_output(&trimmed, ff.trim_start_matches("\r\n"));
                    let out = format!(
                        "{ff}{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "date" => {
                    let body = format!("{}\r\n", current_local_time_12h());
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "uname" => {
                    let body = format!(
                        "OhmyKitty v{ENGINE_VERSION} (HarmonyOS NEXT / OpenGL ES 3.0 / SSH+Mosh)\r\n"
                    );
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "img" => {
                    let apc = build_demo_kitty_apc();
                    self.engine.feed_output(apc.as_bytes());
                    let out = format_starship_prompt(self.last_cols, self.label_id);
                    self.engine.feed_output(out.as_bytes());
                }
                _ => {
                    let body = format!(
                        "\x1b[38;2;249;226;175mlocal:\x1b[0m '{trimmed}' (press TAB or type 'help')\r\n"
                    );
                    self.record_local_output(&trimmed, &body);
                    let out = format!(
                        "\r\n{body}\r\n{}",
                        format_starship_prompt(self.last_cols, self.label_id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
            }
            return None;
        }
        if bytes.first() == Some(&0x1b) {
            return None;
        }
        if let Ok(s) = std::str::from_utf8(bytes) {
            let mut inserted = false;
            for ch in s.chars().filter(|c| !c.is_control()) {
                self.local_chars.insert(self.local_cursor, ch);
                self.local_cursor += 1;
                inserted = true;
            }
            if inserted {
                self.redraw_local_line();
            }
        }
        None
    }
}

struct FastfetchMeta<'a> {
    theme: &'a str,
    font_px: u32,
    uptime_secs: u64,
    tab_count: usize,
    viewport_w: u32,
    viewport_h: u32,
}

fn format_uptime(secs: u64) -> String {
    let h = secs / 3600;
    let m = (secs % 3600) / 60;
    let s = secs % 60;
    if h > 0 {
        format!("{h}h {m}m {s}s")
    } else if m > 0 {
        format!("{m}m {s}s")
    } else {
        format!("{s}s")
    }
}

fn format_fastfetch(cols: usize, rows: usize, meta: &FastfetchMeta<'_>) -> String {
    let mauve = "\x1b[38;2;203;166;247m";
    let pink = "\x1b[38;2;245;194;231m";
    let yellow = "\x1b[1;38;2;249;226;175m";
    let subtext = "\x1b[38;2;147;153;178m";
    let blue = "\x1b[38;2;137;180;250m";
    let text = "\x1b[38;2;205;214;244m";
    let dim = "\x1b[38;2;88;91;112m";
    let reset = "\x1b[0m";

    // Pure-ASCII Kitty mascot — every line is strictly 17 visible cells wide
    let art: [String; 7] = [
        format!("   {mauve}/\\_____/\\{reset}     "),
        format!("  {mauve}/{reset}  {yellow}o{reset}   {yellow}o{reset}  {mauve}\\{reset}    "),
        format!(" {mauve}({reset} {subtext}=={reset}  {pink}^{reset}  {subtext}=={reset} {mauve}){reset}   "),
        format!("  {mauve}){reset}         {mauve}({reset}    "),
        format!(" {mauve}({reset}           {mauve}){reset} {pink}~{reset} "),
        format!(" {mauve}( (  ) (  ) )/{reset}  "),
        format!("  {pink}(__){reset}   {pink}(__){reset}    "),
    ];
    let blank_art = "                 ";

    let info: [String; 10] = [
        format!("\x1b[1m{mauve}ohmykitty{reset}{dim}@{reset}\x1b[1m{blue}harmony{reset}"),
        format!("{dim}─────────────────{reset}"),
        format!("{blue}OS{reset}      {text}HarmonyOS NEXT{reset}"),
        format!("{blue}Term{reset}    {text}OhmyKitty v{ENGINE_VERSION}{reset}"),
        format!("{blue}GPU{reset}     {text}OpenGL ES 3.0{reset}"),
        format!(
            "{blue}Grid{reset}    {text}{cols}x{rows} · {}px{reset}",
            meta.font_px
        ),
        format!(
            "{blue}Display{reset} {text}{}x{} ({} tab){reset}",
            meta.viewport_w, meta.viewport_h, meta.tab_count
        ),
        format!("{blue}Theme{reset}   {text}{}{reset}", meta.theme),
        format!(
            "{blue}Net{reset}     {text}SSH + Mosh · {}{reset}",
            format_uptime(meta.uptime_secs)
        ),
        format!(
            "\x1b[38;2;243;139;168m██\x1b[38;2;250;179;135m██\x1b[38;2;249;226;175m██\x1b[38;2;166;227;161m██\x1b[38;2;148;226;213m██\x1b[38;2;137;180;250m██\x1b[38;2;203;166;247m██\x1b[38;2;245;194;231m██{reset}"
        ),
    ];

    let mut out = String::from("\r\n");
    if cols >= 45 {
        for (i, line) in info.iter().enumerate() {
            let left = art.get(i).map(|s| s.as_str()).unwrap_or(blank_art);
            out.push_str(left);
            out.push_str("  ");
            out.push_str(line);
            out.push_str("\r\n");
        }
    } else {
        for line in &art {
            out.push_str(line);
            out.push_str("\r\n");
        }
        out.push_str("\r\n");
        for line in &info {
            out.push(' ');
            out.push_str(line);
            out.push_str("\r\n");
        }
    }
    out.push_str("\r\n");
    out
}

struct TabSession {
    id: u32,
    split_mode: SplitMode,
    split_ratio: f32,
    broadcast: bool,
    panes: Vec<PaneState>,
    active_pane: usize,
    safe_top: u32,
    safe_left: u32,
    safe_right: u32,
}

impl TabSession {
    fn new(id: u32, cols: usize, rows: usize, theme: &str, custom_conf: &Option<String>) -> Self {
        Self {
            id,
            split_mode: SplitMode::None,
            split_ratio: 0.5,
            broadcast: false,
            panes: vec![PaneState::new(id, cols, rows, theme, custom_conf)],
            active_pane: 0,
            safe_top: 0,
            safe_left: 0,
            safe_right: 0,
        }
    }

    fn pane_rects(&self, vw: u32, vh: u32) -> Vec<PaneRect> {
        let ox = self.safe_left.min(vw / 4);
        let oy = self.safe_top.min(vh / 4);
        let eff_w = vw.saturating_sub(ox + self.safe_right.min(vw / 4)).max(120);
        let eff_h = vh.saturating_sub(oy).max(120);

        if self.panes.len() <= 1 || self.split_mode == SplitMode::None {
            return vec![PaneRect {
                x: ox,
                y: oy,
                w: eff_w,
                h: eff_h,
            }];
        }
        let gap = 4u32;
        let ratio = self.split_ratio.clamp(0.2, 0.8);
        match self.split_mode {
            SplitMode::Horizontal => {
                let usable = eff_h.saturating_sub(gap);
                let h1 = ((usable as f32) * ratio).round() as u32;
                let h1 = h1.clamp(1, usable.saturating_sub(1).max(1));
                let h2 = usable.saturating_sub(h1);
                vec![
                    PaneRect {
                        x: ox,
                        y: oy,
                        w: eff_w,
                        h: h1.max(1),
                    },
                    PaneRect {
                        x: ox,
                        y: oy + h1 + gap,
                        w: eff_w,
                        h: h2.max(1),
                    },
                ]
            }
            SplitMode::Vertical => {
                let usable = eff_w.saturating_sub(gap);
                let w1 = ((usable as f32) * ratio).round() as u32;
                let w1 = w1.clamp(1, usable.saturating_sub(1).max(1));
                let w2 = usable.saturating_sub(w1);
                vec![
                    PaneRect {
                        x: ox,
                        y: oy,
                        w: w1.max(1),
                        h: eff_h,
                    },
                    PaneRect {
                        x: ox + w1 + gap,
                        y: oy,
                        w: w2.max(1),
                        h: eff_h,
                    },
                ]
            }
            SplitMode::None => vec![PaneRect {
                x: ox,
                y: oy,
                w: eff_w,
                h: eff_h,
            }],
        }
    }

    fn update_all_grids(&mut self, vw: u32, vh: u32, fonts: &Option<FontCollection>) {
        let rects = self.pane_rects(vw, vh);
        for (pane, r) in self.panes.iter_mut().zip(rects.iter()) {
            pane.update_grid(r.w, r.h, fonts);
        }
    }

    fn active_pane_mut(&mut self) -> &mut PaneState {
        let idx = self.active_pane.min(self.panes.len().saturating_sub(1));
        &mut self.panes[idx]
    }

    fn active_pane_ref(&self) -> &PaneState {
        let idx = self.active_pane.min(self.panes.len().saturating_sub(1));
        &self.panes[idx]
    }

    fn hit_test_pane(&self, x_px: f32, y_px: f32, vw: u32, vh: u32) -> (usize, PaneRect) {
        let rects = self.pane_rects(vw, vh);
        let x = x_px.max(0.0) as u32;
        let y = y_px.max(0.0) as u32;
        for (idx, &r) in rects.iter().enumerate() {
            if x >= r.x && x <= r.x + r.w && y >= r.y && y <= r.y + r.h {
                return (idx, r);
            }
        }
        (0, rects[0])
    }
}

fn translate_ssh_arrows(bytes: Vec<u8>, app_cursor: bool) -> Vec<u8> {
    if !app_cursor || bytes.len() != 3 || bytes[0] != 0x1b || bytes[1] != b'[' {
        return bytes;
    }
    match bytes[2] {
        b'A' | b'B' | b'C' | b'D' | b'H' | b'F' => vec![0x1b, b'O', bytes[2]],
        _ => bytes,
    }
}

fn load_harmony_fonts(font_size: f32) -> Option<FontCollection> {
    let fallback_candidates = [
        "/system/fonts/HarmonyOS_Sans_SC.ttf",
        "/system/fonts/NotoSansCJK-Regular.ttc",
        "/system/fonts/HarmonyOS_Sans_Regular.ttf",
    ];

    let mut fallbacks = Vec::new();
    for p in fallback_candidates {
        if Path::new(p).exists() {
            if let Ok(bytes) = std::fs::read(p) {
                fallbacks.push(bytes);
                break;
            }
        }
    }

    FontCollection::new(BUNDLED_JETBRAINS_MONO.to_vec(), fallbacks, font_size).ok()
}

fn current_local_time_12h() -> String {
    unsafe {
        let now = libc::time(std::ptr::null_mut());
        let mut tm: libc::tm = std::mem::zeroed();
        if !libc::localtime_r(&now, &mut tm).is_null() {
            let hour24 = tm.tm_hour;
            let suffix = if hour24 >= 12 { "pm" } else { "am" };
            let hour12 = match hour24 % 12 {
                0 => 12,
                h => h,
            };
            return format!("{hour12:02}:{:02}{suffix}", tm.tm_min);
        }
    }
    "00:00am".to_string()
}

fn format_starship_prompt(cols: usize, tab_id: u32) -> String {
    let time_str = current_local_time_12h();
    let name_text = if tab_id == 1 {
        "ohmykitty".to_string()
    } else {
        format!("ohmykitty #{tab_id}")
    };
    let left_vis = 4 + name_text.len() + 1 + 3;
    let right_vis = 1 + time_str.len() + 2 + 1;

    if cols >= left_vis + right_vis + 1 {
        let gap = cols.saturating_sub(left_vis + right_vis).max(1);
        let spaces = " ".repeat(gap);
        return format!(
            "\x1b[38;2;49;50;68m\u{e0b6}\x1b[48;2;49;50;68m\x1b[38;2;203;166;247m\u{f011b} {name_text}\x1b[0m\x1b[38;2;49;50;68m\u{e0b4}\x1b[0m \
             \x1b[38;2;49;50;68m\u{e0b6}\x1b[48;2;49;50;68m\x1b[38;2;137;180;250m~\x1b[0m\x1b[38;2;49;50;68m\u{e0b4}\x1b[0m\
             {spaces}\
             \x1b[38;2;49;50;68m\u{e0b6}\x1b[48;2;49;50;68m\x1b[38;2;243;139;168m{time_str} \u{f43a}\x1b[0m\x1b[38;2;49;50;68m\u{e0b4}\x1b[0m\r\n \
             \x1b[38;2;203;166;247m\u{f060d}\x1b[0m "
        );
    }

    // Compact responsive prompt for narrow split panes so it never wraps
    let short_name = if tab_id == 1 {
        "kitty".to_string()
    } else {
        format!("#{tab_id}")
    };
    let short_left_vis = 4 + short_name.len();
    if cols >= short_left_vis + right_vis + 1 {
        let gap = cols.saturating_sub(short_left_vis + right_vis).max(1);
        let spaces = " ".repeat(gap);
        return format!(
            "\x1b[38;2;49;50;68m\u{e0b6}\x1b[48;2;49;50;68m\x1b[38;2;203;166;247m\u{f011b} {short_name}\x1b[0m\x1b[38;2;49;50;68m\u{e0b4}\x1b[0m\
             {spaces}\
             \x1b[38;2;49;50;68m\u{e0b6}\x1b[48;2;49;50;68m\x1b[38;2;243;139;168m{time_str} \u{f43a}\x1b[0m\x1b[38;2;49;50;68m\u{e0b4}\x1b[0m\r\n \
             \x1b[38;2;203;166;247m\u{f060d}\x1b[0m "
        );
    }

    format!(
        "\x1b[38;2;49;50;68m\u{e0b6}\x1b[48;2;49;50;68m\x1b[38;2;203;166;247m\u{f011b} \x1b[38;2;137;180;250m~\x1b[0m\x1b[38;2;49;50;68m\u{e0b4}\x1b[0m\r\n \
         \x1b[38;2;203;166;247m\u{f060d}\x1b[0m "
    )
}

fn build_demo_kitty_apc() -> String {
    let w: usize = 64;
    let h: usize = 64;
    let mut rgba = Vec::with_capacity(w * h * 4);
    for y in 0..h {
        for x in 0..w {
            let dx = x as f32 - 31.5;
            let dy = y as f32 - 31.5;
            let dist = (dx * dx + dy * dy).sqrt();
            let ring = (dist - 22.0).abs() < 4.5;
            let r = if ring { 245 } else { (100 + x * 2) as u8 };
            let g = if ring { 194 } else { (120 + y * 2) as u8 };
            let b = if ring { 231 } else { 250 };
            let a = if dist <= 30.0 { 255 } else { 0 };
            rgba.extend_from_slice(&[r, g, b, a]);
        }
    }
    use base64::Engine;
    let b64 = base64::engine::general_purpose::STANDARD.encode(&rgba);
    format!("\r\n\x1b_Ga=T,f=32,s={w},v={h},c=14,r=6;{b64}\x1b\\\r\n\r\n\r\n\r\n\r\n\r\n")
}

fn format_welcome_header(cols: usize, label_id: u32) -> String {
    let mut header = String::new();
    if cols >= 40 {
        header.push_str(&format!(
            "\x1b[1;38;2;203;166;247m \u{f011b} OhmyKitty\x1b[0m \x1b[38;2;147;153;178mv{ENGINE_VERSION} · HarmonyOS GPU · #{label_id}\x1b[0m\r\n"
        ));
    } else {
        header.push_str(&format!(
            "\x1b[1;38;2;203;166;247m \u{f011b} OhmyKitty\x1b[0m \x1b[38;2;147;153;178m#{label_id}\x1b[0m\r\n"
        ));
    }
    header.push_str(
        " \x1b[38;2;243;139;168m● \x1b[38;2;250;179;135m● \x1b[38;2;249;226;175m● \
         \x1b[38;2;166;227;161m● \x1b[38;2;148;226;213m● \x1b[38;2;137;180;250m● \
         \x1b[38;2;203;166;247m● \x1b[38;2;245;194;231m●\x1b[0m  \
         \x1b[38;2;127;132;156m输入 \x1b[38;2;148;226;213mman ohmykitty\x1b[38;2;127;132;156m 查看手册\x1b[0m\r\n\r\n",
    );
    header
}

fn seed_welcome_banner(pane: &mut PaneState) {
    let cols = pane.last_cols;
    let mut banner = String::from("\x1b[2J\x1b[3J\x1b[H");
    banner.push_str(&format_welcome_header(cols, pane.label_id));
    banner.push_str(&format_starship_prompt(cols, pane.label_id));
    pane.engine.feed_output(banner.as_bytes());
    pane.banner_seeded = true;
    pane.show_banner = true;
}

fn run_render_thread(rx: Receiver<EngineMsg>) {
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .expect("failed to build tokio runtime");

    let mut egl_ctx: Option<OhosEglContext> = None;
    let mut fonts = load_harmony_fonts(36.0);
    let mut shared_renderer = ohmykitty_engine::GlRenderer::new();
    let mut active_theme = "catppuccin".to_string();
    let mut custom_conf: Option<String> = None;
    let mut tabs: Vec<TabSession> = vec![TabSession::new(1, 54, 24, &active_theme, &custom_conf)];
    let mut active_idx: usize = 0;

    let mut viewport_w: u32 = 1080;
    let mut viewport_h: u32 = 1920;
    let mut bottom_inset_px: u32 = 0;
    let mut safe_top_px: u32 = 0;
    let mut safe_left_px: u32 = 0;
    let mut safe_right_px: u32 = 0;
    let mut frame_count: u64 = 0;
    let mut last_frame_us: u64 = 0;
    let mut total_frame_us: u64 = 0;
    let mut max_frame_us: u64 = 0;
    let mut needs_redraw = false;
    let mut last_emitted_unread: usize = 0;
    let started_at = std::time::Instant::now();

    loop {
        if !needs_redraw {
            // Wait with zero polling delay on BOTH UI/input events and every active SSH/Mosh socket.
            let mut sel = Select::new();
            sel.recv(&rx);
            for tab in &tabs {
                for pane in &tab.panes {
                    if let Some(nrx) = &pane.net_rx {
                        sel.recv(nrx);
                    }
                }
            }
            let _ = sel.ready_timeout(Duration::from_millis(16));
        }

        let mut msgs = Vec::new();
        while let Ok(m) = rx.try_recv() {
            msgs.push(m);
        }

        for msg in msgs {
            let usable_h = viewport_h.saturating_sub(bottom_inset_px).max(160);
            match msg {
                EngineMsg::SurfaceCreated {
                    window_ptr,
                    width,
                    height,
                } => {
                    if let Some(old) = egl_ctx.take() {
                        old.destroy();
                    }
                    viewport_w = width.max(1);
                    viewport_h = height.max(1);
                    let uh = viewport_h.saturating_sub(bottom_inset_px).max(160);
                    if let Ok(ctx) = unsafe { OhosEglContext::new(window_ptr as *mut c_void) } {
                        let _ = unsafe { shared_renderer.init_gl(ctx.gl()) };
                        egl_ctx = Some(ctx);
                        for tab in &mut tabs {
                            tab.update_all_grids(viewport_w, uh, &fonts);
                            for pane in &mut tab.panes {
                                if !pane.banner_seeded {
                                    seed_welcome_banner(pane);
                                }
                            }
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::SurfaceChanged { width, height } => {
                    viewport_w = width.max(1);
                    viewport_h = height.max(1);
                    let uh = viewport_h.saturating_sub(bottom_inset_px).max(160);
                    for tab in &mut tabs {
                        tab.update_all_grids(viewport_w, uh, &fonts);
                        for pane in &mut tab.panes {
                            pane.refresh_after_resize();
                        }
                    }
                    needs_redraw = true;
                }
                EngineMsg::SurfaceDestroyed => {
                    if let Some(old) = egl_ctx.take() {
                        old.destroy();
                    }
                }
                EngineMsg::SendInput(bytes) => {
                    let tabs_len_hint = tabs.len();
                    let font_px = fonts
                        .as_ref()
                        .map(|f| f.metrics().font_size.round() as u32)
                        .unwrap_or(36);
                    let meta = FastfetchMeta {
                        theme: &active_theme,
                        font_px,
                        uptime_secs: started_at.elapsed().as_secs(),
                        tab_count: tabs_len_hint,
                        viewport_w,
                        viewport_h,
                    };
                    let mut local_action: Option<LocalAction> = None;
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if tab.broadcast && tab.panes.len() > 1 {
                            let active_p = tab.active_pane;
                            for (p_idx, pane) in tab.panes.iter_mut().enumerate() {
                                // Production safety rule (T16): Prod panes are excluded from Broadcast!
                                if pane.is_prod {
                                    continue;
                                }
                                pane.selection = None;
                                pane.engine.scroll_to_bottom();
                                if let Some(h) = &pane.ssh_handle {
                                    let translated = translate_ssh_arrows(
                                        bytes.clone(),
                                        pane.engine.app_cursor_mode(),
                                    );
                                    let _ = h.write(translated);
                                } else {
                                    let act = pane.handle_local_input(&bytes, &meta);
                                    if p_idx == active_p {
                                        local_action = act;
                                    }
                                }
                            }
                            needs_redraw = true;
                        } else {
                            let pane = tab.active_pane_mut();
                            if pane.offline_hold {
                                // Never buffer or replay offline keystrokes while awaiting reconnect!
                                continue;
                            }
                            pane.selection = None;
                            pane.engine.scroll_to_bottom();
                            if let Some(h) = &pane.ssh_handle {
                                let translated =
                                    translate_ssh_arrows(bytes, pane.engine.app_cursor_mode());
                                let _ = h.write(translated);
                            } else {
                                local_action = pane.handle_local_input(&bytes, &meta);
                                needs_redraw = true;
                            }
                        }
                    }
                    if let Some(act) = local_action {
                        match act {
                            LocalAction::SetTheme(name) => {
                                active_theme = name;
                                custom_conf = None;
                                for tab in &mut tabs {
                                    for pane in &mut tab.panes {
                                        pane.engine.set_theme(&active_theme);
                                    }
                                }
                            }
                            LocalAction::SetFontDelta(delta) => {
                                if let Some(fc) = fonts.as_mut() {
                                    let next = (fc.metrics().font_size + delta).clamp(22.0, 64.0);
                                    fc.set_font_size(next);
                                    for tab in &mut tabs {
                                        tab.update_all_grids(viewport_w, usable_h, &fonts);
                                        for pane in &mut tab.panes {
                                            pane.refresh_after_resize();
                                        }
                                    }
                                }
                            }
                            LocalAction::SetFontAbsolute(px) => {
                                if let Some(fc) = fonts.as_mut() {
                                    fc.set_font_size(px.clamp(22.0, 64.0));
                                    for tab in &mut tabs {
                                        tab.update_all_grids(viewport_w, usable_h, &fonts);
                                        for pane in &mut tab.panes {
                                            pane.refresh_after_resize();
                                        }
                                    }
                                }
                            }
                            LocalAction::Split { vertical } => {
                                let _ = engine_tx().send(EngineMsg::SplitPane { vertical });
                            }
                            LocalAction::CloseSplit => {
                                let _ = engine_tx().send(EngineMsg::CloseSplit);
                            }
                            LocalAction::ResetSplitRatio => {
                                let _ = engine_tx().send(EngineMsg::SetSplitRatio(0.5));
                                let _ = engine_tx().send(EngineMsg::RefreshSplitPanes);
                            }
                            LocalAction::NewTab => {
                                let next_id = NEXT_TAB_ID
                                    .fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                                let _ = engine_tx().send(EngineMsg::CreateTab(next_id));
                            }
                            LocalAction::NextTab => {
                                if tabs.len() > 1 {
                                    active_idx = (active_idx + 1) % tabs.len();
                                }
                            }
                            LocalAction::PrevTab => {
                                if tabs.len() > 1 {
                                    active_idx = if active_idx == 0 {
                                        tabs.len() - 1
                                    } else {
                                        active_idx - 1
                                    };
                                }
                            }
                            LocalAction::CloseActiveTab => {
                                if let Some(t) = tabs.get(active_idx) {
                                    let _ = engine_tx().send(EngineMsg::CloseTab(t.id));
                                }
                            }
                            LocalAction::SetBroadcast(on) => {
                                if let Some(t) = tabs.get_mut(active_idx) {
                                    t.broadcast = on;
                                    let eligible = t.panes.iter().filter(|p| !p.is_prod).count();
                                    let skipped = t.panes.iter().filter(|p| p.is_prod).count();
                                    emit_broadcast_sync(on, eligible, skipped);
                                }
                            }
                            LocalAction::RunOmkOps(ops) => {
                                execute_omk_ops(
                                    &ops,
                                    &mut tabs,
                                    &mut active_idx,
                                    &mut active_theme,
                                    &mut custom_conf,
                                    &mut fonts,
                                    viewport_w,
                                    usable_h,
                                    viewport_h,
                                    started_at.elapsed().as_secs(),
                                );
                            }
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::RunOmk { source, reply } => {
                    let result_str = match compile_omk(&source) {
                        Ok(prog) => {
                            let dis = prog.disassemble();
                            execute_omk_ops(
                                &prog.ops,
                                &mut tabs,
                                &mut active_idx,
                                &mut active_theme,
                                &mut custom_conf,
                                &mut fonts,
                                viewport_w,
                                usable_h,
                                viewport_h,
                                started_at.elapsed().as_secs(),
                            );
                            needs_redraw = true;
                            format!("{{\"ok\":true,\"output\":\"{}\"}}", json_escape(&dis))
                        }
                        Err(e) => {
                            format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e.to_string()))
                        }
                    };
                    if let Some(tx) = reply {
                        let _ = tx.send(result_str);
                    }
                }
                EngineMsg::ConnectRemote {
                    host,
                    port,
                    username,
                    auth,
                    known_fingerprint,
                    use_mosh,
                    jump_host,
                } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let tab_id = tab.id;
                        let pane = tab.active_pane_mut();
                        if let Some(old) = pane.ssh_handle.take() {
                            old.disconnect();
                        }
                        pane.local_chars.clear();
                        pane.local_cursor = 0;
                        pane.remote_use_mosh = use_mosh;
                        pane.offline_hold = false;
                        let proto_label = if use_mosh { "Mosh UDP" } else { "SSH" };
                        let proto_id = if use_mosh { "mosh" } else { "ssh" };
                        if pane.remote_ever_connected {
                            pane.engine.feed_output(
                                format!(
                                    "\r\n\x1b[38;2;249;226;175m─── [{proto_label}] 正在重新连接 {username}@{host}:{port}... ───\x1b[0m\r\n"
                                )
                                .as_bytes(),
                            );
                        } else {
                            pane.engine.feed_output(
                                format!(
                                    "\r\n\x1b[38;2;137;180;250m[{proto_label}] Connecting to {username}@{host}:{port}...\x1b[0m\r\n"
                                )
                                .as_bytes(),
                            );
                        }
                        push_host_event(format!(
                            "{{\"type\":\"conn_state\",\"tabId\":{tab_id},\"state\":\"connecting\",\"protocol\":\"{proto_id}\"}}"
                        ));
                        let cfg = SshConfig {
                            host,
                            port,
                            username,
                            auth,
                            cols: pane.last_cols as u32,
                            rows: pane.last_rows as u32,
                            known_fingerprint,
                            jump_host,
                        };
                        let (tx, nrx) = unbounded();
                        pane.ssh_handle = Some(if use_mosh {
                            spawn_mosh_session(rt.handle(), cfg, tx)
                        } else {
                            spawn_ssh_session(rt.handle(), cfg, tx)
                        });
                        pane.net_rx = Some(nrx);
                        needs_redraw = true;
                    }
                }
                EngineMsg::ApproveHostKey(trusted) => {
                    if let Ok(mut guard) = pending_challenge().lock() {
                        *guard = None;
                    }
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            h.approve_host_key(trusted);
                        }
                    }
                }
                EngineMsg::RespondAuthPrompt(responses) => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            h.respond_auth_prompt(responses);
                        }
                    }
                }
                EngineMsg::StartLocalForward {
                    local_port,
                    remote_host,
                    remote_port,
                    reply,
                } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let pane = tab.active_pane_mut();
                        if let Some(h) = &pane.ssh_handle {
                            if h.start_local_forward(local_port, remote_host, remote_port, reply.clone())
                                .is_err()
                            {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("请先连接 SSH 或 Mosh 主机".to_string()));
                        }
                    }
                }
                EngineMsg::StartSocks5Proxy { local_port, reply } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let pane = tab.active_pane_mut();
                        if let Some(h) = &pane.ssh_handle {
                            if h.start_socks5_proxy(local_port, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("请先连接 SSH 或 Mosh 主机".to_string()));
                        }
                    }
                }
                EngineMsg::StartRemoteForward {
                    remote_port,
                    local_host,
                    local_port,
                    reply,
                } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let pane = tab.active_pane_mut();
                        if let Some(h) = &pane.ssh_handle {
                            if h.start_remote_forward(
                                remote_port,
                                local_host,
                                local_port,
                                reply.clone(),
                            )
                            .is_err()
                            {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("请先连接 SSH 主机".to_string()));
                        }
                    }
                }
                EngineMsg::GetCryptoInfo(reply) => {
                    let info = tabs
                        .get(active_idx)
                        .and_then(|t| t.active_pane_ref().crypto_info.clone());
                    let _ = reply.send(info);
                }
                EngineMsg::ListLocalForwards(reply) => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.list_local_forwards(reply.clone()).is_err() {
                                let _ = reply.send(Vec::new());
                            }
                        } else {
                            let _ = reply.send(Vec::new());
                        }
                    } else {
                        let _ = reply.send(Vec::new());
                    }
                }
                EngineMsg::StopLocalForward { id, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.stop_local_forward(id, reply.clone()).is_err() {
                                let _ = reply.send(false);
                            }
                        } else {
                            let _ = reply.send(false);
                        }
                    } else {
                        let _ = reply.send(false);
                    }
                }
                EngineMsg::SendPaste { text, broadcast_all } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let do_broadcast = (broadcast_all || tab.broadcast) && tab.panes.len() > 1;
                        if do_broadcast {
                            for pane in &mut tab.panes {
                                if pane.is_prod {
                                    continue;
                                }
                                pane.selection = None;
                                pane.engine.scroll_to_bottom();
                                // Check Bracketed Paste per pane independently!
                                let payload = encode_paste_bytes(&text, pane.engine.bracketed_paste_mode());
                                if let Some(h) = &pane.ssh_handle {
                                    let _ = h.write(payload);
                                } else {
                                    let clean = text.replace('\r', "").replace('\n', " ");
                                    for ch in clean.chars() {
                                        pane.local_chars.insert(pane.local_cursor, ch);
                                        pane.local_cursor += 1;
                                    }
                                    pane.redraw_local_line();
                                }
                            }
                            needs_redraw = true;
                        } else {
                            let pane = tab.active_pane_mut();
                            if pane.offline_hold {
                                // Never buffer or replay offline keystrokes while awaiting reconnect!
                                continue;
                            }
                            pane.selection = None;
                            pane.engine.scroll_to_bottom();
                            let payload = encode_paste_bytes(&text, pane.engine.bracketed_paste_mode());
                            if let Some(h) = &pane.ssh_handle {
                                let _ = h.write(payload);
                            } else {
                                let clean = text.replace('\r', "").replace('\n', " ");
                                for ch in clean.chars() {
                                    pane.local_chars.insert(pane.local_cursor, ch);
                                    pane.local_cursor += 1;
                                }
                                pane.redraw_local_line();
                                needs_redraw = true;
                            }
                        }
                    }
                }
                EngineMsg::SendEditorPayload {
                    tab_id,
                    pane_idx,
                    text,
                    append_enter,
                    use_bracketed,
                    reply,
                } => {
                    let tabs_len_hint = tabs.len();
                    let font_px = fonts
                        .as_ref()
                        .map(|f| f.metrics().font_size.round() as u32)
                        .unwrap_or(36);
                    let meta = FastfetchMeta {
                        theme: &active_theme,
                        font_px,
                        uptime_secs: started_at.elapsed().as_secs(),
                        tab_count: tabs_len_hint,
                        viewport_w,
                        viewport_h,
                    };
                    let mut sent = false;
                    if let Some(tab) = tabs.iter_mut().find(|t| t.id == tab_id) {
                        if let Some(pane) = tab.panes.get_mut(pane_idx) {
                            if pane.offline_hold {
                                let _ = reply.send(false);
                                continue;
                            }
                            pane.selection = None;
                            pane.engine.scroll_to_bottom();
                            if let Some(h) = &pane.ssh_handle {
                                let bracketed = use_bracketed && pane.engine.bracketed_paste_mode();
                                let mut payload = encode_paste_bytes(&text, bracketed);
                                if append_enter {
                                    payload.push(b'\r');
                                }
                                if h.write(payload).is_ok() {
                                    sent = true;
                                }
                            } else {
                                let clean = text.replace('\r', "").replace('\n', " ");
                                for ch in clean.chars() {
                                    pane.local_chars.insert(pane.local_cursor, ch);
                                    pane.local_cursor += 1;
                                }
                                pane.redraw_local_line();
                                if append_enter {
                                    let _ = pane.handle_local_input(b"\r", &meta);
                                }
                                sent = true;
                            }
                            needs_redraw = true;
                        }
                    }
                    let _ = reply.send(sent);
                }
                EngineMsg::SetPaneProd(is_prod) => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        tab.active_pane_mut().is_prod = is_prod;
                        if tab.broadcast {
                            let eligible = tab.panes.iter().filter(|p| !p.is_prod).count();
                            let skipped = tab.panes.iter().filter(|p| p.is_prod).count();
                            emit_broadcast_sync(true, eligible, skipped);
                        }
                    }
                }
                EngineMsg::SetBroadcast(on) => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        tab.broadcast = on;
                        let eligible = tab.panes.iter().filter(|p| !p.is_prod).count();
                        let skipped = tab.panes.iter().filter(|p| p.is_prod).count();
                        emit_broadcast_sync(on, eligible, skipped);
                    }
                }
                EngineMsg::AppBackground => {
                    let mut had_broadcast = false;
                    for tab in &mut tabs {
                        if tab.broadcast {
                            tab.broadcast = false;
                            had_broadcast = true;
                        }
                    }
                    if had_broadcast {
                        emit_broadcast_sync(false, 0, 0);
                    }
                }
                EngineMsg::DisconnectSsh => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let tab_id = tab.id;
                        let pane = tab.active_pane_mut();
                        if let Some(old) = pane.ssh_handle.take() {
                            old.disconnect();
                        }
                        pane.net_rx = None;
                        pane.is_prod = false;
                        pane.remote_ever_connected = false;
                        pane.offline_hold = false;
                        pane.remote_cwd.clear();
                        push_host_event("{\"type\":\"cwd\",\"path\":\"\"}".to_string());
                        let out = format!(
                            "\r\n\x1b[38;2;166;173;200m[已主动断开连接]\x1b[0m\r\n{}",
                            format_starship_prompt(pane.last_cols, pane.label_id)
                        );
                        pane.engine.feed_output(out.as_bytes());
                        push_host_event(format!(
                            "{{\"type\":\"conn_state\",\"tabId\":{tab_id},\"state\":\"local\",\"reason\":\"user\"}}"
                        ));
                        needs_redraw = true;
                    }
                }
                EngineMsg::ReturnToLocal => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let tab_id = tab.id;
                        let pane = tab.active_pane_mut();
                        if let Some(old) = pane.ssh_handle.take() {
                            old.disconnect();
                        }
                        pane.net_rx = None;
                        pane.is_prod = false;
                        pane.remote_ever_connected = false;
                        pane.offline_hold = false;
                        pane.remote_cwd.clear();
                        push_host_event("{\"type\":\"cwd\",\"path\":\"\"}".to_string());
                        pane.local_chars.clear();
                        pane.local_cursor = 0;
                        let prompt = format!(
                            "\r\n{}",
                            format_starship_prompt(pane.last_cols, pane.label_id)
                        );
                        pane.engine.feed_output(prompt.as_bytes());
                        push_host_event(format!(
                            "{{\"type\":\"conn_state\",\"tabId\":{tab_id},\"state\":\"local\",\"reason\":\"user\"}}"
                        ));
                        needs_redraw = true;
                    }
                }
                EngineMsg::GetActiveGridSize(reply) => {
                    let json = if let Some(tab) = tabs.get(active_idx) {
                        let p = tab.active_pane_ref();
                        format!("{{\"cols\":{},\"rows\":{}}}", p.last_cols, p.last_rows)
                    } else {
                        "{\"cols\":80,\"rows\":24}".to_string()
                    };
                    let _ = reply.send(json);
                }
                EngineMsg::ResumeForeground => {
                    for tab in &mut tabs {
                        for pane in &mut tab.panes {
                            if let Some(h) = &pane.ssh_handle {
                                let _ = h.resume_foreground();
                            }
                        }
                    }
                    needs_redraw = true;
                }
                EngineMsg::SetFontSize(px) => {
                    if let Some(fc) = fonts.as_mut() {
                        fc.set_font_size(px.clamp(16.0, 64.0));
                        for tab in &mut tabs {
                            tab.update_all_grids(viewport_w, usable_h, &fonts);
                            for pane in &mut tab.panes {
                                pane.refresh_after_resize();
                            }
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::SetBottomInset(inset) => {
                    if inset != bottom_inset_px {
                        bottom_inset_px = inset;
                        let next_h = viewport_h.saturating_sub(bottom_inset_px).max(160);
                        for tab in &mut tabs {
                            tab.update_all_grids(viewport_w, next_h, &fonts);
                            for pane in &mut tab.panes {
                                pane.engine.scroll_to_bottom();
                                pane.refresh_after_resize();
                            }
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::KittyShortcut(sc) => {
                    use key_handler::KittyShortcut;
                    match sc {
                        KittyShortcut::NewTab => {
                            let next_id = NEXT_TAB_ID.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                            let _ = engine_tx().send(EngineMsg::CreateTab(next_id));
                        }
                        KittyShortcut::CloseWindow => {
                            if let Some(tab) = tabs.get(active_idx) {
                                if tab.split_mode != SplitMode::None && tab.panes.len() > 1 {
                                    let _ = engine_tx().send(EngineMsg::CloseSplit);
                                } else if tabs.len() > 1 {
                                    let _ = engine_tx().send(EngineMsg::CloseTab(tab.id));
                                }
                            }
                        }
                        KittyShortcut::NextTab => {
                            if tabs.len() > 1 {
                                active_idx = (active_idx + 1) % tabs.len();
                                needs_redraw = true;
                            }
                        }
                        KittyShortcut::PrevTab => {
                            if tabs.len() > 1 {
                                active_idx = if active_idx == 0 {
                                    tabs.len() - 1
                                } else {
                                    active_idx - 1
                                };
                                needs_redraw = true;
                            }
                        }
                        KittyShortcut::NewSplit => {
                            let _ = engine_tx().send(EngineMsg::SplitPane { vertical: true });
                        }
                        KittyShortcut::CycleLayout => {
                            if let Some(tab) = tabs.get(active_idx) {
                                match tab.split_mode {
                                    SplitMode::None => {
                                        let _ = engine_tx()
                                            .send(EngineMsg::SplitPane { vertical: true });
                                    }
                                    SplitMode::Vertical => {
                                        let _ = engine_tx()
                                            .send(EngineMsg::SplitPane { vertical: false });
                                    }
                                    SplitMode::Horizontal => {
                                        let _ = engine_tx().send(EngineMsg::CloseSplit);
                                    }
                                }
                            }
                        }
                        KittyShortcut::FontIncrease => {
                            if let Some(fc) = fonts.as_ref() {
                                let next = (fc.metrics().font_size + 3.0).clamp(22.0, 64.0);
                                let _ = engine_tx().send(EngineMsg::SetFontSize(next));
                            }
                        }
                        KittyShortcut::FontDecrease => {
                            if let Some(fc) = fonts.as_ref() {
                                let next = (fc.metrics().font_size - 3.0).clamp(22.0, 64.0);
                                let _ = engine_tx().send(EngineMsg::SetFontSize(next));
                            }
                        }
                        KittyShortcut::FontReset => {
                            let _ = engine_tx().send(EngineMsg::SetFontSize(36.0));
                        }
                        KittyShortcut::ScrollUp => {
                            if let Some(tab) = tabs.get_mut(active_idx) {
                                tab.active_pane_mut().engine.scroll_display(3);
                                needs_redraw = true;
                            }
                        }
                        KittyShortcut::ScrollDown => {
                            if let Some(tab) = tabs.get_mut(active_idx) {
                                tab.active_pane_mut().engine.scroll_display(-3);
                                needs_redraw = true;
                            }
                        }
                        KittyShortcut::ScrollTop => {
                            if let Some(tab) = tabs.get_mut(active_idx) {
                                tab.active_pane_mut().engine.scroll_display(500);
                                needs_redraw = true;
                            }
                        }
                        KittyShortcut::ScrollBottom => {
                            if let Some(tab) = tabs.get_mut(active_idx) {
                                tab.active_pane_mut().engine.scroll_to_bottom();
                                needs_redraw = true;
                            }
                        }
                    }
                }
                EngineMsg::ScrollLines(delta) => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        tab.active_pane_mut().engine.scroll_display(delta);
                        needs_redraw = true;
                    }
                }
                EngineMsg::ScrollToBottom => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        tab.active_pane_mut().engine.scroll_to_bottom();
                        needs_redraw = true;
                    }
                }
                EngineMsg::SearchQuery {
                    query,
                    use_regex,
                    case_sensitive,
                    reply,
                } => {
                    let json = if let Some(tab) = tabs.get_mut(active_idx) {
                        let sum = tab
                            .active_pane_mut()
                            .engine
                            .search_scrollback(&query, use_regex, case_sensitive);
                        needs_redraw = true;
                        let err = sum.error.as_deref().unwrap_or("");
                        format!(
                            "{{\"total\":{},\"current\":{},\"error\":\"{}\"}}",
                            sum.total_matches,
                            sum.current_index,
                            json_escape(err)
                        )
                    } else {
                        "{\"total\":0,\"current\":0,\"error\":\"\"}".to_string()
                    };
                    let _ = reply.send(json);
                }
                EngineMsg::SearchStep { forward, reply } => {
                    let json = if let Some(tab) = tabs.get_mut(active_idx) {
                        let sum = tab.active_pane_mut().engine.search_step(forward);
                        needs_redraw = true;
                        format!(
                            "{{\"total\":{},\"current\":{},\"error\":\"\"}}",
                            sum.total_matches, sum.current_index
                        )
                    } else {
                        "{\"total\":0,\"current\":0,\"error\":\"\"}".to_string()
                    };
                    let _ = reply.send(json);
                }
                EngineMsg::SearchClose => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        tab.active_pane_mut().engine.close_search();
                        needs_redraw = true;
                    }
                }
                EngineMsg::GetPaneSearchState(reply) => {
                    let json = if let Some(tab) = tabs.get(active_idx) {
                        let (active, query, use_regex, case_sensitive, sum) =
                            tab.active_pane_ref().engine.search_state_info();
                        let err = sum.error.as_deref().unwrap_or("");
                        format!(
                            "{{\"active\":{active},\"query\":\"{}\",\"useRegex\":{use_regex},\"caseSensitive\":{case_sensitive},\"total\":{},\"current\":{},\"error\":\"{}\"}}",
                            json_escape(&query),
                            sum.total_matches,
                            sum.current_index,
                            json_escape(err)
                        )
                    } else {
                        "{\"active\":false,\"query\":\"\",\"useRegex\":false,\"caseSensitive\":false,\"total\":0,\"current\":0,\"error\":\"\"}".to_string()
                    };
                    let _ = reply.send(json);
                }
                EngineMsg::GetRecentLines { max_lines, reply } => {
                    let text = if let Some(tab) = tabs.get(active_idx) {
                        tab.active_pane_ref()
                            .engine
                            .recent_logical_lines(max_lines)
                            .join("\n")
                    } else {
                        String::new()
                    };
                    let _ = reply.send(text);
                }
                EngineMsg::GetCommandBlocks { max_blocks, reply } => {
                    let json = if let Some(tab) = tabs.get(active_idx) {
                        let lines = tab.active_pane_ref().engine.recent_logical_lines(360);
                        let blocks = extract_command_blocks(&lines, max_blocks);
                        let mut arr = String::new();
                        for (i, b) in blocks.iter().enumerate() {
                            if i > 0 {
                                arr.push(',');
                            }
                            arr.push_str(&format!(
                                "{{\"command\":\"{}\",\"output\":\"{}\",\"lineCount\":{}}}",
                                json_escape(&b.command),
                                json_escape(&b.output),
                                b.line_count
                            ));
                        }
                        format!("{{\"ok\":true,\"blocks\":[{arr}]}}")
                    } else {
                        "{\"ok\":true,\"blocks\":[]}".to_string()
                    };
                    let _ = reply.send(json);
                }
                EngineMsg::SearchFilterLines {
                    query,
                    use_regex,
                    case_sensitive,
                    reply,
                } => {
                    let json = if let Some(tab) = tabs.get(active_idx) {
                        match tab.active_pane_ref().engine.search_matching_lines(
                            &query,
                            use_regex,
                            case_sensitive,
                            120,
                        ) {
                            Ok(lines) => {
                                let mut arr = String::new();
                                for (i, l) in lines.iter().enumerate() {
                                    if i > 0 {
                                        arr.push(',');
                                    }
                                    arr.push('"');
                                    arr.push_str(&json_escape(l));
                                    arr.push('"');
                                }
                                format!("{{\"ok\":true,\"lines\":[{arr}]}}")
                            }
                            Err(e) => {
                                format!("{{\"ok\":false,\"lines\":[],\"error\":\"{}\"}}", json_escape(&e))
                            }
                        }
                    } else {
                        "{\"ok\":true,\"lines\":[]}".to_string()
                    };
                    let _ = reply.send(json);
                }
                EngineMsg::ScrollLinesAt { x_px, y_px, delta } => {
                    // Scroll whichever pane is under the finger WITHOUT stealing input focus.
                    // When Neovim/TUI enables mouse mode, emit SGR Mouse Wheel events so code
                    // buffers and file explorers scroll natively under your finger!
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let (hit, rect) = tab.hit_test_pane(x_px, y_px, viewport_w, usable_h);
                        let idx = hit.min(tab.panes.len().saturating_sub(1));
                        if let Some(p) = tab.panes.get_mut(idx) {
                            if let Some(h) = &p.ssh_handle {
                                if p.engine.mouse_mode() {
                                    let (col, row) = p.pixel_to_cell(
                                        x_px - rect.x as f32,
                                        y_px - rect.y as f32,
                                        &fonts,
                                    );
                                    let cx = col + 1;
                                    let cy = row + 1;
                                    // delta > 0 = finger dragged down = scroll UP (button 64)
                                    // delta < 0 = finger dragged up   = scroll DOWN (button 65)
                                    let btn = if delta > 0 { 64 } else { 65 };
                                    let steps = delta.unsigned_abs().min(6) as usize;
                                    let mut seq = Vec::with_capacity(steps * 14);
                                    for _ in 0..steps {
                                        seq.extend_from_slice(
                                            format!("\x1b[<{btn};{cx};{cy}M").as_bytes(),
                                        );
                                    }
                                    if !seq.is_empty() {
                                        let _ = h.write(seq);
                                    }
                                    continue;
                                } else if p.engine.alt_screen() {
                                    // Alternate screen without mouse (e.g. less / man): arrow keys
                                    let arrow = if delta > 0 { b"\x1b[A" } else { b"\x1b[B" };
                                    let steps = delta.unsigned_abs().min(6) as usize;
                                    let mut seq = Vec::with_capacity(steps * 3);
                                    for _ in 0..steps {
                                        seq.extend_from_slice(arrow);
                                    }
                                    if !seq.is_empty() {
                                        let _ = h.write(seq);
                                    }
                                    continue;
                                }
                            }
                            p.engine.scroll_display(delta);
                            needs_redraw = true;
                        }
                    }
                }
                EngineMsg::MouseTap {
                    x_px,
                    y_px,
                    double_click,
                    reply,
                } => {
                    let mut handled = false;
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let (hit, rect) = tab.hit_test_pane(x_px, y_px, viewport_w, usable_h);
                        let idx = hit.min(tab.panes.len().saturating_sub(1));
                        if let Some(p) = tab.panes.get_mut(idx) {
                            if p.engine.mouse_mode() {
                                if let Some(h) = &p.ssh_handle {
                                    tab.active_pane = idx;
                                    let (col, row) = p.pixel_to_cell(
                                        x_px - rect.x as f32,
                                        y_px - rect.y as f32,
                                        &fonts,
                                    );
                                    let cx = col + 1;
                                    let cy = row + 1;
                                    let click = format!("\x1b[<0;{cx};{cy}M\x1b[<0;{cx};{cy}m");
                                    let mut payload = click.as_bytes().to_vec();
                                    if double_click {
                                        payload.extend_from_slice(click.as_bytes());
                                    }
                                    let _ = h.write(payload);
                                    handled = true;
                                    needs_redraw = true;
                                }
                            }
                        }
                    }
                    let _ = reply.send(handled);
                }
                EngineMsg::SetTheme(name) => {
                    active_theme = name;
                    custom_conf = None;
                    for tab in &mut tabs {
                        for pane in &mut tab.panes {
                            pane.engine.set_theme(&active_theme);
                        }
                    }
                    needs_redraw = true;
                }
                EngineMsg::ApplyKittyConf(conf) => {
                    custom_conf = Some(conf.clone());
                    for tab in &mut tabs {
                        for pane in &mut tab.panes {
                            pane.engine.apply_kitty_conf(&conf);
                        }
                    }
                    needs_redraw = true;
                }
                EngineMsg::DemoKittyImage => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let apc = build_demo_kitty_apc();
                        tab.active_pane_mut().engine.feed_output(apc.as_bytes());
                        needs_redraw = true;
                    }
                }
                EngineMsg::CreateTab(new_id) => {
                    // Reuse lowest free 1-based visual number (#1, #2, ...) for welcome banner!
                    let mut label_id = 1u32;
                    while tabs.iter().any(|t| t.panes.first().map(|p| p.label_id) == Some(label_id)) {
                        label_id += 1;
                    }
                    let mut tab = TabSession::new(new_id, 54, 24, &active_theme, &custom_conf);
                    if let Some(p0) = tab.panes.first_mut() {
                        p0.label_id = label_id;
                    }
                    tab.safe_top = safe_top_px;
                    tab.safe_left = safe_left_px;
                    tab.safe_right = safe_right_px;
                    tab.update_all_grids(viewport_w, usable_h, &fonts);
                    seed_welcome_banner(&mut tab.panes[0]);
                    tabs.push(tab);
                    active_idx = tabs.len() - 1;
                    sync_active_pane(0);
                    needs_redraw = true;
                }
                EngineMsg::SwitchTab(tab_id) => {
                    if let Some(pos) = tabs.iter().position(|t| t.id == tab_id) {
                        // Safety: turn off broadcast when switching workspaces/tabs
                        if let Some(prev) = tabs.get_mut(active_idx) {
                            if prev.broadcast {
                                prev.broadcast = false;
                                emit_broadcast_sync(false, 0, 0);
                            }
                        }
                        active_idx = pos;
                        sync_active_pane(tabs[active_idx].active_pane);
                        let cwd = tabs[active_idx].active_pane_ref().remote_cwd.clone();
                        push_host_event(format!(
                            "{{\"type\":\"cwd\",\"path\":\"{}\"}}",
                            json_escape(&cwd)
                        ));
                        needs_redraw = true;
                    }
                }
                EngineMsg::CloseTab(tab_id) => {
                    if tabs.len() > 1 {
                        if let Some(pos) = tabs.iter().position(|t| t.id == tab_id) {
                            let mut removed = tabs.remove(pos);
                            for pane in &mut removed.panes {
                                if let Some(h) = pane.ssh_handle.take() {
                                    h.disconnect();
                                }
                            }
                            if active_idx >= tabs.len() {
                                active_idx = tabs.len() - 1;
                            }
                            needs_redraw = true;
                        }
                    }
                }
                EngineMsg::SplitPane { vertical } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let next_mode = if vertical {
                            SplitMode::Vertical
                        } else {
                            SplitMode::Horizontal
                        };
                        if tab.split_mode != next_mode {
                            tab.split_ratio = 0.5;
                        }
                        tab.split_mode = next_mode;
                        if tab.panes.len() < 2 {
                            let new_pane = PaneState::new(
                                tab.id * 10 + 2,
                                40,
                                16,
                                &active_theme,
                                &custom_conf,
                            );
                            tab.panes.push(new_pane);
                        }
                        tab.active_pane = 1;
                        sync_active_pane(1);
                        tab.update_all_grids(viewport_w, usable_h, &fonts);
                        tab.panes[0].refresh_after_resize();
                        if !tab.panes[1].banner_seeded {
                            seed_welcome_banner(&mut tab.panes[1]);
                        } else {
                            tab.panes[1].refresh_after_resize();
                        }
                        emit_split_sync(tab.split_mode, tab.split_ratio);
                        needs_redraw = true;
                    }
                }
                EngineMsg::SetSplitRatio(ratio) => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if tab.split_mode != SplitMode::None && tab.panes.len() > 1 {
                            // GPU-only scissor/viewport slide during live drag (120 FPS, zero Term::resize reflow).
                            // Full grid resize & prompt redraw runs once on finger release via RefreshSplitPanes.
                            tab.split_ratio = ratio.clamp(0.2, 0.8);
                            needs_redraw = true;
                        }
                    }
                }
                EngineMsg::RefreshSplitPanes => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        tab.update_all_grids(viewport_w, usable_h, &fonts);
                        for pane in &mut tab.panes {
                            pane.refresh_after_resize();
                        }
                        emit_split_sync(tab.split_mode, tab.split_ratio);
                        needs_redraw = true;
                    }
                }
                EngineMsg::CloseSplit => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if tab.panes.len() > 1 {
                            let remove_idx = if tab.active_pane == 0 { 1 } else { 0 };
                            let mut removed = tab.panes.remove(remove_idx);
                            if let Some(h) = removed.ssh_handle.take() {
                                h.disconnect();
                            }
                        }
                        tab.split_mode = SplitMode::None;
                        tab.split_ratio = 0.5;
                        tab.active_pane = 0;
                        sync_active_pane(0);
                        tab.update_all_grids(viewport_w, usable_h, &fonts);
                        for pane in &mut tab.panes {
                            pane.refresh_after_resize();
                        }
                        emit_split_sync(SplitMode::None, 0.5);
                        needs_redraw = true;
                    }
                }
                EngineMsg::FocusPaneAt { x_px, y_px, reply } => {
                    let mut switched = false;
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let (hit, _) = tab.hit_test_pane(x_px, y_px, viewport_w, usable_h);
                        if hit != tab.active_pane && hit < tab.panes.len() {
                            tab.active_pane = hit;
                            sync_active_pane(hit);
                            let cwd = tab.panes[hit].remote_cwd.clone();
                            push_host_event(format!(
                                "{{\"type\":\"cwd\",\"path\":\"{}\"}}",
                                json_escape(&cwd)
                            ));
                            switched = true;
                            needs_redraw = true;
                        }
                    }
                    let _ = reply.send(switched);
                }
                EngineMsg::StartSelection { x_px, y_px, reply } => {
                    let mut started = false;
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let (hit, rect) = tab.hit_test_pane(x_px, y_px, viewport_w, usable_h);
                        if hit < tab.panes.len() {
                            let pane = &mut tab.panes[hit];
                            if let Some((raw_c, raw_r)) = pane.pixel_to_cell_checked(
                                x_px - rect.x as f32,
                                y_px - rect.y as f32,
                                &fonts,
                            ) {
                                if let Some((c, r)) = pane.find_text_cell_near(raw_c, raw_r) {
                                    tab.active_pane = hit;
                                    pane.selection = Some(SelectionRange {
                                        start_col: c,
                                        start_row: r,
                                        end_col: c,
                                        end_row: r,
                                    });
                                    started = true;
                                    needs_redraw = true;
                                }
                            }
                        }
                    }
                    let _ = reply.send(started);
                }
                EngineMsg::UpdateSelection { x_px, y_px } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let rects = tab.pane_rects(viewport_w, usable_h);
                        let p_idx = tab.active_pane.min(tab.panes.len().saturating_sub(1));
                        let rect = rects[p_idx];
                        let pane = &mut tab.panes[p_idx];
                        let (c, r) = pane.pixel_to_cell(
                            x_px - rect.x as f32,
                            y_px - rect.y as f32,
                            &fonts,
                        );
                        if let Some(sel) = pane.selection.as_mut() {
                            sel.end_col = c;
                            sel.end_row = r;
                            needs_redraw = true;
                        }
                    }
                }
                EngineMsg::FinishSelection(reply_tx) => {
                    let mut text = String::new();
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let pane = tab.active_pane_mut();
                        text = pane.extract_selected_text();
                        pane.selection = None;
                        needs_redraw = true;
                    }
                    let _ = reply_tx.send(text);
                }
                EngineMsg::ClearSelection => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        for pane in &mut tab.panes {
                            pane.selection = None;
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::DetectUrlAt { x_px, y_px, reply } => {
                    let mut found = String::new();
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let (hit, rect) = tab.hit_test_pane(x_px, y_px, viewport_w, usable_h);
                        if hit < tab.panes.len() {
                            let pane = &mut tab.panes[hit];
                            let (c, r) = pane.pixel_to_cell(
                                x_px - rect.x as f32,
                                y_px - rect.y as f32,
                                &fonts,
                            );
                            found = pane.detect_url_at_cell(c, r);
                        }
                    }
                    let _ = reply.send(found);
                }
                EngineMsg::DetectTargetAt { x_px, y_px, reply } => {
                    let mut found = String::new();
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let (hit, rect) = tab.hit_test_pane(x_px, y_px, viewport_w, usable_h);
                        if hit < tab.panes.len() {
                            let pane = &mut tab.panes[hit];
                            let (c, r) = pane.pixel_to_cell(
                                x_px - rect.x as f32,
                                y_px - rect.y as f32,
                                &fonts,
                            );
                            found = pane.detect_target_at_cell(c, r);
                        }
                    }
                    let _ = reply.send(found);
                }
                EngineMsg::GetActiveCwd(reply) => {
                    let cwd = tabs
                        .get(active_idx)
                        .map(|t| t.active_pane_ref().remote_cwd.clone())
                        .unwrap_or_default();
                    let _ = reply.send(cwd);
                }
                EngineMsg::CopyVisibleText(reply_tx) => {
                    let mut text = String::new();
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let snap = tab.active_pane_mut().engine.take_snapshot();
                        let mut lines: Vec<Vec<char>> =
                            vec![vec![' '; snap.size.cols]; snap.size.rows];
                        for cell in &snap.cells {
                            if cell.row < snap.size.rows
                                && cell.col < snap.size.cols
                                && !cell.wide_spacer
                            {
                                lines[cell.row][cell.col] = cell.ch;
                            }
                        }
                        for row in lines {
                            let s: String = row.into_iter().collect();
                            let trimmed = s.trim_end();
                            if !trimmed.is_empty() {
                                text.push_str(trimmed);
                                text.push('\n');
                            }
                        }
                    }
                    let _ = reply_tx.send(text.trim_end().to_string());
                }
                EngineMsg::SftpListDir { path, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_list_dir(path, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpReadText { path, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_read_text(path, 256 * 1024, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpDownload {
                    remote_path,
                    local_path,
                    reply,
                } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_download(remote_path, local_path, reply.clone())
                                .is_err()
                            {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpUploadText {
                    remote_path,
                    content,
                    expected_mtime,
                    expected_hash,
                    force_overwrite,
                    reply,
                } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_save_text_safe(
                                remote_path,
                                content,
                                expected_mtime,
                                expected_hash,
                                force_overwrite,
                                reply.clone(),
                            )
                            .is_err()
                            {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpMkdir { path, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_mkdir(path, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpCreateFile { path, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_create_file(path, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpRename { old_path, new_path, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_rename(old_path, new_path, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpDelete { path, is_dir, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_delete(path, is_dir, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpUploadFile { local_path, remote_path, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_upload_file(local_path, remote_path, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SftpStartTransfer {
                    direction,
                    local_path,
                    remote_path,
                    resume_offset,
                    progress,
                    reply,
                } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.sftp_start_stream_transfer(
                                direction,
                                local_path,
                                remote_path,
                                resume_offset,
                                progress,
                            )
                            .is_err()
                            {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            } else {
                                let _ = reply.send(Ok(()));
                            }
                        } else {
                            let _ = reply.send(Err("请先连接 SSH 或 Mosh 主机".to_string()));
                        }
                    } else {
                        let _ = reply.send(Err("无活跃标签".to_string()));
                    }
                }
                EngineMsg::ExecRemote { command, reply } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.active_pane_ref().ssh_handle {
                            if h.exec_command(command, reply.clone()).is_err() {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
                EngineMsg::SwapSplitPanes(reply) => {
                    let mut swapped = false;
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if tab.panes.len() >= 2 && tab.split_mode != SplitMode::None {
                            tab.panes.swap(0, 1);
                            tab.active_pane = if tab.active_pane == 0 { 1 } else { 0 };
                            sync_active_pane(tab.active_pane);
                            tab.update_all_grids(viewport_w, usable_h, &fonts);
                            for pane in &mut tab.panes {
                                pane.refresh_after_resize();
                            }
                            needs_redraw = true;
                            swapped = true;
                        }
                    }
                    let _ = reply.send(swapped);
                }
                EngineMsg::SetSafePadding {
                    top_px,
                    left_px,
                    right_px,
                } => {
                    safe_top_px = top_px.min(240);
                    safe_left_px = left_px.min(240);
                    safe_right_px = right_px.min(240);
                    for tab in &mut tabs {
                        tab.safe_top = safe_top_px;
                        tab.safe_left = safe_left_px;
                        tab.safe_right = safe_right_px;
                        tab.update_all_grids(viewport_w, usable_h, &fonts);
                        for pane in &mut tab.panes {
                            pane.refresh_after_resize();
                        }
                    }
                    needs_redraw = true;
                }
                EngineMsg::RunFontBenchmark => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let pane = tab.active_pane_mut();
                        let sheet = build_font_alignment_benchmark(pane.last_cols);
                        pane.engine.scroll_to_bottom();
                        pane.engine.feed_output(sheet.as_bytes());
                        needs_redraw = true;
                    }
                }
                EngineMsg::GetPerfStats(reply) => {
                    let (cols, rows) = tabs
                        .get(active_idx)
                        .map(|t| {
                            let p = t.active_pane_ref();
                            (p.last_cols, p.last_rows)
                        })
                        .unwrap_or((80, 24));
                    let (font_px, cell_w, cell_h) = fonts
                        .as_ref()
                        .map(|f| {
                            let m = f.metrics();
                            (m.font_size, m.cell_width, m.cell_height)
                        })
                        .unwrap_or((36.0, 21.0, 44.0));
                    let total_panes: usize = tabs.iter().map(|t| t.panes.len()).sum();
                    let avg_ms = if frame_count > 0 {
                        (total_frame_us as f64) / (frame_count as f64) / 1000.0
                    } else {
                        0.0
                    };
                    let last_ms = (last_frame_us as f64) / 1000.0;
                    let max_ms = (max_frame_us as f64) / 1000.0;
                    let json = format!(
                        "{{\"engineVersion\":\"{ENGINE_VERSION}\",\"frameCount\":{frame_count},\"lastFrameMs\":{last_ms:.2},\"avgFrameMs\":{avg_ms:.2},\"maxFrameMs\":{max_ms:.2},\"viewportW\":{viewport_w},\"viewportH\":{viewport_h},\"cols\":{cols},\"rows\":{rows},\"cellW\":{cell_w:.1},\"cellH\":{cell_h:.1},\"fontPx\":{font_px:.1},\"tabCount\":{},\"paneCount\":{total_panes},\"uptimeSecs\":{}}}",
                        tabs.len(),
                        started_at.elapsed().as_secs()
                    );
                    let _ = reply.send(json);
                }
            }
        }

        // Drain async SSH/Mosh output across ALL tabs & panes with burst coalescing
        for (t_idx, tab) in tabs.iter_mut().enumerate() {
            let tab_id = tab.id;
            for pane in &mut tab.panes {
                let mut session_closed = false;
                let mut close_reason_text: Option<String> = None;
                let mut coalesced: Vec<u8> = Vec::new();
                if let Some(nrx) = &pane.net_rx {
                    while let Ok(ev) = nrx.try_recv() {
                        if t_idx == active_idx {
                            needs_redraw = true;
                        }
                        match ev {
                            TransportEvent::Output(data) => {
                                coalesced.extend_from_slice(&data);
                                if coalesced.len() >= 256 * 1024 {
                                    break;
                                }
                            }
                            other => {
                                if !coalesced.is_empty() {
                                    pane.engine.feed_output(&coalesced);
                                    coalesced.clear();
                                }
                                match other {
                                    TransportEvent::HostKeyChallenge(ch) => {
                                        let msg = format!(
                                            "\x1b[38;2;249;226;175m[TOFU] Verify host key ({}) {}\x1b[0m\r\n",
                                            ch.key_type, ch.fingerprint
                                        );
                                        pane.engine.feed_output(msg.as_bytes());
                                        if let Ok(mut guard) = pending_challenge().lock() {
                                            *guard = Some(ch);
                                        }
                                    }
                                    TransportEvent::MoshUdpBlocked { host, udp_port } => {
                                        push_host_event(format!(
                                            "{{\"type\":\"mosh_udp_blocked\",\"tabId\":{},\"host\":\"{}\",\"udpPort\":{udp_port}}}",
                                            tab.id,
                                            json_escape(&host)
                                        ));
                                    }
                                    TransportEvent::CryptoNegotiated(ci) => {
                                        push_host_event(format!(
                                            "{{\"type\":\"crypto_negotiated\",\"tabId\":{tab_id},\"protocol\":\"{}\",\"hostKeyAlg\":\"{}\",\"kex\":\"{}\",\"cipher\":\"{}\",\"postQuantum\":{},\"jumpHops\":{},\"fingerprint\":\"{}\"}}",
                                            json_escape(&ci.protocol),
                                            json_escape(&ci.host_key_alg),
                                            json_escape(&ci.kex_suite),
                                            json_escape(&ci.cipher_suite),
                                            ci.post_quantum,
                                            ci.jump_hops,
                                            json_escape(&ci.fingerprint)
                                        ));
                                        pane.crypto_info = Some(ci);
                                    }
                                    TransportEvent::AuthPrompt(ap) => {
                                        let mut prompts_json = String::new();
                                        for (i, (text, echo)) in ap.prompts.iter().enumerate() {
                                            if i > 0 {
                                                prompts_json.push(',');
                                            }
                                            prompts_json.push_str(&format!(
                                                "{{\"text\":\"{}\",\"echo\":{}}}",
                                                json_escape(text),
                                                echo
                                            ));
                                        }
                                        push_host_event(format!(
                                            "{{\"type\":\"auth_prompt\",\"host\":\"{}\",\"title\":\"{}\",\"body\":\"{}\",\"prompts\":[{prompts_json}]}}",
                                            json_escape(&ap.host),
                                            json_escape(&ap.name),
                                            json_escape(&ap.instructions)
                                        ));
                                    }
                                    TransportEvent::Connected => {
                                        let was_reconn = pane.remote_ever_connected;
                                        let proto_id = if pane.remote_use_mosh { "mosh" } else { "ssh" };
                                        if was_reconn {
                                            // Preserve previous terminal output on reconnect + give honest shell notice!
                                            let divider = if pane.remote_use_mosh {
                                                "\r\n\x1b[38;2;148;226;213m─── [Mosh 已恢复连接 · 远端会话状态保持中] ───\x1b[0m\r\n"
                                            } else {
                                                "\r\n\x1b[38;2;166;227;161m─── [SSH 已重新连接 · 已进入新的 Shell（非 tmux 进程未恢复）] ───\x1b[0m\r\n"
                                            };
                                            pane.engine.feed_output(divider.as_bytes());
                                        } else {
                                            pane.engine.feed_output(b"\x1b[2J\x1b[H");
                                        }
                                        pane.remote_ever_connected = true;
                                        pane.offline_hold = false;
                                        push_host_event(format!(
                                            "{{\"type\":\"conn_state\",\"tabId\":{tab_id},\"state\":\"connected\",\"protocol\":\"{proto_id}\",\"reconnected\":{was_reconn}}}"
                                        ));
                                    }
                                    TransportEvent::Notice(note) => {
                                        let msg = format!("\r\n\x1b[38;2;148;226;213m{note}\x1b[0m\r\n");
                                        pane.engine.feed_output(msg.as_bytes());
                                    }
                                    TransportEvent::Closed(reason) => {
                                        let msg = match &reason {
                                            Some(e) => format!(
                                                "\r\n\x1b[38;2;243;139;168m─── [连接已断开: {e}] ───\x1b[0m\r\n"
                                            ),
                                            None => "\r\n\x1b[38;2;166;173;200m─── [远端会话已关闭] ───\x1b[0m\r\n"
                                                .to_string(),
                                        };
                                        pane.engine.feed_output(msg.as_bytes());
                                        close_reason_text = reason;
                                        session_closed = true;
                                        break;
                                    }
                                    TransportEvent::Output(_) => {}
                                }
                            }
                        }
                    }
                }
                if !coalesced.is_empty() {
                    pane.engine.feed_output(&coalesced);
                }
                if session_closed {
                    let reason_code = classify_disconnect_reason(close_reason_text.as_deref());
                    let detail = close_reason_text.unwrap_or_default();
                    let proto_id = if pane.remote_use_mosh { "mosh" } else { "ssh" };
                    pane.ssh_handle = None;
                    pane.net_rx = None;
                    pane.crypto_info = None;
                    pane.local_chars.clear();
                    pane.local_cursor = 0;

                    if pane.remote_ever_connected {
                        // Preserve exact screen content & prevent offline keystroke replay while ConnectionBanner offers reconnect!
                        pane.offline_hold = true;
                        push_host_event(format!(
                            "{{\"type\":\"conn_state\",\"tabId\":{tab_id},\"state\":\"disconnected\",\"reason\":\"{reason_code}\",\"detail\":\"{}\",\"protocol\":\"{proto_id}\"}}",
                            json_escape(&detail)
                        ));
                    } else {
                        // Handshake failed before connecting: keep local shell accessible and surface exact failure reason
                        pane.is_prod = false;
                        pane.offline_hold = false;
                        let prompt = format!(
                            "\r\n{}",
                            format_starship_prompt(pane.last_cols, pane.label_id)
                        );
                        pane.engine.feed_output(prompt.as_bytes());
                        push_host_event(format!(
                            "{{\"type\":\"conn_state\",\"tabId\":{tab_id},\"state\":\"failed\",\"reason\":\"{reason_code}\",\"detail\":\"{}\",\"protocol\":\"{proto_id}\"}}",
                            json_escape(&detail)
                        ));
                    }
                    if t_idx == active_idx {
                        needs_redraw = true;
                    }
                }
            }
        }

        // Drain Kitty OSC 7 (CWD), OSC 52 (clipboard), OSC 99 (notify), and OSC 7770 (remote OMK) across panes
        let mut pending_remote_omk: Vec<String> = Vec::new();
        for (t_idx, tab) in tabs.iter_mut().enumerate() {
            let active_p = tab.active_pane;
            for (p_idx, pane) in tab.panes.iter_mut().enumerate() {
                for ev in pane.engine.take_osc_events() {
                    match ev {
                        OscExtensionEvent::CwdChanged { path, .. } => {
                            if pane.remote_cwd != path {
                                pane.remote_cwd = path.clone();
                                if t_idx == active_idx && p_idx == active_p {
                                    push_host_event(format!(
                                        "{{\"type\":\"cwd\",\"path\":\"{}\"}}",
                                        json_escape(&path)
                                    ));
                                }
                            }
                        }
                        OscExtensionEvent::ClipboardSet(text) => {
                            push_host_event(format!(
                                "{{\"type\":\"clipboard\",\"text\":\"{}\"}}",
                                json_escape(&text)
                            ));
                        }
                        OscExtensionEvent::Notify { title, body } => {
                            let kind = ai::classify_osc99_alert(&title, &body);
                            let msg = if title.is_empty() {
                                body.clone()
                            } else if body.is_empty() {
                                title.clone()
                            } else {
                                format!("{title}: {body}")
                            };
                            let tab_id = tab.id;
                            push_host_event(format!(
                                "{{\"type\":\"notify\",\"kind\":\"{kind}\",\"title\":\"{}\",\"body\":\"{}\",\"msg\":\"{}\",\"tabId\":{tab_id}}}",
                                json_escape(&title),
                                json_escape(&body),
                                json_escape(&msg)
                            ));
                        }
                        OscExtensionEvent::RemoteOmk(src) => {
                            pending_remote_omk.push(src);
                        }
                    }
                }
            }
        }
        for src in pending_remote_omk {
            if let Ok(prog) = compile_omk(&src) {
                let usable_h = viewport_h.saturating_sub(bottom_inset_px).max(160);
                execute_omk_ops(
                    &prog.ops,
                    &mut tabs,
                    &mut active_idx,
                    &mut active_theme,
                    &mut custom_conf,
                    &mut fonts,
                    viewport_w,
                    usable_h,
                    viewport_h,
                    started_at.elapsed().as_secs(),
                );
                needs_redraw = true;
            }
        }

        // Sync active pane's unread new-output counter to UI only when it changes
        let cur_unread = tabs
            .get(active_idx)
            .map(|t| t.active_pane_ref().engine.unread_output_lines())
            .unwrap_or(0);
        if cur_unread != last_emitted_unread {
            last_emitted_unread = cur_unread;
            push_host_event(format!("{{\"type\":\"unread\",\"lines\":{cur_unread}}}"));
        }

        let active_dirty = tabs
            .get(active_idx)
            .map(|t| t.panes.iter().any(|p| p.engine.is_dirty()))
            .unwrap_or(false);

        if (needs_redraw || active_dirty) && egl_ctx.is_some() {
            if let (Some(ctx), Some(fc), Some(tab)) =
                (&egl_ctx, fonts.as_mut(), tabs.get_mut(active_idx))
            {
                let usable_h = viewport_h.saturating_sub(bottom_inset_px).max(160);
                let rects = tab.pane_rects(viewport_w, usable_h);
                let is_split = tab.panes.len() > 1 && tab.split_mode != SplitMode::None;

                // Clear full surface (theme bg below keyboard inset / safe margins, subtle divider in split gap)
                if is_split || bottom_inset_px > 0 || safe_top_px > 0 || safe_left_px > 0 || safe_right_px > 0 {
                    let bg = if is_split {
                        [0.192, 0.196, 0.267, 1.0]
                    } else {
                        [0.118, 0.118, 0.180, 1.0]
                    };
                    unsafe {
                        ctx.gl().disable(glow::SCISSOR_TEST);
                        ctx.gl()
                            .viewport(0, 0, viewport_w as i32, viewport_h as i32);
                        ctx.gl().clear_color(bg[0], bg[1], bg[2], bg[3]);
                        ctx.gl().clear(glow::COLOR_BUFFER_BIT);
                    }
                }

                let frame_start = std::time::Instant::now();
                let focused_idx = tab.active_pane;
                for (idx, (pane, rect)) in tab.panes.iter_mut().zip(rects.iter()).enumerate() {
                    let mut snap = pane.engine.take_snapshot();
                    snap.selection = pane.selection;
                    unsafe {
                        shared_renderer.render_grid_in_rect(
                            ctx.gl(),
                            rect.x,
                            rect.y,
                            rect.w,
                            rect.h,
                            viewport_h,
                            &snap,
                            fc,
                            is_split && idx == focused_idx,
                        );
                    }
                }
                ctx.swap_buffers();
                let elapsed_us = frame_start.elapsed().as_micros() as u64;
                frame_count = frame_count.saturating_add(1);
                last_frame_us = elapsed_us;
                total_frame_us = total_frame_us.saturating_add(elapsed_us);
                if elapsed_us > max_frame_us {
                    max_frame_us = elapsed_us;
                }
            }
            needs_redraw = false;
        }
    }
}

/// Zero-overhead stackless VM executing compiled flat OMK-IR bytecode instructions.
#[allow(clippy::too_many_arguments)]
fn execute_omk_ops(
    ops: &[OmkOp],
    tabs: &mut Vec<TabSession>,
    active_idx: &mut usize,
    active_theme: &mut String,
    custom_conf: &mut Option<String>,
    fonts: &mut Option<FontCollection>,
    viewport_w: u32,
    usable_h: u32,
    viewport_h: u32,
    uptime_secs: u64,
) {
    for op in ops {
        match op {
            OmkOp::SetTheme(name) => {
                *active_theme = name.clone();
                *custom_conf = None;
                for tab in tabs.iter_mut() {
                    for pane in &mut tab.panes {
                        pane.engine.set_theme(active_theme);
                    }
                }
            }
            OmkOp::SetFont(px) => {
                if let Some(fc) = fonts.as_mut() {
                    fc.set_font_size(px.clamp(22.0, 64.0));
                    for tab in tabs.iter_mut() {
                        tab.update_all_grids(viewport_w, usable_h, fonts);
                        for pane in &mut tab.panes {
                            pane.refresh_after_resize();
                        }
                    }
                }
            }
            OmkOp::FontDelta(delta) => {
                if let Some(fc) = fonts.as_mut() {
                    let next = (fc.metrics().font_size + delta).clamp(22.0, 64.0);
                    fc.set_font_size(next);
                    for tab in tabs.iter_mut() {
                        tab.update_all_grids(viewport_w, usable_h, fonts);
                        for pane in &mut tab.panes {
                            pane.refresh_after_resize();
                        }
                    }
                }
            }
            OmkOp::Split { vertical, ratio } => {
                if let Some(tab) = tabs.get_mut(*active_idx) {
                    tab.split_mode = if *vertical {
                        SplitMode::Vertical
                    } else {
                        SplitMode::Horizontal
                    };
                    if let Some(r) = ratio {
                        tab.split_ratio = r.clamp(0.2, 0.8);
                    }
                    if tab.panes.len() < 2 {
                        let new_pane =
                            PaneState::new(tab.id * 10 + 2, 40, 16, active_theme, custom_conf);
                        tab.panes.push(new_pane);
                    }
                    tab.update_all_grids(viewport_w, usable_h, fonts);
                    tab.panes[0].refresh_after_resize();
                    if !tab.panes[1].banner_seeded {
                        seed_welcome_banner(&mut tab.panes[1]);
                    } else {
                        tab.panes[1].refresh_after_resize();
                    }
                    emit_split_sync(tab.split_mode, tab.split_ratio);
                }
            }
            OmkOp::CloseSplit => {
                if let Some(tab) = tabs.get_mut(*active_idx) {
                    if tab.panes.len() > 1 {
                        let remove_idx = if tab.active_pane == 0 { 1 } else { 0 };
                        let mut removed = tab.panes.remove(remove_idx);
                        if let Some(h) = removed.ssh_handle.take() {
                            h.disconnect();
                        }
                    }
                    tab.split_mode = SplitMode::None;
                    tab.split_ratio = 0.5;
                    tab.active_pane = 0;
                    tab.update_all_grids(viewport_w, usable_h, fonts);
                    for pane in &mut tab.panes {
                        pane.refresh_after_resize();
                    }
                    emit_split_sync(SplitMode::None, 0.5);
                }
            }
            OmkOp::NewTab => {
                let new_id = NEXT_TAB_ID.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                let mut tab = TabSession::new(new_id, 54, 24, active_theme, custom_conf);
                tab.update_all_grids(viewport_w, usable_h, fonts);
                seed_welcome_banner(&mut tab.panes[0]);
                tabs.push(tab);
                *active_idx = tabs.len() - 1;
                emit_split_sync(SplitMode::None, 0.5);
            }
            OmkOp::NextTab => {
                if tabs.len() > 1 {
                    *active_idx = (*active_idx + 1) % tabs.len();
                    if let Some(t) = tabs.get(*active_idx) {
                        emit_split_sync(t.split_mode, t.split_ratio);
                    }
                }
            }
            OmkOp::PrevTab => {
                if tabs.len() > 1 {
                    *active_idx = if *active_idx == 0 {
                        tabs.len() - 1
                    } else {
                        *active_idx - 1
                    };
                    if let Some(t) = tabs.get(*active_idx) {
                        emit_split_sync(t.split_mode, t.split_ratio);
                    }
                }
            }
            OmkOp::FocusPane(idx) => {
                if let Some(tab) = tabs.get_mut(*active_idx) {
                    if *idx < tab.panes.len() {
                        tab.active_pane = *idx;
                    }
                }
            }
            OmkOp::SendPane { pane, text } => {
                let tabs_len = tabs.len();
                let font_px = fonts
                    .as_ref()
                    .map(|f| f.metrics().font_size.round() as u32)
                    .unwrap_or(36);
                let meta = FastfetchMeta {
                    theme: active_theme.as_str(),
                    font_px,
                    uptime_secs,
                    tab_count: tabs_len,
                    viewport_w,
                    viewport_h,
                };
                if let Some(tab) = tabs.get_mut(*active_idx) {
                    let target_idx = pane.unwrap_or(tab.active_pane).min(tab.panes.len().saturating_sub(1));
                    if let Some(p) = tab.panes.get_mut(target_idx) {
                        if let Some(h) = &p.ssh_handle {
                            let mut cmd_bytes = text.as_bytes().to_vec();
                            cmd_bytes.push(b'\r');
                            let _ = h.write(cmd_bytes);
                        } else {
                            let _ = p.handle_local_input(text.as_bytes(), &meta);
                            let _ = p.handle_local_input(b"\r", &meta);
                        }
                    }
                }
            }
            OmkOp::Broadcast(on) => {
                if let Some(tab) = tabs.get_mut(*active_idx) {
                    tab.broadcast = *on;
                }
            }
            OmkOp::AddMarker(pat) => {
                if let Some(tab) = tabs.get_mut(*active_idx) {
                    for p in &mut tab.panes {
                        p.engine.add_marker(pat.clone());
                    }
                }
            }
            OmkOp::ClearMarkers => {
                if let Some(tab) = tabs.get_mut(*active_idx) {
                    for p in &mut tab.panes {
                        p.engine.clear_markers();
                    }
                }
            }
            OmkOp::Notify(msg) => {
                push_host_event(format!(
                    "{{\"type\":\"notify\",\"msg\":\"{}\"}}",
                    json_escape(msg)
                ));
            }
            OmkOp::CopyClipboard(text) => {
                push_host_event(format!(
                    "{{\"type\":\"clipboard\",\"text\":\"{}\"}}",
                    json_escape(text)
                ));
            }
            OmkOp::ClearScreen => {
                if let Some(tab) = tabs.get_mut(*active_idx) {
                    let p = tab.active_pane_mut();
                    p.show_banner = false;
                    p.local_transcript.clear();
                    p.engine.scroll_to_bottom();
                    let out = format!(
                        "\x1b[2J\x1b[3J\x1b[H{}",
                        format_starship_prompt(p.last_cols, p.label_id)
                    );
                    p.engine.feed_output(out.as_bytes());
                }
            }
        }
    }
}

fn on_surface_created(xc: XComponentRaw, win: WindowRaw) -> napi_ohos::Result<()> {
    let size = xc.size(win)?;
    let _ = engine_tx().send(EngineMsg::SurfaceCreated {
        window_ptr: win.0 as usize,
        width: size.width as u32,
        height: size.height as u32,
    });
    Ok(())
}

fn on_surface_changed(xc: XComponentRaw, win: WindowRaw) -> napi_ohos::Result<()> {
    let size = xc.size(win)?;
    let _ = engine_tx().send(EngineMsg::SurfaceChanged {
        width: size.width as u32,
        height: size.height as u32,
    });
    Ok(())
}

fn on_surface_destroyed(_xc: XComponentRaw, _win: WindowRaw) -> napi_ohos::Result<()> {
    let _ = engine_tx().send(EngineMsg::SurfaceDestroyed);
    Ok(())
}

#[allow(deprecated)]
#[module_exports]
pub fn init_xcomponent(exports: napi_ohos::JsObject, env: Env) -> napi_ohos::Result<()> {
    use napi_ohos::NapiRaw;
    let obj = unsafe { Object::from_raw(env.raw(), exports.raw()) };
    if let Ok(xc) = XComponent::init(env, obj) {
        let _ = xc.set_frame_rate(60, 120, 120);
        xc.on_surface_created(on_surface_created);
        xc.on_surface_changed(on_surface_changed);
        xc.on_surface_destroyed(on_surface_destroyed);
        let _ = xc.on_key_event(|_xc: XComponentRaw, _win: WindowRaw, ev: KeyEventData| {
            if let Some(outcome) = key_handler::translate_key_event(&ev) {
                match outcome {
                    key_handler::KeyOutcome::Bytes(bytes) => {
                        let _ = engine_tx().send(EngineMsg::SendInput(bytes));
                    }
                    key_handler::KeyOutcome::Shortcut(sc) => {
                        let _ = engine_tx().send(EngineMsg::KittyShortcut(sc));
                    }
                }
            }
            Ok(())
        });
        xc.register_callback()?;
    }
    Ok(())
}

#[napi]
pub fn engine_version() -> String {
    ENGINE_VERSION.to_string()
}

#[napi]
pub fn vt_smoke_test(input: String) -> String {
    let mut engine = SessionEngine::new(80, 24);
    engine.feed_output(input.as_bytes());
    let snap = engine.take_snapshot();
    format!(
        "grid={}x{},cursor=({},{}),cells={}",
        snap.size.cols,
        snap.size.rows,
        snap.cursor_col,
        snap.cursor_row,
        snap.cells.len()
    )
}

#[napi]
pub fn send_input(text: String) {
    let _ = engine_tx().send(EngineMsg::SendInput(text.into_bytes()));
}

#[napi]
pub fn send_raw_bytes(bytes: Vec<u32>) {
    let raw: Vec<u8> = bytes.into_iter().map(|b| (b & 0xFF) as u8).collect();
    let _ = engine_tx().send(EngineMsg::SendInput(raw));
}

#[napi]
pub fn connect_ssh(
    host: String,
    port: u32,
    username: String,
    password: String,
    known_fingerprint: Option<String>,
) {
    let _ = engine_tx().send(EngineMsg::ConnectRemote {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::Password(password),
        known_fingerprint: known_fingerprint.filter(|s| !s.is_empty()),
        use_mosh: false,
        jump_host: None,
    });
}

#[napi]
pub fn connect_ssh_with_key(
    host: String,
    port: u32,
    username: String,
    private_key_pem: String,
    known_fingerprint: Option<String>,
) {
    let _ = engine_tx().send(EngineMsg::ConnectRemote {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::PrivateKeyPem {
            pem: private_key_pem,
            passphrase: None,
        },
        known_fingerprint: known_fingerprint.filter(|s| !s.is_empty()),
        use_mosh: false,
        jump_host: None,
    });
}

/// Connect via an SSH bastion / JumpHost (`ProxyJump -J`) to an internal target server.
#[napi]
#[allow(clippy::too_many_arguments)]
pub fn connect_ssh_via_jump(
    host: String,
    port: u32,
    username: String,
    secret: String,
    use_key: bool,
    known_fingerprint: Option<String>,
    jump_host: String,
    jump_port: u32,
    jump_username: String,
    jump_secret: String,
    jump_use_key: bool,
    jump_known_fingerprint: Option<String>,
) {
    let target_auth = if use_key {
        AuthMethod::PrivateKeyPem {
            pem: secret,
            passphrase: None,
        }
    } else {
        AuthMethod::Password(secret)
    };
    let jump_auth = if jump_use_key {
        AuthMethod::PrivateKeyPem {
            pem: jump_secret,
            passphrase: None,
        }
    } else {
        AuthMethod::Password(jump_secret)
    };
    let jump_cfg = Box::new(SshConfig {
        host: jump_host,
        port: jump_port as u16,
        username: jump_username,
        auth: jump_auth,
        cols: 80,
        rows: 24,
        known_fingerprint: jump_known_fingerprint.filter(|s| !s.is_empty()),
        jump_host: None,
    });
    let _ = engine_tx().send(EngineMsg::ConnectRemote {
        host,
        port: port as u16,
        username,
        auth: target_auth,
        known_fingerprint: known_fingerprint.filter(|s| !s.is_empty()),
        use_mosh: false,
        jump_host: Some(jump_cfg),
    });
}

/// Connect through an ordered multi-hop `ProxyJump` chain (`[Hop1, Hop2, ..., Target]`, up to 6 entries).
/// Each entry is delimited by ASCII Unit Separator `\x1f`:
/// `host\x1fport\x1fusername\x1fuse_key(1/0)\x1fknown_fingerprint\x1fsecret`
#[napi]
pub fn connect_ssh_with_jumps(hops: Vec<String>) -> bool {
    if hops.is_empty() || hops.len() > 6 {
        return false;
    }
    let mut nested: Option<Box<SshConfig>> = None;
    for (idx, raw) in hops.iter().enumerate() {
        let parts: Vec<&str> = raw.splitn(6, '\x1f').collect();
        if parts.len() < 6 {
            return false;
        }
        let host = parts[0].to_string();
        let port = parts[1].parse::<u16>().unwrap_or(22);
        let username = parts[2].to_string();
        let use_key = parts[3] == "1" || parts[3].eq_ignore_ascii_case("true");
        let known_fp = if parts[4].is_empty() {
            None
        } else {
            Some(parts[4].to_string())
        };
        let secret = parts[5].to_string();
        let auth = if use_key {
            AuthMethod::PrivateKeyPem {
                pem: secret,
                passphrase: None,
            }
        } else {
            AuthMethod::Password(secret)
        };
        if idx + 1 == hops.len() {
            let _ = engine_tx().send(EngineMsg::ConnectRemote {
                host,
                port,
                username,
                auth,
                known_fingerprint: known_fp,
                use_mosh: false,
                jump_host: nested,
            });
            return true;
        }
        nested = Some(Box::new(SshConfig {
            host,
            port,
            username,
            auth,
            cols: 80,
            rows: 24,
            known_fingerprint: known_fp,
            jump_host: nested,
        }));
    }
    false
}

/// Connect via Mosh weak-network roaming engine (SSH bootstrap -> UDP/SSP AES-128-OCB3).
#[napi]
pub fn connect_mosh(
    host: String,
    port: u32,
    username: String,
    password: String,
    known_fingerprint: Option<String>,
) {
    let _ = engine_tx().send(EngineMsg::ConnectRemote {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::Password(password),
        known_fingerprint: known_fingerprint.filter(|s| !s.is_empty()),
        use_mosh: true,
        jump_host: None,
    });
}

/// Connect via Mosh weak-network roaming engine using a PEM private key.
#[napi]
pub fn connect_mosh_with_key(
    host: String,
    port: u32,
    username: String,
    private_key_pem: String,
    known_fingerprint: Option<String>,
) {
    let _ = engine_tx().send(EngineMsg::ConnectRemote {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::PrivateKeyPem {
            pem: private_key_pem,
            passphrase: None,
        },
        known_fingerprint: known_fingerprint.filter(|s| !s.is_empty()),
        use_mosh: true,
        jump_host: None,
    });
}

#[napi]
pub fn poll_host_key_challenge() -> String {
    if let Ok(guard) = pending_challenge().lock() {
        if let Some(ch) = guard.as_ref() {
            let changed = ch.expected_fingerprint.is_some();
            return format!(
                "{{\"host\":\"{}\",\"port\":{},\"keyType\":\"{}\",\"fingerprint\":\"{}\",\"changed\":{}}}",
                json_escape(&ch.host),
                ch.port,
                json_escape(&ch.key_type),
                json_escape(&ch.fingerprint),
                changed
            );
        }
    }
    String::new()
}

/// Drain pending Kitty OSC 52 clipboard / OSC 99 notification / split-sync host events as JSON array.
#[napi]
pub fn poll_host_events() -> String {
    let q = HOST_EVENTS.get_or_init(|| Mutex::new(Vec::new()));
    let items = if let Ok(mut guard) = q.lock() {
        std::mem::take(&mut *guard)
    } else {
        Vec::new()
    };
    if items.is_empty() {
        return String::new();
    }
    format!("[{}]", items.join(","))
}

/// Compile and execute an OMK-IR script directly from ArkTS UI or automation.
#[napi]
pub fn run_omk_script(source: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::RunOmk {
        source,
        reply: Some(tx),
    });
    rx.recv_timeout(Duration::from_secs(3))
        .unwrap_or_else(|_| "{\"ok\":false,\"error\":\"OMK execution timed out\"}".to_string())
}

#[napi]
pub fn respond_host_key(trusted: bool) {
    let _ = engine_tx().send(EngineMsg::ApproveHostKey(trusted));
}

#[napi]
pub fn start_local_forward(local_port: u32, remote_host: String, remote_port: u32) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::StartLocalForward {
        local_port: local_port as u16,
        remote_host,
        remote_port: remote_port as u16,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(6)) {
        Ok(Ok(info)) => format!(
            "{{\"ok\":true,\"id\":{},\"kind\":\"{}\",\"localPort\":{},\"remoteHost\":\"{}\",\"remotePort\":{}}}",
            info.id,
            json_escape(&info.kind),
            info.local_port,
            json_escape(&info.remote_host),
            info.remote_port
        ),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"Port forward request timed out\"}".to_string(),
    }
}

/// Start a dynamic local SOCKS5 proxy (`ssh -D localPort`) over the active SSH/Mosh side-channel.
#[napi]
pub fn start_socks5_proxy(local_port: u32) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::StartSocks5Proxy {
        local_port: local_port as u16,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(6)) {
        Ok(Ok(info)) => format!(
            "{{\"ok\":true,\"id\":{},\"kind\":\"{}\",\"localPort\":{},\"remoteHost\":\"{}\",\"remotePort\":{}}}",
            info.id,
            json_escape(&info.kind),
            info.local_port,
            json_escape(&info.remote_host),
            info.remote_port
        ),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SOCKS5 proxy request timed out\"}".to_string(),
    }
}

/// Start a reverse SSH port forward (`ssh -R remotePort:localHost:localPort`) on the active SSH session.
#[napi]
pub fn start_remote_forward(remote_port: u32, local_host: String, local_port: u32) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::StartRemoteForward {
        remote_port: remote_port as u16,
        local_host,
        local_port: local_port as u16,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(8)) {
        Ok(Ok(info)) => format!(
            "{{\"ok\":true,\"id\":{},\"kind\":\"{}\",\"localPort\":{},\"remoteHost\":\"{}\",\"remotePort\":{}}}",
            info.id,
            json_escape(&info.kind),
            info.local_port,
            json_escape(&info.remote_host),
            info.remote_port
        ),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"Reverse forward request timed out\"}".to_string(),
    }
}

/// Return negotiated transport cryptography metadata for the active pane (Sprint 5C).
#[napi]
pub fn get_connection_crypto_info() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::GetCryptoInfo(tx));
    match rx.recv_timeout(Duration::from_millis(300)).ok().flatten() {
        Some(ci) => format!(
            "{{\"ok\":true,\"protocol\":\"{}\",\"hostKeyAlg\":\"{}\",\"kex\":\"{}\",\"cipher\":\"{}\",\"postQuantum\":{},\"jumpHops\":{},\"fingerprint\":\"{}\"}}",
            json_escape(&ci.protocol),
            json_escape(&ci.host_key_alg),
            json_escape(&ci.kex_suite),
            json_escape(&ci.cipher_suite),
            ci.post_quantum,
            ci.jump_hops,
            json_escape(&ci.fingerprint)
        ),
        None => "{\"ok\":false}".to_string(),
    }
}

/// List all active SSH tunnels (`-L`, `-R`, `-D`) on the active session.
#[napi]
pub fn list_local_forwards() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::ListLocalForwards(tx));
    let items = rx.recv_timeout(Duration::from_secs(3)).unwrap_or_default();
    let mut arr = String::new();
    for (i, f) in items.iter().enumerate() {
        if i > 0 {
            arr.push(',');
        }
        arr.push_str(&format!(
            "{{\"id\":{},\"kind\":\"{}\",\"localPort\":{},\"remoteHost\":\"{}\",\"remotePort\":{}}}",
            f.id,
            json_escape(&f.kind),
            f.local_port,
            json_escape(&f.remote_host),
            f.remote_port
        ));
    }
    format!("{{\"ok\":true,\"forwards\":[{arr}]}}")
}

/// Stop an active local port forwarding tunnel by its `id`.
#[napi]
pub fn stop_local_forward(id: u32) -> bool {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::StopLocalForward { id, reply: tx });
    rx.recv_timeout(Duration::from_secs(3)).unwrap_or(false)
}

#[napi]
pub fn disconnect_ssh() {
    let _ = engine_tx().send(EngineMsg::DisconnectSsh);
}

/// Submit or cancel a `keyboard-interactive` (2FA / OTP) SSH authentication response.
#[napi]
pub fn respond_auth_prompt(responses: Option<Vec<String>>) {
    let _ = engine_tx().send(EngineMsg::RespondAuthPrompt(responses));
}

/// Exit offline-hold state after disconnect and cleanly return the active pane to local shell.
#[napi]
pub fn return_to_local() {
    let _ = engine_tx().send(EngineMsg::ReturnToLocal);
}

/// Return the active pane's real terminal grid dimensions (`{"cols":N,"rows":M}`).
#[napi]
pub fn get_active_grid_size() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::GetActiveGridSize(tx));
    rx.recv_timeout(Duration::from_millis(200))
        .unwrap_or_else(|_| "{\"cols\":80,\"rows\":24}".to_string())
}

/// Notify active SSH/Mosh transports when returning to foreground after screen-off/background.
#[napi]
pub fn on_app_foreground() {
    let _ = engine_tx().send(EngineMsg::ResumeForeground);
}

/// Notify native session layer when entering background (auto-disables Broadcast safety lock).
#[napi]
pub fn on_app_background() {
    let _ = engine_tx().send(EngineMsg::AppBackground);
}

/// Paste text into the active pane (or non-prod broadcast panes), checking per-pane Bracketed Paste Mode.
#[napi]
pub fn send_paste(text: String, broadcast_all: bool) {
    let _ = engine_tx().send(EngineMsg::SendPaste {
        text,
        broadcast_all,
    });
}

/// Return the currently focused split pane index (`0` or `1`) in the active tab (lock-free).
#[napi]
pub fn active_pane_index() -> u32 {
    ACTIVE_PANE_IDX.load(std::sync::atomic::Ordering::Relaxed)
}

/// Send multi-line command / AI Prompt editor payload to a verified `(tab_id, pane_idx)` target.
/// Returns `true` if delivered, `false` if the target tab/pane was closed or disconnected.
#[napi]
pub fn send_editor_payload(
    tab_id: u32,
    pane_idx: u32,
    text: String,
    append_enter: bool,
    use_bracketed: bool,
) -> bool {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SendEditorPayload {
        tab_id,
        pane_idx: pane_idx as usize,
        text,
        append_enter,
        use_bracketed,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(500)).unwrap_or(false)
}

/// Mark whether the active pane is connected to a Production (`prod`) host (auto-excluded from Broadcast).
#[napi]
pub fn set_pane_prod(is_prod: bool) {
    let _ = engine_tx().send(EngineMsg::SetPaneProd(is_prod));
}

/// Enable or disable Broadcast mode on the active tab (Prod panes are excluded by default).
#[napi]
pub fn set_broadcast(enabled: bool) {
    let _ = engine_tx().send(EngineMsg::SetBroadcast(enabled));
}

#[napi]
pub fn set_font_size(size_px: f64) {
    let _ = engine_tx().send(EngineMsg::SetFontSize(size_px as f32));
}

/// Reserve bottom pixels (soft keyboard + floating dock) so the active prompt and
/// scrollback stay visible and scrollable above the keyboard with zero EGL flicker.
#[napi]
pub fn set_bottom_inset(inset_px: u32) {
    let _ = engine_tx().send(EngineMsg::SetBottomInset(inset_px));
}

#[napi]
pub fn scroll_lines(delta: i32) {
    let _ = engine_tx().send(EngineMsg::ScrollLines(delta));
}

/// Snap the active pane back to live bottom and reset its unread new-output counter.
#[napi]
pub fn scroll_to_bottom() {
    let _ = engine_tx().send(EngineMsg::ScrollToBottom);
}

/// Search the active pane's full scrollback buffer (literal/regex, case-sensitive, soft-wrap aware).
#[napi]
pub fn search_scrollback(query: String, use_regex: bool, case_sensitive: bool) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SearchQuery {
        query,
        use_regex,
        case_sensitive,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(1200))
        .unwrap_or_else(|_| "{\"total\":0,\"current\":0,\"error\":\"Search timed out\"}".to_string())
}

/// Jump to the next (`forward=true`) or previous (`forward=false`) match in the active pane.
#[napi]
pub fn search_step(forward: bool) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SearchStep { forward, reply: tx });
    rx.recv_timeout(Duration::from_millis(400))
        .unwrap_or_else(|_| "{\"total\":0,\"current\":0,\"error\":\"\"}".to_string())
}

/// Close scrollback search on the active pane, restoring pre-search reading offset & preserving Markers.
#[napi]
pub fn close_search() {
    let _ = engine_tx().send(EngineMsg::SearchClose);
}

/// Read the active pane's independent search state (used when switching tabs/panes).
#[napi]
pub fn get_pane_search_state() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::GetPaneSearchState(tx));
    rx.recv_timeout(Duration::from_millis(300)).unwrap_or_else(|_| {
        "{\"active\":false,\"query\":\"\",\"useRegex\":false,\"caseSensitive\":false,\"total\":0,\"current\":0,\"error\":\"\"}".to_string()
    })
}

/// Scroll the split pane located under physical pixel `(xPx, yPx)` without changing focus.
/// Automatically sends SGR Mouse Wheel events when Neovim/TUI mouse mode is active.
#[napi]
pub fn scroll_lines_at(x_px: f64, y_px: f64, delta: i32) {
    let _ = engine_tx().send(EngineMsg::ScrollLinesAt {
        x_px: x_px as f32,
        y_px: y_px as f32,
        delta,
    });
}

/// Forward a finger tap as an Xterm SGR Left-Click when Neovim/TUI mouse mode is active.
/// Returns `true` if the remote app consumed the mouse click, `false` in normal shell mode.
#[napi]
pub fn send_mouse_tap(x_px: f64, y_px: f64, double_click: bool) -> bool {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::MouseTap {
        x_px: x_px as f32,
        y_px: y_px as f32,
        double_click,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(200)).unwrap_or(false)
}

#[napi]
pub fn set_theme(name: String) {
    let _ = engine_tx().send(EngineMsg::SetTheme(name));
}

#[napi]
pub fn apply_kitty_conf(conf: String) {
    let _ = engine_tx().send(EngineMsg::ApplyKittyConf(conf));
}

#[napi]
pub fn demo_kitty_image() {
    let _ = engine_tx().send(EngineMsg::DemoKittyImage);
}

#[napi]
pub fn create_tab() -> u32 {
    let id = NEXT_TAB_ID.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let _ = engine_tx().send(EngineMsg::CreateTab(id));
    id
}

#[napi]
pub fn switch_tab(tab_id: u32) {
    let _ = engine_tx().send(EngineMsg::SwitchTab(tab_id));
}

#[napi]
pub fn close_tab(tab_id: u32) {
    let _ = engine_tx().send(EngineMsg::CloseTab(tab_id));
}

/// Split the active tab into 2 independent panes (`vertical=true` side-by-side, `false` top/bottom).
#[napi]
pub fn split_pane(vertical: bool) {
    let _ = engine_tx().send(EngineMsg::SplitPane { vertical });
}

/// Adjust active split pane ratio (`0.2`..=`0.8`, default `0.5`).
#[napi]
pub fn set_split_ratio(ratio: f64) {
    let _ = engine_tx().send(EngineMsg::SetSplitRatio(ratio as f32));
}

/// Immediately refresh prompts & PTY dimensions across all panes in the active tab.
#[napi]
pub fn refresh_split_panes() {
    let _ = engine_tx().send(EngineMsg::RefreshSplitPanes);
}

/// Close the secondary split pane and restore single-pane fullscreen.
#[napi]
pub fn close_split() {
    let _ = engine_tx().send(EngineMsg::CloseSplit);
}

/// Focus whichever split pane contains physical pixel `(xPx, yPx)`.
/// Returns `true` if focus switched from a different pane, `false` if already focused.
#[napi]
pub fn focus_pane_at(x_px: f64, y_px: f64) -> bool {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::FocusPaneAt {
        x_px: x_px as f32,
        y_px: y_px as f32,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(200)).unwrap_or(false)
}

/// Begin free-selection text highlight at physical pixel `(xPx, yPx)`.
/// Returns `true` only if the touch landed on an actual text cell; returns `false` on empty space.
#[napi]
pub fn start_selection(x_px: f64, y_px: f64) -> bool {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::StartSelection {
        x_px: x_px as f32,
        y_px: y_px as f32,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(250)).unwrap_or(false)
}

/// Extend free-selection highlight to physical pixel `(xPx, yPx)`.
#[napi]
pub fn update_selection(x_px: f64, y_px: f64) {
    let _ = engine_tx().send(EngineMsg::UpdateSelection {
        x_px: x_px as f32,
        y_px: y_px as f32,
    });
}

/// Extract selected text and clear the GPU highlight.
#[napi]
pub fn finish_selection() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::FinishSelection(tx));
    rx.recv_timeout(Duration::from_millis(500))
        .unwrap_or_default()
}

/// Cancel active selection highlight.
#[napi]
pub fn clear_selection() {
    let _ = engine_tx().send(EngineMsg::ClearSelection);
}

/// Detect an `http://` or `https://` URL at physical pixel `(xPx, yPx)`.
#[napi]
pub fn detect_url_at(x_px: f64, y_px: f64) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::DetectUrlAt {
        x_px: x_px as f32,
        y_px: y_px as f32,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(300))
        .unwrap_or_default()
}

/// Detect either a URL or a file path / compiler error (`path:line:col`) at physical pixel `(xPx, yPx)`.
#[napi]
pub fn detect_target_at(x_px: f64, y_px: f64) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::DetectTargetAt {
        x_px: x_px as f32,
        y_px: y_px as f32,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(300))
        .unwrap_or_default()
}

/// Return the active pane's remote working directory reported via `OSC 7` (empty if unknown).
#[napi]
pub fn get_active_cwd() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::GetActiveCwd(tx));
    rx.recv_timeout(Duration::from_millis(200))
        .unwrap_or_default()
}

#[napi]
pub fn copy_visible_text() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::CopyVisibleText(tx));
    rx.recv_timeout(Duration::from_millis(500))
        .unwrap_or_default()
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if c.is_control() => {}
            c => out.push(c),
        }
    }
    out
}

#[napi]
pub fn sftp_list_dir(path: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpListDir { path, reply: tx });
    match rx.recv_timeout(Duration::from_secs(12)) {
        Ok(Ok(listing)) => {
            let mut items = String::new();
            for (i, e) in listing.entries.iter().enumerate() {
                if i > 0 {
                    items.push(',');
                }
                items.push_str(&format!(
                    "{{\"name\":\"{}\",\"isDir\":{},\"size\":{}}}",
                    json_escape(&e.name),
                    e.is_dir,
                    e.size
                ));
            }
            format!(
                "{{\"ok\":true,\"path\":\"{}\",\"entries\":[{items}]}}",
                json_escape(&listing.path)
            )
        }
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP request timed out\"}".to_string(),
    }
}

#[napi]
pub fn sftp_read_file(path: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpReadText { path, reply: tx });
    match rx.recv_timeout(Duration::from_secs(15)) {
        Ok(Ok(file)) => format!(
            "{{\"ok\":true,\"content\":\"{}\",\"size\":{},\"mtime\":{},\"hash\":\"{}\",\"readOnly\":{}}}",
            json_escape(&file.content),
            file.size,
            file.mtime,
            json_escape(&file.content_hash),
            file.read_only
        ),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP read timed out\"}".to_string(),
    }
}

#[napi]
pub fn sftp_download_file(remote_path: String, local_path: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpDownload {
        remote_path,
        local_path,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(30)) {
        Ok(Ok(bytes)) => format!("{{\"ok\":true,\"bytes\":{bytes}}}"),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP download timed out\"}".to_string(),
    }
}

/// Conflict-checked, atomic-write SFTP save (checks `expectedMtime` + FNV-1a `expectedHash`).
#[napi]
pub fn sftp_save_file_safe(
    remote_path: String,
    content: String,
    expected_mtime: Option<f64>,
    expected_hash: Option<String>,
    force_overwrite: bool,
) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpUploadText {
        remote_path,
        content,
        expected_mtime: expected_mtime.filter(|&v| v > 0.0).map(|v| v as u64),
        expected_hash: expected_hash.filter(|s| !s.is_empty()),
        force_overwrite,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(20)) {
        Ok(Ok(out)) => format!(
            "{{\"ok\":true,\"saved\":{},\"conflict\":{},\"atomic\":{},\"bytes\":{},\"newMtime\":{},\"newHash\":\"{}\",\"remoteMtime\":{},\"remoteContent\":\"{}\",\"warning\":\"{}\"}}",
            out.saved,
            out.conflict,
            out.atomic,
            out.bytes,
            out.new_mtime,
            json_escape(&out.new_hash),
            out.remote_mtime,
            json_escape(&out.remote_content),
            json_escape(&out.warning)
        ),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP save timed out\"}".to_string(),
    }
}

#[napi]
pub fn sftp_upload_text(remote_path: String, content: String) -> String {
    sftp_save_file_safe(remote_path, content, None, None, true)
}

#[napi]
pub fn sftp_mkdir(path: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpMkdir { path, reply: tx });
    match rx.recv_timeout(Duration::from_secs(12)) {
        Ok(Ok(())) => "{\"ok\":true}".to_string(),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP mkdir timed out\"}".to_string(),
    }
}

#[napi]
pub fn sftp_create_file(path: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpCreateFile { path, reply: tx });
    match rx.recv_timeout(Duration::from_secs(12)) {
        Ok(Ok(())) => "{\"ok\":true}".to_string(),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP create file timed out\"}".to_string(),
    }
}

#[napi]
pub fn sftp_rename(old_path: String, new_path: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpRename {
        old_path,
        new_path,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(12)) {
        Ok(Ok(())) => "{\"ok\":true}".to_string(),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP rename timed out\"}".to_string(),
    }
}

#[napi]
pub fn sftp_delete(path: String, is_dir: bool) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpDelete {
        path,
        is_dir,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(12)) {
        Ok(Ok(())) => "{\"ok\":true}".to_string(),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP delete timed out\"}".to_string(),
    }
}

#[napi]
pub fn sftp_upload_file(local_path: String, remote_path: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpUploadFile {
        local_path,
        remote_path,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(45)) {
        Ok(Ok(bytes)) => format!("{{\"ok\":true,\"bytes\":{bytes}}}"),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP upload timed out\"}".to_string(),
    }
}

fn transfer_registry() -> &'static Mutex<Vec<Arc<TransferProgress>>> {
    static REG: OnceLock<Mutex<Vec<Arc<TransferProgress>>>> = OnceLock::new();
    REG.get_or_init(|| Mutex::new(Vec::new()))
}

static NEXT_TRANSFER_ID: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(1);

/// Start an asynchronous 64 KB chunked SFTP upload/download with live progress & resume offset (UX-4).
#[napi]
pub fn sftp_start_transfer(
    direction: String,
    local_path: String,
    remote_path: String,
    resume_offset: Option<f64>,
) -> String {
    let id = NEXT_TRANSFER_ID.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let offset = resume_offset.unwrap_or(0.0).max(0.0) as u64;
    let progress = TransferProgress::new(
        id,
        direction.clone(),
        local_path.clone(),
        remote_path.clone(),
    );
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpStartTransfer {
        direction,
        local_path,
        remote_path,
        resume_offset: offset,
        progress: progress.clone(),
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(5)) {
        Ok(Ok(())) => {
            if let Ok(mut reg) = transfer_registry().lock() {
                reg.insert(0, progress);
                if reg.len() > 30 {
                    reg.truncate(30);
                }
            }
            format!("{{\"ok\":true,\"id\":{id}}}")
        }
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"启动传输超时\"}".to_string(),
    }
}

/// Poll live progress (bytes, total, speed, status) of all active and recent SFTP transfers (UX-4).
#[napi]
pub fn sftp_poll_transfers() -> String {
    use std::sync::atomic::Ordering;
    let mut arr = String::new();
    if let Ok(reg) = transfer_registry().lock() {
        for (i, t) in reg.iter().enumerate() {
            if i > 0 {
                arr.push(',');
            }
            let done = t.bytes_done.load(Ordering::Relaxed);
            let total = t.total_bytes.load(Ordering::Relaxed);
            let elapsed = t.started_at.elapsed().as_secs_f64().max(0.1);
            let speed_bps = (done as f64 / elapsed) as u64;
            let status = t
                .status
                .lock()
                .map(|g| g.clone())
                .unwrap_or_else(|_| "running".to_string());
            let err = t.error.lock().map(|g| g.clone()).unwrap_or_default();
            arr.push_str(&format!(
                "{{\"id\":{},\"direction\":\"{}\",\"localPath\":\"{}\",\"remotePath\":\"{}\",\"bytesDone\":{},\"totalBytes\":{},\"speedBps\":{},\"status\":\"{}\",\"error\":\"{}\"}}",
                t.id,
                json_escape(&t.direction),
                json_escape(&t.local_path),
                json_escape(&t.remote_path),
                done,
                total,
                speed_bps,
                json_escape(&status),
                json_escape(&err)
            ));
        }
    }
    format!("{{\"ok\":true,\"items\":[{arr}]}}")
}

/// Pause / cancel an active chunked SFTP transfer immediately (UX-4).
#[napi]
pub fn sftp_cancel_transfer(id: u32) -> bool {
    if let Ok(reg) = transfer_registry().lock() {
        if let Some(found) = reg.iter().find(|t| t.id == id) {
            found
                .cancelled
                .store(true, std::sync::atomic::Ordering::Relaxed);
            found.set_status("cancelled", Some("已暂停/取消"));
            return true;
        }
    }
    false
}

/// Extract structured command blocks from recent terminal scrollback for Warp-style block reading (UX-4).
#[napi]
pub fn get_command_blocks(max_blocks: Option<u32>) -> String {
    let cap = max_blocks.unwrap_or(30).clamp(1, 60) as usize;
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::GetCommandBlocks {
        max_blocks: cap,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(800))
        .unwrap_or_else(|_| "{\"ok\":true,\"blocks\":[]}".to_string())
}

fn exec_remote_sync(command: String, timeout_secs: u64) -> Result<ExecOutput, String> {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::ExecRemote { command, reply: tx });
    match rx.recv_timeout(Duration::from_secs(timeout_secs)) {
        Ok(res) => res,
        Err(_) => Err("Remote command timed out".to_string()),
    }
}

/// Inspect remote `tmux` availability, version, sessions, and windows over SSH exec side-channel.
#[napi]
pub fn tmux_inspect() -> String {
    match exec_remote_sync(tmux::build_inspect_command().to_string(), 10) {
        Ok(out) => {
            let snap = tmux::parse_inspect_output(&out.stdout);
            let mut sessions_json = String::new();
            for (si, s) in snap.sessions.iter().enumerate() {
                if si > 0 {
                    sessions_json.push(',');
                }
                let mut wins_json = String::new();
                for (wi, w) in s.windows.iter().enumerate() {
                    if wi > 0 {
                        wins_json.push(',');
                    }
                    wins_json.push_str(&format!(
                        "{{\"index\":{},\"name\":\"{}\",\"active\":{},\"panes\":{},\"command\":\"{}\"}}",
                        w.index,
                        json_escape(&w.name),
                        w.active,
                        w.panes,
                        json_escape(&w.command)
                    ));
                }
                sessions_json.push_str(&format!(
                    "{{\"name\":\"{}\",\"windowsCount\":{},\"attached\":{},\"created\":{},\"activity\":{},\"windows\":[{wins_json}]}}",
                    json_escape(&s.name),
                    s.windows_count,
                    s.attached,
                    s.created,
                    s.activity
                ));
            }
            format!(
                "{{\"ok\":true,\"available\":{},\"version\":\"{}\",\"serverRunning\":{},\"sessions\":[{sessions_json}]}}",
                snap.available,
                json_escape(&snap.version),
                snap.server_running
            )
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// Create a new detached remote `tmux` session.
#[napi]
pub fn tmux_create_session(name: String) -> String {
    let cmd = match tmux::build_create_session_command(&name) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    match exec_remote_sync(cmd, 8) {
        Ok(out) if out.exit_code == 0 => {
            let clean = name.trim();
            format!("{{\"ok\":true,\"name\":\"{}\"}}", json_escape(clean))
        }
        Ok(out) => {
            let detail = if out.stderr.trim().is_empty() {
                format!("tmux exited with code {}", out.exit_code)
            } else {
                out.stderr.trim().to_string()
            };
            format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&detail))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// Rename an existing remote `tmux` session.
#[napi]
pub fn tmux_rename_session(old_name: String, new_name: String) -> String {
    let cmd = match tmux::build_rename_session_command(&old_name, &new_name) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    match exec_remote_sync(cmd, 8) {
        Ok(out) if out.exit_code == 0 => "{\"ok\":true}".to_string(),
        Ok(out) => {
            let detail = if out.stderr.trim().is_empty() {
                format!("rename failed (code {})", out.exit_code)
            } else {
                out.stderr.trim().to_string()
            };
            format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&detail))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// Terminate a remote `tmux` session.
#[napi]
pub fn tmux_kill_session(name: String) -> String {
    let cmd = match tmux::build_kill_session_command(&name) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    match exec_remote_sync(cmd, 8) {
        Ok(out) if out.exit_code == 0 => "{\"ok\":true}".to_string(),
        Ok(out) => {
            let detail = if out.stderr.trim().is_empty() {
                format!("kill failed (code {})", out.exit_code)
            } else {
                out.stderr.trim().to_string()
            };
            format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&detail))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// Select a specific window inside a remote `tmux` session via side-channel.
#[napi]
pub fn tmux_select_window(session_name: String, window_index: u32) -> String {
    let cmd = match tmux::build_select_window_command(&session_name, window_index) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    match exec_remote_sync(cmd, 8) {
        Ok(out) if out.exit_code == 0 => "{\"ok\":true}".to_string(),
        Ok(out) => {
            let detail = if out.stderr.trim().is_empty() {
                format!("select-window failed (code {})", out.exit_code)
            } else {
                out.stderr.trim().to_string()
            };
            format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&detail))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// Detach clients from a remote `tmux` session (leaves background processes running).
#[napi]
pub fn tmux_detach_session(name: String) -> String {
    let cmd = match tmux::build_detach_session_command(&name) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    match exec_remote_sync(cmd, 8) {
        Ok(out) if out.exit_code == 0 => "{\"ok\":true}".to_string(),
        Ok(out) => {
            let detail = if out.stderr.trim().is_empty() {
                format!("detach failed (code {})", out.exit_code)
            } else {
                out.stderr.trim().to_string()
            };
            format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&detail))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

fn active_pane_dims() -> (u32, u32) {
    let raw = get_active_grid_size();
    let parse_u32 = |key: &str, fallback: u32| -> u32 {
        raw.find(key)
            .and_then(|i| {
                let tail = &raw[i + key.len()..];
                let digits: String = tail.chars().take_while(|c| c.is_ascii_digit()).collect();
                digits.parse::<u32>().ok()
            })
            .unwrap_or(fallback)
    };
    (parse_u32("\"cols\":", 80), parse_u32("\"rows\":", 24))
}

fn try_switch_attached_phone_client(session_name: &str) -> bool {
    let (cols, rows) = active_pane_dims();
    if let Ok(sw_cmd) = tmux::build_side_channel_switch_command(session_name, cols, rows) {
        if let Ok(out) = exec_remote_sync(sw_cmd, 5) {
            return out.stdout.contains("__OMK_TMUX_SWITCHED__");
        }
    }
    false
}

/// Attach (or switch if already inside `$TMUX`) to a remote `tmux` session.
/// Applies desktop-window-size protection (`aggressive-resize on` + `window-size largest/latest`)
/// over the side-channel, prefers side-channel `switch-client` when the phone is already attached
/// (so we NEVER type shell commands into Codex/Claude/Neovim!), and NEVER uses `-d`.
#[napi]
pub fn tmux_attach_session(
    name: String,
    read_only: bool,
    protect_desktop_size: bool,
    window_index: Option<i32>,
) -> String {
    let win_idx = window_index.filter(|&v| v >= 0).map(|v| v as u32);
    let prep = match tmux::build_prepare_attach_command(&name, read_only, protect_desktop_size, win_idx) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    if !prep.is_empty() {
        let _ = exec_remote_sync(prep, 6);
    }
    if try_switch_attached_phone_client(&name) {
        return format!(
            "{{\"ok\":true,\"readOnly\":{},\"protected\":{},\"switched\":true}}",
            read_only, protect_desktop_size
        );
    }
    let pty_cmd = match tmux::build_pty_attach_command(&name, read_only) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    let _ = engine_tx().send(EngineMsg::SendInput(pty_cmd.as_bytes().to_vec()));
    format!(
        "{{\"ok\":true,\"readOnly\":{},\"protected\":{}}}",
        read_only, protect_desktop_size
    )
}

/// Inspect remote `tmux` panes for running AI CLI Agents (Claude Code / Codex / Gemini / OpenCode / Aider).
#[napi]
pub fn ai_inspect_sessions() -> String {
    match exec_remote_sync(ai::build_ai_inspect_command().to_string(), 10) {
        Ok(out) => {
            let snap = ai::parse_ai_inspect_output(&out.stdout);
            let mut items = String::new();
            for (i, s) in snap.sessions.iter().enumerate() {
                if i > 0 {
                    items.push(',');
                }
                items.push_str(&format!(
                    "{{\"target\":\"{}\",\"sessionName\":\"{}\",\"windowIndex\":{},\"windowName\":\"{}\",\"paneIndex\":{},\"toolId\":\"{}\",\"toolLabel\":\"{}\",\"status\":\"{}\",\"confidence\":\"{}\",\"cwd\":\"{}\",\"command\":\"{}\",\"tailPreview\":\"{}\",\"activity\":{}}}",
                    json_escape(&s.target),
                    json_escape(&s.session_name),
                    s.window_index,
                    json_escape(&s.window_name),
                    s.pane_index,
                    json_escape(&s.tool_id),
                    json_escape(&s.tool_label),
                    s.status.as_str(),
                    s.confidence,
                    json_escape(&s.cwd),
                    json_escape(&s.command),
                    json_escape(&s.tail_preview),
                    s.activity
                ));
            }
            format!(
                "{{\"ok\":true,\"tmuxAvailable\":{},\"serverNow\":{},\"sessions\":[{items}]}}",
                snap.tmux_available, snap.server_now
            )
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// One-tap enter a specific AI CLI `tmux` pane (`session:window.pane`) with desktop size protection.
#[napi]
pub fn ai_enter_session(
    session_name: String,
    window_index: u32,
    pane_index: u32,
    read_only: bool,
    protect_desktop_size: bool,
) -> String {
    let prep = match ai::build_prepare_ai_pane_command(
        &session_name,
        window_index,
        pane_index,
        read_only,
        protect_desktop_size,
    ) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    if !prep.is_empty() {
        let _ = exec_remote_sync(prep, 6);
    }
    if try_switch_attached_phone_client(&session_name) {
        return format!("{{\"ok\":true,\"readOnly\":{read_only},\"switched\":true}}");
    }
    let pty_cmd = match tmux::build_pty_attach_command(&session_name, read_only) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    let _ = engine_tx().send(EngineMsg::SendInput(pty_cmd.as_bytes().to_vec()));
    format!("{{\"ok\":true,\"readOnly\":{read_only}}}")
}

/// Launch a fresh remote `tmux` session running an AI CLI (`claude`/`codex`/`gemini`/`opencode`/`aider`)
/// and attach cleanly without disturbing desktop tmux clients.
#[napi]
pub fn ai_launch_session(
    session_name: String,
    tool_cmd: String,
    cwd: Option<String>,
    protect_desktop_size: bool,
) -> String {
    let create_cmd = match ai::build_launch_ai_session_command(
        &session_name,
        &tool_cmd,
        cwd.as_deref(),
    ) {
        Ok(c) => c,
        Err(e) => return format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    };
    match exec_remote_sync(create_cmd, 8) {
        Ok(out) if out.exit_code == 0 => {
            tmux_attach_session(session_name, false, protect_desktop_size, None)
        }
        Ok(out) => {
            let detail = if out.stderr.trim().is_empty() {
                format!("launch failed (code {})", out.exit_code)
            } else {
                out.stderr.trim().to_string()
            };
            format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&detail))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// Inspect remote `git status` + file-level numstat + summary `git diff` in `cwd`.
#[napi]
pub fn git_inspect_diff(cwd: Option<String>) -> String {
    let dir = cwd.filter(|s| !s.trim().is_empty()).or_else(|| {
        let cur = get_active_cwd();
        if cur.is_empty() { None } else { Some(cur) }
    });
    let cmd = ai::build_git_diff_command(dir.as_deref());
    match exec_remote_sync(cmd, 10) {
        Ok(out) => {
            let snap = ai::parse_git_diff_output(&out.stdout);
            let mut status_json = String::new();
            for (i, line) in snap.status_lines.iter().enumerate() {
                if i > 0 {
                    status_json.push(',');
                }
                status_json.push('"');
                status_json.push_str(&json_escape(line));
                status_json.push('"');
            }
            let mut files_json = String::new();
            for (i, f) in snap.files.iter().enumerate() {
                if i > 0 {
                    files_json.push(',');
                }
                files_json.push_str(&format!(
                    "{{\"path\":\"{}\",\"code\":\"{}\",\"section\":\"{}\",\"added\":{},\"deleted\":{},\"binary\":{}}}",
                    json_escape(&f.path),
                    json_escape(&f.code),
                    json_escape(&f.section),
                    f.added,
                    f.deleted,
                    f.binary
                ));
            }
            format!(
                "{{\"ok\":true,\"isRepo\":{},\"root\":\"{}\",\"branch\":\"{}\",\"statusLines\":[{status_json}],\"files\":[{files_json}],\"totalAdded\":{},\"totalDeleted\":{},\"statSummary\":\"{}\",\"diffText\":\"{}\",\"truncated\":{}}}",
                snap.is_repo,
                json_escape(&snap.root),
                json_escape(&snap.branch),
                snap.total_added,
                snap.total_deleted,
                json_escape(&snap.stat_summary),
                json_escape(&snap.diff_text),
                snap.truncated
            )
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// Fetch full unified diff (or untracked content preview) of a single file on demand (UX-3).
#[napi]
pub fn git_inspect_file_diff(
    cwd: Option<String>,
    file_path: String,
    staged: bool,
    untracked: bool,
) -> String {
    if file_path.trim().is_empty() {
        return "{\"ok\":false,\"error\":\"File path is empty\"}".to_string();
    }
    let dir = cwd.filter(|s| !s.trim().is_empty()).or_else(|| {
        let cur = get_active_cwd();
        if cur.is_empty() { None } else { Some(cur) }
    });
    let cmd = ai::build_git_file_diff_command(dir.as_deref(), &file_path, staged, untracked);
    match exec_remote_sync(cmd, 10) {
        Ok(out) => {
            let trimmed = out.stdout.trim_end();
            if trimmed == "__OMK_GIT_FILE_MISSING__" {
                return "{\"ok\":false,\"error\":\"远端文件不存在或已被移除\"}".to_string();
            }
            let truncated = out.stdout.len() >= 95_000;
            format!(
                "{{\"ok\":true,\"diffText\":\"{}\",\"truncated\":{}}}",
                json_escape(&out.stdout),
                truncated
            )
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

/// Extract recent logical (soft-wrap rejoined) lines from the active pane for AI Reading Mode & Prompt Context (UX-3).
#[napi]
pub fn get_recent_screen_text(max_lines: Option<u32>) -> String {
    let cap = max_lines.unwrap_or(120).clamp(10, 400) as usize;
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::GetRecentLines {
        max_lines: cap,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(800))
        .unwrap_or_default()
}

/// Extract up to 120 matching scrollback lines for filtered log reading mode (Sprint 4D).
#[napi]
pub fn search_filter_lines(query: String, use_regex: bool, case_sensitive: bool) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SearchFilterLines {
        query,
        use_regex,
        case_sensitive,
        reply: tx,
    });
    rx.recv_timeout(Duration::from_millis(1200))
        .unwrap_or_else(|_| "{\"ok\":false,\"lines\":[],\"error\":\"Filter timed out\"}".to_string())
}

/// Inspect remote server CPU/RAM/Disk/GPU/Uptime telemetry over SSH/Mosh exec side-channel (Sprint 4D).
#[napi]
pub fn server_inspect_stats() -> String {
    match exec_remote_sync(monitor::build_server_stats_command().to_string(), 8) {
        Ok(out) => {
            let s = monitor::parse_server_stats_output(&out.stdout);
            let mut gpus_json = String::new();
            for (i, g) in s.gpus.iter().enumerate() {
                if i > 0 {
                    gpus_json.push(',');
                }
                gpus_json.push_str(&format!(
                    "{{\"name\":\"{}\",\"util\":{},\"memUsedMb\":{},\"memTotalMb\":{},\"tempC\":{}}}",
                    json_escape(&g.name),
                    g.util_percent,
                    g.mem_used_mb,
                    g.mem_total_mb,
                    g.temp_c
                ));
            }
            format!(
                "{{\"ok\":true,\"hostname\":\"{}\",\"uptime\":\"{}\",\"loadAvg\":\"{}\",\"cpuCores\":{},\"memUsedMb\":{},\"memTotalMb\":{},\"diskUsed\":\"{}\",\"diskTotal\":\"{}\",\"diskPercent\":{},\"gpus\":[{gpus_json}]}}",
                json_escape(&s.hostname),
                json_escape(&s.uptime_pretty),
                json_escape(&s.load_avg),
                s.cpu_cores,
                s.mem_used_mb,
                s.mem_total_mb,
                json_escape(&s.disk_used),
                json_escape(&s.disk_total),
                s.disk_percent
            )
        }
        Err(e) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
    }
}

fn build_font_alignment_benchmark(cols: usize) -> String {
    let mut out = String::from("\r\n\x1b[1;38;2;203;166;247m╭─── OhmyKitty 字体对齐 · 缺字 · 真彩色基准测试 ───╮\x1b[0m\r\n");
    out.push_str("\x1b[38;2;147;153;178m[1] 2:1 中英等宽网格对齐（上下竖线 │ 应严格垂直对齐）\x1b[0m\r\n");
    out.push_str("│1234567890│ABCDEFGH│abcdefgh│0O1lI|`~│\r\n");
    out.push_str("│中文等宽测│全角标点│表格边框│鸿蒙终端│\r\n");
    out.push_str("│Mix中1英2!│A中B文C!│🚀🔥🐱📁│✓ ✗ ⚡🔍│\r\n");
    out.push_str("\x1b[38;2;147;153;178m[2] Box-Drawing & Nerd Font / Powerline / LazyVim 图标\x1b[0m\r\n");
    out.push_str("┌──────┬──────┐  \x1b[38;2;203;166;247m\u{f011b}\x1b[0m Kitty  \x1b[38;2;166;227;161m\u{e0a0}\x1b[0m main  \x1b[38;2;137;180;250m\u{e0b6}pill\u{e0b4}\x1b[0m  \x1b[38;2;249;226;175m\u{f43a}\x1b[0m clock\r\n");
    out.push_str("│ 单元格 │ 对齐项 │  -> => != === <= >= :: // /* */\r\n");
    out.push_str("└──────┴──────┘  \x1b[1mBold\x1b[0m \x1b[3mItalic\x1b[0m \x1b[4mUnderline\x1b[0m \x1b[9mStrike\x1b[0m \x1b[7mInverse\x1b[0m\r\n");
    out.push_str("\x1b[38;2;147;153;178m[3] 24-bit TrueColor 渐变条\x1b[0m\r\n");
    let bar_len = cols.clamp(24, 48);
    for i in 0..bar_len {
        let r = ((i * 255) / bar_len) as u8;
        let g = (180usize.saturating_sub((i * 120) / bar_len)) as u8;
        let b = (255usize.saturating_sub((i * 200) / bar_len)) as u8;
        out.push_str(&format!("\x1b[48;2;{r};{g};{b}m "));
    }
    out.push_str("\x1b[0m\r\n\x1b[38;2;166;227;161m╰─── 测试完成 · 如存在缺字或错位请在「字体与边距」微调 ───╯\x1b[0m\r\n");
    out
}

/// Swap split panes 0 and 1 in the active tab (Sprint 4E).
#[napi]
pub fn swap_split_panes() -> bool {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SwapSplitPanes(tx));
    rx.recv_timeout(Duration::from_millis(400)).unwrap_or(false)
}

/// Configure custom safe-area terminal viewport padding in physical pixels (Sprint 4E).
#[napi]
pub fn set_safe_padding(top_px: u32, left_px: u32, right_px: u32) {
    let _ = engine_tx().send(EngineMsg::SetSafePadding {
        top_px,
        left_px,
        right_px,
    });
}

/// Render an ANSI font alignment, CJK 2:1 grid, Nerd Font & TrueColor test sheet into active pane (Sprint 4E).
#[napi]
pub fn run_font_benchmark() {
    let _ = engine_tx().send(EngineMsg::RunFontBenchmark);
}

/// Return live OpenGL ES frame-time & terminal engine diagnostics JSON (Sprint 4E).
#[napi]
pub fn get_perf_stats() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::GetPerfStats(tx));
    rx.recv_timeout(Duration::from_millis(400))
        .unwrap_or_else(|_| "{}".to_string())
}

//! HarmonyOS NEXT NAPI + XComponent + EGL/GLES3 bridge for OhmyKitty.
//!
//! Supports multiple independent terminal tabs (`TabSession`), async `russh` SSHv2 PTYs
//! with TOFU SHA-256 `known_hosts` verification and Local Port Forwarding (`-L`),
//! DECCKM APP_CURSOR arrows, full local line editing, Kitty Graphics/Keyboard protocols,
//! 5 built-in themes, and NDK hardware keyboards.

mod egl;
mod key_handler;

use std::ffi::c_void;
use std::path::Path;
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

use crossbeam_channel::{Receiver, Sender, unbounded};
use napi_derive_ohos::{module_exports, napi};
use napi_ohos::bindgen_prelude::Object;
use napi_ohos::Env;
use ohmykitty_engine::{
    AuthMethod, BUNDLED_JETBRAINS_MONO, ENGINE_VERSION, FontCollection, HostKeyChallenge,
    SessionEngine, SftpDirListing, SshConfig, SshSessionHandle, TransportEvent, spawn_ssh_session,
};
use ohos_xcomponent_binding::{KeyEventData, WindowRaw, XComponent, XComponentRaw};

use crate::egl::OhosEglContext;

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
    ConnectSsh {
        host: String,
        port: u16,
        username: String,
        auth: AuthMethod,
        known_fingerprint: Option<String>,
    },
    ApproveHostKey(bool),
    StartLocalForward {
        local_port: u16,
        remote_host: String,
        remote_port: u16,
    },
    DisconnectSsh,
    SetFontSize(f32),
    ScrollLines(i32),
    SetTheme(String),
    ApplyKittyConf(String),
    DemoKittyImage,
    CreateTab(u32),
    SwitchTab(u32),
    CloseTab(u32),
    CopyVisibleText(Sender<String>),
    SftpListDir {
        path: String,
        reply: Sender<Result<SftpDirListing, String>>,
    },
    SftpReadText {
        path: String,
        reply: Sender<Result<String, String>>,
    },
    SftpDownload {
        remote_path: String,
        local_path: String,
        reply: Sender<Result<u64, String>>,
    },
    SftpUploadText {
        remote_path: String,
        content: String,
        reply: Sender<Result<u64, String>>,
    },
}

static ENGINE_TX: OnceLock<Sender<EngineMsg>> = OnceLock::new();
static NEXT_TAB_ID: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(2);
static PENDING_CHALLENGE: OnceLock<Mutex<Option<HostKeyChallenge>>> = OnceLock::new();

fn pending_challenge() -> &'static Mutex<Option<HostKeyChallenge>> {
    PENDING_CHALLENGE.get_or_init(|| Mutex::new(None))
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

struct TabSession {
    id: u32,
    engine: SessionEngine,
    ssh_handle: Option<SshSessionHandle>,
    net_rx: Option<Receiver<TransportEvent>>,
    last_cols: usize,
    last_rows: usize,
    banner_seeded: bool,
    local_chars: Vec<char>,
    local_cursor: usize,
    local_history: Vec<String>,
    history_idx: usize,
}

impl TabSession {
    fn new(id: u32, cols: usize, rows: usize, theme: &str) -> Self {
        let mut engine = SessionEngine::new(cols, rows);
        engine.set_theme(theme);
        Self {
            id,
            engine,
            ssh_handle: None,
            net_rx: None,
            last_cols: cols,
            last_rows: rows,
            banner_seeded: false,
            local_chars: Vec::new(),
            local_cursor: 0,
            local_history: Vec::new(),
            history_idx: 0,
        }
    }

    fn update_grid(&mut self, viewport_w: u32, viewport_h: u32, fonts: &Option<FontCollection>) {
        if let Some(fc) = fonts {
            let (cols, rows) = self.engine.renderer().grid_size_for_viewport(
                viewport_w,
                viewport_h,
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

    /// Redraw the current local input line cleanly after cursor edits or history recall.
    fn redraw_local_line(&mut self) {
        let prompt = "\r\x1b[K\x1b[38;2;203;166;247m└─>\x1b[0m ";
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

    fn handle_local_input(&mut self, bytes: &[u8]) {
        if bytes == b"\x03" {
            self.local_chars.clear();
            self.local_cursor = 0;
            self.history_idx = self.local_history.len();
            let out = format!("^C\r\n{}", format_starship_prompt(self.last_cols, self.id));
            self.engine.feed_output(out.as_bytes());
            return;
        }
        if bytes == b"\x0c" {
            self.local_chars.clear();
            self.local_cursor = 0;
            let out = format!(
                "\x1b[2J\x1b[H{}",
                format_starship_prompt(self.last_cols, self.id)
            );
            self.engine.feed_output(out.as_bytes());
            return;
        }
        // Left arrow
        if bytes == b"\x1b[D" || bytes == b"\x1bOD" {
            if self.local_cursor > 0 {
                self.local_cursor -= 1;
                let w = char_display_width(self.local_chars[self.local_cursor]);
                self.engine
                    .feed_output(format!("\x1b[{w}D").as_bytes());
            }
            return;
        }
        // Right arrow
        if bytes == b"\x1b[C" || bytes == b"\x1bOC" {
            if self.local_cursor < self.local_chars.len() {
                let w = char_display_width(self.local_chars[self.local_cursor]);
                self.local_cursor += 1;
                self.engine
                    .feed_output(format!("\x1b[{w}C").as_bytes());
            }
            return;
        }
        // Up arrow (command history previous)
        if bytes == b"\x1b[A" || bytes == b"\x1bOA" {
            if self.history_idx > 0 {
                self.history_idx -= 1;
                self.local_chars = self.local_history[self.history_idx].chars().collect();
                self.local_cursor = self.local_chars.len();
                self.redraw_local_line();
            }
            return;
        }
        // Down arrow (command history next)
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
            return;
        }
        // Home / End
        if bytes == b"\x1b[H" {
            self.local_cursor = 0;
            self.redraw_local_line();
            return;
        }
        if bytes == b"\x1b[F" {
            self.local_cursor = self.local_chars.len();
            self.redraw_local_line();
            return;
        }
        // Tab completion for local built-in commands
        if bytes == b"\t" {
            let prefix: String = self.local_chars.iter().collect();
            let cmds = ["help", "clear", "date", "uname", "img"];
            if let Some(matched) = cmds.iter().find(|c| c.starts_with(prefix.as_str())) {
                self.local_chars = matched.chars().collect();
                self.local_cursor = self.local_chars.len();
                self.redraw_local_line();
            }
            return;
        }
        // Backspace at cursor (NEVER eats prompt!)
        if bytes == b"\x7f" || bytes == b"\x08" {
            if self.local_cursor > 0 {
                self.local_cursor -= 1;
                self.local_chars.remove(self.local_cursor);
                self.redraw_local_line();
            }
            return;
        }
        // Forward Delete
        if bytes == b"\x1b[3~" {
            if self.local_cursor < self.local_chars.len() {
                self.local_chars.remove(self.local_cursor);
                self.redraw_local_line();
            }
            return;
        }
        // Enter / Submit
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

            match trimmed.as_str() {
                "" => {
                    let out = format!("\r\n{}", format_starship_prompt(self.last_cols, self.id));
                    self.engine.feed_output(out.as_bytes());
                }
                "clear" | "cls" => {
                    let out = format!(
                        "\x1b[2J\x1b[H{}",
                        format_starship_prompt(self.last_cols, self.id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "help" => {
                    let out = format!(
                        "\r\n\x1b[38;2;137;180;250mLocal Commands:\x1b[0m help | clear | date | uname | img\r\n\
                         \x1b[38;2;166;173;200mTip: Tap T1 in the floating dock for SSH, Port Forward & Snippets.\x1b[0m\r\n\r\n{}",
                        format_starship_prompt(self.last_cols, self.id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "date" => {
                    let out = format!(
                        "\r\n{}\r\n\r\n{}",
                        current_local_time_12h(),
                        format_starship_prompt(self.last_cols, self.id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "uname" => {
                    let out = format!(
                        "\r\nOhmyKitty v{ENGINE_VERSION} (HarmonyOS NEXT arm64-v8a / OpenGL ES 3.0)\r\n\r\n{}",
                        format_starship_prompt(self.last_cols, self.id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
                "img" => {
                    let apc = build_demo_kitty_apc();
                    self.engine.feed_output(apc.as_bytes());
                    let out = format_starship_prompt(self.last_cols, self.id);
                    self.engine.feed_output(out.as_bytes());
                }
                _ => {
                    let out = format!(
                        "\r\n\x1b[38;2;249;226;175mlocal:\x1b[0m '{trimmed}' (connect SSH for remote shell, or type 'help')\r\n\r\n{}",
                        format_starship_prompt(self.last_cols, self.id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
            }
            return;
        }
        // Ignore unknown escape sequences in local mode
        if bytes.first() == Some(&0x1b) {
            return;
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
    let label = if tab_id == 1 {
        " ohmykitty ".to_string()
    } else {
        format!(" ohmykitty #{tab_id} ")
    };
    let left_vis = label.len() + 1 + 3;
    let right_vis = time_str.len() + 2;
    let gap = cols.saturating_sub(left_vis + right_vis).max(1);
    let spaces = " ".repeat(gap);

    format!(
        "\x1b[48;2;49;50;68m\x1b[38;2;203;166;247m{label}\x1b[0m \
         \x1b[48;2;49;50;68m\x1b[38;2;137;180;250m ~ \x1b[0m\
         {spaces}\
         \x1b[48;2;49;50;68m\x1b[38;2;243;139;168m {time_str} \x1b[0m\r\n\
         \x1b[38;2;203;166;247m└─>\x1b[0m "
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

fn seed_welcome_banner(tab: &mut TabSession) {
    let cols = tab.last_cols;
    let inner_w = cols.saturating_sub(4).clamp(24, 46);
    let line = "─".repeat(inner_w);
    let title = format!("  OhmyKitty v{ENGINE_VERSION} · Tab #{}", tab.id);
    let pad_len = inner_w.saturating_sub(title.chars().count());
    let pad = " ".repeat(pad_len);

    let mut banner = String::new();
    banner.push_str("\x1b[2J\x1b[H");
    banner.push_str(&format!("\x1b[38;2;137;180;250m╭{line}╮\r\n"));
    banner.push_str(&format!(
        "│\x1b[1;38;2;245;194;231m{title}\x1b[0m{pad}\x1b[38;2;137;180;250m│\r\n"
    ));
    banner.push_str(&format!("╰{line}╯\x1b[0m\r\n\r\n"));

    banner.push_str("\x1b[38;2;148;226;213m你好，鸿蒙 NEXT！OpenGL ES 3.0 渲染就绪\x1b[0m\r\n");
    banner.push_str("\x1b[38;2;249;226;175mLigatures:\x1b[0m fn() -> Result { a != b => a === b }\r\n\r\n");

    let bar_len = cols.saturating_sub(4).clamp(16, 40);
    banner.push_str(" ");
    for i in 0..bar_len {
        let r = (137 + (108 * i / bar_len.max(1))) as u8;
        let g = (180 - (40 * i / bar_len.max(1))) as u8;
        let b = (250 - (80 * i / bar_len.max(1))) as u8;
        banner.push_str(&format!("\x1b[48;2;{r};{g};{b}m "));
    }
    banner.push_str("\x1b[0m\r\n\r\n");
    banner.push_str(&format_starship_prompt(cols, tab.id));
    tab.engine.feed_output(banner.as_bytes());
    tab.banner_seeded = true;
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
    let mut tabs: Vec<TabSession> = vec![TabSession::new(1, 54, 24, &active_theme)];
    let mut active_idx: usize = 0;

    let mut viewport_w: u32 = 1080;
    let mut viewport_h: u32 = 1920;
    let mut needs_redraw = false;

    loop {
        let first_msg = if needs_redraw {
            rx.try_recv().ok()
        } else {
            rx.recv_timeout(Duration::from_millis(4)).ok()
        };

        let mut msgs = Vec::new();
        if let Some(m) = first_msg {
            msgs.push(m);
            while let Ok(more) = rx.try_recv() {
                msgs.push(more);
            }
        }

        for msg in msgs {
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
                    if let Ok(ctx) = unsafe { OhosEglContext::new(window_ptr as *mut c_void) } {
                        let _ = unsafe { shared_renderer.init_gl(ctx.gl()) };
                        egl_ctx = Some(ctx);
                        for tab in &mut tabs {
                            tab.update_grid(viewport_w, viewport_h, &fonts);
                            if !tab.banner_seeded {
                                seed_welcome_banner(tab);
                            }
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::SurfaceChanged { width, height } => {
                    viewport_w = width.max(1);
                    viewport_h = height.max(1);
                    for tab in &mut tabs {
                        tab.update_grid(viewport_w, viewport_h, &fonts);
                    }
                    needs_redraw = true;
                }
                EngineMsg::SurfaceDestroyed => {
                    if let Some(old) = egl_ctx.take() {
                        old.destroy();
                    }
                }
                EngineMsg::SendInput(bytes) => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        tab.engine.scroll_to_bottom();
                        if let Some(h) = &tab.ssh_handle {
                            let translated =
                                translate_ssh_arrows(bytes, tab.engine.app_cursor_mode());
                            let _ = h.write(translated);
                        } else {
                            tab.handle_local_input(&bytes);
                            needs_redraw = true;
                        }
                    }
                }
                EngineMsg::ConnectSsh {
                    host,
                    port,
                    username,
                    auth,
                    known_fingerprint,
                } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if let Some(old) = tab.ssh_handle.take() {
                            old.disconnect();
                        }
                        tab.local_chars.clear();
                        tab.local_cursor = 0;
                        tab.engine.feed_output(
                            format!(
                                "\r\n\x1b[38;2;137;180;250mConnecting to {username}@{host}:{port}...\x1b[0m\r\n"
                            )
                            .as_bytes(),
                        );
                        let cfg = SshConfig {
                            host,
                            port,
                            username,
                            auth,
                            cols: tab.last_cols as u32,
                            rows: tab.last_rows as u32,
                            known_fingerprint,
                        };
                        let (tx, nrx) = unbounded();
                        tab.ssh_handle = Some(spawn_ssh_session(rt.handle(), cfg, tx));
                        tab.net_rx = Some(nrx);
                        needs_redraw = true;
                    }
                }
                EngineMsg::ApproveHostKey(trusted) => {
                    if let Ok(mut guard) = pending_challenge().lock() {
                        *guard = None;
                    }
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if let Some(h) = &tab.ssh_handle {
                            h.approve_host_key(trusted);
                        }
                    }
                }
                EngineMsg::StartLocalForward {
                    local_port,
                    remote_host,
                    remote_port,
                } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if let Some(h) = &tab.ssh_handle {
                            let _ = h.start_local_forward(local_port, remote_host, remote_port);
                        } else {
                            tab.engine.feed_output(
                                b"\r\n\x1b[38;2;243;139;168m[Forward] Connect SSH first.\x1b[0m\r\n",
                            );
                            needs_redraw = true;
                        }
                    }
                }
                EngineMsg::DisconnectSsh => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if let Some(old) = tab.ssh_handle.take() {
                            old.disconnect();
                        }
                        tab.net_rx = None;
                        let out = format!(
                            "\r\n\x1b[38;2;166;173;200m[Disconnected]\x1b[0m\r\n{}",
                            format_starship_prompt(tab.last_cols, tab.id)
                        );
                        tab.engine.feed_output(out.as_bytes());
                        needs_redraw = true;
                    }
                }
                EngineMsg::SetFontSize(px) => {
                    if let Some(fc) = fonts.as_mut() {
                        fc.set_font_size(px);
                        for tab in &mut tabs {
                            tab.update_grid(viewport_w, viewport_h, &fonts);
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::ScrollLines(delta) => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        tab.engine.scroll_display(delta);
                        needs_redraw = true;
                    }
                }
                EngineMsg::SetTheme(name) => {
                    active_theme = name;
                    for tab in &mut tabs {
                        tab.engine.set_theme(&active_theme);
                    }
                    needs_redraw = true;
                }
                EngineMsg::ApplyKittyConf(conf) => {
                    for tab in &mut tabs {
                        tab.engine.apply_kitty_conf(&conf);
                    }
                    needs_redraw = true;
                }
                EngineMsg::DemoKittyImage => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let apc = build_demo_kitty_apc();
                        tab.engine.feed_output(apc.as_bytes());
                        needs_redraw = true;
                    }
                }
                EngineMsg::CreateTab(new_id) => {
                    let mut tab = TabSession::new(new_id, 54, 24, &active_theme);
                    tab.update_grid(viewport_w, viewport_h, &fonts);
                    seed_welcome_banner(&mut tab);
                    tabs.push(tab);
                    active_idx = tabs.len() - 1;
                    needs_redraw = true;
                }
                EngineMsg::SwitchTab(tab_id) => {
                    if let Some(pos) = tabs.iter().position(|t| t.id == tab_id) {
                        active_idx = pos;
                        needs_redraw = true;
                    }
                }
                EngineMsg::CloseTab(tab_id) => {
                    if tabs.len() > 1 {
                        if let Some(pos) = tabs.iter().position(|t| t.id == tab_id) {
                            let mut removed = tabs.remove(pos);
                            if let Some(h) = removed.ssh_handle.take() {
                                h.disconnect();
                            }
                            if active_idx >= tabs.len() {
                                active_idx = tabs.len() - 1;
                            }
                            needs_redraw = true;
                        }
                    }
                }
                EngineMsg::CopyVisibleText(reply_tx) => {
                    let mut text = String::new();
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        let snap = tab.engine.take_snapshot();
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
                        if let Some(h) = &tab.ssh_handle {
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
                        if let Some(h) = &tab.ssh_handle {
                            if h.sftp_read_text(path, 128 * 1024, reply.clone()).is_err() {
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
                        if let Some(h) = &tab.ssh_handle {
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
                    reply,
                } => {
                    if let Some(tab) = tabs.get(active_idx) {
                        if let Some(h) = &tab.ssh_handle {
                            if h.sftp_upload_text(remote_path, content, reply.clone())
                                .is_err()
                            {
                                let _ = reply.send(Err("SSH session closed".to_string()));
                            }
                        } else {
                            let _ = reply.send(Err("Connect SSH first".to_string()));
                        }
                    }
                }
            }
        }

        // Drain async SSH output across ALL tabs
        for (idx, tab) in tabs.iter_mut().enumerate() {
            if let Some(nrx) = &tab.net_rx {
                while let Ok(ev) = nrx.try_recv() {
                    if idx == active_idx {
                        needs_redraw = true;
                    }
                    match ev {
                        TransportEvent::HostKeyChallenge(ch) => {
                            let msg = format!(
                                "\x1b[38;2;249;226;175m[TOFU] Verify host key ({}) {}\x1b[0m\r\n",
                                ch.key_type, ch.fingerprint
                            );
                            tab.engine.feed_output(msg.as_bytes());
                            if let Ok(mut guard) = pending_challenge().lock() {
                                *guard = Some(ch);
                            }
                        }
                        TransportEvent::Connected => {
                            tab.engine.feed_output(b"\x1b[2J\x1b[H");
                        }
                        TransportEvent::Output(data) => {
                            tab.engine.feed_output(&data);
                        }
                        TransportEvent::Notice(note) => {
                            let msg = format!("\r\n\x1b[38;2;148;226;213m{note}\x1b[0m\r\n");
                            tab.engine.feed_output(msg.as_bytes());
                        }
                        TransportEvent::Closed(reason) => {
                            let msg = match reason {
                                Some(e) => {
                                    format!("\r\n\x1b[38;2;243;139;168m[SSH Closed: {e}]\x1b[0m\r\n")
                                }
                                None => "\r\n\x1b[38;2;166;173;200m[SSH Session Closed]\x1b[0m\r\n"
                                    .to_string(),
                            };
                            tab.engine.feed_output(msg.as_bytes());
                        }
                    }
                }
            }
        }

        let active_dirty = tabs
            .get(active_idx)
            .map(|t| t.engine.is_dirty())
            .unwrap_or(false);

        if (needs_redraw || active_dirty) && egl_ctx.is_some() {
            if let (Some(ctx), Some(fc), Some(tab)) =
                (&egl_ctx, fonts.as_mut(), tabs.get_mut(active_idx))
            {
                let snap = tab.engine.take_snapshot();
                unsafe {
                    shared_renderer.render_grid(ctx.gl(), viewport_w, viewport_h, &snap, fc);
                }
                ctx.swap_buffers();
            }
            needs_redraw = false;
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
            if let Some(bytes) = key_handler::translate_key_event(&ev) {
                let _ = engine_tx().send(EngineMsg::SendInput(bytes));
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
    let _ = engine_tx().send(EngineMsg::ConnectSsh {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::Password(password),
        known_fingerprint: known_fingerprint.filter(|s| !s.is_empty()),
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
    let _ = engine_tx().send(EngineMsg::ConnectSsh {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::PrivateKeyPem {
            pem: private_key_pem,
            passphrase: None,
        },
        known_fingerprint: known_fingerprint.filter(|s| !s.is_empty()),
    });
}

/// Poll for a pending SSH TOFU host-key verification challenge.
/// Returns empty string if none, or JSON `{"host","port","keyType","fingerprint","changed"}`.
#[napi]
pub fn poll_host_key_challenge() -> String {
    if let Ok(guard) = pending_challenge().lock() {
        if let Some(ch) = guard.as_ref() {
            let changed = ch.expected_fingerprint.is_some();
            return format!(
                "{{\"host\":\"{}\",\"port\":{},\"keyType\":\"{}\",\"fingerprint\":\"{}\",\"changed\":{}}}",
                ch.host.replace('"', ""),
                ch.port,
                ch.key_type.replace('"', ""),
                ch.fingerprint.replace('"', ""),
                changed
            );
        }
    }
    String::new()
}

/// Approve or reject the pending SSH host key challenge.
#[napi]
pub fn respond_host_key(trusted: bool) {
    let _ = engine_tx().send(EngineMsg::ApproveHostKey(trusted));
}

/// Start SSH Local Port Forwarding (`127.0.0.1:localPort -> remoteHost:remotePort`).
#[napi]
pub fn start_local_forward(local_port: u32, remote_host: String, remote_port: u32) {
    let _ = engine_tx().send(EngineMsg::StartLocalForward {
        local_port: local_port as u16,
        remote_host,
        remote_port: remote_port as u16,
    });
}

#[napi]
pub fn disconnect_ssh() {
    let _ = engine_tx().send(EngineMsg::DisconnectSsh);
}

#[napi]
pub fn set_font_size(size_px: f64) {
    let _ = engine_tx().send(EngineMsg::SetFontSize(size_px as f32));
}

#[napi]
pub fn scroll_lines(delta: i32) {
    let _ = engine_tx().send(EngineMsg::ScrollLines(delta));
}

#[napi]
pub fn set_theme(name: String) {
    let _ = engine_tx().send(EngineMsg::SetTheme(name));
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

#[napi]
pub fn copy_visible_text() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::CopyVisibleText(tx));
    rx.recv_timeout(Duration::from_millis(500))
        .unwrap_or_default()
}

/// Apply custom colors parsed from standard `kitty.conf` syntax.
#[napi]
pub fn apply_kitty_conf(conf: String) {
    let _ = engine_tx().send(EngineMsg::ApplyKittyConf(conf));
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

/// List a remote directory via SFTP on the active SSH tab.
/// Returns JSON `{"ok":true,"path":"...","entries":[{"name","isDir","size"}]}` or `{"ok":false,"error":"..."}`.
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

/// Read up to 128KB of a remote UTF-8 text file via SFTP for quick preview/editing.
#[napi]
pub fn sftp_read_file(path: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpReadText { path, reply: tx });
    match rx.recv_timeout(Duration::from_secs(15)) {
        Ok(Ok(content)) => format!("{{\"ok\":true,\"content\":\"{}\"}}", json_escape(&content)),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP read timed out\"}".to_string(),
    }
}

/// Download a remote file via SFTP to a local sandbox path.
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

/// Upload/save UTF-8 text content back to a remote file via SFTP.
#[napi]
pub fn sftp_upload_text(remote_path: String, content: String) -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::SftpUploadText {
        remote_path,
        content,
        reply: tx,
    });
    match rx.recv_timeout(Duration::from_secs(20)) {
        Ok(Ok(bytes)) => format!("{{\"ok\":true,\"bytes\":{bytes}}}"),
        Ok(Err(e)) => format!("{{\"ok\":false,\"error\":\"{}\"}}", json_escape(&e)),
        Err(_) => "{\"ok\":false,\"error\":\"SFTP upload timed out\"}".to_string(),
    }
}

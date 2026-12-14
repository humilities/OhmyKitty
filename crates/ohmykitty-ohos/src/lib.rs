//! HarmonyOS NEXT NAPI + XComponent + EGL/GLES3 bridge for OhmyKitty.
//!
//! Supports multiple independent terminal tabs (`TabSession`), async `russh` SSHv2 PTYs,
//! Kitty Graphics/Keyboard protocols, 5 built-in themes, and NDK hardware keyboards.

mod egl;
mod key_handler;

use std::ffi::c_void;
use std::path::Path;
use std::sync::OnceLock;
use std::time::Duration;

use crossbeam_channel::{Receiver, Sender, unbounded};
use napi_derive_ohos::{module_exports, napi};
use napi_ohos::bindgen_prelude::Object;
use napi_ohos::Env;
use ohmykitty_engine::{
    AuthMethod, BUNDLED_JETBRAINS_MONO, ENGINE_VERSION, FontCollection, SessionEngine, SshConfig,
    SshSessionHandle, TransportEvent, spawn_ssh_session,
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
    },
    DisconnectSsh,
    SetFontSize(f32),
    ScrollLines(i32),
    SetTheme(String),
    DemoKittyImage,
    CreateTab(u32),
    SwitchTab(u32),
    CloseTab(u32),
    CopyVisibleText(Sender<String>),
}

static ENGINE_TX: OnceLock<Sender<EngineMsg>> = OnceLock::new();
static NEXT_TAB_ID: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(2);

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

struct TabSession {
    id: u32,
    engine: SessionEngine,
    ssh_handle: Option<SshSessionHandle>,
    net_rx: Option<Receiver<TransportEvent>>,
    last_cols: usize,
    last_rows: usize,
    banner_seeded: bool,
    local_line: String,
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
            local_line: String::new(),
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

    fn handle_local_input(&mut self, bytes: &[u8]) {
        if bytes == b"\x03" {
            // Ctrl+C
            self.local_line.clear();
            let out = format!("^C\r\n{}", format_starship_prompt(self.last_cols, self.id));
            self.engine.feed_output(out.as_bytes());
            return;
        }
        if bytes == b"\x0c" {
            // Ctrl+L (clear screen)
            self.local_line.clear();
            let out = format!(
                "\x1b[2J\x1b[H{}",
                format_starship_prompt(self.last_cols, self.id)
            );
            self.engine.feed_output(out.as_bytes());
            return;
        }
        if bytes == b"\x7f" || bytes == b"\x08" {
            // Backspace: NEVER eat past the prompt!
            if let Some(ch) = self.local_line.pop() {
                // Erase 2 cells for wide CJK chars, 1 cell for ASCII
                if ch.len_utf8() > 1 && !ch.is_ascii() {
                    self.engine.feed_output(b"\x08\x08  \x08\x08");
                } else {
                    self.engine.feed_output(b"\x08 \x08");
                }
            }
            return;
        }
        if bytes == b"\r" || bytes == b"\n" {
            let cmd = self.local_line.trim().to_string();
            self.local_line.clear();
            match cmd.as_str() {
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
                         \x1b[38;2;166;173;200mTip: Tap SSH in the floating dock to connect a Linux server.\x1b[0m\r\n\r\n{}",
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
                        "\r\n\x1b[38;2;249;226;175mlocal:\x1b[0m '{cmd}' (connect SSH for remote shell, or type 'help')\r\n\r\n{}",
                        format_starship_prompt(self.last_cols, self.id)
                    );
                    self.engine.feed_output(out.as_bytes());
                }
            }
            return;
        }
        // Ignore raw escape sequences (arrows/esc) in local demo echo so they don't print garbage
        if bytes.first() == Some(&0x1b) {
            return;
        }
        if let Ok(s) = std::str::from_utf8(bytes) {
            let printable: String = s.chars().filter(|c| !c.is_control() || *c == '\t').collect();
            if !printable.is_empty() {
                self.local_line.push_str(&printable);
                self.engine.feed_output(printable.as_bytes());
            }
        }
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
            rx.recv_timeout(Duration::from_millis(8)).ok()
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
                            let _ = h.write(bytes);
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
                } => {
                    if let Some(tab) = tabs.get_mut(active_idx) {
                        if let Some(old) = tab.ssh_handle.take() {
                            old.disconnect();
                        }
                        tab.local_line.clear();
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
                        };
                        let (tx, nrx) = unbounded();
                        tab.ssh_handle = Some(spawn_ssh_session(rt.handle(), cfg, tx));
                        tab.net_rx = Some(nrx);
                        needs_redraw = true;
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
            }
        }

        // Drain async SSH output across ALL tabs (background tabs keep updating!)
        for (idx, tab) in tabs.iter_mut().enumerate() {
            if let Some(nrx) = &tab.net_rx {
                while let Ok(ev) = nrx.try_recv() {
                    if idx == active_idx {
                        needs_redraw = true;
                    }
                    match ev {
                        TransportEvent::Connected => {
                            tab.engine.feed_output(b"\x1b[2J\x1b[H");
                        }
                        TransportEvent::Output(data) => {
                            tab.engine.feed_output(&data);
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

/// Automatically invoked by HarmonyOS when `XComponent` loads `libohmykitty_ohos.so`.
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
pub fn connect_ssh(host: String, port: u32, username: String, password: String) {
    let _ = engine_tx().send(EngineMsg::ConnectSsh {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::Password(password),
    });
}

#[napi]
pub fn connect_ssh_with_key(host: String, port: u32, username: String, private_key_pem: String) {
    let _ = engine_tx().send(EngineMsg::ConnectSsh {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::PrivateKeyPem {
            pem: private_key_pem,
            passphrase: None,
        },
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

/// Create a new independent terminal tab, switch to it, and return its tab ID.
#[napi]
pub fn create_tab() -> u32 {
    let id = NEXT_TAB_ID.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let _ = engine_tx().send(EngineMsg::CreateTab(id));
    id
}

/// Switch active terminal tab by ID.
#[napi]
pub fn switch_tab(tab_id: u32) {
    let _ = engine_tx().send(EngineMsg::SwitchTab(tab_id));
}

/// Close a terminal tab (disconnects its SSH session if active; keeps at least 1 tab).
#[napi]
pub fn close_tab(tab_id: u32) {
    let _ = engine_tx().send(EngineMsg::CloseTab(tab_id));
}

/// Snapshot visible text of the active terminal tab for clipboard copy.
#[napi]
pub fn copy_visible_text() -> String {
    let (tx, rx) = unbounded();
    let _ = engine_tx().send(EngineMsg::CopyVisibleText(tx));
    rx.recv_timeout(Duration::from_millis(500))
        .unwrap_or_default()
}

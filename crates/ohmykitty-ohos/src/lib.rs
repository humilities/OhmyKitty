//! HarmonyOS NEXT NAPI + XComponent + EGL/GLES3 bridge for OhmyKitty.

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
}

static ENGINE_TX: OnceLock<Sender<EngineMsg>> = OnceLock::new();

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

fn format_starship_prompt(cols: usize) -> String {
    let time_str = current_local_time_12h();
    // Left visible:  " ohmykitty " (11) + " " (1) + " ~ " (3) = 15
    // Right visible: " 08:02pm " (9)
    let left_vis = 15usize;
    let right_vis = time_str.len() + 2;
    let gap = cols.saturating_sub(left_vis + right_vis).max(1);
    let spaces = " ".repeat(gap);

    format!(
        "\x1b[48;2;49;50;68m\x1b[38;2;203;166;247m ohmykitty \x1b[0m \
         \x1b[48;2;49;50;68m\x1b[38;2;137;180;250m ~ \x1b[0m\
         {spaces}\
         \x1b[48;2;49;50;68m\x1b[38;2;243;139;168m {time_str} \x1b[0m\r\n\
         \x1b[38;2;203;166;247m└─>\x1b[0m "
    )
}

fn seed_welcome_banner(engine: &mut SessionEngine, cols: usize) {
    let inner_w = cols.saturating_sub(4).clamp(24, 46);
    let line = "─".repeat(inner_w);
    let title = format!("  OhmyKitty v{ENGINE_VERSION} · HarmonyOS GPU");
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
    banner.push_str(&format_starship_prompt(cols));
    engine.feed_output(banner.as_bytes());
}

fn run_render_thread(rx: Receiver<EngineMsg>) {
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .expect("failed to build tokio runtime");

    let mut egl_ctx: Option<OhosEglContext> = None;
    let mut fonts = load_harmony_fonts(36.0);
    let mut engine = SessionEngine::new(54, 24);
    let mut ssh_handle: Option<SshSessionHandle> = None;
    let mut net_rx: Option<Receiver<TransportEvent>> = None;
    let mut viewport_w: u32 = 1080;
    let mut viewport_h: u32 = 1920;
    let mut last_cols: usize = 54;
    let mut last_rows: usize = 24;
    let mut needs_redraw = false;
    let mut banner_seeded = false;

    let update_grid = |viewport_w: u32,
                       viewport_h: u32,
                       fonts: &Option<FontCollection>,
                       engine: &mut SessionEngine,
                       ssh: &Option<SshSessionHandle>,
                       last_cols: &mut usize,
                       last_rows: &mut usize| {
        if let Some(fc) = fonts {
            let (cols, rows) = engine.renderer().grid_size_for_viewport(
                viewport_w,
                viewport_h,
                fc.metrics(),
            );
            if cols != *last_cols || rows != *last_rows {
                *last_cols = cols;
                *last_rows = rows;
                engine.resize(cols, rows);
                if let Some(h) = ssh {
                    let _ = h.resize(cols as u32, rows as u32);
                }
            }
        }
    };

    loop {
        // Drain pending UI/XComponent messages (short wait when idle to save battery).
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
                        let _ = unsafe { engine.renderer_mut().init_gl(ctx.gl()) };
                        egl_ctx = Some(ctx);
                        update_grid(
                            viewport_w,
                            viewport_h,
                            &fonts,
                            &mut engine,
                            &ssh_handle,
                            &mut last_cols,
                            &mut last_rows,
                        );
                        if !banner_seeded {
                            seed_welcome_banner(&mut engine, last_cols);
                            banner_seeded = true;
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::SurfaceChanged { width, height } => {
                    viewport_w = width.max(1);
                    viewport_h = height.max(1);
                    update_grid(
                        viewport_w,
                        viewport_h,
                        &fonts,
                        &mut engine,
                        &ssh_handle,
                        &mut last_cols,
                        &mut last_rows,
                    );
                    needs_redraw = true;
                }
                EngineMsg::SurfaceDestroyed => {
                    if let Some(old) = egl_ctx.take() {
                        old.destroy();
                    }
                }
                EngineMsg::SendInput(bytes) => {
                    engine.scroll_to_bottom();
                    if let Some(h) = &ssh_handle {
                        let _ = h.write(bytes);
                    } else {
                        if bytes == b"\r" {
                            let next_prompt = format!("\r\n{}", format_starship_prompt(last_cols));
                            engine.feed_output(next_prompt.as_bytes());
                        } else if bytes == b"\x7f" {
                            engine.feed_output(b"\x08 \x08");
                        } else {
                            engine.feed_output(&bytes);
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::ConnectSsh {
                    host,
                    port,
                    username,
                    auth,
                } => {
                    if let Some(old) = ssh_handle.take() {
                        old.disconnect();
                    }
                    engine.feed_output(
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
                        cols: last_cols as u32,
                        rows: last_rows as u32,
                    };
                    let (tx, nrx) = unbounded();
                    ssh_handle = Some(spawn_ssh_session(rt.handle(), cfg, tx));
                    net_rx = Some(nrx);
                    needs_redraw = true;
                }
                EngineMsg::DisconnectSsh => {
                    if let Some(old) = ssh_handle.take() {
                        old.disconnect();
                    }
                    net_rx = None;
                }
                EngineMsg::SetFontSize(px) => {
                    if let Some(fc) = fonts.as_mut() {
                        fc.set_font_size(px);
                        update_grid(
                            viewport_w,
                            viewport_h,
                            &fonts,
                            &mut engine,
                            &ssh_handle,
                            &mut last_cols,
                            &mut last_rows,
                        );
                        if !banner_seeded {
                            seed_welcome_banner(&mut engine, last_cols);
                            banner_seeded = true;
                        }
                        needs_redraw = true;
                    }
                }
                EngineMsg::ScrollLines(delta) => {
                    engine.scroll_display(delta);
                    needs_redraw = true;
                }
                EngineMsg::SetTheme(name) => {
                    engine.set_theme(&name);
                    needs_redraw = true;
                }
                EngineMsg::DemoKittyImage => {
                    // Generate a 64x64 RGBA Kitty-style gradient & ring graphic and feed it
                    // through the REAL Kitty Graphics Protocol APC sequence!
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
                    let apc = format!("\r\n\x1b_Ga=T,f=32,s={w},v={h},c=14,r=6;{b64}\x1b\\\r\n\r\n\r\n\r\n\r\n\r\n");
                    engine.feed_output(apc.as_bytes());
                    needs_redraw = true;
                }
            }
        }

        // Drain async SSH output
        if let Some(nrx) = &net_rx {
            while let Ok(ev) = nrx.try_recv() {
                needs_redraw = true;
                match ev {
                    TransportEvent::Connected => {
                        engine.feed_output(b"\x1b[2J\x1b[H");
                    }
                    TransportEvent::Output(data) => {
                        engine.feed_output(&data);
                    }
                    TransportEvent::Closed(reason) => {
                        let msg = match reason {
                            Some(e) => format!("\r\n\x1b[38;2;243;139;168m[SSH Closed: {e}]\x1b[0m\r\n"),
                            None => "\r\n\x1b[38;2;166;173;200m[SSH Session Closed]\x1b[0m\r\n".to_string(),
                        };
                        engine.feed_output(msg.as_bytes());
                    }
                }
            }
        }

        if (needs_redraw || engine.is_dirty()) && egl_ctx.is_some() {
            if let (Some(ctx), Some(fc)) = (&egl_ctx, fonts.as_mut()) {
                let snap = engine.take_snapshot();
                unsafe {
                    engine.renderer_mut().render_grid(
                        ctx.gl(),
                        viewport_w,
                        viewport_h,
                        &snap,
                        fc,
                    );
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

/// Returns the OhmyKitty engine version string to ArkTS.
#[napi]
pub fn engine_version() -> String {
    ENGINE_VERSION.to_string()
}

/// Smoke-test NAPI export: feeds text into a temporary VT engine and returns cursor info.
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

/// Send UTF-8 text from ArkTS (IME committed text or characters) to the terminal session.
#[napi]
pub fn send_input(text: String) {
    let _ = engine_tx().send(EngineMsg::SendInput(text.into_bytes()));
}

/// Send raw control bytes (e.g. Ctrl+C `[3]`, Esc `[27]`, ArrowUp `[27, 91, 65]`).
#[napi]
pub fn send_raw_bytes(bytes: Vec<u32>) {
    let raw: Vec<u8> = bytes.into_iter().map(|b| (b & 0xFF) as u8).collect();
    let _ = engine_tx().send(EngineMsg::SendInput(raw));
}

/// Connect to a remote SSH server using password authentication.
#[napi]
pub fn connect_ssh(host: String, port: u32, username: String, password: String) {
    let _ = engine_tx().send(EngineMsg::ConnectSsh {
        host,
        port: port as u16,
        username,
        auth: AuthMethod::Password(password),
    });
}

/// Connect to a remote SSH server using a PEM private key.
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

/// Disconnect the active SSH session.
#[napi]
pub fn disconnect_ssh() {
    let _ = engine_tx().send(EngineMsg::DisconnectSsh);
}

/// Update terminal font size in physical pixels (triggers live reflow + SIGWINCH).
#[napi]
pub fn set_font_size(size_px: f64) {
    let _ = engine_tx().send(EngineMsg::SetFontSize(size_px as f32));
}

/// Scroll terminal scrollback history (`delta > 0` scrolls up into history, `< 0` scrolls down).
#[napi]
pub fn scroll_lines(delta: i32) {
    let _ = engine_tx().send(EngineMsg::ScrollLines(delta));
}

/// Switch active Kitty color theme (`catppuccin`, `dracula`, `tokyo-night`, `nord`, `gruvbox`).
#[napi]
pub fn set_theme(name: String) {
    let _ = engine_tx().send(EngineMsg::SetTheme(name));
}

/// Render a sample inline graphic via the Kitty Graphics Protocol APC pipeline.
#[napi]
pub fn demo_kitty_image() {
    let _ = engine_tx().send(EngineMsg::DemoKittyImage);
}

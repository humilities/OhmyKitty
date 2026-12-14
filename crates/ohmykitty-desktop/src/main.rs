//! Windows/desktop development harness for OhmyKitty.
//!
//! Run in Demo mode (ligatures, 24-bit truecolor, CJK fallback, local typing):
//!   cargo run -p ohmykitty-desktop
//!
//! Run in Real SSH mode:
//!   cargo run -p ohmykitty-desktop -- --host 1.2.3.4 --user root --password secret
//!   cargo run -p ohmykitty-desktop -- --host 1.2.3.4 --user ubuntu --key ~/.ssh/id_ed25519

use std::ffi::CString;
use std::num::NonZeroU32;
use std::path::Path;
use std::sync::Arc;

use crossbeam_channel::{Receiver, unbounded};
use glutin::config::ConfigTemplateBuilder;
use glutin::context::{ContextApi, ContextAttributesBuilder, PossiblyCurrentContext, Version};
use glutin::display::GetGlDisplay;
use glutin::prelude::*;
use glutin::surface::{Surface, SurfaceAttributesBuilder, SwapInterval, WindowSurface};
use glutin_winit::{DisplayBuilder, GlWindow};
use ohmykitty_engine::{
    AuthMethod, BUNDLED_JETBRAINS_MONO, ENGINE_VERSION, FontCollection, SessionEngine, SshConfig,
    SshSessionHandle, TransportEvent, spawn_ssh_session,
};
use raw_window_handle::HasWindowHandle;
use winit::application::ApplicationHandler;
use winit::dpi::LogicalSize;
use winit::event::{ElementState, KeyEvent, Modifiers, WindowEvent};
use winit::event_loop::{ActiveEventLoop, ControlFlow, EventLoop};
use winit::keyboard::{Key, NamedKey};
use winit::window::{Window, WindowAttributes, WindowId};

#[derive(Debug, Clone)]
struct CliOptions {
    host: Option<String>,
    port: u16,
    user: Option<String>,
    password: Option<String>,
    key_path: Option<String>,
    font_size: f32,
}

fn parse_cli() -> CliOptions {
    let mut opts = CliOptions {
        host: None,
        port: 22,
        user: None,
        password: None,
        key_path: None,
        font_size: 18.0,
    };
    let args: Vec<String> = std::env::args().skip(1).collect();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--host" if i + 1 < args.len() => {
                opts.host = Some(args[i + 1].clone());
                i += 2;
            }
            "--port" if i + 1 < args.len() => {
                opts.port = args[i + 1].parse().unwrap_or(22);
                i += 2;
            }
            "--user" if i + 1 < args.len() => {
                opts.user = Some(args[i + 1].clone());
                i += 2;
            }
            "--password" if i + 1 < args.len() => {
                opts.password = Some(args[i + 1].clone());
                i += 2;
            }
            "--key" if i + 1 < args.len() => {
                opts.key_path = Some(args[i + 1].clone());
                i += 2;
            }
            "--font-size" if i + 1 < args.len() => {
                opts.font_size = args[i + 1].parse().unwrap_or(18.0);
                i += 2;
            }
            _ => i += 1,
        }
    }
    opts
}

fn load_system_fonts(font_size: f32) -> Result<FontCollection, String> {
    let fallback_candidates = [
        r"C:\Windows\Fonts\msyh.ttc",
        r"C:\Windows\Fonts\simhei.ttf",
        r"C:\Windows\Fonts\simsun.ttc",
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

    FontCollection::new(BUNDLED_JETBRAINS_MONO.to_vec(), fallbacks, font_size)
}

struct GlState {
    window: Window,
    gl_surface: Surface<WindowSurface>,
    gl_context: PossiblyCurrentContext,
    gl: Arc<glow::Context>,
}

struct DesktopApp {
    opts: CliOptions,
    rt: tokio::runtime::Runtime,
    gl_state: Option<GlState>,
    fonts: FontCollection,
    engine: SessionEngine,
    ssh_handle: Option<SshSessionHandle>,
    net_rx: Option<Receiver<TransportEvent>>,
    modifiers: Modifiers,
    viewport_w: u32,
    viewport_h: u32,
    last_cols: usize,
    last_rows: usize,
}

impl DesktopApp {
    fn new(opts: CliOptions) -> Self {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .build()
            .expect("failed to build Tokio runtime");
        let fonts = load_system_fonts(opts.font_size).expect("failed to load fonts");
        let engine = SessionEngine::new(100, 30);

        Self {
            opts,
            rt,
            gl_state: None,
            fonts,
            engine,
            ssh_handle: None,
            net_rx: None,
            modifiers: Modifiers::default(),
            viewport_w: 1120,
            viewport_h: 680,
            last_cols: 100,
            last_rows: 30,
        }
    }

    fn seed_demo_banner(&mut self) {
        let mut demo = String::new();
        demo.push_str("\x1b[1;38;2;137;180;250m╭──────────────────────────────────────────────────────────────╮\r\n");
        demo.push_str("│  \x1b[1;38;2;245;194;231mOhmyKitty\x1b[0m \x1b[38;2;166;227;161mv");
        demo.push_str(ENGINE_VERSION);
        demo.push_str("\x1b[0m — HarmonyOS NEXT GPU Terminal Core (Desktop)   \x1b[1;38;2;137;180;250m│\r\n");
        demo.push_str("╰──────────────────────────────────────────────────────────────╯\x1b[0m\r\n\r\n");

        demo.push_str("\x1b[38;2;249;226;175m▸ Programming Ligatures (rustybuzz + swash):\x1b[0m\r\n");
        demo.push_str("  fn connect(a != b) -> Result<(), Error> { x >= y && z <= 100 => a === b :: ok }\r\n\r\n");

        demo.push_str("\x1b[38;2;148;226;213m▸ CJK Font Fallback (中文混排):\x1b[0m\r\n");
        demo.push_str("  你好，鸿蒙 NEXT！OhmyKitty 原生 GPU 渲染管线已就绪 (60/120Hz Instanced).\r\n\r\n");

        demo.push_str("\x1b[38;2;243;139;168m▸ 24-bit Truecolor Gradient:\x1b[0m\r\n  ");
        for i in 0..48 {
            let r = (255 * i / 47) as u8;
            let g = (140 + (100 * (47 - i) / 47)) as u8;
            let b = (255 - (180 * i / 47)) as u8;
            demo.push_str(&format!("\x1b[48;2;{r};{g};{b}m "));
        }
        demo.push_str("\x1b[0m\r\n\r\n");

        demo.push_str("\x1b[38;2;166;173;200mTip: Type here to test local echo, Ctrl+=/Ctrl+- to zoom font.\r\n");
        demo.push_str("SSH: cargo run -p ohmykitty-desktop -- --host <IP> --user <USER> --password <PASS>\x1b[0m\r\n\r\n");
        demo.push_str("\x1b[38;2;166;227;161mohmykitty\x1b[0m \x1b[38;2;137;180;250m~ ❯\x1b[0m ");

        self.engine.feed_output(demo.as_bytes());
    }

    fn start_session(&mut self) {
        if let (Some(host), Some(user)) = (self.opts.host.clone(), self.opts.user.clone()) {
            let auth = if let Some(key_path) = self.opts.key_path.clone() {
                AuthMethod::PrivateKeyFile {
                    path: key_path,
                    passphrase: None,
                }
            } else {
                AuthMethod::Password(self.opts.password.clone().unwrap_or_default())
            };

            let cfg = SshConfig {
                host: host.clone(),
                port: self.opts.port,
                username: user.clone(),
                auth,
                cols: self.last_cols as u32,
                rows: self.last_rows as u32,
                known_fingerprint: None,
            };

            self.engine.feed_output(
                format!("\x1b[38;2;137;180;250mConnecting to {user}@{host}:{}...\x1b[0m\r\n", self.opts.port)
                    .as_bytes(),
            );

            let (tx, rx) = unbounded();
            let handle = spawn_ssh_session(self.rt.handle(), cfg, tx);
            self.ssh_handle = Some(handle);
            self.net_rx = Some(rx);
        } else {
            self.seed_demo_banner();
        }
    }

    fn update_grid_dimensions(&mut self) {
        let metrics = self.fonts.metrics();
        let (cols, rows) = self.engine.renderer().grid_size_for_viewport(
            self.viewport_w,
            self.viewport_h,
            metrics,
        );
        if cols != self.last_cols || rows != self.last_rows {
            self.last_cols = cols;
            self.last_rows = rows;
            self.engine.resize(cols, rows);
            if let Some(ssh) = &self.ssh_handle {
                let _ = ssh.resize(cols as u32, rows as u32);
            }
        }
    }

    fn poll_network(&mut self) -> bool {
        let mut received = false;
        if let Some(rx) = &self.net_rx {
            while let Ok(ev) = rx.try_recv() {
                received = true;
                match ev {
                    TransportEvent::HostKeyChallenge(ch) => {
                        let msg = format!(
                            "\x1b[38;2;249;226;175m[Host Key {} {}] auto-trusted in desktop dev\x1b[0m\r\n",
                            ch.key_type, ch.fingerprint
                        );
                        self.engine.feed_output(msg.as_bytes());
                        if let Some(ssh) = &self.ssh_handle {
                            ssh.approve_host_key(true);
                        }
                    }
                    TransportEvent::Connected => {
                        self.engine.feed_output(b"\x1b[2J\x1b[H");
                    }
                    TransportEvent::Output(bytes) => {
                        self.engine.feed_output(&bytes);
                    }
                    TransportEvent::Notice(note) => {
                        self.engine.feed_output(format!("\r\n{note}\r\n").as_bytes());
                    }
                    TransportEvent::Closed(reason) => {
                        let msg = match reason {
                            Some(err) => format!("\r\n\x1b[38;2;243;139;168m[SSH Disconnected: {err}]\x1b[0m\r\n"),
                            None => "\r\n\x1b[38;2;166;173;200m[SSH Session Closed]\x1b[0m\r\n".to_string(),
                        };
                        self.engine.feed_output(msg.as_bytes());
                    }
                }
            }
        }
        received
    }

    fn send_input_bytes(&mut self, bytes: &[u8]) {
        if bytes.is_empty() {
            return;
        }
        if let Some(ssh) = &self.ssh_handle {
            let _ = ssh.write(bytes.to_vec());
        } else {
            // Local demo echo
            if bytes == b"\r" {
                self.engine
                    .feed_output(b"\r\n\x1b[38;2;166;227;161mohmykitty\x1b[0m \x1b[38;2;137;180;250m~ \xe2\x9d\xaf\x1b[0m ");
            } else if bytes == b"\x7f" {
                self.engine.feed_output(b"\x08 \x08");
            } else {
                self.engine.feed_output(bytes);
            }
        }
    }

    fn handle_key(&mut self, event: KeyEvent) {
        if event.state != ElementState::Pressed {
            return;
        }
        let ctrl = self.modifiers.state().control_key();

        // Font zoom shortcuts (Ctrl+= / Ctrl+-)
        if ctrl {
            if let Key::Character(ref s) = event.logical_key {
                if s == "=" || s == "+" {
                    let next = self.fonts.metrics().font_size + 2.0;
                    self.fonts.set_font_size(next);
                    self.update_grid_dimensions();
                    return;
                } else if s == "-" {
                    let next = self.fonts.metrics().font_size - 2.0;
                    self.fonts.set_font_size(next);
                    self.update_grid_dimensions();
                    return;
                }
            }
        }

        let bytes: Vec<u8> = match event.logical_key {
            Key::Named(NamedKey::Enter) => b"\r".to_vec(),
            Key::Named(NamedKey::Backspace) => b"\x7f".to_vec(),
            Key::Named(NamedKey::Tab) => b"\t".to_vec(),
            Key::Named(NamedKey::Escape) => b"\x1b".to_vec(),
            Key::Named(NamedKey::ArrowUp) => b"\x1b[A".to_vec(),
            Key::Named(NamedKey::ArrowDown) => b"\x1b[B".to_vec(),
            Key::Named(NamedKey::ArrowRight) => b"\x1b[C".to_vec(),
            Key::Named(NamedKey::ArrowLeft) => b"\x1b[D".to_vec(),
            Key::Named(NamedKey::Home) => b"\x1b[H".to_vec(),
            Key::Named(NamedKey::End) => b"\x1b[F".to_vec(),
            Key::Named(NamedKey::Delete) => b"\x1b[3~".to_vec(),
            Key::Character(ref s) if ctrl && s.len() == 1 => {
                let b = s.as_bytes()[0].to_ascii_lowercase();
                if b.is_ascii_lowercase() {
                    vec![b - b'a' + 1]
                } else {
                    Vec::new()
                }
            }
            _ => event
                .text
                .as_ref()
                .map(|t| t.as_bytes().to_vec())
                .unwrap_or_default(),
        };

        self.send_input_bytes(&bytes);
    }

    fn redraw(&mut self) {
        let Some(state) = &self.gl_state else {
            return;
        };
        let snapshot = self.engine.take_snapshot();
        unsafe {
            self.engine.renderer_mut().render_grid(
                &state.gl,
                self.viewport_w,
                self.viewport_h,
                &snapshot,
                &mut self.fonts,
            );
        }
        let _ = state.gl_surface.swap_buffers(&state.gl_context);
    }
}

impl ApplicationHandler for DesktopApp {
    fn resumed(&mut self, event_loop: &ActiveEventLoop) {
        if self.gl_state.is_some() {
            return;
        }

        let window_attrs = WindowAttributes::default()
            .with_title(format!("OhmyKitty Desktop v{ENGINE_VERSION}"))
            .with_inner_size(LogicalSize::new(1120.0, 680.0));

        let template = ConfigTemplateBuilder::new().with_alpha_size(8);
        let display_builder = DisplayBuilder::new().with_window_attributes(Some(window_attrs));

        let (window, gl_config) = display_builder
            .build(event_loop, template, |configs| {
                configs
                    .reduce(|acc, c| {
                        if c.num_samples() > acc.num_samples() {
                            c
                        } else {
                            acc
                        }
                    })
                    .unwrap()
            })
            .expect("failed to build GL display");

        let window = window.expect("window not created");
        let raw_window_handle = window.window_handle().ok().map(|h| h.as_raw());
        let gl_display = gl_config.display();

        let context_attrs = ContextAttributesBuilder::new()
            .with_context_api(ContextApi::OpenGl(Some(Version::new(3, 3))))
            .build(raw_window_handle);

        let not_current = unsafe {
            gl_display
                .create_context(&gl_config, &context_attrs)
                .expect("failed to create OpenGL 3.3 context")
        };

        let attrs = window
            .build_surface_attributes(SurfaceAttributesBuilder::default())
            .expect("failed to build surface attributes");
        let gl_surface = unsafe {
            gl_display
                .create_window_surface(&gl_config, &attrs)
                .expect("failed to create window surface")
        };

        let gl_context = not_current
            .make_current(&gl_surface)
            .expect("failed to make GL context current");

        let _ = gl_surface.set_swap_interval(&gl_context, SwapInterval::Wait(NonZeroU32::new(1).unwrap()));

        let gl = Arc::new(unsafe {
            glow::Context::from_loader_function(|s| {
                let c_str = CString::new(s).unwrap();
                gl_display.get_proc_address(&c_str) as *const _
            })
        });

        unsafe {
            self.engine
                .renderer_mut()
                .init_gl(&gl)
                .expect("failed to init GlRenderer");
        }

        let size = window.inner_size();
        self.viewport_w = size.width.max(1);
        self.viewport_h = size.height.max(1);
        self.gl_state = Some(GlState {
            window,
            gl_surface,
            gl_context,
            gl,
        });

        self.update_grid_dimensions();
        self.start_session();
        if let Some(state) = &self.gl_state {
            state.window.request_redraw();
        }
    }

    fn window_event(&mut self, event_loop: &ActiveEventLoop, _id: WindowId, event: WindowEvent) {
        match event {
            WindowEvent::CloseRequested => {
                if let Some(ssh) = &self.ssh_handle {
                    ssh.disconnect();
                }
                event_loop.exit();
            }
            WindowEvent::Resized(size) => {
                if size.width > 0 && size.height > 0 {
                    self.viewport_w = size.width;
                    self.viewport_h = size.height;
                    if let Some(state) = &self.gl_state {
                        state.gl_surface.resize(
                            &state.gl_context,
                            NonZeroU32::new(size.width).unwrap(),
                            NonZeroU32::new(size.height).unwrap(),
                        );
                    }
                    self.update_grid_dimensions();
                    if let Some(state) = &self.gl_state {
                        state.window.request_redraw();
                    }
                }
            }
            WindowEvent::ModifiersChanged(mods) => {
                self.modifiers = mods;
            }
            WindowEvent::KeyboardInput { event, .. } => {
                self.handle_key(event);
                if let Some(state) = &self.gl_state {
                    state.window.request_redraw();
                }
            }
            WindowEvent::RedrawRequested => {
                self.redraw();
            }
            _ => {}
        }
    }

    fn about_to_wait(&mut self, _event_loop: &ActiveEventLoop) {
        if self.poll_network() || self.engine.is_dirty() {
            if let Some(state) = &self.gl_state {
                state.window.request_redraw();
            }
        }
    }
}

fn main() {
    let opts = parse_cli();
    let event_loop = EventLoop::new().expect("failed to create EventLoop");
    event_loop.set_control_flow(ControlFlow::WaitUntil(
        std::time::Instant::now() + std::time::Duration::from_millis(16),
    ));
    let mut app = DesktopApp::new(opts);
    event_loop.run_app(&mut app).expect("event loop failed");
}

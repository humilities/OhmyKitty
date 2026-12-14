//! Terminal emulation state machine abstraction.
//!
//! MVP implements [`TerminalBackend`] via `alacritty_terminal`, with extension hooks
//! reserved for Kitty Graphics (APC) and Kitty Keyboard (CSI) protocols.

use alacritty_terminal::event::{Event, EventListener};
use alacritty_terminal::grid::{Dimensions, Scroll};
use alacritty_terminal::term::cell::Flags;
use alacritty_terminal::term::{Config, Term};
use alacritty_terminal::vte::ansi::{self, Color, NamedColor};

/// Terminal dimensions in cells.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TerminalSize {
    pub cols: usize,
    pub rows: usize,
}

impl Dimensions for TerminalSize {
    fn total_lines(&self) -> usize {
        self.rows
    }

    fn screen_lines(&self) -> usize {
        self.rows
    }

    fn columns(&self) -> usize {
        self.cols
    }
}

/// RGB true-color representation.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rgb {
    pub r: u8,
    pub g: u8,
    pub b: u8,
}

impl Rgb {
    pub const fn new(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b }
    }

    pub fn to_rgba_f32(self, a: f32) -> [f32; 4] {
        [
            self.r as f32 / 255.0,
            self.g as f32 / 255.0,
            self.b as f32 / 255.0,
            a,
        ]
    }
}

/// Built-in Catppuccin Mocha color palette.
#[derive(Debug, Clone, Copy)]
pub struct ColorPalette {
    pub foreground: Rgb,
    pub background: Rgb,
    pub cursor: Rgb,
    pub ansi: [Rgb; 16],
}

impl Default for ColorPalette {
    fn default() -> Self {
        Self::catppuccin_mocha()
    }
}

impl ColorPalette {
    pub const fn catppuccin_mocha() -> Self {
        Self {
            foreground: Rgb::new(0xCD, 0xD6, 0xF4), // Text
            background: Rgb::new(0x1E, 0x1E, 0x2E), // Base
            cursor: Rgb::new(0xF5, 0xE0, 0xDC),     // Rosewater
            ansi: [
                Rgb::new(0x45, 0x47, 0x5A), // 0 Black (Surface1)
                Rgb::new(0xF3, 0x8B, 0xA8), // 1 Red
                Rgb::new(0xA6, 0xE3, 0xA1), // 2 Green
                Rgb::new(0xF9, 0xE2, 0xAF), // 3 Yellow
                Rgb::new(0x89, 0xB4, 0xFA), // 4 Blue
                Rgb::new(0xF5, 0xC2, 0xE7), // 5 Magenta (Pink)
                Rgb::new(0x94, 0xE2, 0xD5), // 6 Cyan (Teal)
                Rgb::new(0xBA, 0xC2, 0xDE), // 7 White (Subtext1)
                Rgb::new(0x58, 0x5B, 0x70), // 8 Bright Black (Surface2)
                Rgb::new(0xF3, 0x8B, 0xA8), // 9 Bright Red
                Rgb::new(0xA6, 0xE3, 0xA1), // 10 Bright Green
                Rgb::new(0xF9, 0xE2, 0xAF), // 11 Bright Yellow
                Rgb::new(0x89, 0xB4, 0xFA), // 12 Bright Blue
                Rgb::new(0xF5, 0xC2, 0xE7), // 13 Bright Magenta
                Rgb::new(0x94, 0xE2, 0xD5), // 14 Bright Cyan
                Rgb::new(0xA6, 0xAD, 0xC8), // 15 Bright White (Subtext0)
            ],
        }
    }

    pub fn resolve(&self, color: Color) -> Rgb {
        match color {
            Color::Spec(rgb) => Rgb::new(rgb.r, rgb.g, rgb.b),
            Color::Named(named) => match named {
                NamedColor::Black | NamedColor::DimBlack => self.ansi[0],
                NamedColor::Red | NamedColor::DimRed => self.ansi[1],
                NamedColor::Green | NamedColor::DimGreen => self.ansi[2],
                NamedColor::Yellow | NamedColor::DimYellow => self.ansi[3],
                NamedColor::Blue | NamedColor::DimBlue => self.ansi[4],
                NamedColor::Magenta | NamedColor::DimMagenta => self.ansi[5],
                NamedColor::Cyan | NamedColor::DimCyan => self.ansi[6],
                NamedColor::White | NamedColor::DimWhite => self.ansi[7],
                NamedColor::BrightBlack => self.ansi[8],
                NamedColor::BrightRed => self.ansi[9],
                NamedColor::BrightGreen => self.ansi[10],
                NamedColor::BrightYellow => self.ansi[11],
                NamedColor::BrightBlue => self.ansi[12],
                NamedColor::BrightMagenta => self.ansi[13],
                NamedColor::BrightCyan => self.ansi[14],
                NamedColor::BrightWhite => self.ansi[15],
                NamedColor::Foreground | NamedColor::BrightForeground | NamedColor::DimForeground => {
                    self.foreground
                }
                NamedColor::Background => self.background,
                NamedColor::Cursor => self.cursor,
            },
            Color::Indexed(idx) => self.resolve_indexed(idx),
        }
    }

    fn resolve_indexed(&self, idx: u8) -> Rgb {
        if idx < 16 {
            return self.ansi[idx as usize];
        }
        if idx < 232 {
            let v = idx - 16;
            let r = v / 36;
            let g = (v % 36) / 6;
            let b = v % 6;
            let to_channel = |c: u8| if c == 0 { 0 } else { 55 + c * 40 };
            return Rgb::new(to_channel(r), to_channel(g), to_channel(b));
        }
        let gray = 8 + (idx - 232) * 10;
        Rgb::new(gray, gray, gray)
    }
}

/// Platform-agnostic snapshot of a single terminal cell for the GPU renderer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RenderCell {
    pub col: usize,
    pub row: usize,
    pub ch: char,
    pub fg: Rgb,
    pub bg: Rgb,
    pub bold: bool,
    pub wide: bool,
    pub wide_spacer: bool,
}

/// Immutable frame snapshot handed from VT state machine to the render thread.
#[derive(Debug, Clone)]
pub struct GridSnapshot {
    pub size: TerminalSize,
    pub palette: ColorPalette,
    pub cursor_col: usize,
    pub cursor_row: usize,
    pub cells: Vec<RenderCell>,
}

/// Abstraction over the underlying VT state machine (`alacritty_terminal`, or `libghostty-vt` later).
pub trait TerminalBackend: Send {
    /// Feed raw bytes received from SSH/Mosh PTY into the VT parser.
    fn advance_bytes(&mut self, bytes: &[u8]);

    /// Resize the terminal grid (cells) and trigger local reflow.
    fn resize(&mut self, size: TerminalSize);

    /// Whether the grid has visual changes since the last snapshot.
    fn is_dirty(&self) -> bool;

    /// Capture a renderable snapshot and clear the dirty flag.
    fn take_snapshot(&mut self) -> GridSnapshot;

    /// Scroll the viewport through scrollback history (`delta > 0` scrolls up into history).
    fn scroll_display(&mut self, delta: i32);

    /// Snap the viewport back to the bottom (live output).
    fn scroll_to_bottom(&mut self);
}

#[derive(Default)]
struct NoopEventListener;

impl EventListener for NoopEventListener {
    fn send_event(&self, _event: Event) {}
}

/// Default MVP backend powered by `alacritty_terminal`.
pub struct AlacrittyBackend {
    term: Term<NoopEventListener>,
    parser: ansi::Processor,
    size: TerminalSize,
    palette: ColorPalette,
    dirty: bool,
}

impl AlacrittyBackend {
    pub fn new(size: TerminalSize) -> Self {
        let term = Term::new(Config::default(), &size, NoopEventListener);
        Self {
            term,
            parser: ansi::Processor::new(),
            size,
            palette: ColorPalette::default(),
            dirty: true,
        }
    }

    pub fn set_palette(&mut self, palette: ColorPalette) {
        self.palette = palette;
        self.dirty = true;
    }
}

impl TerminalBackend for AlacrittyBackend {
    fn advance_bytes(&mut self, bytes: &[u8]) {
        if bytes.is_empty() {
            return;
        }
        self.parser.advance(&mut self.term, bytes);
        self.dirty = true;
    }

    fn resize(&mut self, size: TerminalSize) {
        if size.cols == 0 || size.rows == 0 {
            return;
        }
        self.size = size;
        self.term.resize(size);
        self.dirty = true;
    }

    fn is_dirty(&self) -> bool {
        self.dirty
    }

    fn take_snapshot(&mut self) -> GridSnapshot {
        self.dirty = false;
        let content = self.term.renderable_content();
        let display_offset = content.display_offset as i32;
        let cursor = content.cursor.point;
        let mut cells = Vec::with_capacity(self.size.cols * self.size.rows);

        for indexed in content.display_iter {
            let screen_row = indexed.point.line.0 + display_offset;
            if screen_row < 0 || screen_row >= self.size.rows as i32 {
                continue;
            }
            let flags = indexed.cell.flags;
            let mut fg = self.palette.resolve(indexed.cell.fg);
            let mut bg = self.palette.resolve(indexed.cell.bg);
            if flags.contains(Flags::INVERSE) {
                std::mem::swap(&mut fg, &mut bg);
            }
            if flags.contains(Flags::HIDDEN) {
                fg = bg;
            }
            cells.push(RenderCell {
                col: indexed.point.column.0,
                row: screen_row as usize,
                ch: indexed.cell.c,
                fg,
                bg,
                bold: flags.contains(Flags::BOLD),
                wide: flags.contains(Flags::WIDE_CHAR),
                wide_spacer: flags.contains(Flags::WIDE_CHAR_SPACER),
            });
        }

        let cursor_row = (cursor.line.0 + display_offset).max(0) as usize;

        GridSnapshot {
            size: self.size,
            palette: self.palette,
            cursor_col: cursor.column.0,
            cursor_row,
            cells,
        }
    }

    fn scroll_display(&mut self, delta: i32) {
        if delta != 0 {
            self.term.scroll_display(Scroll::Delta(delta));
            self.dirty = true;
        }
    }

    fn scroll_to_bottom(&mut self) {
        self.term.scroll_display(Scroll::Bottom);
        self.dirty = true;
    }
}

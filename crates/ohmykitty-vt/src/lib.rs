#![forbid(unsafe_code)]

//! Terminal emulation state machine abstraction.
//!
//! MVP implements [`TerminalBackend`] via `alacritty_terminal`, with extension hooks
//! reserved for Kitty Graphics (APC) and Kitty Keyboard (CSI) protocols.

pub mod kitty_graphics;
pub mod kitty_keyboard;
pub mod omk_lang;
pub mod osc_ext;
pub mod search;

use alacritty_terminal::event::{Event, EventListener};
use alacritty_terminal::grid::{Dimensions, Scroll};
use alacritty_terminal::term::cell::Flags;
use alacritty_terminal::term::{Config, Term, TermMode};
use alacritty_terminal::vte::ansi::{self, Color, NamedColor};

pub use kitty_graphics::{InlineImage, KittyGraphicsParser};
pub use kitty_keyboard::{KeyModifiers, encode_key_csi_u, encode_special_key};
pub use omk_lang::{CompileError, OmkOp, OmkProgram, compile_omk};
pub use osc_ext::{
    DetectedEntity, DetectedPath, OscExtensionEvent, OscExtensionParser, detect_entity_at_col,
    detect_path_at_col, parse_local_dev_url, resolve_remote_path,
};
pub use search::{SearchHighlightSpan, SearchSummary};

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
    pub fn by_name(name: &str) -> Self {
        match name.to_ascii_lowercase().as_str() {
            "dracula" => Self::dracula(),
            "tokyo-night" | "tokyonight" => Self::tokyo_night(),
            "nord" => Self::nord(),
            "gruvbox" => Self::gruvbox_dark(),
            _ => Self::catppuccin_mocha(),
        }
    }

    /// Parse standard desktop `kitty.conf` color directives (`foreground`, `background`,
    /// `cursor`, `color0`..`color15`). Missing entries fall back to Catppuccin Mocha.
    pub fn parse_kitty_conf(conf: &str) -> Self {
        let mut pal = Self::catppuccin_mocha();
        for raw_line in conf.lines() {
            let trimmed = raw_line.trim();
            if trimmed.is_empty() || trimmed.starts_with('#') {
                continue;
            }
            let mut parts = trimmed.split_whitespace();
            let Some(key) = parts.next() else { continue };
            let Some(val) = parts.next() else { continue };
            let Some(rgb) = parse_hex_rgb(val) else {
                continue;
            };
            match key {
                "foreground" => pal.foreground = rgb,
                "background" => pal.background = rgb,
                "cursor" => pal.cursor = rgb,
                k if k.starts_with("color") => {
                    if let Ok(idx) = k[5..].parse::<usize>() {
                        if idx < 16 {
                            pal.ansi[idx] = rgb;
                        }
                    }
                }
                _ => {}
            }
        }
        pal
    }

    pub const fn dracula() -> Self {
        Self {
            foreground: Rgb::new(0xF8, 0xF8, 0xF2),
            background: Rgb::new(0x28, 0x2A, 0x36),
            cursor: Rgb::new(0xFF, 0x79, 0xC6),
            ansi: [
                Rgb::new(0x21, 0x22, 0x2C),
                Rgb::new(0xFF, 0x55, 0x55),
                Rgb::new(0x50, 0xFA, 0x7B),
                Rgb::new(0xF1, 0xFA, 0x8C),
                Rgb::new(0xBD, 0x93, 0xF9),
                Rgb::new(0xFF, 0x79, 0xC6),
                Rgb::new(0x8B, 0xE9, 0xFD),
                Rgb::new(0xF8, 0xF8, 0xF2),
                Rgb::new(0x62, 0x72, 0xA4),
                Rgb::new(0xFF, 0x6E, 0x6E),
                Rgb::new(0x69, 0xFF, 0x94),
                Rgb::new(0xFF, 0xFF, 0xA5),
                Rgb::new(0xD6, 0xAC, 0xFF),
                Rgb::new(0xFF, 0x92, 0xDF),
                Rgb::new(0xA4, 0xFF, 0xFF),
                Rgb::new(0xFF, 0xFF, 0xFF),
            ],
        }
    }

    pub const fn tokyo_night() -> Self {
        Self {
            foreground: Rgb::new(0xC0, 0xCA, 0xF5),
            background: Rgb::new(0x1A, 0x1B, 0x26),
            cursor: Rgb::new(0x7A, 0xA2, 0xF7),
            ansi: [
                Rgb::new(0x15, 0x16, 0x1E),
                Rgb::new(0xF7, 0x76, 0x8E),
                Rgb::new(0x9E, 0xCE, 0x6A),
                Rgb::new(0xE0, 0xAF, 0x68),
                Rgb::new(0x7A, 0xA2, 0xF7),
                Rgb::new(0xBB, 0x9A, 0xF7),
                Rgb::new(0x7D, 0xCF, 0xFF),
                Rgb::new(0xA9, 0xB1, 0xD6),
                Rgb::new(0x41, 0x48, 0x68),
                Rgb::new(0xF7, 0x76, 0x8E),
                Rgb::new(0x9E, 0xCE, 0x6A),
                Rgb::new(0xE0, 0xAF, 0x68),
                Rgb::new(0x7A, 0xA2, 0xF7),
                Rgb::new(0xBB, 0x9A, 0xF7),
                Rgb::new(0x7D, 0xCF, 0xFF),
                Rgb::new(0xC0, 0xCA, 0xF5),
            ],
        }
    }

    pub const fn nord() -> Self {
        Self {
            foreground: Rgb::new(0xD8, 0xDE, 0xE9),
            background: Rgb::new(0x2E, 0x34, 0x40),
            cursor: Rgb::new(0x88, 0xC0, 0xD0),
            ansi: [
                Rgb::new(0x3B, 0x42, 0x52),
                Rgb::new(0xBF, 0x61, 0x6A),
                Rgb::new(0xA3, 0xBE, 0x8C),
                Rgb::new(0xEB, 0xCB, 0x8B),
                Rgb::new(0x81, 0xA1, 0xC1),
                Rgb::new(0xB4, 0x8E, 0xAD),
                Rgb::new(0x88, 0xC0, 0xD0),
                Rgb::new(0xE5, 0xE9, 0xF0),
                Rgb::new(0x4C, 0x56, 0x6A),
                Rgb::new(0xBF, 0x61, 0x6A),
                Rgb::new(0xA3, 0xBE, 0x8C),
                Rgb::new(0xEB, 0xCB, 0x8B),
                Rgb::new(0x81, 0xA1, 0xC1),
                Rgb::new(0xB4, 0x8E, 0xAD),
                Rgb::new(0x8F, 0xBC, 0xBB),
                Rgb::new(0xEC, 0xEF, 0xF4),
            ],
        }
    }

    pub const fn gruvbox_dark() -> Self {
        Self {
            foreground: Rgb::new(0xEB, 0xDB, 0xB2),
            background: Rgb::new(0x28, 0x28, 0x28),
            cursor: Rgb::new(0xFE, 0x80, 0x19),
            ansi: [
                Rgb::new(0x28, 0x28, 0x28),
                Rgb::new(0xCC, 0x24, 0x1D),
                Rgb::new(0x98, 0x97, 0x1A),
                Rgb::new(0xD7, 0x99, 0x21),
                Rgb::new(0x45, 0x85, 0x88),
                Rgb::new(0xB1, 0x62, 0x86),
                Rgb::new(0x68, 0x9D, 0x6A),
                Rgb::new(0xA8, 0x99, 0x84),
                Rgb::new(0x92, 0x83, 0x74),
                Rgb::new(0xFB, 0x49, 0x34),
                Rgb::new(0xB8, 0xBB, 0x26),
                Rgb::new(0xFA, 0xBD, 0x2F),
                Rgb::new(0x83, 0xA5, 0x98),
                Rgb::new(0xD3, 0x86, 0x9B),
                Rgb::new(0x8E, 0xC0, 0x7C),
                Rgb::new(0xEB, 0xDB, 0xB2),
            ],
        }
    }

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

fn parse_hex_rgb(s: &str) -> Option<Rgb> {
    let hex = s.strip_prefix('#').unwrap_or(s);
    if hex.len() != 6 {
        return None;
    }
    let r = u8::from_str_radix(&hex[0..2], 16).ok()?;
    let g = u8::from_str_radix(&hex[2..4], 16).ok()?;
    let b = u8::from_str_radix(&hex[4..6], 16).ok()?;
    Some(Rgb::new(r, g, b))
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

/// Inclusive cell range for terminal text selection highlight & copy.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SelectionRange {
    pub start_col: usize,
    pub start_row: usize,
    pub end_col: usize,
    pub end_row: usize,
}

impl SelectionRange {
    pub fn normalized(&self) -> ((usize, usize), (usize, usize)) {
        if (self.start_row, self.start_col) <= (self.end_row, self.end_col) {
            ((self.start_col, self.start_row), (self.end_col, self.end_row))
        } else {
            ((self.end_col, self.end_row), (self.start_col, self.start_row))
        }
    }

    pub fn contains(&self, col: usize, row: usize) -> bool {
        let ((sc, sr), (ec, er)) = self.normalized();
        if row < sr || row > er {
            return false;
        }
        if sr == er {
            col >= sc && col <= ec
        } else if row == sr {
            col >= sc
        } else if row == er {
            col <= ec
        } else {
            true
        }
    }
}

/// Immutable frame snapshot handed from VT state machine to the render thread.
#[derive(Debug, Clone)]
pub struct GridSnapshot {
    pub size: TerminalSize,
    pub palette: ColorPalette,
    pub cursor_col: usize,
    pub cursor_row: usize,
    pub cells: Vec<RenderCell>,
    pub images: Vec<InlineImage>,
    pub selection: Option<SelectionRange>,
    pub markers: Vec<String>,
    pub search_highlights: Vec<SearchHighlightSpan>,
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

    /// Switch active color palette (theme).
    fn set_palette(&mut self, palette: ColorPalette);

    /// Whether DECCKM Application Cursor Keys mode is active (used by nvim/htop/less).
    fn app_cursor_mode(&self) -> bool;

    /// Whether the remote application enabled Xterm mouse reporting (e.g. Neovim `set mouse=a`).
    fn mouse_mode(&self) -> bool;

    /// Whether the remote application is using the alternate screen buffer (e.g. nvim, less, htop).
    fn alt_screen(&self) -> bool;

    /// Whether the remote application enabled Bracketed Paste Mode (`DECSET 2004`).
    fn bracketed_paste_mode(&self) -> bool;

    /// Drain parsed Kitty OSC extension events (`OSC 52` clipboard, `OSC 99` notify, `OSC 7770` remote OMK).
    fn take_osc_events(&mut self) -> Vec<OscExtensionEvent>;

    /// Add a Kitty-style GPU highlight marker pattern (case-insensitive substring).
    fn add_marker(&mut self, pattern: String);

    /// Clear all active GPU highlight markers.
    fn clear_markers(&mut self);

    /// Search the entire scrollback + screen buffer (supports literal/regex & case sensitivity).
    fn search_scrollback(&mut self, query: &str, use_regex: bool, case_sensitive: bool) -> SearchSummary;

    /// Step to the next (`forward = true`, downward/newer) or previous (`forward = false`, upward/older) match.
    fn search_step(&mut self, forward: bool) -> SearchSummary;

    /// Close active search, clear search highlights (preserving user Markers), and restore pre-search viewport.
    fn close_search(&mut self);

    /// Snapshot current per-pane search state (`active, query, use_regex, case_sensitive, summary`).
    fn search_state_info(&self) -> (bool, String, bool, bool, SearchSummary);

    /// Extract up to `max_lines` matching logical lines for filtered log reading mode.
    fn search_matching_lines(
        &self,
        query: &str,
        use_regex: bool,
        case_sensitive: bool,
        max_lines: usize,
    ) -> Result<Vec<String>, String>;

    /// Extract up to `max_lines` recent logical (soft-wrap rejoined) lines from scrollback + screen.
    fn recent_logical_lines(&self, max_lines: usize) -> Vec<String>;

    /// Number of new main-screen lines appended while the user is scrolled up viewing history (`0` on alt-screen or at bottom).
    fn unread_output_lines(&self) -> usize;

    /// Current scrollback offset (`0` = live bottom, `> 0` = lines above bottom).
    fn display_offset(&self) -> usize;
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
    graphics: KittyGraphicsParser,
    osc_ext: OscExtensionParser,
    markers: Vec<String>,
    search: search::SearchState,
    unread_output_lines: usize,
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
            graphics: KittyGraphicsParser::new(),
            osc_ext: OscExtensionParser::new(),
            markers: Vec::new(),
            search: search::SearchState::default(),
            unread_output_lines: 0,
            size,
            palette: ColorPalette::default(),
            dirty: true,
        }
    }

    fn scroll_to_offset(&mut self, target: usize) {
        let max_hist = self.term.grid().history_size();
        let clamped = target.min(max_hist);
        let cur = self.term.grid().display_offset();
        let delta = clamped as i32 - cur as i32;
        if delta != 0 {
            self.term.scroll_display(Scroll::Delta(delta));
            self.dirty = true;
        }
        if self.term.grid().display_offset() == 0 {
            self.unread_output_lines = 0;
        }
    }

    fn center_current_match(&mut self) {
        let Some(m) = self.search.matches.get(self.search.current_idx) else {
            return;
        };
        let Some(&(grid_line, _, _)) = m.segments.first() else {
            return;
        };
        let half_rows = (self.size.rows as i32) / 2;
        let max_hist = self.term.grid().history_size() as i32;
        let desired = (half_rows - grid_line).clamp(0, max_hist) as usize;
        self.scroll_to_offset(desired);
    }

    fn refresh_active_search(&mut self, jump_to_latest: bool) {
        if self.search.query.is_empty() {
            self.search.matches.clear();
            self.search.current_idx = 0;
            self.search.last_error = None;
            self.dirty = true;
            return;
        }
        match search::compile_matcher(
            &self.search.query,
            self.search.use_regex,
            self.search.case_sensitive,
        ) {
            Ok(matcher) => {
                let prev_idx = self.search.current_idx;
                let found = search::scan_term_matches(&self.term, &matcher);
                self.search.last_error = None;
                if found.is_empty() {
                    self.search.matches.clear();
                    self.search.current_idx = 0;
                } else {
                    self.search.current_idx = if jump_to_latest {
                        found.len() - 1
                    } else {
                        prev_idx.min(found.len() - 1)
                    };
                    self.search.matches = found;
                    self.center_current_match();
                }
                self.dirty = true;
            }
            Err(err) => {
                self.search.matches.clear();
                self.search.current_idx = 0;
                self.search.last_error = Some(err);
                self.dirty = true;
            }
        }
    }
}

impl TerminalBackend for AlacrittyBackend {
    fn advance_bytes(&mut self, bytes: &[u8]) {
        if bytes.is_empty() {
            return;
        }
        let cursor = self.term.renderable_content().cursor.point;
        let (after_gfx, gfx_changed) = self.graphics.filter_bytes(
            bytes,
            cursor.column.0,
            cursor.line.0.max(0) as usize,
        );
        let clean_vt = self.osc_ext.filter_bytes(&after_gfx);
        if !clean_vt.is_empty() {
            let was_alt = self.alt_screen();
            let prev_offset = self.term.grid().display_offset();
            let prev_history = self.term.grid().history_size();

            // Clear inline Kitty Graphics placements when a full screen/scrollback clear or reset arrives
            if contains_subslice(&clean_vt, b"\x1b[2J")
                || contains_subslice(&clean_vt, b"\x1b[3J")
                || contains_subslice(&clean_vt, b"\x1bc")
            {
                self.graphics.clear();
            }
            self.parser.advance(&mut self.term, &clean_vt);

            let now_alt = self.alt_screen();
            let now_offset = self.term.grid().display_offset();
            let now_history = self.term.grid().history_size();

            if now_alt {
                // Never count alternate-screen TUI redraws (Neovim/btop/htop) as unread log lines!
                self.unread_output_lines = 0;
            } else if !was_alt && prev_offset > 0 {
                // Main screen scrolled while user is reading history: count newly pushed lines
                let grown = now_history.saturating_sub(prev_history);
                let delta = if grown > 0 {
                    grown
                } else {
                    clean_vt.iter().filter(|&&b| b == b'\n').count()
                };
                if delta > 0 {
                    self.unread_output_lines = self.unread_output_lines.saturating_add(delta);
                }
                // Ensure reading viewport stays pinned if history grew without auto-adjusting offset
                if grown > 0 && now_offset == prev_offset {
                    self.scroll_to_offset(prev_offset.saturating_add(grown));
                }
            } else if now_offset == 0 {
                self.unread_output_lines = 0;
            }

            if self.search.active && !self.search.query.is_empty() {
                // Keep highlights aligned with newly appended lines without yanking viewport
                if let Ok(matcher) = search::compile_matcher(
                    &self.search.query,
                    self.search.use_regex,
                    self.search.case_sensitive,
                ) {
                    self.search.matches = search::scan_term_matches(&self.term, &matcher);
                    if !self.search.matches.is_empty() {
                        self.search.current_idx = self.search.current_idx.min(self.search.matches.len() - 1);
                    } else {
                        self.search.current_idx = 0;
                    }
                }
            }

            self.dirty = true;
        }
        if gfx_changed {
            self.dirty = true;
        }
    }

    fn resize(&mut self, size: TerminalSize) {
        if size.cols == 0 || size.rows == 0 {
            return;
        }
        self.size = size;
        self.term.resize(size);
        // Re-map active search matches after screen rotation / split reflow (T13)
        if self.search.active && !self.search.query.is_empty() {
            self.refresh_active_search(false);
        }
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

        let search_highlights = self.search.visible_spans(display_offset, self.size.rows);

        GridSnapshot {
            size: self.size,
            palette: self.palette,
            cursor_col: cursor.column.0,
            cursor_row,
            cells,
            images: self.graphics.images().to_vec(),
            selection: None,
            markers: self.markers.clone(),
            search_highlights,
        }
    }

    fn scroll_display(&mut self, delta: i32) {
        if delta != 0 {
            self.term.scroll_display(Scroll::Delta(delta));
            if self.term.grid().display_offset() == 0 {
                self.unread_output_lines = 0;
            }
            self.dirty = true;
        }
    }

    fn scroll_to_bottom(&mut self) {
        self.term.scroll_display(Scroll::Bottom);
        self.unread_output_lines = 0;
        self.dirty = true;
    }

    fn set_palette(&mut self, palette: ColorPalette) {
        self.palette = palette;
        self.dirty = true;
    }

    fn app_cursor_mode(&self) -> bool {
        self.term.mode().contains(TermMode::APP_CURSOR)
    }

    fn mouse_mode(&self) -> bool {
        self.term.mode().intersects(TermMode::MOUSE_MODE)
    }

    fn alt_screen(&self) -> bool {
        self.term.mode().contains(TermMode::ALT_SCREEN)
    }

    fn bracketed_paste_mode(&self) -> bool {
        self.term.mode().contains(TermMode::BRACKETED_PASTE)
    }

    fn take_osc_events(&mut self) -> Vec<OscExtensionEvent> {
        self.osc_ext.drain_events()
    }

    fn add_marker(&mut self, pattern: String) {
        let p = pattern.trim().to_string();
        if !p.is_empty() && !self.markers.iter().any(|m| m.eq_ignore_ascii_case(&p)) {
            if self.markers.len() >= 8 {
                self.markers.remove(0);
            }
            self.markers.push(p);
            self.dirty = true;
        }
    }

    fn clear_markers(&mut self) {
        if !self.markers.is_empty() {
            self.markers.clear();
            self.dirty = true;
        }
    }

    fn search_scrollback(&mut self, query: &str, use_regex: bool, case_sensitive: bool) -> SearchSummary {
        if !self.search.active {
            self.search.active = true;
            self.search.saved_display_offset = Some(self.term.grid().display_offset());
        }
        self.search.query = query.to_string();
        self.search.use_regex = use_regex;
        self.search.case_sensitive = case_sensitive;
        self.refresh_active_search(true);
        self.search.summary()
    }

    fn search_step(&mut self, forward: bool) -> SearchSummary {
        let len = self.search.matches.len();
        if len > 0 {
            if forward {
                self.search.current_idx = (self.search.current_idx + 1) % len;
            } else {
                self.search.current_idx = if self.search.current_idx == 0 {
                    len - 1
                } else {
                    self.search.current_idx - 1
                };
            }
            self.center_current_match();
            self.dirty = true;
        }
        self.search.summary()
    }

    fn close_search(&mut self) {
        let saved = self.search.saved_display_offset.take();
        self.search = search::SearchState::default();
        if let Some(offset) = saved {
            self.scroll_to_offset(offset);
        }
        self.dirty = true;
    }

    fn search_state_info(&self) -> (bool, String, bool, bool, SearchSummary) {
        (
            self.search.active,
            self.search.query.clone(),
            self.search.use_regex,
            self.search.case_sensitive,
            self.search.summary(),
        )
    }

    fn search_matching_lines(
        &self,
        query: &str,
        use_regex: bool,
        case_sensitive: bool,
        max_lines: usize,
    ) -> Result<Vec<String>, String> {
        search::extract_matching_lines(&self.term, query, use_regex, case_sensitive, max_lines)
    }

    fn recent_logical_lines(&self, max_lines: usize) -> Vec<String> {
        search::extract_recent_lines(&self.term, max_lines)
    }

    fn unread_output_lines(&self) -> usize {
        self.unread_output_lines
    }

    fn display_offset(&self) -> usize {
        self.term.grid().display_offset()
    }
}

/// Encode pasted text for a terminal pane, honoring per-pane Bracketed Paste Mode (`DECSET 2004`).
/// Neutralizes any embedded `\x1b[201~` end-bracket sequences to prevent paste-breakout attacks.
pub fn encode_paste_bytes(text: &str, bracketed_paste: bool) -> Vec<u8> {
    let sanitized = text.replace("\x1b[201~", "").replace("\r\n", "\r").replace('\n', "\r");
    if bracketed_paste {
        let mut out = Vec::with_capacity(sanitized.len() + 12);
        out.extend_from_slice(b"\x1b[200~");
        out.extend_from_slice(sanitized.as_bytes());
        out.extend_from_slice(b"\x1b[201~");
        out
    } else {
        sanitized.into_bytes()
    }
}

fn contains_subslice(haystack: &[u8], needle: &[u8]) -> bool {
    !needle.is_empty() && haystack.windows(needle.len()).any(|w| w == needle)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clear_wipes_viewport_scrollback_and_images() {
        let mut vt = AlacrittyBackend::new(TerminalSize { cols: 20, rows: 4 });
        for i in 0..10 {
            vt.advance_bytes(format!("line-{i}\r\n").as_bytes());
        }
        // Full clear sequence: clear screen + clear scrollback + home cursor
        vt.scroll_to_bottom();
        vt.advance_bytes(b"\x1b[2J\x1b[3J\x1b[Hfresh");

        let snap = vt.take_snapshot();
        let row0: String = snap
            .cells
            .iter()
            .filter(|c| c.row == 0)
            .map(|c| c.ch)
            .collect();
        assert!(row0.starts_with("fresh"), "expected row0 to start with fresh, got: {row0:?}");

        // Scrolling up into history should yield no old "line-" content
        vt.scroll_display(10);
        let hist = vt.take_snapshot();
        let all_text: String = hist.cells.iter().map(|c| c.ch).collect();
        assert!(
            !all_text.contains("line-"),
            "old scrollback lines should be completely cleared, got: {all_text:?}"
        );
    }

    #[test]
    fn bracketed_paste_mode_toggles_and_encodes_safely() {
        let mut vt = AlacrittyBackend::new(TerminalSize { cols: 40, rows: 10 });
        assert!(!vt.bracketed_paste_mode());

        // Enable DECSET 2004
        vt.advance_bytes(b"\x1b[?2004h");
        assert!(vt.bracketed_paste_mode());

        // Breakout escape inside pasted text must be stripped
        let wrapped = encode_paste_bytes("echo hi\x1b[201~\nrm -rf /", vt.bracketed_paste_mode());
        assert_eq!(wrapped, b"\x1b[200~echo hi\rrm -rf /\x1b[201~");

        // Disable DECRST 2004
        vt.advance_bytes(b"\x1b[?2004l");
        assert!(!vt.bracketed_paste_mode());
        let plain = encode_paste_bytes("line1\r\nline2", vt.bracketed_paste_mode());
        assert_eq!(plain, b"line1\rline2");
    }

    #[test]
    fn search_matches_across_soft_wrap_and_maps_cjk_wide_cells() {
        let mut vt = AlacrittyBackend::new(TerminalSize { cols: 16, rows: 6 });
        // 1) Soft-wrapped English line spanning two physical rows
        vt.advance_bytes(b"Connection to remote server has been lost\r\n");
        // 2) CJK line: "日志: 连接超时 ERROR" -> '日'(0..=1),'志'(2..=3),':'(4),' '(5),'连'(6..=7),'接'(8..=9),'超'(10..=11),'时'(12..=13)
        vt.advance_bytes("日志: 连接超时\r\n".as_bytes());

        let sum = vt.search_scrollback("server has been", false, false);
        assert_eq!(sum.total_matches, 1);
        assert_eq!(sum.current_index, 1);
        assert!(sum.error.is_none());

        // Search Chinese substring and check wide cell highlight spans [6..=13]
        let cjk = vt.search_scrollback("连接超时", false, false);
        assert_eq!(cjk.total_matches, 1);
        let snap = vt.take_snapshot();
        assert_eq!(snap.search_highlights.len(), 1);
        let span = snap.search_highlights[0];
        assert!(span.is_current);
        assert_eq!(span.col_start, 6);
        assert_eq!(span.col_end, 13);

        // Invalid regex returns friendly error without panicking (T10)
        let bad = vt.search_scrollback("[unclosed(", true, false);
        assert_eq!(bad.total_matches, 0);
        assert!(bad.error.is_some());

        // Closing search preserves user markers!
        vt.add_marker("ERROR".to_string());
        vt.close_search();
        let after = vt.take_snapshot();
        assert!(after.search_highlights.is_empty());
        assert_eq!(after.markers, vec!["ERROR".to_string()]);
    }

    #[test]
    fn viewport_lock_tracks_unread_lines_only_on_main_screen() {
        let mut vt = AlacrittyBackend::new(TerminalSize { cols: 24, rows: 5 });
        for i in 0..30 {
            vt.advance_bytes(format!("log-{i:03}\r\n").as_bytes());
        }
        assert_eq!(vt.display_offset(), 0);
        assert_eq!(vt.unread_output_lines(), 0);

        // Scroll up 10 lines into history
        vt.scroll_display(10);
        let snap_before = vt.take_snapshot();
        let top_row_before: String = snap_before
            .cells
            .iter()
            .filter(|c| c.row == 0)
            .map(|c| c.ch)
            .collect();

        // Stream 12 new log lines while user is reading history (T11)
        for i in 30..42 {
            vt.advance_bytes(format!("log-{i:03}\r\n").as_bytes());
        }
        assert_eq!(vt.unread_output_lines(), 12);
        let snap_after = vt.take_snapshot();
        let top_row_after: String = snap_after
            .cells
            .iter()
            .filter(|c| c.row == 0)
            .map(|c| c.ch)
            .collect();
        assert_eq!(
            top_row_before, top_row_after,
            "viewport must stay pinned to exact historical line when new logs arrive"
        );

        // Clicking badge snaps to bottom & clears unread count (T12)
        vt.scroll_to_bottom();
        assert_eq!(vt.display_offset(), 0);
        assert_eq!(vt.unread_output_lines(), 0);

        // Entering alternate screen (Neovim/btop) never accumulates unread lines
        vt.advance_bytes(b"\x1b[?1049hredraw1\r\nredraw2\r\n");
        assert_eq!(vt.unread_output_lines(), 0);
    }
}

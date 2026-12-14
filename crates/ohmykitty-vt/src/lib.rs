//! Terminal emulation state machine abstraction.
//!
//! MVP implements [`TerminalBackend`] via `alacritty_terminal`, with extension hooks
//! reserved for Kitty Graphics (APC) and Kitty Keyboard (CSI) protocols.

use alacritty_terminal::event::{Event, EventListener};
use alacritty_terminal::grid::Dimensions;
use alacritty_terminal::term::{Config, Term};
use alacritty_terminal::vte::ansi;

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

/// Platform-agnostic snapshot of a single terminal cell for the GPU renderer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RenderCell {
    pub col: usize,
    pub row: usize,
    pub ch: char,
    pub fg: Rgb,
    pub bg: Rgb,
    pub wide: bool,
}

/// Immutable frame snapshot handed from VT state machine to the render thread.
#[derive(Debug, Clone)]
pub struct GridSnapshot {
    pub size: TerminalSize,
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
    dirty: bool,
}

impl AlacrittyBackend {
    pub fn new(size: TerminalSize) -> Self {
        let term = Term::new(Config::default(), &size, NoopEventListener);
        Self {
            term,
            parser: ansi::Processor::new(),
            size,
            dirty: true,
        }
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
        let cursor = content.cursor.point;
        let mut cells = Vec::with_capacity(self.size.cols * self.size.rows);

        for indexed in content.display_iter {
            let line = indexed.point.line.0;
            if line < 0 {
                continue;
            }
            cells.push(RenderCell {
                col: indexed.point.column.0,
                row: line as usize,
                ch: indexed.cell.c,
                fg: Rgb {
                    r: 220,
                    g: 224,
                    b: 232,
                },
                bg: Rgb {
                    r: 24,
                    g: 24,
                    b: 37,
                },
                wide: indexed
                    .cell
                    .flags
                    .contains(alacritty_terminal::term::cell::Flags::WIDE_CHAR),
            });
        }

        GridSnapshot {
            size: self.size,
            cursor_col: cursor.column.0,
            cursor_row: cursor.line.0.max(0) as usize,
            cells,
        }
    }
}

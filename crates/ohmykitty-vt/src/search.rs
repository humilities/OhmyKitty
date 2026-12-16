//! Scrollback search engine with logical soft-wrap matching, regex/case-sensitivity,
//! and exact CJK / Emoji / wide-character cell coordinate mapping.

use alacritty_terminal::grid::Dimensions;
use alacritty_terminal::index::{Column, Line};
use alacritty_terminal::term::cell::Flags;
use alacritty_terminal::Term;
use regex_automata::meta::Regex;
use regex_automata::util::syntax;

const MAX_MATCHES: usize = 10_000;

/// A highlighted match span on a visible screen row (`col_start..=col_end`, inclusive).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SearchHighlightSpan {
    pub row: usize,
    pub col_start: usize,
    pub col_end: usize,
    pub is_current: bool,
}

/// Summary returned to UI after running or stepping through a scrollback search.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SearchSummary {
    pub total_matches: usize,
    /// 1-based index of the current highlighted match (`0` when `total_matches == 0`).
    pub current_index: usize,
    pub error: Option<String>,
}

#[derive(Debug, Clone)]
pub(crate) struct GridMatch {
    /// Physical row spans `(grid_line, col_start, col_end_inclusive)`.
    pub segments: Vec<(i32, usize, usize)>,
}

#[derive(Debug, Default)]
pub(crate) struct SearchState {
    pub active: bool,
    pub query: String,
    pub use_regex: bool,
    pub case_sensitive: bool,
    pub matches: Vec<GridMatch>,
    pub current_idx: usize,
    pub saved_display_offset: Option<usize>,
    pub last_error: Option<String>,
}

impl SearchState {
    pub fn summary(&self) -> SearchSummary {
        SearchSummary {
            total_matches: self.matches.len(),
            current_index: if self.matches.is_empty() {
                0
            } else {
                self.current_idx + 1
            },
            error: self.last_error.clone(),
        }
    }

    pub fn visible_spans(&self, display_offset: i32, screen_rows: usize) -> Vec<SearchHighlightSpan> {
        if !self.active || self.matches.is_empty() {
            return Vec::new();
        }
        let mut out = Vec::new();
        let rows_i32 = screen_rows as i32;
        for (idx, m) in self.matches.iter().enumerate() {
            let is_current = idx == self.current_idx;
            for &(grid_line, col_start, col_end) in &m.segments {
                let screen_row = grid_line + display_offset;
                if screen_row >= 0 && screen_row < rows_i32 {
                    out.push(SearchHighlightSpan {
                        row: screen_row as usize,
                        col_start,
                        col_end,
                        is_current,
                    });
                }
            }
        }
        out
    }
}

#[derive(Clone, Copy)]
struct CellOrigin {
    byte_off: usize,
    grid_line: i32,
    col: usize,
    wide: bool,
}

/// Compile a regex or escaped literal pattern cleanly (never panics on invalid user regex).
pub(crate) fn compile_matcher(
    query: &str,
    use_regex: bool,
    case_sensitive: bool,
) -> Result<Regex, String> {
    let pattern = if use_regex {
        query.to_string()
    } else {
        regex_syntax::escape(query)
    };
    Regex::builder()
        .syntax(syntax::Config::new().case_insensitive(!case_sensitive))
        .build(&pattern)
        .map_err(|e| format!("Invalid regex: {e}"))
}

/// Scan the entire scrollback + active screen of `term`, merging `WRAPLINE`-connected rows
/// into logical lines and mapping UTF-8 byte matches back to exact `(grid_line, col)` spans.
pub(crate) fn scan_term_matches<T>(
    term: &Term<T>,
    matcher: &Regex,
) -> Vec<GridMatch> {
    let grid = term.grid();
    let history_size = grid.history_size() as i32;
    let screen_lines = grid.screen_lines() as i32;
    let cols = grid.columns();
    if cols == 0 || screen_lines <= 0 {
        return Vec::new();
    }

    let mut matches: Vec<GridMatch> = Vec::new();
    let mut logical_text = String::with_capacity(cols * 2);
    let mut origins: Vec<CellOrigin> = Vec::with_capacity(cols * 2);

    let mut line_i = -history_size;
    while line_i < screen_lines && matches.len() < MAX_MATCHES {
        logical_text.clear();
        origins.clear();

        // Collect one logical line across any soft-wrapped physical rows (`Flags::WRAPLINE`).
        loop {
            let row = &grid[Line(line_i)];
            let wrapped = row[Column(cols - 1)].flags.contains(Flags::WRAPLINE)
                && (line_i + 1) < screen_lines;

            let row_end = if wrapped {
                cols
            } else {
                // Trim trailing blank cells on the final physical row of a logical line.
                let mut end = cols;
                while end > 0 {
                    let cell = &row[Column(end - 1)];
                    if !cell.flags.contains(Flags::WIDE_CHAR_SPACER)
                        && (cell.c == ' ' || cell.c == '\0')
                    {
                        end -= 1;
                    } else {
                        break;
                    }
                }
                end
            };

            for col in 0..row_end {
                let cell = &row[Column(col)];
                if cell.flags.contains(Flags::WIDE_CHAR_SPACER) {
                    continue;
                }
                let ch = if cell.c == '\0' { ' ' } else { cell.c };
                let wide = cell.flags.contains(Flags::WIDE_CHAR);
                origins.push(CellOrigin {
                    byte_off: logical_text.len(),
                    grid_line: line_i,
                    col,
                    wide,
                });
                logical_text.push(ch);
            }

            line_i += 1;
            if !wrapped || line_i >= screen_lines {
                break;
            }
        }

        if logical_text.is_empty() {
            continue;
        }

        for m in matcher.find_iter(&logical_text) {
            if m.start() >= m.end() {
                continue;
            }
            let start_idx = origins.partition_point(|o| o.byte_off < m.start());
            if start_idx >= origins.len() {
                continue;
            }

            let mut segments: Vec<(i32, usize, usize)> = Vec::new();
            for o in &origins[start_idx..] {
                if o.byte_off >= m.end() {
                    break;
                }
                let cell_end_col = if o.wide {
                    (o.col + 1).min(cols - 1)
                } else {
                    o.col
                };
                if let Some(last) = segments.last_mut() {
                    if last.0 == o.grid_line && o.col <= last.2 + 1 {
                        last.2 = last.2.max(cell_end_col);
                        continue;
                    }
                }
                segments.push((o.grid_line, o.col, cell_end_col));
            }

            if !segments.is_empty() {
                matches.push(GridMatch { segments });
                if matches.len() >= MAX_MATCHES {
                    break;
                }
            }
        }
    }

    matches
}

/// Extract up to `max_lines` matching logical lines (newest-last) for Log Filter View (Sprint 4D).
pub(crate) fn extract_matching_lines<T>(
    term: &Term<T>,
    query: &str,
    use_regex: bool,
    case_sensitive: bool,
    max_lines: usize,
) -> Result<Vec<String>, String> {
    if query.is_empty() {
        return Ok(Vec::new());
    }
    let matcher = compile_matcher(query, use_regex, case_sensitive)?;
    let grid = term.grid();
    let cols = grid.columns();
    let screen_lines = grid.screen_lines() as i32;
    let history_size = grid.history_size() as i32;
    if cols == 0 || screen_lines <= 0 {
        return Ok(Vec::new());
    }

    let mut matched: Vec<String> = Vec::new();
    let mut line_i = -history_size;
    while line_i < screen_lines {
        let mut logical_text = String::new();
        loop {
            let row = &grid[Line(line_i)];
            let mut last_non_space = 0usize;
            for col in 0..cols {
                let cell = &row[Column(col)];
                if cell.flags.contains(Flags::WIDE_CHAR_SPACER) {
                    continue;
                }
                if cell.c != ' ' && cell.c != '\0' {
                    last_non_space = col + 1;
                }
            }
            let wrapped = row[Column(cols - 1)].flags.contains(Flags::WRAPLINE);
            let limit = if wrapped { cols } else { last_non_space };
            for col in 0..limit {
                let cell = &row[Column(col)];
                if cell.flags.contains(Flags::WIDE_CHAR_SPACER) {
                    continue;
                }
                let ch = if cell.c == '\0' { ' ' } else { cell.c };
                logical_text.push(ch);
            }
            line_i += 1;
            if !wrapped || line_i >= screen_lines {
                break;
            }
        }
        let trimmed = logical_text.trim_end();
        if !trimmed.is_empty() && matcher.is_match(trimmed) {
            matched.push(trimmed.to_string());
        }
    }

    if matched.len() > max_lines {
        let skip = matched.len() - max_lines;
        matched.drain(0..skip);
    }
    Ok(matched)
}

/// Extract the most recent `max_lines` logical (soft-wrap rejoined) lines from scrollback + screen.
/// Used by UX-3 Native AI Markdown Reading Mode and Prompt Template context attachment.
pub fn extract_recent_lines<T>(term: &Term<T>, max_lines: usize) -> Vec<String> {
    let cap = max_lines.clamp(1, 400);
    let grid = term.grid();
    let cols = grid.columns();
    let screen_lines = grid.screen_lines() as i32;
    let history_size = grid.history_size() as i32;
    if cols == 0 || screen_lines <= 0 {
        return Vec::new();
    }

    let mut out: Vec<String> = Vec::new();
    let start_line = (-history_size).max(screen_lines - (cap as i32) * 3);
    let mut line_i = start_line;
    while line_i < screen_lines {
        let mut logical_text = String::new();
        loop {
            let row = &grid[Line(line_i)];
            let mut last_non_space = 0usize;
            for col in 0..cols {
                let cell = &row[Column(col)];
                if cell.flags.contains(Flags::WIDE_CHAR_SPACER) {
                    continue;
                }
                if cell.c != ' ' && cell.c != '\0' {
                    last_non_space = col + 1;
                }
            }
            let wrapped = row[Column(cols - 1)].flags.contains(Flags::WRAPLINE);
            let limit = if wrapped { cols } else { last_non_space };
            for col in 0..limit {
                let cell = &row[Column(col)];
                if cell.flags.contains(Flags::WIDE_CHAR_SPACER) {
                    continue;
                }
                let ch = if cell.c == '\0' { ' ' } else { cell.c };
                logical_text.push(ch);
            }
            line_i += 1;
            if !wrapped || line_i >= screen_lines {
                break;
            }
        }
        out.push(logical_text.trim_end().to_string());
    }

    while out.last().is_some_and(|l| l.is_empty()) {
        out.pop();
    }
    if out.len() > cap {
        let skip = out.len() - cap;
        out.drain(0..skip);
    }
    out
}

/// Structured command block extracted from terminal history (UX-4 Warp-style optional block view).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CommandBlockItem {
    pub command: String,
    pub output: String,
    pub line_count: usize,
}

fn split_prompt_command(line: &str) -> Option<String> {
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return None;
    }
    // Common modern shell prompts: "$ cmd", "❯ cmd", "➜ ~ cmd", "↪ cmd", "user@host:~$ cmd"
    for sep in ["$ ", "❯ ", "↪ ", "➜ "] {
        if let Some((prefix, rest)) = trimmed.rsplit_once(sep) {
            let cmd = rest.trim();
            if cmd.is_empty() {
                continue;
            }
            // Reject obvious prose/code lines where '$' is a variable or currency
            if sep == "$ " && prefix.len() > 48 {
                continue;
            }
            if sep == "➜ " {
                // Oh-My-Zsh: "➜  ~ git status" -> strip short dir token before command
                let mut parts = cmd.splitn(2, ' ');
                let first = parts.next().unwrap_or("");
                if let Some(after) = parts.next() {
                    if first == "~" || first.starts_with('/') || first.starts_with("~/") || first.starts_with('.') {
                        let c2 = after.trim();
                        if !c2.is_empty() {
                            return Some(c2.to_string());
                        }
                    }
                }
            }
            return Some(cmd.to_string());
        }
    }
    None
}

/// Segment recent logical terminal lines into structured Command Blocks (works out of the box
/// on bash/zsh/fish/starship/ohmykitty prompts even before OSC 133 is configured).
pub fn extract_command_blocks(lines: &[String], max_blocks: usize) -> Vec<CommandBlockItem> {
    let mut blocks: Vec<CommandBlockItem> = Vec::new();
    let mut cur_cmd: Option<String> = None;
    let mut cur_out: Vec<String> = Vec::new();

    for line in lines {
        if let Some(cmd) = split_prompt_command(line) {
            if let Some(prev_cmd) = cur_cmd.take() {
                while cur_out.last().is_some_and(|l| l.trim().is_empty()) {
                    cur_out.pop();
                }
                let line_count = cur_out.len();
                blocks.push(CommandBlockItem {
                    command: prev_cmd,
                    output: cur_out.join("\n"),
                    line_count,
                });
                cur_out.clear();
            }
            cur_cmd = Some(cmd);
        } else if cur_cmd.is_some() {
            cur_out.push(line.clone());
        }
    }

    if let Some(last_cmd) = cur_cmd {
        while cur_out.last().is_some_and(|l| l.trim().is_empty()) {
            cur_out.pop();
        }
        let line_count = cur_out.len();
        blocks.push(CommandBlockItem {
            command: last_cmd,
            output: cur_out.join("\n"),
            line_count,
        });
    }

    let cap = max_blocks.clamp(1, 60);
    if blocks.len() > cap {
        let skip = blocks.len() - cap;
        blocks.drain(0..skip);
    }
    blocks
}

#[cfg(test)]
mod block_tests {
    use super::*;

    #[test]
    fn extracts_command_blocks_from_common_prompts() {
        let lines: Vec<String> = vec![
            "➜  ~ cargo test".into(),
            "running 29 tests".into(),
            "test result: ok.".into(),
            "".into(),
            "rugers@fedora:~/app$ git status".into(),
            "On branch main".into(),
        ];
        let blocks = extract_command_blocks(&lines, 10);
        assert_eq!(blocks.len(), 2);
        assert_eq!(blocks[0].command, "cargo test");
        assert_eq!(blocks[0].line_count, 2);
        assert_eq!(blocks[1].command, "git status");
        assert!(blocks[1].output.contains("On branch main"));
    }
}

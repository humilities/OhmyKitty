//! **OMK-IR** — OhmyKitty's own compiled terminal orchestration DSL & flat bytecode format.
//!
//! Instead of re-parsing shell/config strings at runtime, `.omk` scripts go through a
//! fast two-stage Rust compiler:
//!   `Source -> Lexer/Parser -> Compile-Time Constant Folding & Macro Inlining -> Flat Vec<OmkOp>`
//!
//! Example `.omk` script:
//! ```text
//! let t = "tokyo-night"
//! macro ops {
//!   theme $t
//!   font 34
//!   split h 0.45
//!   mark "ERROR"
//!   send 0 "fastfetch"
//!   send 1 "cal"
//!   notify "Ops layout ready"
//! }
//! run ops
//! ```

use std::collections::HashMap;
use std::time::Instant;

/// Compact, flat VM opcode produced by the OMK compiler (zero runtime parsing!).
#[derive(Debug, Clone, PartialEq)]
pub enum OmkOp {
    SetTheme(String),
    SetFont(f32),
    FontDelta(f32),
    Split { vertical: bool, ratio: Option<f32> },
    CloseSplit,
    NewTab,
    NextTab,
    PrevTab,
    FocusPane(usize),
    SendPane { pane: Option<usize>, text: String },
    Broadcast(bool),
    AddMarker(String),
    ClearMarkers,
    Notify(String),
    CopyClipboard(String),
    ClearScreen,
}

/// Compiled flat bytecode program with compile-time metadata.
#[derive(Debug, Clone)]
pub struct OmkProgram {
    pub ops: Vec<OmkOp>,
    pub compile_micros: u128,
}

impl OmkProgram {
    /// Produce a human-readable disassembly of the compiled flat bytecode.
    pub fn disassemble(&self) -> String {
        let mut out = format!(
            "OMK-IR v1 · {} ops · compiled in {} µs\r\n",
            self.ops.len(),
            self.compile_micros
        );
        for (pc, op) in self.ops.iter().enumerate() {
            let line = match op {
                OmkOp::SetTheme(t) => format!("SET_THEME   \"{t}\""),
                OmkOp::SetFont(px) => format!("SET_FONT    {px:.0}px"),
                OmkOp::FontDelta(d) => format!("FONT_DELTA  {d:+.0}px"),
                OmkOp::Split { vertical, ratio } => {
                    let dir = if *vertical { "H(L|R)" } else { "V(T/B)" };
                    match ratio {
                        Some(r) => format!("SPLIT       {dir} {:.0}%", r * 100.0),
                        None => format!("SPLIT       {dir}"),
                    }
                }
                OmkOp::CloseSplit => "CLOSE_SPLIT".to_string(),
                OmkOp::NewTab => "NEW_TAB".to_string(),
                OmkOp::NextTab => "NEXT_TAB".to_string(),
                OmkOp::PrevTab => "PREV_TAB".to_string(),
                OmkOp::FocusPane(idx) => format!("FOCUS_PANE  #{idx}"),
                OmkOp::SendPane { pane, text } => match pane {
                    Some(p) => format!("SEND_PANE   #{p} \"{text}\""),
                    None => format!("SEND_ACTIVE \"{text}\""),
                },
                OmkOp::Broadcast(on) => format!("BROADCAST   {}", if *on { "ON" } else { "OFF" }),
                OmkOp::AddMarker(pat) => format!("MARK_ADD    \"{pat}\""),
                OmkOp::ClearMarkers => "MARK_CLEAR".to_string(),
                OmkOp::Notify(msg) => format!("NOTIFY      \"{msg}\""),
                OmkOp::CopyClipboard(s) => format!("OSC52_COPY  \"{}\"", s),
                OmkOp::ClearScreen => "CLEAR".to_string(),
            };
            out.push_str(&format!("  {pc:04}  {line}\r\n"));
        }
        out
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CompileError {
    pub line: usize,
    pub message: String,
}

impl std::fmt::Display for CompileError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "line {}: {}", self.line, self.message)
    }
}

/// Compile an `.omk` script into flat, constant-folded, macro-inlined bytecode.
pub fn compile_omk(source: &str) -> Result<OmkProgram, CompileError> {
    let t0 = Instant::now();
    let mut consts: HashMap<String, String> = HashMap::new();
    let mut macros: HashMap<String, Vec<OmkOp>> = HashMap::new();
    let mut ops: Vec<OmkOp> = Vec::new();

    let stmts = split_statements(source)?;
    let mut i = 0usize;
    while i < stmts.len() {
        let (line_no, stmt) = &stmts[i];
        let tokens = tokenize(stmt, *line_no)?;
        if tokens.is_empty() {
            i += 1;
            continue;
        }

        match tokens[0].as_str() {
            "let" => {
                // Syntax: let name = value
                if tokens.len() < 4 || tokens[2] != "=" {
                    return Err(CompileError {
                        line: *line_no,
                        message: "expected `let <name> = <value>`".to_string(),
                    });
                }
                let val = substitute_vars(&tokens[3], &consts, *line_no)?;
                consts.insert(tokens[1].clone(), val);
                i += 1;
            }
            "macro" => {
                // Syntax: macro <name> { <stmt1>; <stmt2>; ... }
                if tokens.len() < 3 {
                    return Err(CompileError {
                        line: *line_no,
                        message: "expected `macro <name> { ... }`".to_string(),
                    });
                }
                let name = tokens[1].clone();
                // Collect body tokens between `{` and `}`
                let mut body_ops = Vec::new();
                if tokens[2] == "{" {
                    // Multi-statement block: check inline statements after `{` or subsequent statements until `}`
                    if tokens.len() > 3 {
                        let inline_rest = tokens[3..].join(" ");
                        let trimmed = inline_rest.trim_end_matches('}').trim();
                        if !trimmed.is_empty() {
                            let sub_toks = tokenize(trimmed, *line_no)?;
                            compile_action(&sub_toks, &consts, &macros, &mut body_ops, *line_no)?;
                        }
                        if tokens.last().map(|s| s.as_str()) == Some("}") {
                            macros.insert(name, body_ops);
                            i += 1;
                            continue;
                        }
                    }
                    i += 1;
                    let mut closed = false;
                    while i < stmts.len() {
                        let (bl, bstmt) = &stmts[i];
                        let btrim = bstmt.trim();
                        if btrim == "}" {
                            closed = true;
                            i += 1;
                            break;
                        }
                        let btoks = tokenize(btrim, *bl)?;
                        if !btoks.is_empty() {
                            compile_action(&btoks, &consts, &macros, &mut body_ops, *bl)?;
                        }
                        i += 1;
                    }
                    if !closed {
                        return Err(CompileError {
                            line: *line_no,
                            message: format!("unclosed macro `{name}` (missing `}}`)"),
                        });
                    }
                    macros.insert(name, body_ops);
                } else {
                    return Err(CompileError {
                        line: *line_no,
                        message: "expected `{` after macro name".to_string(),
                    });
                }
            }
            _ => {
                compile_action(&tokens, &consts, &macros, &mut ops, *line_no)?;
                i += 1;
            }
        }
    }

    Ok(OmkProgram {
        ops,
        compile_micros: t0.elapsed().as_micros(),
    })
}

fn compile_action(
    tokens: &[String],
    consts: &HashMap<String, String>,
    macros: &HashMap<String, Vec<OmkOp>>,
    out: &mut Vec<OmkOp>,
    line: usize,
) -> Result<(), CompileError> {
    if tokens.is_empty() {
        return Ok(());
    }
    let resolved: Vec<String> = tokens
        .iter()
        .map(|t| substitute_vars(t, consts, line))
        .collect::<Result<_, _>>()?;

    match resolved[0].as_str() {
        "run" => {
            let name = resolved.get(1).ok_or_else(|| CompileError {
                line,
                message: "expected macro name after `run`".to_string(),
            })?;
            let expanded = macros.get(name).ok_or_else(|| CompileError {
                line,
                message: format!("unknown macro `{name}`"),
            })?;
            // Compile-time macro inlining -> zero runtime call overhead!
            out.extend(expanded.iter().cloned());
        }
        "repeat" => {
            // Syntax: repeat <count> <macro_name>
            if resolved.len() < 3 {
                return Err(CompileError {
                    line,
                    message: "expected `repeat <count> <macro>`".to_string(),
                });
            }
            let count: usize = resolved[1].parse().map_err(|_| CompileError {
                line,
                message: format!("invalid repeat count `{}`", resolved[1]),
            })?;
            if count > 32 {
                return Err(CompileError {
                    line,
                    message: "repeat count capped at 32 for safety".to_string(),
                });
            }
            let name = &resolved[2];
            let expanded = macros.get(name).ok_or_else(|| CompileError {
                line,
                message: format!("unknown macro `{name}`"),
            })?;
            for _ in 0..count {
                out.extend(expanded.iter().cloned());
            }
        }
        "theme" => {
            let name = resolved.get(1).ok_or_else(|| CompileError {
                line,
                message: "expected theme name (catppuccin|dracula|tokyo-night|nord|gruvbox)"
                    .to_string(),
            })?;
            out.push(OmkOp::SetTheme(name.clone()));
        }
        "font" => {
            let arg = resolved.get(1).ok_or_else(|| CompileError {
                line,
                message: "expected font argument (+|-|reset|22..64)".to_string(),
            })?;
            match arg.as_str() {
                "+" => out.push(OmkOp::FontDelta(3.0)),
                "-" => out.push(OmkOp::FontDelta(-3.0)),
                "reset" => out.push(OmkOp::SetFont(36.0)),
                n => {
                    let px: f32 = n.parse().map_err(|_| CompileError {
                        line,
                        message: format!("invalid font size `{n}`"),
                    })?;
                    out.push(OmkOp::SetFont(px.clamp(22.0, 64.0)));
                }
            }
        }
        "split" => {
            let mode = resolved.get(1).map(|s| s.as_str()).unwrap_or("h");
            match mode {
                "h" | "lr" => {
                    let ratio = parse_optional_ratio(resolved.get(2), line)?;
                    out.push(OmkOp::Split {
                        vertical: true,
                        ratio,
                    });
                }
                "v" | "tb" => {
                    let ratio = parse_optional_ratio(resolved.get(2), line)?;
                    out.push(OmkOp::Split {
                        vertical: false,
                        ratio,
                    });
                }
                "off" | "close" | "single" => out.push(OmkOp::CloseSplit),
                other => {
                    return Err(CompileError {
                        line,
                        message: format!("unknown split mode `{other}` (use h|v|off)"),
                    });
                }
            }
        }
        "tab" => {
            let sub = resolved.get(1).map(|s| s.as_str()).unwrap_or("new");
            match sub {
                "new" => out.push(OmkOp::NewTab),
                "next" => out.push(OmkOp::NextTab),
                "prev" => out.push(OmkOp::PrevTab),
                other => {
                    return Err(CompileError {
                        line,
                        message: format!("unknown tab action `{other}` (use new|next|prev)"),
                    });
                }
            }
        }
        "focus" => {
            let idx: usize = resolved
                .get(1)
                .ok_or_else(|| CompileError {
                    line,
                    message: "expected pane index after `focus`".to_string(),
                })?
                .parse()
                .map_err(|_| CompileError {
                    line,
                    message: "pane index must be a non-negative integer".to_string(),
                })?;
            out.push(OmkOp::FocusPane(idx));
        }
        "send" => {
            // `send <pane_idx> <text>` OR `send <text>`
            if resolved.len() < 2 {
                return Err(CompileError {
                    line,
                    message: "expected `send [pane] <text>`".to_string(),
                });
            }
            if resolved.len() >= 3 {
                if let Ok(p) = resolved[1].parse::<usize>() {
                    out.push(OmkOp::SendPane {
                        pane: Some(p),
                        text: resolved[2..].join(" "),
                    });
                    return Ok(());
                }
            }
            out.push(OmkOp::SendPane {
                pane: None,
                text: resolved[1..].join(" "),
            });
        }
        "broadcast" => {
            let on = match resolved.get(1).map(|s| s.as_str()).unwrap_or("on") {
                "on" | "true" | "1" => true,
                "off" | "false" | "0" => false,
                other => {
                    return Err(CompileError {
                        line,
                        message: format!("expected `on` or `off`, got `{other}`"),
                    });
                }
            };
            out.push(OmkOp::Broadcast(on));
        }
        "mark" => {
            let pat = resolved.get(1).ok_or_else(|| CompileError {
                line,
                message: "expected pattern or `clear` after `mark`".to_string(),
            })?;
            if pat == "clear" || pat == "off" {
                out.push(OmkOp::ClearMarkers);
            } else {
                out.push(OmkOp::AddMarker(pat.clone()));
            }
        }
        "notify" => {
            if resolved.len() < 2 {
                return Err(CompileError {
                    line,
                    message: "expected message after `notify`".to_string(),
                });
            }
            out.push(OmkOp::Notify(resolved[1..].join(" ")));
        }
        "copy" => {
            if resolved.len() < 2 {
                return Err(CompileError {
                    line,
                    message: "expected text after `copy`".to_string(),
                });
            }
            out.push(OmkOp::CopyClipboard(resolved[1..].join(" ")));
        }
        "clear" => out.push(OmkOp::ClearScreen),
        unknown => {
            return Err(CompileError {
                line,
                message: format!("unknown OMK instruction `{unknown}`"),
            });
        }
    }
    Ok(())
}

fn parse_optional_ratio(raw: Option<&String>, line: usize) -> Result<Option<f32>, CompileError> {
    let Some(s) = raw else {
        return Ok(None);
    };
    let v: f32 = s.parse().map_err(|_| CompileError {
        line,
        message: format!("invalid split ratio `{s}` (use 0.2..0.8)"),
    })?;
    if !(0.2..=0.8).contains(&v) {
        return Err(CompileError {
            line,
            message: format!("split ratio `{v}` out of bounds (must be 0.2..0.8)"),
        });
    }
    Ok(Some(v))
}

fn substitute_vars(
    token: &str,
    consts: &HashMap<String, String>,
    line: usize,
) -> Result<String, CompileError> {
    if let Some(var_name) = token.strip_prefix('$') {
        consts.get(var_name).cloned().ok_or_else(|| CompileError {
            line,
            message: format!("undefined constant `${var_name}`"),
        })
    } else {
        Ok(token.to_string())
    }
}

/// Split source into `(line_number, statement)` pairs, honoring `#` comments, quotes,
/// newlines, `;`, and `{` / `}` block delimiters.
fn split_statements(source: &str) -> Result<Vec<(usize, String)>, CompileError> {
    let mut out = Vec::new();
    for (idx, raw_line) in source.lines().enumerate() {
        let line_no = idx + 1;
        let mut cur = String::new();
        let mut in_quotes = false;
        let mut quote_char = '"';
        for ch in raw_line.chars() {
            if in_quotes {
                if ch == quote_char {
                    in_quotes = false;
                }
                cur.push(ch);
            } else {
                match ch {
                    '#' => break,
                    '"' | '\'' => {
                        in_quotes = true;
                        quote_char = ch;
                        cur.push(ch);
                    }
                    ';' => {
                        let t = cur.trim();
                        if !t.is_empty() {
                            out.push((line_no, t.to_string()));
                        }
                        cur.clear();
                    }
                    '{' => {
                        cur.push(' ');
                        cur.push('{');
                        let t = cur.trim();
                        if !t.is_empty() {
                            out.push((line_no, t.to_string()));
                        }
                        cur.clear();
                    }
                    '}' => {
                        let t = cur.trim();
                        if !t.is_empty() {
                            out.push((line_no, t.to_string()));
                        }
                        cur.clear();
                        out.push((line_no, "}".to_string()));
                    }
                    _ => cur.push(ch),
                }
            }
        }
        if in_quotes {
            return Err(CompileError {
                line: line_no,
                message: "unterminated string literal".to_string(),
            });
        }
        let t = cur.trim();
        if !t.is_empty() {
            out.push((line_no, t.to_string()));
        }
    }
    Ok(out)
}

fn tokenize(stmt: &str, line: usize) -> Result<Vec<String>, CompileError> {
    let mut tokens = Vec::new();
    let mut cur = String::new();
    let mut in_quotes = false;
    let mut quote_char = '"';
    let mut chars = stmt.chars().peekable();
    while let Some(ch) = chars.next() {
        if in_quotes {
            if ch == '\\' {
                if let Some(esc) = chars.next() {
                    match esc {
                        'n' => cur.push('\n'),
                        'r' => cur.push('\r'),
                        't' => cur.push('\t'),
                        other => cur.push(other),
                    }
                }
            } else if ch == quote_char {
                in_quotes = false;
            } else {
                cur.push(ch);
            }
        } else if ch == '"' || ch == '\'' {
            in_quotes = true;
            quote_char = ch;
        } else if ch.is_whitespace() {
            if !cur.is_empty() {
                tokens.push(std::mem::take(&mut cur));
            }
        } else {
            cur.push(ch);
        }
    }
    if in_quotes {
        return Err(CompileError {
            line,
            message: "unterminated string literal".to_string(),
        });
    }
    if !cur.is_empty() {
        tokens.push(cur);
    }
    Ok(tokens)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compiles_constants_and_inlines_macros_to_flat_bytecode() {
        let src = r#"
            let t = "tokyo-night"
            macro dev {
                theme $t
                split h 0.40
                mark "ERROR"
                send 0 "fastfetch"
                send 1 "cal"
                notify "Ready"
            }
            run dev
        "#;
        let prog = compile_omk(src).expect("omk compile should succeed");
        assert_eq!(
            prog.ops,
            vec![
                OmkOp::SetTheme("tokyo-night".to_string()),
                OmkOp::Split {
                    vertical: true,
                    ratio: Some(0.40)
                },
                OmkOp::AddMarker("ERROR".to_string()),
                OmkOp::SendPane {
                    pane: Some(0),
                    text: "fastfetch".to_string()
                },
                OmkOp::SendPane {
                    pane: Some(1),
                    text: "cal".to_string()
                },
                OmkOp::Notify("Ready".to_string()),
            ]
        );
        let dis = prog.disassemble();
        assert!(dis.contains("SET_THEME"));
        assert!(dis.contains("MARK_ADD"));
    }

    #[test]
    fn compiles_inline_semicolon_one_liner() {
        let prog = compile_omk("theme dracula; split v 0.35; broadcast on; mark WARN").unwrap();
        assert_eq!(prog.ops.len(), 4);
        assert_eq!(prog.ops[2], OmkOp::Broadcast(true));
    }

    #[test]
    fn rejects_invalid_ratio_at_compile_time() {
        let err = compile_omk("split h 0.95").unwrap_err();
        assert_eq!(err.line, 1);
        assert!(err.message.contains("out of bounds"));
    }
}

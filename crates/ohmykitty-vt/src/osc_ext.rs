//! Kitty-compatible OSC extensions parser:
//! - **OSC 7**: Current Working Directory reporting (`ESC ] 7 ; file://<host><path> BEL/ST`)
//! - **OSC 52**: Clipboard write (`ESC ] 52 ; c ; <base64> BEL/ST`) for remote vim/tmux/shell copy
//! - **OSC 99**: Kitty Desktop Notifications (`ESC ] 99 ; <meta> ; <payload> BEL/ST`)
//! - **OSC 7770**: OhmyKitty Remote Control (`ESC ] 7770 ; <omk-script> BEL/ST`)

use base64::Engine;

/// Structured event extracted from Kitty/OhmyKitty OSC escape sequences.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum OscExtensionEvent {
    /// Remote shell reported its current working directory (`OSC 7`).
    CwdChanged { host: String, path: String },
    /// Remote program requested copying UTF-8 text into the host clipboard (`OSC 52`).
    ClipboardSet(String),
    /// Remote program sent a Kitty Desktop Notification (`OSC 99`).
    Notify { title: String, body: String },
    /// Remote script sent an OMK-IR control script (`OSC 7770`).
    RemoteOmk(String),
}

/// File path + optional compiler/stacktrace line & column detected in a terminal row.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DetectedPath {
    pub path: String,
    pub line: Option<u32>,
    pub col: Option<u32>,
}

/// Extended terminal entity detected on a tapped row (Sprint 4D).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DetectedEntity {
    IpPort { ip: String, port: Option<u16> },
    GitCommit(String),
    ColorHex(String),
    JsonSnippet(String),
}

/// Detect extended developer entities (`IP:Port`, `Git Commit SHA`, `#RRGGBB` color, or inline JSON)
/// at character column `col` in a terminal row.
pub fn detect_entity_at_col(row_str: &str, col: usize) -> Option<DetectedEntity> {
    let chars: Vec<char> = row_str.chars().collect();
    if chars.is_empty() || col >= chars.len() {
        return None;
    }

    // 1. Check inline JSON object/array containing `col` on this row
    if let Some(json_str) = extract_inline_json_at(&chars, col) {
        return Some(DetectedEntity::JsonSnippet(json_str));
    }

    // 2. Locate whitespace-delimited token containing `col`
    let mut idx = 0usize;
    while idx < chars.len() {
        while idx < chars.len() && chars[idx].is_whitespace() {
            idx += 1;
        }
        let start = idx;
        while idx < chars.len() && !chars[idx].is_whitespace() {
            idx += 1;
        }
        if start <= col && col < idx {
            let raw: String = chars[start..idx].iter().collect();
            let tok = raw.trim_matches(|c: char| {
                matches!(c, '"' | '\'' | '`' | '(' | ')' | '[' | ']' | '{' | '}' | ',' | ';' | '<' | '>')
            });
            if tok.is_empty() {
                return None;
            }

            // #RRGGBB color hex
            if let Some(hex_body) = tok.strip_prefix('#') {
                if (hex_body.len() == 6 || hex_body.len() == 8)
                    && hex_body.chars().all(|c| c.is_ascii_hexdigit())
                {
                    return Some(DetectedEntity::ColorHex(tok.to_uppercase()));
                }
            }

            // IPv4 or IPv4:Port
            let (ip_cand, port_opt) = match tok.rsplit_once(':') {
                Some((h, p)) => match p.parse::<u16>() {
                    Ok(port) if port > 0 => (h, Some(port)),
                    _ => (tok, None),
                },
                None => (tok, None),
            };
            if is_valid_ipv4(ip_cand) {
                return Some(DetectedEntity::IpPort {
                    ip: ip_cand.to_string(),
                    port: port_opt,
                });
            }

            // Git Commit SHA (7..=40 lowercase hex chars, containing BOTH a digit and a-f to avoid plain words/numbers)
            if (7..=40).contains(&tok.len())
                && tok.chars().all(|c| matches!(c, '0'..='9' | 'a'..='f'))
                && tok.chars().any(|c| c.is_ascii_digit())
                && tok.chars().any(|c| matches!(c, 'a'..='f'))
            {
                return Some(DetectedEntity::GitCommit(tok.to_string()));
            }
            return None;
        }
    }
    None
}

fn is_valid_ipv4(s: &str) -> bool {
    let parts: Vec<&str> = s.split('.').collect();
    if parts.len() != 4 {
        return false;
    }
    parts.iter().all(|p| !p.is_empty() && p.parse::<u8>().is_ok())
}

fn extract_inline_json_at(chars: &[char], col: usize) -> Option<String> {
    // Scan left for '{' or '[' and match balanced closing delimiter enclosing `col`
    let mut left = col;
    loop {
        let open = chars[left];
        if open == '{' || open == '[' {
            let close = if open == '{' { '}' } else { ']' };
            let mut depth = 0i32;
            let mut in_str = false;
            let mut escape = false;
            for (i, &c) in chars.iter().enumerate().skip(left) {
                if in_str {
                    if escape {
                        escape = false;
                    } else if c == '\\' {
                        escape = true;
                    } else if c == '"' {
                        in_str = false;
                    }
                    continue;
                }
                if c == '"' {
                    in_str = true;
                } else if c == open {
                    depth += 1;
                } else if c == close {
                    depth -= 1;
                    if depth == 0 {
                        if i >= col {
                            let s: String = chars[left..=i].iter().collect();
                            // Must look like actual JSON (contains ':' for objects or quotes for arrays)
                            if (open == '{' && s.contains(':'))
                                || (open == '[' && s.contains('"'))
                            {
                                return Some(s);
                            }
                        }
                        break;
                    }
                }
            }
        }
        if left == 0 {
            break;
        }
        left -= 1;
    }
    None
}

/// Detect if a URL points to a remote loopback dev server (`localhost:PORT`, `127.0.0.1:PORT`,
/// `0.0.0.0:PORT`, or `[::1]:PORT`), returning `(port, path_and_query)` for 1-tap `-L` preview.
pub fn parse_local_dev_url(url: &str) -> Option<(u16, String)> {
    let rest = url
        .strip_prefix("http://")
        .or_else(|| url.strip_prefix("https://"))?;
    let (authority, tail) = match rest.find('/') {
        Some(idx) => (&rest[..idx], &rest[idx..]),
        None => (rest, "/"),
    };
    let (host, port_str) = if let Some(after_bracket) = authority.strip_prefix("[::1]:") {
        ("[::1]", after_bracket)
    } else {
        authority.rsplit_once(':')?
    };
    let h_lower = host.to_ascii_lowercase();
    if h_lower != "localhost" && h_lower != "127.0.0.1" && h_lower != "0.0.0.0" && h_lower != "[::1]" {
        return None;
    }
    let port = port_str.parse::<u16>().ok()?;
    if port == 0 {
        return None;
    }
    Some((port, tail.to_string()))
}

/// Percent-decode a UTF-8 URI path (`%20` -> ` `, `%E4%B8%AD` -> `中`).
pub fn percent_decode_utf8(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0usize;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            let hi = (bytes[i + 1] as char).to_digit(16);
            let lo = (bytes[i + 2] as char).to_digit(16);
            if let (Some(h), Some(l)) = (hi, lo) {
                out.push(((h << 4) | l) as u8);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Parse an `OSC 7` payload (`file://host/path`, `file:///path`, or raw `/path`) into `(host, decoded_path)`.
pub fn decode_osc7_uri(raw: &str) -> Option<(String, String)> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(rest) = trimmed
        .strip_prefix("file://")
        .or_else(|| trimmed.strip_prefix("FILE://"))
    {
        let slash = rest.find('/')?;
        let host = rest[..slash].to_string();
        let decoded = percent_decode_utf8(&rest[slash..]);
        if decoded.is_empty() {
            return None;
        }
        return Some((host, decoded));
    }
    if trimmed.starts_with('/') {
        return Some((String::new(), percent_decode_utf8(trimmed)));
    }
    None
}

fn looks_like_file_path(candidate: &str) -> bool {
    if candidate.len() < 2
        || candidate.starts_with("http://")
        || candidate.starts_with("https://")
        || candidate.contains("://")
    {
        return false;
    }
    if candidate.starts_with('/') || candidate.starts_with("~/") || candidate.starts_with("./") || candidate.starts_with("../") {
        // Reject lone "/" or "//"
        return candidate.chars().any(|c| c.is_alphanumeric() || c == '_' || c == '.');
    }
    if candidate.contains('/') {
        let parts: Vec<&str> = candidate.split('/').collect();
        if parts.len() >= 2 && parts.iter().any(|p| !p.is_empty() && p.chars().any(|c| c.is_alphanumeric())) {
            // Avoid matching fractions/ratios like "12/86" or dates like "12/16"
            let all_numeric = parts
                .iter()
                .filter(|p| !p.is_empty())
                .all(|p| p.chars().all(|c| c.is_ascii_digit()));
            return !all_numeric;
        }
    }
    // Single-segment filename with known code/config/doc extension
    if let Some((_, ext)) = candidate.rsplit_once('.') {
        let lower = ext.to_ascii_lowercase();
        return matches!(
            lower.as_str(),
            "rs" | "ts"
                | "ets"
                | "tsx"
                | "js"
                | "jsx"
                | "py"
                | "go"
                | "c"
                | "cc"
                | "cpp"
                | "h"
                | "hpp"
                | "java"
                | "kt"
                | "swift"
                | "sh"
                | "bash"
                | "zsh"
                | "toml"
                | "json"
                | "json5"
                | "yaml"
                | "yml"
                | "md"
                | "tex"
                | "txt"
                | "log"
                | "conf"
                | "cfg"
                | "ini"
                | "env"
                | "sql"
                | "html"
                | "css"
                | "xml"
                | "pdf"
                | "docx"
        );
    }
    false
}

/// Detect a file path (and optional `:line`, `:line:col`, `(line,col)`, or Python `, line N`)
/// at character column `col` in a rendered terminal line.
pub fn detect_path_at_col(row_str: &str, col: usize) -> Option<DetectedPath> {
    let chars: Vec<char> = row_str.chars().collect();
    if chars.is_empty() || col >= chars.len() {
        return None;
    }

    // Locate whitespace-delimited token containing `col`
    let mut idx = 0usize;
    while idx < chars.len() {
        while idx < chars.len() && chars[idx].is_whitespace() {
            idx += 1;
        }
        let start = idx;
        while idx < chars.len() && !chars[idx].is_whitespace() {
            idx += 1;
        }
        if start <= col && col < idx {
            let raw_token: String = chars[start..idx].iter().collect();
            let rest_of_line: String = chars[idx..].iter().collect();
            let cleaned = raw_token.trim_matches(|c: char| {
                matches!(c, '"' | '\'' | '`' | '<' | '>' | '[' | ']' | '{' | '}' | ',' | ';' | ':')
            });
            if cleaned.is_empty() {
                return None;
            }

            // 1. Check `path(line,col)` or `path(line)` format (e.g. TypeScript/MSBuild)
            if let Some(open) = cleaned.rfind('(') {
                if cleaned.ends_with(')') && open > 0 {
                    let path_part = &cleaned[..open];
                    let inside = &cleaned[open + 1..cleaned.len() - 1];
                    let mut nums = inside.split(',');
                    if let Some(Ok(l)) = nums.next().map(|s| s.trim().parse::<u32>()) {
                        let c = nums.next().and_then(|s| s.trim().parse::<u32>().ok());
                        if looks_like_file_path(path_part) {
                            return Some(DetectedPath {
                                path: path_part.to_string(),
                                line: Some(l),
                                col: c,
                            });
                        }
                    }
                }
            }

            // Strip outer parens for standard colon-separated formats
            let token = cleaned.trim_matches(|c: char| matches!(c, '(' | ')' | ':'));
            // 2. Check `path:line:col` or `path:line`
            let mut path_part = token;
            let mut line: Option<u32> = None;
            let mut col_num: Option<u32> = None;

            if let Some((before_last, last)) = path_part.rsplit_once(':') {
                if let Ok(n1) = last.parse::<u32>() {
                    if let Some((before_mid, mid)) = before_last.rsplit_once(':') {
                        if let Ok(n0) = mid.parse::<u32>() {
                            path_part = before_mid;
                            line = Some(n0);
                            col_num = Some(n1);
                        } else {
                            path_part = before_last;
                            line = Some(n1);
                        }
                    } else {
                        path_part = before_last;
                        line = Some(n1);
                    }
                }
            }

            // 3. Check Python traceback style: `File "/app/main.py", line 42`
            if line.is_none() {
                let tail = rest_of_line.trim_start();
                if let Some(after_kw) = tail.strip_prefix("line ") {
                    let digits: String = after_kw.chars().take_while(|c| c.is_ascii_digit()).collect();
                    if let Ok(l) = digits.parse::<u32>() {
                        line = Some(l);
                    }
                }
            }

            let path_part = path_part.trim_end_matches(|c: char| matches!(c, '.' | ',' | ';'));
            if looks_like_file_path(path_part) {
                return Some(DetectedPath {
                    path: path_part.to_string(),
                    line,
                    col: col_num,
                });
            }
            return None;
        }
    }
    None
}

/// Resolve a detected relative path against a pane's `OSC 7` remote working directory,
/// collapsing `.` and `..` segments cleanly.
pub fn resolve_remote_path(raw_path: &str, cwd: &str) -> String {
    let trimmed = raw_path.trim();
    if trimmed.is_empty() {
        return cwd.to_string();
    }
    let combined = if trimmed.starts_with('/') {
        trimmed.to_string()
    } else if let Some(rest) = trimmed.strip_prefix("~/") {
        // SFTP root `.` is the remote user's $HOME; return relative-to-home path if cwd isn't known
        return rest.to_string();
    } else if !cwd.is_empty() {
        if cwd.ends_with('/') {
            format!("{cwd}{trimmed}")
        } else {
            format!("{cwd}/{trimmed}")
        }
    } else {
        trimmed.trim_start_matches("./").to_string()
    };

    let is_abs = combined.starts_with('/');
    let mut stack: Vec<&str> = Vec::new();
    for seg in combined.split('/') {
        if seg.is_empty() || seg == "." {
            continue;
        }
        if seg == ".." {
            if !stack.is_empty() {
                stack.pop();
            }
        } else {
            stack.push(seg);
        }
    }
    if is_abs {
        format!("/{}", stack.join("/"))
    } else {
        stack.join("/")
    }
}

/// Stateful stream scanner that extracts `OSC 52`, `OSC 99`, and `OSC 7770` while
/// forwarding all other VT/OSC sequences untouched.
pub struct OscExtensionParser {
    state: State,
    buf: Vec<u8>,
    events: Vec<OscExtensionEvent>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum State {
    Normal,
    SawEsc,
    InOsc,
    InOscSawEsc,
}

impl Default for OscExtensionParser {
    fn default() -> Self {
        Self::new()
    }
}

impl OscExtensionParser {
    pub fn new() -> Self {
        Self {
            state: State::Normal,
            buf: Vec::new(),
            events: Vec::new(),
        }
    }

    pub fn drain_events(&mut self) -> Vec<OscExtensionEvent> {
        std::mem::take(&mut self.events)
    }

    /// Filter incoming bytes: consumes `OSC 52`/`99`/`7770` into `self.events` and
    /// returns the remaining bytes to pass to `alacritty_terminal`.
    pub fn filter_bytes(&mut self, input: &[u8]) -> Vec<u8> {
        let mut out = Vec::with_capacity(input.len());
        for &b in input {
            match self.state {
                State::Normal => {
                    if b == 0x1b {
                        self.state = State::SawEsc;
                    } else {
                        out.push(b);
                    }
                }
                State::SawEsc => {
                    if b == b']' {
                        self.buf.clear();
                        self.state = State::InOsc;
                    } else {
                        out.push(0x1b);
                        if b == 0x1b {
                            self.state = State::SawEsc;
                        } else {
                            out.push(b);
                            self.state = State::Normal;
                        }
                    }
                }
                State::InOsc => {
                    if b == 0x07 {
                        // BEL terminator
                        if !self.try_handle_osc() {
                            out.push(0x1b);
                            out.push(b']');
                            out.extend_from_slice(&self.buf);
                            out.push(0x07);
                        }
                        self.buf.clear();
                        self.state = State::Normal;
                    } else if b == 0x1b {
                        self.state = State::InOscSawEsc;
                    } else if self.buf.len() < 131_072 {
                        self.buf.push(b);
                    }
                }
                State::InOscSawEsc => {
                    if b == b'\\' {
                        // ST (`ESC \`) terminator
                        if !self.try_handle_osc() {
                            out.push(0x1b);
                            out.push(b']');
                            out.extend_from_slice(&self.buf);
                            out.push(0x1b);
                            out.push(b'\\');
                        }
                        self.buf.clear();
                        self.state = State::Normal;
                    } else {
                        self.buf.push(0x1b);
                        if b == 0x1b {
                            self.state = State::InOscSawEsc;
                        } else {
                            self.buf.push(b);
                            self.state = State::InOsc;
                        }
                    }
                }
            }
        }
        out
    }

    /// Return `true` if the OSC payload was one of our handled extensions (`52`, `99`, `7770`).
    fn try_handle_osc(&mut self) -> bool {
        let Ok(raw) = std::str::from_utf8(&self.buf) else {
            return false;
        };
        let Some((code, rest)) = raw.split_once(';') else {
            return false;
        };

        match code {
            "7" => {
                if let Some((host, path)) = decode_osc7_uri(rest) {
                    self.events.push(OscExtensionEvent::CwdChanged { host, path });
                }
                true
            }
            "52" => {
                // Format: 52 ; <selection> ; <base64>
                if let Some((_sel, b64)) = rest.split_once(';') {
                    let clean: String = b64.chars().filter(|c| !c.is_whitespace()).collect();
                    if clean != "?" && !clean.is_empty() {
                        if let Ok(decoded) =
                            base64::engine::general_purpose::STANDARD.decode(clean.as_bytes())
                        {
                            if let Ok(text) = String::from_utf8(decoded) {
                                self.events.push(OscExtensionEvent::ClipboardSet(text));
                            }
                        }
                    }
                }
                true
            }
            "99" => {
                // Format: 99 ; <meta> ; <payload>
                let (meta, payload) = rest.split_once(';').unwrap_or(("", rest));
                let is_body = meta.split(':').any(|kv| kv == "p=body");
                if !payload.is_empty() {
                    if is_body {
                        self.events.push(OscExtensionEvent::Notify {
                            title: String::new(),
                            body: payload.to_string(),
                        });
                    } else {
                        self.events.push(OscExtensionEvent::Notify {
                            title: payload.to_string(),
                            body: String::new(),
                        });
                    }
                }
                true
            }
            "7770" => {
                let script = rest.trim();
                if !script.is_empty() {
                    self.events
                        .push(OscExtensionEvent::RemoteOmk(script.to_string()));
                }
                true
            }
            _ => false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_osc52_osc99_and_osc7770_while_passing_regular_text() {
        let mut p = OscExtensionParser::new();
        let input = b"hi \x1b]52;c;SGVsbG8gT2hteUtpdHR5\x07\x1b]99;;Build OK!\x1b\\\x1b]7770;theme dracula; mark ERROR\x1b\\bye";
        let clean = p.filter_bytes(input);
        assert_eq!(clean, b"hi bye");
        let evs = p.drain_events();
        assert_eq!(
            evs,
            vec![
                OscExtensionEvent::ClipboardSet("Hello OhmyKitty".to_string()),
                OscExtensionEvent::Notify {
                    title: "Build OK!".to_string(),
                    body: String::new()
                },
                OscExtensionEvent::RemoteOmk("theme dracula; mark ERROR".to_string()),
            ]
        );
    }

    #[test]
    fn forwards_standard_osc0_window_title_untouched() {
        let mut p = OscExtensionParser::new();
        let input = b"\x1b]0;my-title\x07ok";
        let clean = p.filter_bytes(input);
        assert_eq!(clean, input);
        assert!(p.drain_events().is_empty());
    }

    #[test]
    fn parses_osc7_cwd_with_percent_encoding_and_utf8() {
        let mut p = OscExtensionParser::new();
        let input = b"\x1b]7;file://ubuntu-dev/home/rugers/my%20app/%E4%B8%AD%E6%96%87\x07prompt$ ";
        let clean = p.filter_bytes(input);
        assert_eq!(clean, b"prompt$ ");
        assert_eq!(
            p.drain_events(),
            vec![OscExtensionEvent::CwdChanged {
                host: "ubuntu-dev".to_string(),
                path: "/home/rugers/my app/中文".to_string(),
            }]
        );
    }

    #[test]
    fn detects_compiler_error_paths_and_resolves_against_cwd() {
        let rust_err = "  --> crates/ohmykitty-vt/src/lib.rs:128:14";
        let hit = detect_path_at_col(rust_err, 12).expect("rust error path");
        assert_eq!(hit.path, "crates/ohmykitty-vt/src/lib.rs");
        assert_eq!(hit.line, Some(128));
        assert_eq!(hit.col, Some(14));
        assert_eq!(
            resolve_remote_path(&hit.path, "/home/rugers/OhmyKitty"),
            "/home/rugers/OhmyKitty/crates/ohmykitty-vt/src/lib.rs"
        );

        let ts_err = "Error at src/pages/Index.ets(407,22): type error";
        let hit2 = detect_path_at_col(ts_err, 15).expect("ts error path");
        assert_eq!(hit2.path, "src/pages/Index.ets");
        assert_eq!(hit2.line, Some(407));
        assert_eq!(hit2.col, Some(22));

        let py_err = "  File \"/app/server.py\", line 89, in handle";
        let hit3 = detect_path_at_col(py_err, 12).expect("python error path");
        assert_eq!(hit3.path, "/app/server.py");
        assert_eq!(hit3.line, Some(89));

        // Must ignore URLs and numeric ratios like 12/86
        assert!(detect_path_at_col("Visit https://example.com/a/b:80", 10).is_none());
        assert!(detect_path_at_col("Matches 12/86 found", 9).is_none());
    }

    #[test]
    fn parses_local_dev_server_urls_for_one_tap_preview() {
        assert_eq!(
            parse_local_dev_url("http://localhost:5173/dashboard?tab=1"),
            Some((5173, "/dashboard?tab=1".to_string()))
        );
        assert_eq!(
            parse_local_dev_url("http://127.0.0.1:8000"),
            Some((8000, "/".to_string()))
        );
        assert_eq!(
            parse_local_dev_url("http://0.0.0.0:3000/api"),
            Some((3000, "/api".to_string()))
        );
        assert_eq!(
            parse_local_dev_url("http://[::1]:4321/"),
            Some((4321, "/".to_string()))
        );
        assert_eq!(parse_local_dev_url("https://github.com/humilities/OhmyKitty"), None);
    }

    #[test]
    fn detects_ip_port_git_commit_color_hex_and_inline_json() {
        assert_eq!(
            detect_entity_at_col("Connected to 192.168.43.7:2222 ok", 16),
            Some(DetectedEntity::IpPort {
                ip: "192.168.43.7".to_string(),
                port: Some(2222)
            })
        );
        assert_eq!(
            detect_entity_at_col("commit 02aa119 feat: sprint 4c", 9),
            Some(DetectedEntity::GitCommit("02aa119".to_string()))
        );
        assert_eq!(
            detect_entity_at_col("accent = #89b4fa;", 11),
            Some(DetectedEntity::ColorHex("#89B4FA".to_string()))
        );
        assert_eq!(
            detect_entity_at_col("RESP {\"ok\":true,\"count\":3} done", 12),
            Some(DetectedEntity::JsonSnippet("{\"ok\":true,\"count\":3}".to_string()))
        );
    }
}

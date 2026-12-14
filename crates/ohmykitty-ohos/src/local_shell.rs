//! Built-in local shell utilities for OhmyKitty (Unix essentials + DevOps helpers).
//!
//! Pure Rust, zero external binaries required — runs natively inside the HarmonyOS sandbox
//! before or alongside SSH/Mosh sessions.

use std::net::{TcpStream, ToSocketAddrs, UdpSocket};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use base64::Engine;

pub const ALL_COMMANDS: &[&str] = &[
    "@",
    "base64",
    "broadcast",
    "cal",
    "calc",
    "cat",
    "cd",
    "clear",
    "cls",
    "date",
    "dig",
    "echo",
    "env",
    "fastfetch",
    "ff",
    "font",
    "help",
    "history",
    "id",
    "ifconfig",
    "img",
    "ip",
    "keys",
    "kitty",
    "ll",
    "ls",
    "mark",
    "neofetch",
    "nslookup",
    "omk",
    "ping",
    "pwd",
    "split",
    "tab",
    "theme",
    "uname",
    "uptime",
    "uuid",
    "whoami",
];

pub const ARG_COMMANDS: &[&str] = &[
    "@", "base64", "broadcast", "calc", "cat", "cd", "dig", "echo", "font", "kitty", "ls", "mark",
    "nslookup", "omk", "ping", "split", "tab", "theme",
];

/// Return candidate completions for the second token of `cmd`.
pub fn subcommand_candidates(cmd: &str, arg_prefix: &str, cwd: &Path) -> Vec<String> {
    let static_pool: &[&str] = match cmd {
        "theme" => &["catppuccin", "dracula", "tokyo-night", "nord", "gruvbox"],
        "split" => &["h", "v", "off", "reset"],
        "font" => &["+", "-", "reset"],
        "tab" => &["new", "next", "prev", "close"],
        "kitty" => &["shortcuts", "themes", "version", "img"],
        "base64" => &["enc", "dec"],
        "mark" => &["ERROR", "WARN", "INFO", "OK", "clear"],
        "broadcast" => &["on", "off"],
        "omk" => &["demo", "run", "disasm", "syntax"],
        "@" => &[
            "theme",
            "split",
            "font",
            "mark",
            "broadcast",
            "notify",
            "copy",
            "send",
            "tab",
        ],
        _ => &[],
    };
    if !static_pool.is_empty() {
        return static_pool
            .iter()
            .filter(|c| c.starts_with(arg_prefix))
            .map(|s| (*s).to_string())
            .collect();
    }

    if matches!(cmd, "cd" | "cat" | "ls" | "ll") {
        let mut results = Vec::new();
        if let Ok(rd) = std::fs::read_dir(cwd) {
            for entry in rd.flatten() {
                if let Some(name) = entry.file_name().to_str() {
                    let is_dir = entry.file_type().map(|t| t.is_dir()).unwrap_or(false);
                    if cmd == "cd" && !is_dir {
                        continue;
                    }
                    if name.starts_with(arg_prefix) {
                        results.push(if is_dir {
                            format!("{name}/")
                        } else {
                            name.to_string()
                        });
                    }
                }
            }
        }
        results.sort();
        return results;
    }

    Vec::new()
}

pub fn format_human_bytes(n: u64) -> String {
    if n < 1024 {
        format!("{n}B")
    } else if n < 1024 * 1024 {
        format!("{:.1}K", n as f64 / 1024.0)
    } else {
        format!("{:.1}M", n as f64 / (1024.0 * 1024.0))
    }
}

pub fn cmd_ls(cwd: &Path, arg: &str, long: bool) -> String {
    let target = if arg.is_empty() || arg.starts_with('-') {
        cwd.to_path_buf()
    } else {
        resolve_path(cwd, arg)
    };
    let show_all = long || arg.contains('a');
    let Ok(rd) = std::fs::read_dir(&target) else {
        return format!(
            "\x1b[38;2;243;139;168mls:\x1b[0m cannot access '{}'\r\n",
            target.display()
        );
    };

    let mut entries: Vec<(String, bool, u64)> = Vec::new();
    for e in rd.flatten() {
        let name = e.file_name().to_string_lossy().to_string();
        if !show_all && name.starts_with('.') {
            continue;
        }
        let meta = e.metadata().ok();
        let is_dir = meta.as_ref().map(|m| m.is_dir()).unwrap_or(false);
        let size = meta.as_ref().map(|m| m.len()).unwrap_or(0);
        entries.push((name, is_dir, size));
    }
    entries.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

    if entries.is_empty() {
        return "\x1b[38;2;147;153;178m(empty directory)\x1b[0m\r\n".to_string();
    }

    let mut out = String::new();
    if long {
        for (name, is_dir, size) in entries {
            if is_dir {
                out.push_str(&format!(
                    "\x1b[38;2;137;180;250mdrwxr-xr-x\x1b[0m  {:>6}  \x1b[1;38;2;137;180;250m{name}/\x1b[0m\r\n",
                    "-"
                ));
            } else {
                out.push_str(&format!(
                    "\x1b[38;2;147;153;178m-rw-r--r--\x1b[0m  {:>6}  \x1b[38;2;205;214;244m{name}\x1b[0m\r\n",
                    format_human_bytes(size)
                ));
            }
        }
    } else {
        for (i, (name, is_dir, _)) in entries.into_iter().enumerate() {
            if i > 0 {
                out.push_str("  ");
            }
            if is_dir {
                out.push_str(&format!("\x1b[1;38;2;137;180;250m{name}/\x1b[0m"));
            } else {
                out.push_str(&format!("\x1b[38;2;205;214;244m{name}\x1b[0m"));
            }
        }
        out.push_str("\r\n");
    }
    out
}

pub fn resolve_path(cwd: &Path, input: &str) -> PathBuf {
    let trimmed = input.trim();
    if trimmed.is_empty() || trimmed == "~" {
        return std::env::current_dir().unwrap_or_else(|_| PathBuf::from("/"));
    }
    let p = Path::new(trimmed);
    let joined = if p.is_absolute() {
        p.to_path_buf()
    } else {
        cwd.join(p)
    };
    joined.canonicalize().unwrap_or(joined)
}

pub fn cmd_cat(cwd: &Path, arg: &str) -> String {
    if arg.is_empty() {
        return "Usage: cat <file>\r\n".to_string();
    }
    let path = resolve_path(cwd, arg);
    match std::fs::read(&path) {
        Ok(bytes) => {
            let max_len = 8192usize;
            let truncated = bytes.len() > max_len;
            let slice = &bytes[..bytes.len().min(max_len)];
            let text = String::from_utf8_lossy(slice).replace('\n', "\r\n");
            if truncated {
                format!("{text}\r\n\x1b[38;2;249;226;175m... (truncated at 8KB)\x1b[0m\r\n")
            } else if text.ends_with("\r\n") {
                text
            } else {
                format!("{text}\r\n")
            }
        }
        Err(e) => format!("\x1b[38;2;243;139;168mcat:\x1b[0m {arg}: {e}\r\n"),
    }
}

pub fn cmd_echo(rest: &str, cwd: &Path, version: &str) -> String {
    let expanded = rest
        .replace("$USER", "ohmykitty")
        .replace("$TERM", "xterm-kitty")
        .replace("$SHELL", "/bin/ohmykitty")
        .replace("$PWD", &cwd.display().to_string())
        .replace("$VERSION", version);
    format!("{expanded}\r\n")
}

pub fn cmd_cal() -> String {
    let (year, month, today) = unsafe {
        let now = libc::time(std::ptr::null_mut());
        let mut tm: libc::tm = std::mem::zeroed();
        if !libc::localtime_r(&now, &mut tm).is_null() {
            (tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday)
        } else {
            (2026, 1, 1)
        }
    };
    let month_names = [
        "January",
        "February",
        "March",
        "April",
        "May",
        "June",
        "July",
        "August",
        "September",
        "October",
        "November",
        "December",
    ];
    let m_name = month_names
        .get((month - 1).clamp(0, 11) as usize)
        .copied()
        .unwrap_or("Month");
    let days_in_month = match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => {
            if (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 {
                29
            } else {
                28
            }
        }
        _ => 30,
    };
    // Sakamoto's algorithm for day-of-week of 1st of month (0 = Sunday)
    let t = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4];
    let y = if month < 3 { year - 1 } else { year };
    let first_dow =
        (y + y / 4 - y / 100 + y / 400 + t[(month - 1).clamp(0, 11) as usize] + 1) % 7;

    let mut out = format!("\x1b[1;38;2;203;166;247m   {m_name} {year}\x1b[0m\r\n");
    out.push_str("\x1b[38;2;137;180;250mSu Mo Tu We Th Fr Sa\x1b[0m\r\n");
    for _ in 0..first_dow {
        out.push_str("   ");
    }
    let mut dow = first_dow;
    for d in 1..=days_in_month {
        if d == today {
            out.push_str(&format!("\x1b[7;38;2;245;194;231m{d:>2}\x1b[0m"));
        } else {
            out.push_str(&format!("{d:>2}"));
        }
        dow += 1;
        if dow == 7 {
            out.push_str("\r\n");
            dow = 0;
        } else {
            out.push(' ');
        }
    }
    if dow != 0 {
        out.push_str("\r\n");
    }
    out
}

pub fn cmd_ping(arg: &str) -> String {
    let target = arg.trim();
    if target.is_empty() {
        return "Usage: ping <host[:port]> (TCP probe, default :443)\r\n".to_string();
    }
    let (host, port) = if let Some((h, p)) = target.rsplit_once(':') {
        if let Ok(pn) = p.parse::<u16>() {
            (h, pn)
        } else {
            (target, 443)
        }
    } else {
        (target, 443)
    };

    let addr_str = format!("{host}:{port}");
    let Ok(mut addrs) = addr_str.to_socket_addrs() else {
        return format!("\x1b[38;2;243;139;168mping:\x1b[0m cannot resolve '{host}'\r\n");
    };
    let Some(sock_addr) = addrs.next() else {
        return format!("\x1b[38;2;243;139;168mping:\x1b[0m no address for '{host}'\r\n");
    };

    let mut out = format!(
        "\x1b[38;2;137;180;250mTCP PING\x1b[0m {host} ({sock_addr}): 3 probes\r\n"
    );
    let mut rtts = Vec::new();
    for seq in 1..=3 {
        let t0 = Instant::now();
        match TcpStream::connect_timeout(&sock_addr, Duration::from_millis(1500)) {
            Ok(_) => {
                let ms = t0.elapsed().as_secs_f64() * 1000.0;
                rtts.push(ms);
                out.push_str(&format!(
                    "  seq={seq} \x1b[38;2;166;227;161mconnected\x1b[0m time={ms:.1} ms\r\n"
                ));
            }
            Err(e) => {
                out.push_str(&format!(
                    "  seq={seq} \x1b[38;2;243;139;168mfailed\x1b[0m ({e})\r\n"
                ));
            }
        }
    }
    if !rtts.is_empty() {
        let min = rtts.iter().cloned().fold(f64::INFINITY, f64::min);
        let max = rtts.iter().cloned().fold(0.0_f64, f64::max);
        let avg = rtts.iter().sum::<f64>() / rtts.len() as f64;
        out.push_str(&format!(
            "\x1b[38;2;148;226;213mrtt min/avg/max\x1b[0m = {min:.1}/{avg:.1}/{max:.1} ms\r\n"
        ));
    }
    out
}

pub fn cmd_dig(arg: &str) -> String {
    let host = arg.trim();
    if host.is_empty() {
        return "Usage: dig <domain>\r\n".to_string();
    }
    match (host, 80).to_socket_addrs() {
        Ok(addrs) => {
            let mut ips = Vec::new();
            for a in addrs {
                let s = a.ip().to_string();
                if !ips.contains(&s) {
                    ips.push(s);
                }
            }
            if ips.is_empty() {
                format!("\x1b[38;2;243;139;168mdig:\x1b[0m no records for {host}\r\n")
            } else {
                let mut out = format!("\x1b[38;2;137;180;250mDNS\x1b[0m {host}:\r\n");
                for ip in ips {
                    out.push_str(&format!("  \x1b[38;2;166;227;161m{ip}\x1b[0m\r\n"));
                }
                out
            }
        }
        Err(e) => format!("\x1b[38;2;243;139;168mdig:\x1b[0m {host}: {e}\r\n"),
    }
}

pub fn cmd_ip() -> String {
    let mut out = String::from("\x1b[38;2;137;180;250mLocal Network:\x1b[0m\r\n");
    if let Ok(sock) = UdpSocket::bind("0.0.0.0:0") {
        if sock.connect("1.1.1.1:80").is_ok() {
            if let Ok(addr) = sock.local_addr() {
                out.push_str(&format!("  IPv4  \x1b[38;2;166;227;161m{}\x1b[0m\r\n", addr.ip()));
                return out;
            }
        }
    }
    out.push_str("  IPv4  \x1b[38;2;147;153;178m127.0.0.1 (offline)\x1b[0m\r\n");
    out
}

pub fn cmd_base64(rest: &str) -> String {
    let mut parts = rest.splitn(2, char::is_whitespace);
    let mode = parts.next().unwrap_or("").trim();
    let payload = parts.next().unwrap_or("").trim();
    if payload.is_empty() {
        return "Usage: base64 <enc|dec> <text>\r\n".to_string();
    }
    match mode {
        "enc" | "e" | "encode" => {
            let encoded = base64::engine::general_purpose::STANDARD.encode(payload.as_bytes());
            format!("\x1b[38;2;166;227;161m{encoded}\x1b[0m\r\n")
        }
        "dec" | "d" | "decode" => {
            match base64::engine::general_purpose::STANDARD.decode(payload.as_bytes()) {
                Ok(bytes) => format!(
                    "\x1b[38;2;166;227;161m{}\x1b[0m\r\n",
                    String::from_utf8_lossy(&bytes)
                ),
                Err(e) => format!("\x1b[38;2;243;139;168mbase64 decode error:\x1b[0m {e}\r\n"),
            }
        }
        _ => "Usage: base64 <enc|dec> <text>\r\n".to_string(),
    }
}

pub fn cmd_uuid() -> String {
    let mut bytes = [0u8; 16];
    // Fast CSPRNG-free fallback using /dev/urandom, or time-mixed entropy
    if let Ok(mut f) = std::fs::File::open("/dev/urandom") {
        use std::io::Read;
        let _ = f.read_exact(&mut bytes);
    } else {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        bytes = nanos.to_le_bytes();
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    format!(
        "\x1b[38;2;148;226;213m{:02x}{:02x}{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}{:02x}{:02x}{:02x}{:02x}\x1b[0m\r\n",
        bytes[0], bytes[1], bytes[2], bytes[3],
        bytes[4], bytes[5],
        bytes[6], bytes[7],
        bytes[8], bytes[9],
        bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
    )
}

pub fn cmd_calc(expr: &str) -> String {
    let trimmed = expr.trim();
    if trimmed.is_empty() {
        return "Usage: calc <expr> (e.g. calc (1024+512)*2)\r\n".to_string();
    }
    match eval_expr(trimmed) {
        Ok(v) => {
            if (v.fract()).abs() < 1e-9 && v.abs() < 1e15 {
                format!("\x1b[38;2;166;227;161m{}\x1b[0m\r\n", v.round() as i64)
            } else {
                format!("\x1b[38;2;166;227;161m{v:.6}\x1b[0m\r\n")
            }
        }
        Err(e) => format!("\x1b[38;2;243;139;168mcalc:\x1b[0m {e}\r\n"),
    }
}

/// Simple recursive-descent arithmetic evaluator (`+ - * / % ( )`).
fn eval_expr(s: &str) -> Result<f64, &'static str> {
    let chars: Vec<char> = s.chars().filter(|c| !c.is_whitespace()).collect();
    let mut pos = 0usize;
    let val = parse_add(&chars, &mut pos)?;
    if pos != chars.len() {
        return Err("unexpected token");
    }
    Ok(val)
}

fn parse_add(chars: &[char], pos: &mut usize) -> Result<f64, &'static str> {
    let mut left = parse_mul(chars, pos)?;
    while *pos < chars.len() {
        match chars[*pos] {
            '+' => {
                *pos += 1;
                left += parse_mul(chars, pos)?;
            }
            '-' => {
                *pos += 1;
                left -= parse_mul(chars, pos)?;
            }
            _ => break,
        }
    }
    Ok(left)
}

fn parse_mul(chars: &[char], pos: &mut usize) -> Result<f64, &'static str> {
    let mut left = parse_unary(chars, pos)?;
    while *pos < chars.len() {
        match chars[*pos] {
            '*' => {
                *pos += 1;
                left *= parse_unary(chars, pos)?;
            }
            '/' => {
                *pos += 1;
                let r = parse_unary(chars, pos)?;
                if r == 0.0 {
                    return Err("division by zero");
                }
                left /= r;
            }
            '%' => {
                *pos += 1;
                let r = parse_unary(chars, pos)?;
                if r == 0.0 {
                    return Err("modulo by zero");
                }
                left %= r;
            }
            _ => break,
        }
    }
    Ok(left)
}

fn parse_unary(chars: &[char], pos: &mut usize) -> Result<f64, &'static str> {
    if *pos < chars.len() && chars[*pos] == '-' {
        *pos += 1;
        return Ok(-parse_unary(chars, pos)?);
    }
    if *pos < chars.len() && chars[*pos] == '+' {
        *pos += 1;
        return parse_unary(chars, pos);
    }
    parse_primary(chars, pos)
}

fn parse_primary(chars: &[char], pos: &mut usize) -> Result<f64, &'static str> {
    if *pos >= chars.len() {
        return Err("incomplete expression");
    }
    if chars[*pos] == '(' {
        *pos += 1;
        let v = parse_add(chars, pos)?;
        if *pos >= chars.len() || chars[*pos] != ')' {
            return Err("missing ')'");
        }
        *pos += 1;
        return Ok(v);
    }
    let start = *pos;
    while *pos < chars.len() && (chars[*pos].is_ascii_digit() || chars[*pos] == '.') {
        *pos += 1;
    }
    if *pos == start {
        return Err("expected number");
    }
    let num_str: String = chars[start..*pos].iter().collect();
    num_str.parse::<f64>().map_err(|_| "invalid number")
}

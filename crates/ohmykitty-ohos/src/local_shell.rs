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
    "man",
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
    "@", "base64", "broadcast", "calc", "cat", "cd", "dig", "echo", "font", "kitty", "ls", "man",
    "mark", "nslookup", "omk", "ping", "split", "tab", "theme",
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
        "man" => &[
            "ohmykitty",
            "ssh",
            "mosh",
            "ai",
            "sftp",
            "tmux",
            "omk",
            "keys",
            "harmony",
        ],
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

/// Built-in Unix-style `man` documentation engine for OhmyKitty v1.0.0.
/// Mirrors the complete First-Launch Feature Guide inside the local shell.
pub fn cmd_man(raw_args: &str, version: &str) -> String {
    let tokens: Vec<&str> = raw_args.split_whitespace().collect();
    let topic = match tokens.as_slice() {
        [] => "ohmykitty",
        [sec, name, ..] if sec.chars().all(|c| c.is_ascii_digit()) => name,
        [name, ..] => name,
    };

    let h = "\x1b[1;38;2;203;166;247m"; // violet section header
    let b = "\x1b[1;38;2;137;180;250m"; // blue command/title
    let t = "\x1b[38;2;148;226;213m"; // teal accent
    let g = "\x1b[38;2;166;227;161m"; // green accent
    let y = "\x1b[38;2;249;226;175m"; // yellow note
    let d = "\x1b[38;2;147;153;178m"; // muted gray
    let r = "\x1b[0m";

    match topic.to_ascii_lowercase().as_str() {
        "ohmykitty" | "kitty" | "intro" | "guide" => format!(
            "{b}OHMYKITTY(1){r}              {d}OhmyKitty v{version} 用户手册{r}              {b}OHMYKITTY(1){r}\r\n\
             \r\n\
             {h}NAME{r}\r\n\
             \x20\x20ohmykitty — 鸿蒙原生 GPU 远程开发工作台（SSHv2 · Mosh · AI CLI · SFTP · tmux）\r\n\
             \r\n\
             {h}SYNOPSIS{r}\r\n\
             \x20\x20{t}man ohmykitty{r} | {t}man ssh{r} | {t}man mosh{r} | {t}man ai{r} | {t}man sftp{r} | {t}man tmux{r} | {t}man omk{r} | {t}man keys{r} | {t}man harmony{r}\r\n\
             \r\n\
             {h}1. 核心界面与 3 秒续工作{r}\r\n\
             \x20\x20• {g}首页（HomeDashboard）{r}：一键继续上次多标签工作区、切换项目工作区与最近远端文件。\r\n\
             \x20\x20• {g}T1 控制台{r}：点底栏 {b}T1{r} 打开 7 大模块（主机/AI/tmux/文件/片段/转发/设置），任何子页面返回均回到原标签。\r\n\
             \x20\x20• {g}⌘ 全局搜索{r}：单框检索项目、活跃会话、主机、文件、草稿、AI 消息、设置与主题。\r\n\
             \x20\x20• {g}✎ 多行编辑器 & ⊹ 触控板{r}：写长中文命令/AI Prompt 自动 HUKS 加密存草稿；四向滑动微调光标。\r\n\
             \x20\x20• {g}命令分块 & Carbon 快照{r}：Warp 风格输出卡片折叠复制；一键脱敏（隐去 IP/Token）分享终端快照。\r\n\
             \r\n\
             {h}2. 安全传输与隧道网络（详见 man ssh / man mosh）{r}\r\n\
             \x20\x20• {g}纯 Rust SSHv2（russh 0.66）{r}：后量子混合密钥交换 {t}mlkem768x25519{r}、2FA/OTP、{t}known_hosts{r} TOFU 管理。\r\n\
             \x20\x20• {g}多跳跳板 & 全功能隧道{r}：支持最多 5 跳递归 ProxyJump、{t}-L{r} 本地转发、{t}-R{r} 反向映射、{t}-D{r} SOCKS5 动态代理。\r\n\
             \x20\x20• {g}Mosh 弱网漫游{r}：AES-128-OCB3 加密、高延迟自适应本地预测回显、UDP 被拦 3 秒自动提示切回 SSH。\r\n\
             \r\n\
             {h}3. 移动 AI 编程 & tmux 工作台（详见 man ai / man tmux）{r}\r\n\
             \x20\x20• {g}AI 会话发现{r}：自动扫描远端 tmux 中的 Claude / Codex / Gemini(agy) / OpenCode / Aider，支持桌面尺寸保护。\r\n\
             \x20\x20• {g}审查与接力{r}：文件级 Git Diff 审查（含基准快照对比）、Prompt 模板库、原生 Markdown 阅读模式、传图给 AI。\r\n\
             \x20\x20• {g}精准提醒{r}：OSC 99 系统通知排队与点击直达原窗格，支持锁屏隐正文与单主机静音。\r\n\
             \r\n\
             {h}4. SFTP 流式文件与鸿蒙生态（详见 man sftp / man harmony）{r}\r\n\
             \x20\x20• {g}64 KB 分块异步传输中心{r}：10 文件多选上传、速率/ETA、断点续传、文件冲突 Diff 与原子保存。\r\n\
             \x20\x20• {g}鸿蒙原生体验{r}：2×2/2×4 桌面服务卡片、系统分享菜单接收、通知栏进度条、折叠屏悬停触控、口令加密换机迁移。\r\n\
             \r\n\
             {h}SEE ALSO{r}\r\n\
             \x20\x20{y}help{r} (命令速查) · {y}fastfetch{r} (系统信息) · {y}man ssh{r} · {y}man ai{r} · {y}man sftp{r} · {y}man keys{r}\r\n"
        ),
        "ssh" => format!(
            "{b}SSH(1){r}                    {d}OhmyKitty v{version} 加密传输手册{r}                    {b}SSH(1){r}\r\n\
             \r\n\
             {h}核心能力{r}\r\n\
             \x20\x20• 引擎：纯 Rust {t}russh 0.66.2{r}（零 unsafe 代码），默认协商后量子 {t}mlkem768x25519-sha256{r} + ChaCha20/AES-GCM。\r\n\
             \x20\x20• 认证：密码、PEM 私钥（HUKS 硬件级加密存储）、生物识别解锁、{g}keyboard-interactive (2FA/OTP){r}。\r\n\
             \x20\x20• 指纹校验：每台主机及每一跳跳板机均走 SHA-256 TOFU 校验；可在「设置 → 已信任主机指纹」随时查看或撤销。\r\n\
             \x20\x20• 多跳 ProxyJump：在主机编辑中绑定跳板机，支持 {t}A → B → C → Target{r} 最多 5 跳递归建连。\r\n\
             \x20\x20• 端口转发（T1 → 转发）：\r\n\
             \x20\x20\x20\x20- {b}-L 本地{r}：映射远端端口到手机 127.0.0.1，支持一键浏览器预览（终端双击 localhost:PORT 也可直开）。\r\n\
             \x20\x20\x20\x20- {b}-R 反向{r}：将本机服务暴露到远端监听端口（SSH 模式）。\r\n\
             \x20\x20\x20\x20- {b}-D SOCKS5{r}：纯 Rust RFC 1928 动态代理（支持 IPv4/域名/IPv6，SSH 与 Mosh 侧信道均可用）。\r\n\
             \x20\x20• 查看协商算法：连接后点 T1 顶栏绿色 {g}PQ{r} 徽章。\r\n"
        ),
        "mosh" => format!(
            "{b}MOSH(1){r}                   {d}OhmyKitty v{version} 弱网漫游手册{r}                   {b}MOSH(1){r}\r\n\
             \r\n\
             {h}核心能力{r}\r\n\
             \x20\x20• 协议：SSH 引导启动远端 {t}mosh-server{r} 后切换至纯 Rust UDP/SSP（{t}AES-128-OCB3{r} 认证加密）。\r\n\
             \x20\x20• 网络漫游：Wi-Fi ↔ 5G 切换、熄屏唤醒自动重建 UDP Socket，会话与 Neovim 光标不断线。\r\n\
             \x20\x20• 自适应预测回显：实时追踪平滑 RTT，当 {y}RTT ≥ 80ms{r} 自动本地淡灰下划线即时回显，远端回包后无痕校正。\r\n\
             \x20\x20• 防火墙 3 秒降级：若校园/企业网拦截 UDP 60000–61000，3 秒无首包自动弹出横幅一键无缝切回 SSH。\r\n\
             \x20\x20• 侧信道增强：Mosh 模式下 SFTP、tmux、AI 扫描、-L 转发与 -D SOCKS5 均自动走独立 SSH 侧信道。\r\n"
        ),
        "ai" => format!(
            "{b}AI(1){r}                   {d}OhmyKitty v{version} AI 编程工作台手册{r}                   {b}AI(1){r}\r\n\
             \r\n\
             {h}核心能力（T1 → AI）{r}\r\n\
             \x20\x20• 会话发现：自动探测远端 tmux 中的 {t}Claude Code / Codex / Gemini (agy) / OpenCode / Aider{r}。\r\n\
             \x20\x20• 桌面 Keyring 继承：启动 {t}agy{r} 前自动注入桌面 {t}XDG_RUNTIME_DIR{r} 与 {t}DBUS_SESSION_BUS_ADDRESS{r}，免重复登录。\r\n\
             \x20\x20• 安全脱离：点 {b}脱离 tmux{r} 发送 Ctrl-b d 仅让手机退回 Shell，远端与电脑端 AI 进程无损继续。\r\n\
             \x20\x20• 文件级 Git 审查：分组查看 Staged/Unstaged/Untracked，单文件 96KB 按需加载、行号跳转 SFTP、📸 基准对比。\r\n\
             \x20\x20• Prompt 模板库 & 阅读模式：支持 {{var=default}} 填参并附带 Git/选中/终端上下文；原生排版阅读长回复与复制代码块。\r\n\
             \x20\x20• 传图给 AI：相册选图自动传至 {t}.ohmykitty_uploads/{r} 并在多行编辑器预填 {g}@路径{r}。\r\n\
             \x20\x20• OSC 99 精准提醒：在 Hook 中输出 {y}printf '\\033]99;;Task completed\\033\\\\'{r} 触发鸿蒙通知直达原窗格。\r\n"
        ),
        "sftp" => format!(
            "{b}SFTP(1){r}                  {d}OhmyKitty v{version} 流式文件手册{r}                  {b}SFTP(1){r}\r\n\
             \r\n\
             {h}核心能力（T1 → 文件）{r}\r\n\
             \x20\x20• 64 KB 分块异步流式引擎：上传/下载在独立 Tokio 任务分块流式读写，边传大文件边 120 FPS 敲终端。\r\n\
             \x20\x20• 传输中心：支持 10 文件多选上传、实时速率/ETA、暂停取消、字节偏移断点续传与通知栏实时进度条。\r\n\
             \x20\x20• 冲突安全编辑器：FNV-1a 内容哈希检测远端外部修改，支持行级红绿 Diff 对比、原子临时文件写入、查找与替换。\r\n\
             \x20\x20• 双向联动：自动跟随 OSC 7 终端目录，提供可点击路径面包屑、★ 目录收藏夹、在此开终端与系统原生文档预览（PDF/DOCX/图片）。\r\n"
        ),
        "tmux" => format!(
            "{b}TMUX(1){r}                  {d}OhmyKitty v{version} tmux 协同手册{r}                  {b}TMUX(1){r}\r\n\
             \r\n\
             {h}核心能力（T1 → tmux）{r}\r\n\
             \x20\x20• 桌面尺寸保护（默认开启）：自动启用 {t}aggressive-resize on{r} 与 {t}window-size latest{r}，手机接入绝不挤窄电脑大屏。\r\n\
             \x20\x20• 只读旁观（-r）：安全围观电脑端构建或 AI 输出，防止误触按键。\r\n\
             \x20\x20• 主机自动接入：在主机配置中可设置连接后自动接入或询问目标 tmux 会话。\r\n"
        ),
        "omk" => format!(
            "{b}OMK(1){r}                  {d}OhmyKitty v{version} OMK-IR 脚本手册{r}                 {b}OMK(1){r}\r\n\
             \r\n\
             {h}本地与远端编排语法{r}\r\n\
             \x20\x20• 本地即时执行：{t}@ theme dracula; split h 0.45; mark ERROR{r}\r\n\
             \x20\x20• 编译运行/反汇编：{t}omk demo{r} | {t}omk run <script>{r} | {t}omk disasm <script>{r}\r\n\
             \x20\x20• 远端 SSH/Mosh 反向触发（OSC 7770）：\r\n\
             \x20\x20\x20\x20{y}printf '\\x1b]7770;theme tokyo-night; mark WARN\\x1b\\\\'{r}\r\n\
             \x20\x20• 支持指令：let | macro/run/repeat | theme | split | font | mark | broadcast | send | notify | copy\r\n"
        ),
        "keys" => format!(
            "{b}KEYS(1){r}                 {d}OhmyKitty v{version} 手势与快捷键手册{r}                {b}KEYS(1){r}\r\n\
             \r\n\
             {h}触控与移动端交互{r}\r\n\
             \x20\x20• 单击终端：唤起/收起系统键盘；双指捏合：缩放终端字号；上下滑动：平滑滚动历史缓冲。\r\n\
             \x20\x20• 长按文字：自由划词复制/搜/发 AI；双击实体：自动识别 URL、localhost 预览、报错 path:line、IP、Git SHA、颜色与 JSON。\r\n\
             \x20\x20• 悬浮底栏：支持左手/居中/右手贴边，点 {b}SH/CODE/VIM/AI{r} 切换 4 套场景键位；Ctrl 单击一次、双击锁定。\r\n\
             \x20\x20• 折叠屏悬停模式：设置页或 ⌘ 开启「悬停触控模式」，上半屏终端 + 下半屏精准触控板。\r\n\
             \r\n\
             {h}外接蓝牙键盘（Kitty 协议 · Ctrl+Shift+...）{r}\r\n\
             \x20\x20{b}T / W{r} 新建/关闭标签 · {b}← / →{r} 切换标签 · {b}Enter / L{r} 分屏/切布局 · {b}+ / -{r} 调字号\r\n"
        ),
        "harmony" => format!(
            "{b}HARMONY(1){r}               {d}OhmyKitty v{version} 鸿蒙生态手册{r}               {b}HARMONY(1){r}\r\n\
             \r\n\
             {h}鸿蒙原生差异化能力{r}\r\n\
             \x20\x20• 桌面服务卡片：长按桌面图标添加 2×2 / 2×4 卡片，一键「续工作 / AI 台 / 首页」。\r\n\
             \x20\x20• 系统分享菜单：从图库、文件管理、浏览器、微信「分享 → OhmyKitty」，直传远端目录或填入 AI Prompt。\r\n\
             \x20\x20• 通知栏进度与点击直达：SFTP 传输实时显示百分比；点击 AI 通知冷/热启动精准跳回原标签窗格。\r\n\
             \x20\x20• 换机备份与脱敏诊断：T1 → 设置 →「换机备份 / 脱敏诊断」导出剥离私钥的加密备份或脱敏诊断报告。\r\n"
        ),
        other => format!(
            "\x1b[38;2;243;139;168mman:\x1b[0m No manual entry for '{other}'\r\n\
             {d}可用手册：{r}{t}man ohmykitty{r} | {t}man ssh{r} | {t}man mosh{r} | {t}man ai{r} | {t}man sftp{r} | {t}man tmux{r} | {t}man omk{r} | {t}man keys{r} | {t}man harmony\r\n"
        ),
    }
}

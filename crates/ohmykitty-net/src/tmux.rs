//! Remote `tmux` inspection, session management, and desktop-safe attach helpers.
//!
//! All inspection and mutating operations (`list`, `create`, `rename`, `kill`, `select-window`,
//! `detach-clients`, and `window-size` protection) run over the lightweight SSH `exec`
//! side-channel (supported on both SSH and Mosh sessions) without disturbing the active PTY.

use std::collections::BTreeMap;

/// Single window inside a remote `tmux` session.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TmuxWindow {
    pub index: u32,
    pub name: String,
    pub active: bool,
    pub panes: u32,
    pub command: String,
}

/// Summary of a remote `tmux` session and its windows.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TmuxSession {
    pub name: String,
    pub windows_count: u32,
    pub attached: u32,
    pub created: u64,
    pub activity: u64,
    pub windows: Vec<TmuxWindow>,
}

/// Snapshot returned by a single-roundtrip remote `tmux` inspection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TmuxSnapshot {
    pub available: bool,
    pub version: String,
    pub server_running: bool,
    pub sessions: Vec<TmuxSession>,
}

/// POSIX-safe single-quote escaping for remote shell arguments.
pub fn shell_quote(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len() + 2);
    out.push('\'');
    for ch in raw.chars() {
        if ch == '\'' {
            out.push_str("'\\''");
        } else {
            out.push(ch);
        }
    }
    out.push('\'');
    out
}

/// Validate a `tmux` session name (rejects empty names, control chars, and tmux target delimiters `:` / `.`).
pub fn validate_session_name(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Session name cannot be empty".to_string());
    }
    if trimmed.len() > 64 {
        return Err("Session name too long (max 64 chars)".to_string());
    }
    if trimmed
        .chars()
        .any(|c| c.is_control() || c == ':' || c == '.' || c == '\n' || c == '\r')
    {
        return Err("Session name cannot contain ':', '.', or control characters".to_string());
    }
    Ok(trimmed.to_string())
}

/// Build a single-roundtrip POSIX shell command that checks `tmux` availability,
/// version, all active sessions, and all windows across sessions.
pub fn build_inspect_command() -> &'static str {
    concat!(
        "if ! command -v tmux >/dev/null 2>&1; then ",
        "echo '__OMK_TMUX_MISSING__'; ",
        "else ",
        "echo \"__OMK_TMUX_VER__:$(tmux -V 2>/dev/null)\"; ",
        "echo '__OMK_TMUX_SESSIONS__'; ",
        "tmux list-sessions -F '#{session_name}\t#{session_windows}\t#{session_attached}\t#{session_created}\t#{session_activity}' 2>/dev/null || echo '__OMK_TMUX_NO_SERVER__'; ",
        "echo '__OMK_TMUX_WINDOWS__'; ",
        "tmux list-windows -a -F '#{session_name}\t#{window_index}\t#{window_name}\t#{window_active}\t#{window_panes}\t#{pane_current_command}' 2>/dev/null || true; ",
        "fi"
    )
}

/// Parse stdout produced by [`build_inspect_command`] into a structured [`TmuxSnapshot`].
pub fn parse_inspect_output(stdout: &str) -> TmuxSnapshot {
    let mut available = false;
    let mut version = String::new();
    let mut server_running = false;
    let mut sessions_map: BTreeMap<String, TmuxSession> = BTreeMap::new();
    let mut session_order: Vec<String> = Vec::new();

    #[derive(Clone, Copy, PartialEq, Eq)]
    enum Section {
        Header,
        Sessions,
        Windows,
    }
    let mut section = Section::Header;

    for raw_line in stdout.lines() {
        let line = raw_line.trim_end_matches('\r');
        if line == "__OMK_TMUX_MISSING__" {
            return TmuxSnapshot {
                available: false,
                version: String::new(),
                server_running: false,
                sessions: Vec::new(),
            };
        }
        if let Some(ver) = line.strip_prefix("__OMK_TMUX_VER__:") {
            available = true;
            version = ver.trim().to_string();
            continue;
        }
        if line == "__OMK_TMUX_SESSIONS__" {
            available = true;
            section = Section::Sessions;
            continue;
        }
        if line == "__OMK_TMUX_NO_SERVER__" {
            server_running = false;
            continue;
        }
        if line == "__OMK_TMUX_WINDOWS__" {
            section = Section::Windows;
            continue;
        }
        if line.is_empty() {
            continue;
        }

        match section {
            Section::Header => {}
            Section::Sessions => {
                let parts: Vec<&str> = line.split('\t').collect();
                if parts.len() >= 5 {
                    let name = parts[0].to_string();
                    let windows_count = parts[1].parse::<u32>().unwrap_or(1);
                    let attached = parts[2].parse::<u32>().unwrap_or(0);
                    let created = parts[3].parse::<u64>().unwrap_or(0);
                    let activity = parts[4].parse::<u64>().unwrap_or(0);
                    server_running = true;
                    if !sessions_map.contains_key(&name) {
                        session_order.push(name.clone());
                    }
                    sessions_map.insert(
                        name.clone(),
                        TmuxSession {
                            name,
                            windows_count,
                            attached,
                            created,
                            activity,
                            windows: Vec::new(),
                        },
                    );
                }
            }
            Section::Windows => {
                let parts: Vec<&str> = line.split('\t').collect();
                if parts.len() >= 6 {
                    let sess_name = parts[0];
                    let index = parts[1].parse::<u32>().unwrap_or(0);
                    let name = parts[2].to_string();
                    let active = parts[3] == "1";
                    let panes = parts[4].parse::<u32>().unwrap_or(1);
                    let command = parts[5].to_string();
                    if let Some(sess) = sessions_map.get_mut(sess_name) {
                        sess.windows.push(TmuxWindow {
                            index,
                            name,
                            active,
                            panes,
                            command,
                        });
                    }
                }
            }
        }
    }

    let mut sessions = Vec::with_capacity(session_order.len());
    for name in session_order {
        if let Some(mut sess) = sessions_map.remove(&name) {
            sess.windows.sort_by_key(|w| w.index);
            sessions.push(sess);
        }
    }

    TmuxSnapshot {
        available,
        version,
        server_running,
        sessions,
    }
}

/// Build command to create a new detached `tmux` session.
pub fn build_create_session_command(name: &str) -> Result<String, String> {
    let valid = validate_session_name(name)?;
    Ok(format!("tmux new-session -d -s {}", shell_quote(&valid)))
}

/// Build command to rename an existing `tmux` session.
pub fn build_rename_session_command(old_name: &str, new_name: &str) -> Result<String, String> {
    let old_v = validate_session_name(old_name)?;
    let new_v = validate_session_name(new_name)?;
    Ok(format!(
        "tmux rename-session -t {} {}",
        shell_quote(&old_v),
        shell_quote(&new_v)
    ))
}

/// Build command to terminate a `tmux` session.
pub fn build_kill_session_command(name: &str) -> Result<String, String> {
    let valid = validate_session_name(name)?;
    Ok(format!("tmux kill-session -t {}", shell_quote(&valid)))
}

/// Build command to switch the active window inside a `tmux` session.
pub fn build_select_window_command(session_name: &str, window_index: u32) -> Result<String, String> {
    let valid = validate_session_name(session_name)?;
    let target = format!("{valid}:{window_index}");
    Ok(format!("tmux select-window -t {}", shell_quote(&target)))
}

/// Build command to detach clients attached to a session (used for explicit detach action).
pub fn build_detach_session_command(name: &str) -> Result<String, String> {
    let valid = validate_session_name(name)?;
    Ok(format!("tmux detach-client -s {}", shell_quote(&valid)))
}

/// Build side-channel preparation command before attaching from mobile.
///
/// When `protect_desktop_size` is true:
/// - Enables `aggressive-resize on` (helps tmux < 2.9 avoid shrinking all windows to phone width)
/// - Sets `window-size largest` when attaching read-only (zero impact on desktop viewport!)
///   or `window-size latest` when attaching interactively (desktop reclaims full size on focus/input)
/// - Never kicks (`-d`) existing desktop clients.
/// - Optionally selects a specific `window_index` before attaching.
pub fn build_prepare_attach_command(
    name: &str,
    read_only: bool,
    protect_desktop_size: bool,
    window_index: Option<u32>,
) -> Result<String, String> {
    let valid = validate_session_name(name)?;
    let q = shell_quote(&valid);
    let mut cmds: Vec<String> = Vec::new();
    if protect_desktop_size {
        let size_policy = if read_only { "largest" } else { "latest" };
        cmds.push(format!(
            "tmux set-window-option -t {q} aggressive-resize on >/dev/null 2>&1 || true"
        ));
        cmds.push(format!(
            "tmux set-option -t {q} window-size {size_policy} >/dev/null 2>&1 || true"
        ));
    }
    if let Some(idx) = window_index {
        let target = format!("{valid}:{idx}");
        cmds.push(format!(
            "tmux select-window -t {} >/dev/null 2>&1 || true",
            shell_quote(&target)
        ));
    }
    Ok(cmds.join("; "))
}

/// Build a side-channel command that attempts to switch the phone's currently attached `tmux`
/// client (matched by viewport `cols × rows` so desktop clients are NEVER touched) directly via
/// `tmux switch-client -c <tty> -t <session>`, avoiding typing anything into an active TUI
/// (like Codex / Claude / Neovim). Prints `__OMK_TMUX_SWITCHED__` on stdout if switched.
pub fn build_side_channel_switch_command(
    name: &str,
    phone_cols: u32,
    phone_rows: u32,
) -> Result<String, String> {
    let valid = validate_session_name(name)?;
    let q = shell_quote(&valid);
    let inner = format!(
        "c=$(tmux list-clients -F '#{{client_tty}} #{{client_width}} #{{client_height}}' 2>/dev/null | \
         awk -v cw={phone_cols} -v ch={phone_rows} 'function a(x){{return x<0?-x:x}} \
         {{n++; t1=$1; w1=$2; h1=$3; if (!m && a($2-cw)<=4 && a($3-ch)<=4) m=$1}} \
         END{{if (m) print m; else if (n==1 && a(w1-cw)<=12 && a(h1-ch)<=12) print t1}}'); \
         if [ -n \"$c\" ]; then tmux switch-client -c \"$c\" -t {q} >/dev/null 2>&1 && echo __OMK_TMUX_SWITCHED__; fi"
    );
    Ok(format!("sh -c {}", shell_quote(&inner)))
}

/// Build the PTY shell command to attach (or switch if already inside `$TMUX`) without kicking desktop clients.
pub fn build_pty_attach_command(name: &str, read_only: bool) -> Result<String, String> {
    let valid = validate_session_name(name)?;
    let q = shell_quote(&valid);
    if read_only {
        Ok(format!(
            "if [ -n \"$TMUX\" ]; then tmux switch-client -t {q}; else tmux attach-session -r -t {q}; fi\r"
        ))
    } else {
        Ok(format!(
            "if [ -n \"$TMUX\" ]; then tmux switch-client -t {q}; else tmux attach-session -t {q}; fi\r"
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_missing_tmux() {
        let snap = parse_inspect_output("__OMK_TMUX_MISSING__\n");
        assert!(!snap.available);
        assert!(!snap.server_running);
        assert!(snap.sessions.is_empty());
    }

    #[test]
    fn parses_no_running_server() {
        let raw = "__OMK_TMUX_VER__:tmux 3.4\n__OMK_TMUX_SESSIONS__\n__OMK_TMUX_NO_SERVER__\n__OMK_TMUX_WINDOWS__\n";
        let snap = parse_inspect_output(raw);
        assert!(snap.available);
        assert_eq!(snap.version, "tmux 3.4");
        assert!(!snap.server_running);
        assert!(snap.sessions.is_empty());
    }

    #[test]
    fn parses_multi_session_and_windows_snapshot() {
        let raw = concat!(
            "__OMK_TMUX_VER__:tmux 3.4\n",
            "__OMK_TMUX_SESSIONS__\n",
            "dev\t2\t1\t1700000000\t1700000500\n",
            "ai-agent\t1\t0\t1700000100\t1700000600\n",
            "__OMK_TMUX_WINDOWS__\n",
            "dev\t1\tserver\t0\t2\tcargo\n",
            "dev\t0\teditor\t1\t1\tnvim\n",
            "ai-agent\t0\tclaude\t1\t1\tclaude\n",
        );
        let snap = parse_inspect_output(raw);
        assert!(snap.available);
        assert!(snap.server_running);
        assert_eq!(snap.sessions.len(), 2);
        assert_eq!(snap.sessions[0].name, "dev");
        assert_eq!(snap.sessions[0].attached, 1);
        assert_eq!(snap.sessions[0].windows.len(), 2);
        // Windows should be sorted by index
        assert_eq!(snap.sessions[0].windows[0].index, 0);
        assert_eq!(snap.sessions[0].windows[0].command, "nvim");
        assert!(snap.sessions[0].windows[0].active);
        assert_eq!(snap.sessions[0].windows[1].index, 1);
        assert_eq!(snap.sessions[1].name, "ai-agent");
        assert_eq!(snap.sessions[1].windows[0].command, "claude");
    }

    #[test]
    fn validates_names_and_builds_desktop_safe_attach() {
        assert!(validate_session_name("").is_err());
        assert!(validate_session_name("bad:name").is_err());
        assert!(validate_session_name("bad.name").is_err());
        assert_eq!(validate_session_name(" work-1 ").unwrap(), "work-1");

        let prep_ro = build_prepare_attach_command("dev", true, true, Some(2)).unwrap();
        assert!(prep_ro.contains("window-size largest"));
        assert!(prep_ro.contains("aggressive-resize on"));
        assert!(prep_ro.contains("select-window -t 'dev:2'"));

        let prep_rw = build_prepare_attach_command("dev", false, true, None).unwrap();
        assert!(prep_rw.contains("window-size latest"));

        let pty_ro = build_pty_attach_command("dev", true).unwrap();
        assert!(pty_ro.contains("attach-session -r -t 'dev'"));
        assert!(!pty_ro.contains(" -d "));

        let pty_rw = build_pty_attach_command("dev", false).unwrap();
        assert!(pty_rw.contains("attach-session -t 'dev'"));
        assert!(pty_rw.contains("switch-client -t 'dev'"));
    }
}

//! AI CLI Agent Workbench inspection & honest status classification (Sprint 3C).
//!
//! Discovers running CLI AI Agents (`Claude Code`, `Codex CLI`, `Gemini CLI`, `OpenCode`,
//! `Aider`, `Cursor Agent`) inside remote `tmux` panes over the lightweight SSH/Mosh `exec`
//! side-channel. Always reports detection provenance (`heuristic` vs `osc99`) transparently.

use crate::tmux::{shell_quote, validate_session_name};

/// Detected AI CLI tool family.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AiToolKind {
    ClaudeCode,
    CodexCli,
    GeminiCli,
    OpenCode,
    Aider,
    CursorAgent,
}

impl AiToolKind {
    pub fn as_id(self) -> &'static str {
        match self {
            Self::ClaudeCode => "claude",
            Self::CodexCli => "codex",
            Self::GeminiCli => "gemini",
            Self::OpenCode => "opencode",
            Self::Aider => "aider",
            Self::CursorAgent => "cursor",
        }
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::ClaudeCode => "Claude Code",
            Self::CodexCli => "Codex CLI",
            Self::GeminiCli => "Gemini (agy)",
            Self::OpenCode => "OpenCode",
            Self::Aider => "Aider",
            Self::CursorAgent => "Cursor Agent",
        }
    }
}

/// Honest status classification for an AI session pane.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AiSessionStatus {
    WaitingInput,
    Running,
    Completed,
}

impl AiSessionStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::WaitingInput => "waiting_input",
            Self::Running => "running",
            Self::Completed => "completed",
        }
    }
}

/// Single discovered AI agent session running in a remote `tmux` pane.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AiSessionEntry {
    pub target: String,
    pub session_name: String,
    pub window_index: u32,
    pub window_name: String,
    pub pane_index: u32,
    pub tool_id: String,
    pub tool_label: String,
    pub status: AiSessionStatus,
    pub confidence: &'static str,
    pub cwd: String,
    pub command: String,
    pub tail_preview: String,
    pub activity: u64,
}

/// Snapshot returned by a single-roundtrip remote AI workbench scan.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AiWorkbenchSnapshot {
    pub tmux_available: bool,
    pub server_now: u64,
    pub sessions: Vec<AiSessionEntry>,
}

/// Match an AI CLI tool from session name, process command, window name, pane title, or tail preview.
pub fn identify_ai_tool(
    session_name: &str,
    command: &str,
    window_name: &str,
    pane_title: &str,
    tail: &str,
) -> Option<AiToolKind> {
    let combined = format!(
        "{} {} {} {} {}",
        session_name.to_ascii_lowercase(),
        command.to_ascii_lowercase(),
        window_name.to_ascii_lowercase(),
        pane_title.to_ascii_lowercase(),
        tail.to_ascii_lowercase()
    );
    if combined.contains("claude") {
        return Some(AiToolKind::ClaudeCode);
    }
    if combined.contains("codex") {
        return Some(AiToolKind::CodexCli);
    }
    if combined.contains("gemini")
        || combined.contains("antigravity")
        || command.trim().eq_ignore_ascii_case("agy")
        || combined
            .split(|c: char| !c.is_ascii_alphanumeric() && c != '-' && c != '_')
            .any(|tok| tok == "agy")
    {
        return Some(AiToolKind::GeminiCli);
    }
    if combined.contains("opencode") {
        return Some(AiToolKind::OpenCode);
    }
    if combined.contains("aider") {
        return Some(AiToolKind::Aider);
    }
    if combined.contains("cursor-agent") || combined.contains("cursor agent") {
        return Some(AiToolKind::CursorAgent);
    }
    None
}

/// Classify an `OSC 99` notification payload into `"waiting_input"`, `"completed"`, or `"info"`.
pub fn classify_osc99_alert(title: &str, body: &str) -> &'static str {
    let lower = format!("{} {}", title.to_ascii_lowercase(), body.to_ascii_lowercase());
    let waiting_markers = [
        "waiting",
        "permission",
        "approve",
        "approval",
        "confirm",
        "input required",
        "needs input",
        "awaiting",
        "等待输入",
        "等待确认",
        "需要确认",
        "授权",
    ];
    if waiting_markers.iter().any(|m| lower.contains(m)) {
        return "waiting_input";
    }
    let done_markers = [
        "complete",
        "completed",
        "finished",
        "done",
        "succeeded",
        "ready",
        "完成",
        "已结束",
        "构建成功",
    ];
    if done_markers.iter().any(|m| lower.contains(m)) {
        return "completed";
    }
    "info"
}

/// Heuristically classify an AI pane's status from its last few terminal lines + idle age.
pub fn classify_pane_tail(tail: &str, idle_secs: u64) -> AiSessionStatus {
    let lower = tail.to_ascii_lowercase();
    let waiting_patterns = [
        "(y/n)",
        "[y/n]",
        "[y/n/a]",
        "do you want to proceed",
        "do you want to",
        "allow this",
        "allow once",
        "approve",
        "press enter",
        "waiting for",
        "confirm?",
        "yes, allow",
        "是否继续",
        "确认执行",
        "按回车",
    ];
    if waiting_patterns.iter().any(|p| lower.contains(p)) {
        return AiSessionStatus::WaitingInput;
    }

    let running_patterns = [
        "thinking",
        "working",
        "running",
        "esc to interrupt",
        "ctrl+c to cancel",
        "generating",
        "searching",
        "reading ",
        "editing ",
        "⠋",
        "⠙",
        "⠹",
        "⠸",
        "⠼",
        "⠴",
        "⠦",
        "⠧",
        "⠇",
        "⠏",
    ];
    if idle_secs < 12 && running_patterns.iter().any(|p| lower.contains(p)) {
        return AiSessionStatus::Running;
    }

    let trimmed_lines: Vec<&str> = tail
        .lines()
        .map(|l| l.trim())
        .filter(|l| !l.is_empty())
        .collect();
    if let Some(last) = trimmed_lines.last() {
        let prompt_like = last.starts_with('❯')
            || last.starts_with('>')
            || last.contains("? for shortcuts")
            || last.contains("type your message");
        if prompt_like && idle_secs >= 15 {
            return AiSessionStatus::Completed;
        }
    }

    if idle_secs >= 25 {
        AiSessionStatus::Completed
    } else {
        AiSessionStatus::Running
    }
}

/// Single-roundtrip POSIX `sh -c` command that lists all `tmux` panes using a non-whitespace
/// delimiter (`|OMK|`) and captures a compact 5-line tail per pane (immune to `zsh`/`fish`/empty-field
/// `IFS` pitfalls), letting Rust perform exact AI agent detection & status classification.
pub fn build_ai_inspect_command() -> &'static str {
    concat!(
        "sh -c '",
        "if ! command -v tmux >/dev/null 2>&1; then ",
        "echo __OMK_AI_NO_TMUX__; ",
        "else ",
        "echo \"__OMK_AI_NOW__:$(date +%s 2>/dev/null || echo 0)\"; ",
        "tmux list-panes -a -F \"#{session_name}|OMK|#{window_index}|OMK|#{window_name}|OMK|#{pane_index}|OMK|#{pane_current_command}|OMK|#{pane_current_path}|OMK|#{pane_title}|OMK|#{window_activity}\" 2>/dev/null | ",
        "while IFS= read -r line; do ",
        "  printf \"__OMK_AI_PANE__|OMK|%s\\n\" \"$line\"; ",
        "  t=$(printf \"%s\" \"$line\" | awk -F\"\\\\|OMK\\\\|\" \"{print \\$1\\\":\\\"\\$2\\\".\\\"\\$4}\"); ",
        "  if [ -n \"$t\" ]; then ",
        "    tmux capture-pane -p -t \"$t\" -S -6 2>/dev/null | tail -n 5 | sed \"s/^/__OMK_AI_TAIL__:/\"; ",
        "  fi; ",
        "done; ",
        "fi'"
    )
}

/// Parse stdout from [`build_ai_inspect_command`] into an [`AiWorkbenchSnapshot`].
pub fn parse_ai_inspect_output(stdout: &str) -> AiWorkbenchSnapshot {
    let mut tmux_available = true;
    let mut server_now: u64 = 0;

    struct Pending {
        session_name: String,
        window_index: u32,
        window_name: String,
        pane_index: u32,
        command: String,
        cwd: String,
        title: String,
        activity: u64,
        tail_lines: Vec<String>,
    }

    let mut items: Vec<Pending> = Vec::new();

    for raw in stdout.lines() {
        let line = raw.trim_end_matches('\r');
        if line == "__OMK_AI_NO_TMUX__" {
            tmux_available = false;
            continue;
        }
        if let Some(now_s) = line.strip_prefix("__OMK_AI_NOW__:") {
            server_now = now_s.trim().parse::<u64>().unwrap_or(0);
            continue;
        }
        if let Some(rest) = line.strip_prefix("__OMK_AI_PANE__|OMK|") {
            let parts: Vec<&str> = rest.split("|OMK|").collect();
            if parts.len() >= 8 {
                items.push(Pending {
                    session_name: parts[0].to_string(),
                    window_index: parts[1].parse::<u32>().unwrap_or(0),
                    window_name: parts[2].to_string(),
                    pane_index: parts[3].parse::<u32>().unwrap_or(0),
                    command: parts[4].to_string(),
                    cwd: parts[5].to_string(),
                    title: parts[6].to_string(),
                    activity: parts[7].parse::<u64>().unwrap_or(0),
                    tail_lines: Vec::new(),
                });
            }
            continue;
        }
        if let Some(rest) = line.strip_prefix("__OMK_AI_PANE__\t") {
            let parts: Vec<&str> = rest.split('\t').collect();
            if parts.len() >= 8 {
                items.push(Pending {
                    session_name: parts[0].to_string(),
                    window_index: parts[1].parse::<u32>().unwrap_or(0),
                    window_name: parts[2].to_string(),
                    pane_index: parts[3].parse::<u32>().unwrap_or(0),
                    command: parts[4].to_string(),
                    cwd: parts[5].to_string(),
                    title: parts[6].to_string(),
                    activity: parts[7].parse::<u64>().unwrap_or(0),
                    tail_lines: Vec::new(),
                });
            }
            continue;
        }
        if let Some(tail_line) = line.strip_prefix("__OMK_AI_TAIL__:") {
            if let Some(last) = items.last_mut() {
                let t = tail_line.trim();
                if !t.is_empty() {
                    last.tail_lines.push(t.to_string());
                }
            }
        }
    }

    let mut sessions = Vec::with_capacity(items.len());
    for item in items {
        let tail_joined = item.tail_lines.join("\n");
        let Some(tool) = identify_ai_tool(
            &item.session_name,
            &item.command,
            &item.window_name,
            &item.title,
            &tail_joined,
        ) else {
            continue;
        };
        let idle_secs = if server_now > 0 && item.activity > 0 {
            server_now.saturating_sub(item.activity)
        } else {
            0
        };
        let status = classify_pane_tail(&tail_joined, idle_secs);
        let tail_preview = item
            .tail_lines
            .iter()
            .rev()
            .take(2)
            .cloned()
            .collect::<Vec<_>>()
            .into_iter()
            .rev()
            .collect::<Vec<_>>()
            .join(" | ");
        let target = format!(
            "{}:{}.{}",
            item.session_name, item.window_index, item.pane_index
        );
        sessions.push(AiSessionEntry {
            target,
            session_name: item.session_name,
            window_index: item.window_index,
            window_name: item.window_name,
            pane_index: item.pane_index,
            tool_id: tool.as_id().to_string(),
            tool_label: tool.display_name().to_string(),
            status,
            confidence: "heuristic",
            cwd: item.cwd,
            command: item.command,
            tail_preview,
            activity: item.activity,
        });
    }

    // Prioritize waiting_input -> running -> completed, then newest activity
    sessions.sort_by(|a, b| {
        let rank = |s: AiSessionStatus| match s {
            AiSessionStatus::WaitingInput => 0u8,
            AiSessionStatus::Running => 1u8,
            AiSessionStatus::Completed => 2u8,
        };
        rank(a.status)
            .cmp(&rank(b.status))
            .then_with(|| b.activity.cmp(&a.activity))
    });

    AiWorkbenchSnapshot {
        tmux_available,
        server_now,
        sessions,
    }
}

/// Build side-channel preparation command to select the exact `session:window.pane` before attaching.
pub fn build_prepare_ai_pane_command(
    session_name: &str,
    window_index: u32,
    pane_index: u32,
    read_only: bool,
    protect_desktop_size: bool,
) -> Result<String, String> {
    let valid = validate_session_name(session_name)?;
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
    let win_target = format!("{valid}:{window_index}");
    let pane_target = format!("{valid}:{window_index}.{pane_index}");
    cmds.push(format!(
        "tmux select-window -t {} >/dev/null 2>&1 || true",
        shell_quote(&win_target)
    ));
    cmds.push(format!(
        "tmux select-pane -t {} >/dev/null 2>&1 || true",
        shell_quote(&pane_target)
    ));
    Ok(cmds.join("; "))
}

/// Build side-channel command to launch a fresh detached `tmux` session running a chosen AI CLI.
pub fn build_launch_ai_session_command(
    session_name: &str,
    tool_cmd: &str,
    cwd: Option<&str>,
) -> Result<String, String> {
    let valid = validate_session_name(session_name)?;
    let allowed_cmd = match tool_cmd.trim() {
        "claude" | "codex" | "gemini" | "agy" | "opencode" | "aider" => tool_cmd.trim(),
        _ => return Err("Unsupported AI CLI command".to_string()),
    };
    let mut cmd = format!("tmux new-session -d -s {}", shell_quote(&valid));
    if let Some(dir) = cwd.map(str::trim).filter(|s| !s.is_empty()) {
        cmd.push_str(&format!(" -c {}", shell_quote(dir)));
    }
    // Run inside the user's login+interactive shell (`-lic`) so ~/.zshrc / ~/.bashrc / ~/.local/bin PATH is loaded,
    // AND inherit Linux desktop session D-Bus (`XDG_RUNTIME_DIR` + `DBUS_SESSION_BUS_ADDRESS`) so `agy` / CLI tools
    // can seamlessly access Fedora's unlocked GNOME Keyring / KDE Wallet without re-prompting Google OAuth login!
    let keyring_env = "export XDG_RUNTIME_DIR=\"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}\"; [ -S \"$XDG_RUNTIME_DIR/bus\" ] && [ -z \"$DBUS_SESSION_BUS_ADDRESS\" ] && export DBUS_SESSION_BUS_ADDRESS=\"unix:path=$XDG_RUNTIME_DIR/bus\"; ";
    let body = if allowed_cmd == "agy" || allowed_cmd == "gemini" {
        format!("{keyring_env}if command -v agy >/dev/null 2>&1; then agy; elif command -v gemini >/dev/null 2>&1; then gemini; else echo \"未找到 agy 或 gemini 命令\"; fi; exec ${{SHELL:-bash}} -l")
    } else {
        format!("{keyring_env}{allowed_cmd}; exec ${{SHELL:-bash}} -l")
    };
    let launch_inner = format!("${{SHELL:-bash}} -lic {}", shell_quote(&body));
    cmd.push_str(&format!(" {}", shell_quote(&launch_inner)));
    Ok(cmd)
}

/// Per-file change summary for UX-3 File-Level Git Review.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GitFileChange {
    pub path: String,
    pub code: String,
    /// `"staged"`, `"unstaged"`, or `"untracked"`.
    pub section: String,
    pub added: i32,
    pub deleted: i32,
    pub binary: bool,
}

/// Snapshot returned by a single-roundtrip remote Git status + file-level numstat + summary diff inspection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GitDiffSnapshot {
    pub is_repo: bool,
    pub root: String,
    pub branch: String,
    pub status_lines: Vec<String>,
    pub files: Vec<GitFileChange>,
    pub total_added: i32,
    pub total_deleted: i32,
    pub stat_summary: String,
    pub diff_text: String,
    pub truncated: bool,
}

/// Build a single-roundtrip POSIX shell command to inspect file-level `git status` + `numstat`
/// (staged & unstaged) + summary `git diff` in `cwd`.
pub fn build_git_diff_command(cwd: Option<&str>) -> String {
    let cd_prefix = match cwd.map(str::trim).filter(|s| !s.is_empty()) {
        Some(dir) => format!("cd {} 2>/dev/null || true; ", shell_quote(dir)),
        None => String::new(),
    };
    format!(
        "{cd_prefix}if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then \
         echo '__OMK_GIT_NOT_REPO__'; \
         else \
         echo \"__OMK_GIT_ROOT__:$(git rev-parse --show-toplevel 2>/dev/null)\"; \
         echo \"__OMK_GIT_BRANCH__:$(git rev-parse --abbrev-ref HEAD 2>/dev/null)\"; \
         echo '__OMK_GIT_STATUS__'; \
         git status --porcelain 2>/dev/null | head -n 150; \
         echo '__OMK_GIT_NUMSTAT_UNSTAGED__'; \
         git diff --numstat 2>/dev/null | head -n 150; \
         echo '__OMK_GIT_NUMSTAT_STAGED__'; \
         git diff --cached --numstat 2>/dev/null | head -n 150; \
         echo '__OMK_GIT_STAT__'; \
         git diff --stat 2>/dev/null | tail -n 1; \
         echo '__OMK_GIT_DIFF__'; \
         git diff --no-color 2>/dev/null | head -c 45000; \
         fi"
    )
}

/// Build a focused on-demand command to fetch the unified diff (or file content for untracked files)
/// of a single file in `cwd`, capped safely at 96 KB so large lockfiles never freeze mobile UI.
pub fn build_git_file_diff_command(
    cwd: Option<&str>,
    file_path: &str,
    staged: bool,
    untracked: bool,
) -> String {
    let cd_prefix = match cwd.map(str::trim).filter(|s| !s.is_empty()) {
        Some(dir) => format!("cd {} 2>/dev/null || true; ", shell_quote(dir)),
        None => String::new(),
    };
    let q_file = shell_quote(file_path.trim());
    if untracked {
        format!(
            "{cd_prefix}if [ -f {q_file} ]; then \
             echo \"diff --git a/{f} b/{f}\"; \
             echo \"--- /dev/null\"; \
             echo \"+++ b/{f}\"; \
             echo \"@@ -0,0 +1,1 @@\"; \
             head -c 96000 {q_file} 2>/dev/null | sed 's/^/+/'; \
             else echo '__OMK_GIT_FILE_MISSING__'; fi",
            f = file_path.trim().replace('"', "'")
        )
    } else if staged {
        format!(
            "{cd_prefix}git diff --cached --no-color -- {q_file} 2>/dev/null | head -c 96000"
        )
    } else {
        format!(
            "{cd_prefix}git diff --no-color -- {q_file} 2>/dev/null | head -c 96000"
        )
    }
}

fn parse_numstat_line(line: &str) -> Option<(String, i32, i32, bool)> {
    let mut parts = line.splitn(3, '\t');
    let add_s = parts.next()?.trim();
    let del_s = parts.next()?.trim();
    let path = parts.next()?.trim().to_string();
    if path.is_empty() {
        return None;
    }
    if add_s == "-" || del_s == "-" {
        return Some((path, 0, 0, true));
    }
    let added = add_s.parse::<i32>().unwrap_or(0);
    let deleted = del_s.parse::<i32>().unwrap_or(0);
    Some((path, added, deleted, false))
}

/// Parse stdout from [`build_git_diff_command`] into a structured [`GitDiffSnapshot`].
pub fn parse_git_diff_output(stdout: &str) -> GitDiffSnapshot {
    use std::collections::HashMap;
    #[derive(Clone, Copy, PartialEq, Eq)]
    enum Sec {
        Header,
        Status,
        NumUnstaged,
        NumStaged,
        Stat,
        Diff,
    }
    let mut sec = Sec::Header;
    let mut is_repo = true;
    let mut root = String::new();
    let mut branch = String::new();
    let mut status_lines: Vec<String> = Vec::new();
    let mut unstaged_stats: HashMap<String, (i32, i32, bool)> = HashMap::new();
    let mut staged_stats: HashMap<String, (i32, i32, bool)> = HashMap::new();
    let mut stat_summary = String::new();
    let mut diff_lines: Vec<&str> = Vec::new();

    for raw in stdout.lines() {
        let line = raw.trim_end_matches('\r');
        if line == "__OMK_GIT_NOT_REPO__" {
            is_repo = false;
            continue;
        }
        if let Some(r) = line.strip_prefix("__OMK_GIT_ROOT__:") {
            root = r.trim().to_string();
            continue;
        }
        if let Some(b) = line.strip_prefix("__OMK_GIT_BRANCH__:") {
            branch = b.trim().to_string();
            continue;
        }
        if line == "__OMK_GIT_STATUS__" {
            sec = Sec::Status;
            continue;
        }
        if line == "__OMK_GIT_NUMSTAT_UNSTAGED__" {
            sec = Sec::NumUnstaged;
            continue;
        }
        if line == "__OMK_GIT_NUMSTAT_STAGED__" {
            sec = Sec::NumStaged;
            continue;
        }
        if line == "__OMK_GIT_STAT__" {
            sec = Sec::Stat;
            continue;
        }
        if line == "__OMK_GIT_DIFF__" {
            sec = Sec::Diff;
            continue;
        }
        match sec {
            Sec::Header => {}
            Sec::Status => {
                if !line.trim().is_empty() {
                    status_lines.push(line.to_string());
                }
            }
            Sec::NumUnstaged => {
                if let Some((path, a, d, bin)) = parse_numstat_line(line) {
                    unstaged_stats.insert(path, (a, d, bin));
                }
            }
            Sec::NumStaged => {
                if let Some((path, a, d, bin)) = parse_numstat_line(line) {
                    staged_stats.insert(path, (a, d, bin));
                }
            }
            Sec::Stat => {
                if !line.trim().is_empty() {
                    stat_summary = line.trim().to_string();
                }
            }
            Sec::Diff => {
                diff_lines.push(line);
            }
        }
    }

    let mut files: Vec<GitFileChange> = Vec::new();
    let mut total_added: i32 = 0;
    let mut total_deleted: i32 = 0;

    for raw in &status_lines {
        if raw.len() < 3 {
            continue;
        }
        let bytes = raw.as_bytes();
        let x = bytes[0] as char;
        let y = bytes[1] as char;
        let path_part = raw[3..].trim();
        let clean_path = match path_part.rsplit_once(" -> ") {
            Some((_, dst)) => dst.trim_matches('"').to_string(),
            None => path_part.trim_matches('"').to_string(),
        };
        if clean_path.is_empty() {
            continue;
        }

        if x == '?' && y == '?' {
            files.push(GitFileChange {
                path: clean_path,
                code: "??".to_string(),
                section: "untracked".to_string(),
                added: 0,
                deleted: 0,
                binary: false,
            });
            continue;
        }
        if x != ' ' && x != '?' {
            let (a, d, bin) = staged_stats.get(&clean_path).copied().unwrap_or((0, 0, false));
            total_added += a;
            total_deleted += d;
            files.push(GitFileChange {
                path: clean_path.clone(),
                code: x.to_string(),
                section: "staged".to_string(),
                added: a,
                deleted: d,
                binary: bin,
            });
        }
        if y != ' ' && y != '?' {
            let (a, d, bin) = unstaged_stats.get(&clean_path).copied().unwrap_or((0, 0, false));
            total_added += a;
            total_deleted += d;
            files.push(GitFileChange {
                path: clean_path,
                code: y.to_string(),
                section: "unstaged".to_string(),
                added: a,
                deleted: d,
                binary: bin,
            });
        }
    }

    let diff_text = diff_lines.join("\n");
    let truncated = diff_text.len() >= 44_000;
    GitDiffSnapshot {
        is_repo,
        root,
        branch,
        status_lines,
        files,
        total_added,
        total_deleted,
        stat_summary,
        diff_text,
        truncated,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_ai_panes_and_ranks_waiting_input_first() {
        let raw = concat!(
            "__OMK_AI_NOW__:1700000100\n",
            "__OMK_AI_PANE__\tdev\t0\tcodex\t0\tnode\t/home/u/app\tcodex\t1700000095\n",
            "__OMK_AI_TAIL__:Working on refactor (esc to interrupt)\n",
            "__OMK_AI_PANE__\tai\t1\tclaude\t0\tclaude\t/home/u/api\tClaude Code\t1700000090\n",
            "__OMK_AI_TAIL__:Run command `cargo test`?\n",
            "__OMK_AI_TAIL__:Do you want to proceed? (y/n)\n",
            "__OMK_AI_PANE__\tdocs\t0\tgemini\t0\tgemini\t/home/u/docs\tGemini CLI\t1700000020\n",
            "__OMK_AI_TAIL__:All files updated.\n",
            "__OMK_AI_TAIL__:❯\n",
        );
        let snap = parse_ai_inspect_output(raw);
        assert!(snap.tmux_available);
        assert_eq!(snap.sessions.len(), 3);
        // Waiting input must be ranked first!
        assert_eq!(snap.sessions[0].tool_id, "claude");
        assert_eq!(snap.sessions[0].status, AiSessionStatus::WaitingInput);
        assert_eq!(snap.sessions[0].confidence, "heuristic");
        assert_eq!(snap.sessions[1].tool_id, "codex");
        assert_eq!(snap.sessions[1].status, AiSessionStatus::Running);
        assert_eq!(snap.sessions[2].tool_id, "gemini");
        assert_eq!(snap.sessions[2].status, AiSessionStatus::Completed);
    }

    #[test]
    fn classifies_osc99_waiting_and_completed_alerts() {
        assert_eq!(
            classify_osc99_alert("Claude Code", "Waiting for permission approval"),
            "waiting_input"
        );
        assert_eq!(
            classify_osc99_alert("Codex", "任务已完成"),
            "completed"
        );
        assert_eq!(
            classify_osc99_alert("Build", "All tests passed — completed"),
            "completed"
        );
        assert_eq!(classify_osc99_alert("Notice", "Connected"), "info");
    }

    #[test]
    fn parses_file_level_git_diff_with_staged_unstaged_and_untracked() {
        let raw = concat!(
            "__OMK_GIT_ROOT__:/home/u/repo\n",
            "__OMK_GIT_BRANCH__:main\n",
            "__OMK_GIT_STATUS__\n",
            "MM src/main.rs\n",
            "A  src/new_mod.rs\n",
            "?? notes.md\n",
            "__OMK_GIT_NUMSTAT_UNSTAGED__\n",
            "12\t4\tsrc/main.rs\n",
            "__OMK_GIT_NUMSTAT_STAGED__\n",
            "5\t1\tsrc/main.rs\n",
            "40\t0\tsrc/new_mod.rs\n",
            "__OMK_GIT_STAT__\n",
            " 2 files changed, 57 insertions(+), 5 deletions(-)\n",
            "__OMK_GIT_DIFF__\n",
            "diff --git a/src/main.rs b/src/main.rs\n",
        );
        let snap = parse_git_diff_output(raw);
        assert!(snap.is_repo);
        assert_eq!(snap.branch, "main");
        assert_eq!(snap.files.len(), 4);
        assert_eq!(snap.total_added, 57);
        assert_eq!(snap.total_deleted, 5);
        assert!(snap.files.iter().any(|f| f.path == "src/main.rs" && f.section == "staged" && f.added == 5));
        assert!(snap.files.iter().any(|f| f.path == "src/main.rs" && f.section == "unstaged" && f.added == 12));
        assert!(snap.files.iter().any(|f| f.path == "notes.md" && f.section == "untracked"));
    }

    #[test]
    fn builds_safe_ai_launch_command() {
        let cmd = build_launch_ai_session_command("ai-claude", "claude", Some("/home/u/my app")).unwrap();
        assert!(cmd.contains("tmux new-session -d -s 'ai-claude'"));
        assert!(cmd.contains("-c '/home/u/my app'"));
        assert!(cmd.contains("claude; exec"));
        let agy_cmd = build_launch_ai_session_command("ai-agy", "agy", None).unwrap();
        assert!(agy_cmd.contains("command -v agy"));
        assert_eq!(identify_ai_tool("ai-agy", "agy", "zsh", "", ""), Some(AiToolKind::GeminiCli));
        // Real-device Fedora Codex case: node/zsh wrapper with session name `ai-codex-0` & `|OMK|` delimiter
        let omk_raw = concat!(
            "__OMK_AI_NOW__:1700000100\n",
            "__OMK_AI_PANE__|OMK|ai-codex-0|OMK|0|OMK|node|OMK|0|OMK|node|OMK|/home/rugers|OMK|Run a test | rugers|OMK|1700000095\n",
            "__OMK_AI_TAIL__:Ask Codex to do anything\n",
        );
        let omk_snap = parse_ai_inspect_output(omk_raw);
        assert_eq!(omk_snap.sessions.len(), 1);
        assert_eq!(omk_snap.sessions[0].tool_id, "codex");
        assert!(build_launch_ai_session_command("bad", "rm -rf /", None).is_err());
    }

    #[test]
    fn parses_git_diff_snapshot_and_non_repo() {
        let not_repo = parse_git_diff_output("__OMK_GIT_NOT_REPO__\n");
        assert!(!not_repo.is_repo);

        let sample = concat!(
            "__OMK_GIT_ROOT__:/home/u/OhmyKitty\n",
            "__OMK_GIT_BRANCH__:main\n",
            "__OMK_GIT_STATUS__\n",
            " M src/main.rs\n",
            "?? notes.md\n",
            "__OMK_GIT_STAT__\n",
            " 1 file changed, 2 insertions(+), 1 deletion(-)\n",
            "__OMK_GIT_DIFF__\n",
            "diff --git a/src/main.rs b/src/main.rs\n",
            "@@ -1,3 +1,4 @@\n",
            "-let x = 1;\n",
            "+let x = 2;\n",
        );
        let snap = parse_git_diff_output(sample);
        assert!(snap.is_repo);
        assert_eq!(snap.root, "/home/u/OhmyKitty");
        assert_eq!(snap.branch, "main");
        assert_eq!(snap.status_lines.len(), 2);
        assert!(snap.stat_summary.contains("1 file changed"));
        assert!(snap.diff_text.contains("+let x = 2;"));
        assert!(!snap.truncated);
    }
}

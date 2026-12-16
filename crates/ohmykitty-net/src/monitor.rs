//! Lightweight read-only remote server telemetry inspector (Sprint 4D).
//!
//! Fetches hostname, uptime, load average, CPU cores, memory usage, root disk usage,
//! and optional NVIDIA GPU metrics in ONE lightweight SSH/Mosh `exec` roundtrip.
//! Never fabricates unavailable fields.

/// Single NVIDIA GPU telemetry row (present only when `nvidia-smi` is available).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GpuMetric {
    pub name: String,
    pub util_percent: u32,
    pub mem_used_mb: u32,
    pub mem_total_mb: u32,
    pub temp_c: u32,
}

/// Snapshot of remote Linux/Unix server health.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServerStatsSnapshot {
    pub hostname: String,
    pub uptime_pretty: String,
    pub load_avg: String,
    pub cpu_cores: u32,
    pub mem_used_mb: u64,
    pub mem_total_mb: u64,
    pub disk_used: String,
    pub disk_total: String,
    pub disk_percent: u32,
    pub gpus: Vec<GpuMetric>,
}

/// Build a single-roundtrip POSIX shell probe for CPU/RAM/Disk/GPU/Uptime.
pub fn build_server_stats_command() -> &'static str {
    concat!(
        "echo \"__OMK_HOST__:$(hostname 2>/dev/null || uname -n)\"; ",
        "echo \"__OMK_UP__:$(uptime -p 2>/dev/null || uptime 2>/dev/null | sed 's/.*up //;s/,.*load.*//')\"; ",
        "echo \"__OMK_LOAD__:$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null || uptime 2>/dev/null | awk -F'load average:' '{print $2}')\"; ",
        "echo \"__OMK_CORES__:$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 0)\"; ",
        "echo \"__OMK_MEM__:$(free -m 2>/dev/null | awk '/^Mem:/ {print $3\" \"$2}')\"; ",
        "echo \"__OMK_DISK__:$(df -h / 2>/dev/null | awk 'NR==2 {print $3\" \"$2\" \"$5}')\"; ",
        "if command -v nvidia-smi >/dev/null 2>&1; then ",
        "  nvidia-smi --query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | sed 's/^/__OMK_GPU__:/'; ",
        "fi"
    )
}

/// Parse stdout from [`build_server_stats_command`] into a structured [`ServerStatsSnapshot`].
pub fn parse_server_stats_output(stdout: &str) -> ServerStatsSnapshot {
    let mut snap = ServerStatsSnapshot {
        hostname: String::new(),
        uptime_pretty: String::new(),
        load_avg: String::new(),
        cpu_cores: 0,
        mem_used_mb: 0,
        mem_total_mb: 0,
        disk_used: String::new(),
        disk_total: String::new(),
        disk_percent: 0,
        gpus: Vec::new(),
    };

    for raw in stdout.lines() {
        let line = raw.trim_end_matches('\r');
        if let Some(v) = line.strip_prefix("__OMK_HOST__:") {
            snap.hostname = v.trim().to_string();
        } else if let Some(v) = line.strip_prefix("__OMK_UP__:") {
            snap.uptime_pretty = v.trim().to_string();
        } else if let Some(v) = line.strip_prefix("__OMK_LOAD__:") {
            snap.load_avg = v.trim().to_string();
        } else if let Some(v) = line.strip_prefix("__OMK_CORES__:") {
            snap.cpu_cores = v.trim().parse::<u32>().unwrap_or(0);
        } else if let Some(v) = line.strip_prefix("__OMK_MEM__:") {
            let parts: Vec<&str> = v.split_whitespace().collect();
            if parts.len() >= 2 {
                snap.mem_used_mb = parts[0].parse::<u64>().unwrap_or(0);
                snap.mem_total_mb = parts[1].parse::<u64>().unwrap_or(0);
            }
        } else if let Some(v) = line.strip_prefix("__OMK_DISK__:") {
            let parts: Vec<&str> = v.split_whitespace().collect();
            if parts.len() >= 3 {
                snap.disk_used = parts[0].to_string();
                snap.disk_total = parts[1].to_string();
                snap.disk_percent = parts[2]
                    .trim_end_matches('%')
                    .parse::<u32>()
                    .unwrap_or(0)
                    .min(100);
            }
        } else if let Some(v) = line.strip_prefix("__OMK_GPU__:") {
            let parts: Vec<&str> = v.split(',').map(str::trim).collect();
            if parts.len() >= 5 {
                snap.gpus.push(GpuMetric {
                    name: parts[0].to_string(),
                    util_percent: parts[1].parse::<u32>().unwrap_or(0).min(100),
                    mem_used_mb: parts[2].parse::<u32>().unwrap_or(0),
                    mem_total_mb: parts[3].parse::<u32>().unwrap_or(0),
                    temp_c: parts[4].parse::<u32>().unwrap_or(0),
                });
            }
        }
    }

    snap
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_linux_server_stats_with_gpu() {
        let sample = concat!(
            "__OMK_HOST__:gpu-box-01\n",
            "__OMK_UP__:up 4 days, 3 hours\n",
            "__OMK_LOAD__:0.42 0.35 0.28\n",
            "__OMK_CORES__:16\n",
            "__OMK_MEM__:6144 32768\n",
            "__OMK_DISK__:120G 500G 25%\n",
            "__OMK_GPU__:NVIDIA RTX 4090, 68, 12400, 24564, 62\n",
        );
        let s = parse_server_stats_output(sample);
        assert_eq!(s.hostname, "gpu-box-01");
        assert_eq!(s.cpu_cores, 16);
        assert_eq!(s.mem_used_mb, 6144);
        assert_eq!(s.mem_total_mb, 32768);
        assert_eq!(s.disk_percent, 25);
        assert_eq!(s.gpus.len(), 1);
        assert_eq!(s.gpus[0].name, "NVIDIA RTX 4090");
        assert_eq!(s.gpus[0].util_percent, 68);
        assert_eq!(s.gpus[0].temp_c, 62);
    }
}

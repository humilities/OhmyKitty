# OhmyKitty 产品与架构演进蓝图 v4.0（Track A · 安全底盘加固 & 传输引擎深水区）

> **双轨并列说明**：本蓝图（**Track A · 底层安全与传输引擎线**）与 [ROADMAP_UX_V4.md](./ROADMAP_UX_V4.md)（**Track B · 产品体验 / 工作流联动 / 鸿蒙生态线**）并列推进，共同指导 `v1.0.0` 发布前收敛与 `v1.1+` 演进。  
> 基于 2026-12-16《Rust 主流 SSH / Mosh 库调研对比与选型指南》对 OhmyKitty 网络层的深度代码审计沉淀生成。  
> **战略目标**：以纯 Rust + 零 GPL 传染的清洁架构，打造兼顾**安全合规、后量子抗性、弱网原生漫游与 120 FPS 零阻塞交互**的鸿蒙旗舰移动远程开发工作台。

---

## 一、v1.0.0 发布前安全与底盘加固冲刺（Sprint 5A · ✅ 已完成并真机装包）

| 编号 | 加固项 | 对应调研教训 / 隐患 | 落地技术方案 | 状态 |
|---|---|---|---|---|
| **S1** | **升级 `russh` 至最新稳定版 + 对齐 `russh-sftp`** | 规避 `russh 0.54.5` 受 2026 年多起已披露 CVE 影响，同时保持 `ring` 后端避坑 `russh#541`（Windows/OHOS 无 CMake/NASM 依赖） | 升级 `Cargo.toml` 至 **`russh 0.66.2` + `russh-sftp 4.0.0`**（保持 `ring` 后端与 `flate2/rsa`），解锁后量子混合密钥交换（PQ-KEX）并消除 `future-incompat` 编译告警 | ✅ 已完成 |
| **S2** | **核心协议栈 `#![forbid(unsafe_code)]`** | 吸收 `mosh-rs` 内存安全红线思路，将不可避免的 FFI 严格隔离在 `ohmykitty-render`（GLES）与 `ohmykitty-ohos`（NAPI/EGL） | 在 `ohmykitty-vt`、`ohmykitty-net`、`ohmykitty-engine` 显式启用 `#![forbid(unsafe_code)]` | ✅ 已完成 |
| **S3** | **彻底修复跳板机 TOFU 校验 & `known_hosts` 管理** | 避免 `check_server_key` 返回 `Ok(true)` 引发 MITM 风险，且解决服务器重装后旧指纹无法清除的运维痛点 | 跳板机直连复用带 TOFU 弹窗的 `ClientHandler`；`SftpSideChannelHandler` 无已知指纹时严格拒绝放行；Mosh 引导指纹透传给侧信道；设置页新增 **已信任主机指纹管理（查看/单条撤销）** | ✅ 已完成 |
| **S4** | **12s TCP 建连超时 & SFTP/Exec 异步防阻塞** | 吸取 `ssh2` 全局锁阻塞教训与 `lablup/bssh#239` 超时隐患 | 所有 `TcpStream::connect` 统一经 `tcp_connect_with_timeout(12s)` + `TCP_NODELAY`；`run_ssh_loop` 内 SFTP 全套操作与 `ExecCommand` 全部 `tokio::spawn` 并发执行，传文件/扫 AI 绝不卡顿终端按键与刷屏 | ✅ 已完成 |
| **S5** | **`keyboard-interactive`（2FA / OTP）认证支持** | 满足企业生产堡垒机、高校超算集群与动态验证码场景刚需 | Rust 侧在 password/key 之后平滑接管 `keyboard-interactive` 挑战（自动应答单次 PAM 密码提示，多步 2FA/OTP 经 `TransportEvent::AuthPrompt` 回传）；前端新增 2FA/OTP 动态码输入弹窗 + `respondAuthPrompt` NAPI | ✅ 已完成 |
| **S6** | **AI 工作台完整会话闭环 & Linux 桌面 Keyring 继承** | 实测反馈：AI 面板缺少退出/脱离按键；SSH/tmux 启动 `agy` 未继承桌面 D-Bus 导致重复拉起 Google 登录 | AI 面板新增 **「脱离 tmux」**（发送 `Ctrl-b d` 仅手机端退回 Shell，桌面与后台 AI 无损存活）与 **「结束会话（二次确认）」**；启动 AI CLI 前自动探测并导出 `XDG_RUNTIME_DIR` 与 `DBUS_SESSION_BUS_ADDRESS`（复用已解锁的 GNOME Keyring / KWallet） | ✅ 已完成 |

---

## 二、v1.1 传输层与弱网体验深水区（Sprint 5B → 5C）

| 冲刺 | 核心能力（吸收优秀案例架构） | 目标体验与技术亮点 | 状态 |
|---|---|---|---|
| **Sprint 5B** | **Mosh 弱网旗舰体验升级**（吸收 `mosh-rs`） | ① **本地预测回显（`PredictiveEchoState`）**：基于 UDP `ts_reply` 计算平滑 RTT，RTT ≥ 80ms 自动即时带淡灰下划线渲染输入字符，收到远端 `host_bytes` 自动无痕回滚替换；② **防火墙 3 秒自动降级**：Mosh UDP 引导成功后若 3 秒无回包，自动弹出顶部降级横幅并一键无缝切回 SSH | ✅ 已完成 |
| **Sprint 5C** | **SFTP 流式传输 & 高级隧道网**（吸收 `openssh-sftp-client` / `openssh`） | ① **64 KB 分块异步流式上传/下载 + 进度条 + 断点续传**；② **递归多跳级联 `ProxyJump`（最多 5 跳 + 环检测）** + **反向转发 `-R`**（`tcpip_forward` + `server_channel_open_forwarded_tcpip`）+ **纯 Rust RFC 1928 本地动态 SOCKS5 代理 `-D`**；③ **协商加密套件与后量子 KEX 详情徽章**（`🔐 PQ` / `🔐 OCB3` 点击查看 KEX / Cipher / 公钥算法 / 跳板跳数 / 指纹） | ✅ 已完成 |

---

## 三、发版节奏原则

1. **双轨全部冲刺（Track A `5A → 5B → 5C` × Track B `UX-1 → UX-5`）已全部工程落地并真机装包**；
2. **真机全流程打磨与 T01–T38 验收确认无重大瑕疵后**，再正式发布 **GitHub Release `v1.0.0`**（附 `PERF_AND_REGRESSION_REPORT.md` 与 `arm64-v8a` 产物说明）。

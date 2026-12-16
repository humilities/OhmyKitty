# OhmyKitty 工程演进日志与变更记录（CHANGELOG）

本文档按时间倒序记录 OhmyKitty 每次功能迭代、技术选型、性能调优与真机 Bug 修复详情，方便追溯每一项改动的**实现技术**与**解决的问题**。

---

## 2026-12-16 · 华为应用市场上架合规筹备（正式包名迁移 + 首启隐私政策同意弹窗 + GitHub Pages 隐私页 + 512×512 官方图标 + 专业级 README）

### 上架 AppGallery Connect 合规与品牌视觉全面升级
- **使用技术与核心改动**：
  1. **正式包名与品牌标识迁移**（`harmony/AppScope/app.json5`、`harmony/entry/src/main/resources/base/element/color.json`）：
     - 将模板包名 `com.example.myapplication` 正式迁移为 **`com.humilities.ohmykitty`**（`vendor: "humilities"`），并将冷启动背景色对齐为深邃 Obsidian 暗夜色 `#0E101A`；
  2. **512×512 官方旗舰应用图标与鸿蒙分层图标**（`docs/assets/app_icon_512.png`、`harmony/AppScope/resources/base/media/*`、`harmony/entry/src/main/resources/base/media/*`）：
     - 全新设计 Obsidian Glass 猫耳 × 终端提示符 `>_` 霓虹紫青渐变图标，输出满铺无圆角 `512×512 PNG`（满足 AGC 图标规范）及鸿蒙分层图标（`background.png` + `foreground.png` + `256×256 startIcon.png`）；
  3. **首启隐私政策同意弹窗 & GitHub Pages 隐私页**（`components/session/PrivacyConsentModal.ets`、`model/HostStore.ets`、`pages/Index.ets`、`PRIVACY.md`、`docs/privacy.html`）：
     - 严格遵循华为应用市场隐私合规要求：首次启动在任何网络/通知操作之前弹出 `PrivacyConsentModal`，清晰列明零采集承诺与 `INTERNET / KEEP_BACKGROUND_RUNNING / ACCESS_BIOMETRIC` 三项权限最小化用途，支持展开全文/打开公网链接、`不同意并退出`（`terminateSelf()`）与 `同意并继续`；T1 设置页同步提供「隐私政策与系统权限声明」常驻入口；
     - 新增符合上架审核要求的 [PRIVACY.md](../PRIVACY.md) 与移动端适配的 [docs/privacy.html](privacy.html)；
  4. **专业级开源旗舰 `README.md` 重构**：新增居中 Logo 与徽章、特性全景矩阵、Mermaid 分层架构图、内置 `man` 手册速查、完整源码构建指引与合规文档导航。

## 2026-12-16 · v1.0.0 正式发布（首启交互式功能说明 + 内置 Shell `man` 完整手册体系）

### v1.0.0 里程碑封板
- **使用技术与核心升级**：
  1. **内置本地 Shell `man` 手册引擎**（`crates/ohmykitty-ohos/src/local_shell.rs`、`crates/ohmykitty-ohos/src/lib.rs`）：
     - 在纯 Rust 沙盒本地 Shell 中新增完整 Unix 风格 `man` 命令与 TAB 补全：支持 `man ohmykitty`（全量总览）以及 8 套专题手册（`man ssh` / `man mosh` / `man ai` / `man sftp` / `man tmux` / `man omk` / `man keys` / `man harmony`），彩色 ANSI 排版并自动读取 `ENGINE_VERSION`（`v1.0.0`）；欢迎横幅与 `help` 命令同步提示 `man ohmykitty`；
  2. **首启交互式 5 分区功能说明弹窗**（`components/session/OnboardingSheet.ets`、`model/HostStore.ets`、`components/session/CommandPalette.ets`、`pages/Index.ets`）：
     - 升级为 Obsidian Glass 5 标签交互式引导（`终端与交互 / SSH & Mosh / AI 与 tmux / SFTP 与鸿蒙 / FAQ`），与 `man ohmykitty` 内容完全对齐，底部提供 **「终端看 man」**（一键直出 `man ohmykitty`）、**「添加主机」** 与 **「开始使用」**；
     - 随时可在 **T1 → 设置 → OhmyKitty v1.0 功能说明** 或 **`⌘` 全局搜索** 再次查阅（支持完整 T1 返回栈）；
  3. **版本号正式升至 `v1.0.0`**（`Cargo.toml`、`harmony/AppScope/app.json5`）：全 Workspace 6 个 Crate 与鸿蒙工程统一对齐 `1.0.0`，通过 `cargo test` 32/32、Release `arm64-v8a` `.so`、签名 HAP 真机装包，并发布 GitHub Release **`v1.0.0`**。

## 2026-12-16 · 旗舰 Obsidian Glass UI 全面美化 & T1 抽屉全量返回栈根治

### 界面美学重构 & 导航一致性修复（真机截图反馈闭环）
- **使用技术与核心改进**：
  1. **根治横竖屏 T1 顶栏及全部弹窗顶部裁切问题**（`pages/Index.ets` 及全项目 29 处纵向 `Scroll()`）：
     - 定位到 ArkUI `Scroll` 默认采用 `Alignment.Center`，内容超出 `maxHeight` 时会将首行向上顶出视口导致 T1 顶栏被截断一半；
     - 将 T1 控制抽屉重构为 **三段式固定骨架**：**固定顶栏（会话状态 + 紧凑 `PQ/OCB3` 徽章 + `首页 / 监控 / 重连 / 竖横屏 / 断开 / ✕`）** + **固定凹槽分段标签栏（7 项不随内容滚走）** + **`.align(Alignment.TopStart)` 顶部对齐滚动内容区**，并同步为全项目 24 个弹窗/面板的 29 处纵向 `Scroll()` 统一补齐 `.align(Alignment.TopStart)`，彻底消灭任何屏幕比例下的顶部裁切；
  2. **AI 工作台按钮去重与视觉层级重构**（`components/session/AiPanel.ets`）：
     - 清除重复出现的 `时间线` 按钮，改为两行 4 等宽对称 Obsidian Glass 网格：第 1 行突出唯一主色按钮 `写 Prompt` + 统一暗色磨砂玻璃 `模板库 / 阅读模式 / 消息`；第 2 行均匀排布 `Git 审查 / 传图给 AI / 时间线 / 脱离 tmux`；
     - 将顶部状态计数与卡片状态徽章升级为 **6vp 语义光点胶囊**，移除杂乱彩色系统 Emoji，统一描边（`1px #2B3048`）与表面层级（`#121420` / `#171A28` / `#0F111B`）；
  3. **统一其余界面视觉语言**（`components/session/PortForwardPanel.ets`、`BackupRestoreModal.ets`、`ShareReceiveModal.ets`、`pages/Index.ets`）：
     - 升级端口转发 `-L/-R/-D`、换机备份、加密详情与 `kitty.conf` 导入弹窗为统一凹槽分段器与 Obsidian Glass 卡片，并完成 `kitty.conf` 弹窗中文化；
  4. **全量 T1 面板返回栈（`modalReturnDrawerTab`）**（`pages/Index.ets`）：
     - 引入统一的 `captureT1ReturnIfOpen()` / `restoreT1DrawerIfNeeded()` 返回栈：无论从 T1 顶栏、AI、SFTP 或设置页点击任何按钮打开新界面（`首页 / 加密详情 / 服务器监控 / 写 Prompt / 模板库 / 阅读模式 / 时间线 / Git 审查 / AI 消息 / 传输中心 / SFTP 文件编辑器 / kitty.conf / 字体边距 / GPU 诊断 / 换机备份 / 草稿中心 / 已信任指纹`），关闭或点「返回」后**100% 精准回到 T1 原标签页**（点击弹窗外黑色遮罩则清空返回栈直接回终端）。

## 2026-12-16 · Sprint 5C + UX-5 双轨圆满收官并真机装包（多跳 ProxyJump + `-R/-D` SOCKS5 隧道 + 后量子加密徽章 + 鸿蒙桌面服务卡片 + 系统分享菜单 + 实况进度通知 + 折叠悬停触控 + 便携加密换机迁移）

### Track A · Sprint 5C（高级隧道网 & 传输安全可观测性）& Track B · UX-5（鸿蒙原生生态与跨设备旗舰体验）
- **使用技术与核心升级**：
  1. **递归多跳级联 `ProxyJump`（最多 5 跳）**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`pages/Index.ets`）：
     - 在零 `unsafe` 的 `ohmykitty-net` 中实现 `connect_ssh_chain()` 递归跳板链路，保持每一跳 `client::Handle` 生命周期存活，每跳严格走 TOFU 校验与 `12s` 超时；新增 `connectSshWithJumps(hops)` NAPI（采用 ASCII `\x1f` 分隔避免多行 PEM 转义问题）；`Index.ets` 自动沿 `jumpHostId` 向上回溯最多 5 跳并内置环路检测；
  2. **反向端口转发 `-R` & 纯 Rust RFC 1928 本地动态 SOCKS5 代理 `-D`**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-net/src/mosh.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`components/session/PortForwardPanel.ets`）：
     - 完整对接 `russh 0.66.2` 的 `session.tcpip_forward`、`cancel_tcpip_forward` 及 `Handler::server_channel_open_forwarded_tcpip`（显式调用 `reply.accept().await` 完成信道握手确认并双向转发至本机目标端口）；
     - 零额外依赖实现纯 Rust RFC 1928 SOCKS5 `CONNECT` 握手解析器（支持 IPv4 / 域名 / IPv6），经 SSH `direct-tcpip`（及 Mosh SSH 侧信道）提供 `-D` 动态代理；`PortForwardPanel` 升级为 **`-L 本地 / -R 反向 / -D SOCKS5`** 三合一隧道管理器；
  3. **协商加密套件与后量子 KEX 徽章**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-net/src/mosh.rs`、`crates/ohmykitty-engine/src/lib.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`pages/Index.ets`）：
     - 新增 `ConnectionCryptoInfo` 与 `TransportEvent::CryptoNegotiated`、暴露 `getConnectionCryptoInfo()` NAPI；连接建立后在 T1 抽屉顶栏展示可点击的 **`🔐 PQ`** / **`🔐 OCB3`** 徽章，弹出查看协议栈、KEX（`mlkem768x25519-sha256`）、对称加密、主机公钥算法、跳板跳数与 SHA-256 指纹；
  4. **鸿蒙桌面服务卡片（`FormExtensionAbility`）**（`module.json5`、`resources/base/profile/form_config.json`、`entryformability/EntryFormAbility.ets`、`widget/pages/WidgetCard.ets`、`entryability/EntryAbility.ets`）：
     - 注册 `EntryFormAbility` 与 2×2 / 2×4 Obsidian Glass 桌面卡片，展示最近项目/主机与工作区统计，点击 **`续工作 / AI 台 / 首页`** 经 `postCardAction` 路由直达对应工作现场；
  5. **鸿蒙系统分享菜单接入（`ohos.want.action.sendData`）**（`module.json5`、`entryability/EntryAbility.ets`、`components/session/ShareReceiveModal.ets`、`pages/Index.ets`）：
     - 支持从图库、截图、文件管理器、浏览器、微信直接将文本/图片/通用文件「分享到 OhmyKitty」，唤起 `ShareReceiveModal` 一键路由至 **远端分块 SFTP 上传 / AI Prompt / 终端多行编辑 / 保存常用片段**；
  6. **实况进度通知桥（`LiveViewBridge`）**（`services/LiveViewBridge.ets`、`components/session/TransferCenterModal.ets`）：
     - 接入鸿蒙 `notificationManager` `downloadTemplate` 常驻进度通知，SFTP 64 KB 分块传输期间在系统通知栏实时更新百分比与速率（无权限时优雅降级）；
  7. **折叠屏三态 & 悬停触控模式**（`services/DeviceLayout.ets`、`pages/Index.ets`）：
     - 升级 `DeviceLayout` 接入 `display.isFoldable()` / `FOLD_STATUS_HALF_FOLDED` 判定，并在设置页与 `⌘` 命令面板新增 **「📱 悬停触控模式」**（上半屏渲染终端、下半屏停靠精准 `CursorTrackpad` 触控板与键盘唤起）；
  8. **便携加密配置迁移 & 一键脱敏诊断**（`services/ConfigBackup.ets`、`components/session/BackupRestoreModal.ets`）：
     - 支持全量导出与合并导入主机、项目、常用片段与自定义 Prompt 模板（**强制剥离所有密码与私钥**，可选口令流加密 + FNV-1a MAC 完整性校验），并支持一键复制自动隐藏 IP 与指纹的脱敏诊断报告。
- **验证与实装**：全库 `cargo test` **32/32 通过**（新增 RFC 1928 SOCKS5 IPv4/域名/IPv6 解析单测），Release `arm64-v8a` `.so` **`9.27 MB`**，`hvigorw.bat clean && assembleHap` **0 Error（15.43s）**，签名 HAP **`12.65 MB`** 已通过 `hdc install -r` 实装至 Huawei nova 12 Pro 真机（待真机验收确认后再发 Release `v1.0.0`）。

## 2026-12-16 · Sprint 5B + UX-4 双轨落地并真机装包（Mosh 本地预测回显 & 3s 防火墙降级 + 64 KB 分块文件传输中心 + SFTP 面包屑/收藏/查找替换 + 命令分块 + Carbon 脱敏快照 + 单手底栏）

### Track A · Sprint 5B（Mosh 弱网旗舰体验）& Track B · UX-4（文件与终端生产力）
- **使用技术与核心升级**：
  1. **Mosh 自适应本地预测回显 & 3 秒 UDP 防火墙自动降级**（`crates/ohmykitty-net/src/mosh.rs`、`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`pages/Index.ets`）：
     - 在纯 Rust 零 `unsafe` 引擎中实现 `PredictiveEchoState`：基于 Mosh 解密包头 `ts_reply` 实时计算 EWMA 平滑 RTT；当 `srtt ≥ 80ms` 时，对可打印 ASCII 输入即时渲染淡灰下划线预测回显（`\x1b[4;90m`），退格键局部消除，收到远端权威 `host_bytes` 或控制键时自动无痕回滚替换为远端真实画面；
     - 在 `run_mosh_session` 内嵌 **3 秒首包看门狗**：若 SSH 引导成功但 3 秒内未收到任何 `DIR_TO_CLIENT` UDP 回包（企业/校园网防火墙拦截 UDP 60000–61000），自动发射 `TransportEvent::MoshUdpBlocked`，前端弹出顶部横幅提供 **`切回 SSH`** 一键无缝降级；
  2. **64 KB 分块异步流式 SFTP 传输引擎 & 统一文件传输中心**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-net/src/mosh.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`components/session/TransferCenterModal.ets`）：
     - 将上传/下载全面重构为 **64 KB 分块异步流式传输**（`sftp_stream_transfer_with` + `Arc<TransferProgress>`），大文件不再整块读入内存，每 64 KB 检查取消标记并支持字节偏移量（`resume_offset`）断点续传；新增 `sftpStartTransfer / sftpPollTransfers / sftpCancelTransfer` NAPI；
     - `pickAndUploadLocalFile` 升级为 **10 文件多选 + 异步拷贝**，`TransferCenterModal` 实时轮询展示进度条、字节数、速率、ETA、暂停取消、断点续传与定位远端目录；
  3. **SFTP 面包屑导航、目录收藏夹 & 编辑器查找替换**（`components/sftp/FileBrowser.ets`、`components/sftp/FileEditor.ets`、`model/HostStore.ets`）：
     - `FileBrowser` 新增可点击路径面包屑条与按主机持久化的 `★` 目录收藏夹；`FileEditor` 新增折叠式「查找 / 替换」栏（实时匹配数、总行数、替换首处/全部替换）；
  4. **可选 Warp 风格「命令分块视图」 & Carbon 风格脱敏快照**（`crates/ohmykitty-vt/src/search.rs`、`components/session/CommandBlocksModal.ets`、`components/session/TerminalSnapshotModal.ets`）：
     - Rust 零 `unsafe` 新增 `extract_command_blocks()` 与 `getCommandBlocks` NAPI，自动切分常用 Shell 提示符命令与输出；`CommandBlocksModal` 支持折叠长输出、单独复制命令/输出、问 AI、一键存片段与转快照；
     - `TerminalSnapshotModal` 提供 4 套 Carbon 主题边框、可选主机名与 **`🛡 一键脱敏`**（自动遮罩 IPv4 / Bearer / `sk-` / `ghp_` / 邮箱），支持复制 Markdown 代码块或脱敏纯文本；
  5. **单手悬浮栏对齐 & 自动场景感知开关**（`model/HostStore.ets`、`pages/Index.ets`）：设置页新增 `左手 / 居中 / 右手` 单手布局切换（收缩胶囊 `[ ⌨ ]` 随左右手贴边）与自动场景开关。
- **验证与实装**：全库 `cargo test` **31/31 通过**（新增 Mosh 预测回显单测 + 命令分块单测），Release `arm64-v8a` `.so` 与 `hvigorw.bat assembleHap` **0 Error（11.89s）**，已通过 `hdc install -r` 实装至 Huawei nova 12 Pro 真机（暂未打 Release Tag）。

## 2026-12-16 · UX-3 落地并真机装包（文件级 Git Diff 审查 + AI 基准快照对比 + Prompt 模板库 + 原生 Markdown 阅读模式 + 任务时间线 + 隐私通知过滤）

### Track B · UX-3（AI 编程体验 2.0 & 文件级 Git Review 全链路落地）
- **使用技术与核心升级**：
  1. **Rust 按需单文件 Git Diff 与软换行逻辑行提取**（`crates/ohmykitty-vt/src/search.rs`、`crates/ohmykitty-engine/src/lib.rs`、`crates/ohmykitty-net/src/ai.rs`、`crates/ohmykitty-ohos/src/lib.rs`）：
     - `build_git_diff_command()` 与 `parse_git_diff_output()` 升级解析 `git status --porcelain` + `git diff --numstat` + `git diff --cached --numstat`，输出按 `staged / unstaged / untracked` 分组的精确文件级 `+added / -deleted` 清单；新增 **`gitInspectFileDiff(cwd, path, staged, untracked)`** NAPI 按需拉取单文件 96 KB 独立限额 Diff（含未追踪新文件预览），彻底消除整库 90 KB 截断瓶颈；
     - 在 `ohmykitty-vt` 零 `unsafe` 环境下新增 `extract_recent_lines()` 并暴露 **`getRecentScreenText(maxLines)`** NAPI，把终端软换行自动重新拼接为纯净 UTF-8 逻辑行，直接支撑阅读模式与 Prompt 上下文附带；
  2. **文件级 Git Review 工作台 & AI 基准快照对比**（`components/session/GitDiffModal.ets`）：
     - 总览页按「未暂存 / 已暂存 / 未追踪」可折叠展示全部改动文件、`+N -M` 行数统计、`✓ 已阅` 进度与 **`📸 记基准` / `基准对比`**（精准高亮自基准快照以来 AI 新改动的文件）；
     - 单文件详情页支持真实新旧双行号、**`↑ / ↓ 块`（Hunk）跳转**、**自动换行/横向滚动切换**、**点击新行号直达 SFTP 编辑器对应行**、点击任意代码块 **`问 AI 此块` / `复制`** 与 **`✓ 标已阅`**；
  3. **Prompt 模板库（支持变量与附加上下文预览）**（`model/PromptTemplateStore.ets`、`components/session/PromptLibraryModal.ets`）：
     - 内置 6 套高频开发模板（代码审查 / 分析当前报错 / 补充单元测试 / 生成 Commit / 排查性能 / 更新文档）并支持自定义增删；支持 `{{变量=默认值}}` 填参、勾选实时附加「Git 状态 / 选中文本 / 最近 40 行终端输出」，发送前完整预览，支持「填入 AI 编辑框」或「直接发送 ↵」；
  4. **原生 AI Markdown 阅读模式**（`components/session/ReadingModeModal.ets`）：
     - 从 Rust 拉取纯净终端逻辑行并原生解析标题、带语言标签与独立 **`复制代码`** 按钮的横滚代码块、横滚 Markdown 表格、引用块、列表与可自由划词的段落，支持 **`A- / A+`** 字号缩放、复制全文与一键引用追问 AI；
  5. **AI Mission Control 升级、隐私通知过滤 & 项目任务时间线**（`components/session/AiPanel.ets`、`components/session/AiAlertCenterModal.ets`、`components/session/TaskTimelineModal.ets`、`model/HostStore.ets`、`model/ProjectStore.ets`、`services/AiNotifier.ets`）：
     - `AiPanel` 顶栏新增 **`模板库 / 阅读模式 / 时间线 / 消息`** 快达与实时状态汇总胶囊（`⏳ 等待 / ⚡ 运行 / ✓ 完成`）；
     - `AiAlertCenterModal` 与 `AiNotifier` 落地 **提醒过滤（全部 / 仅等待确认 / 仅任务完成）**、**锁屏隐藏通知正文**隐私开关与**按主机静音**；
     - 新增最多 80 条轻量元数据活动日志与 **`TaskTimelineModal`**（按主机/项目筛选，方便跨天回溯）。
- **验证与实装**：全库 `cargo test` **29/29 通过**（新增文件级 Git Diff 单测），Release `arm64-v8a` `.so` + `hvigorw.bat assembleHap` **0 Error（12.43s）**，已通过 `hdc install -r` 实装至 Huawei nova 12 Pro 真机（暂未打 Release Tag）。

## 2026-12-16 · UX-2 落地并真机装包（3 秒续工作首页 + `Project Workspace` 项目工作区引擎 + 统一全局搜索 2.0）

### Track B · UX-2（首页、项目工作区与全局搜索全链路闭环）
- **使用技术与核心升级**：
  1. **3 秒续工作移动端首页 & 5 档自定义启动页**（`components/session/HomeDashboard.ets`、`model/HostStore.ets`、`pages/Index.ets`）：
     - 全新 Obsidian Glass 首页整合：**统一搜索栏**、**「继续工作」主卡片**（智能区分活跃会话回到终端 vs 冷启动一键恢复上次工作区）、**实时在线会话与 AI 待处理动态**、**项目工作区卡片组**、**常用设备横向胶囊**、**最近远端文件**与**未保存草稿快达徽章**；
     - 在 `HostStore` 新增 `LaunchPageMode`（`首页 / 上次工作区 / 主机 / AI / 直接终端`），设置页可随心切换；同时在 T1 抽屉顶栏与 `⌘` 命令面板首行提供 **`⌂ 首页`** 一键返回入口；
  2. **`Project Workspace` 核心对象与一键联动引擎**（`model/ProjectStore.ets`、`components/session/ProjectFormModal.ets`、`pages/Index.ets`）：
     - 新增 `ProjectStore` 持久化项目工作区（绑定 `hostId / workDir / tmuxSession / defaultAiTool / devPort / splitMode / accentColor / pinned / notes`）与最近打开的远端文件列表（`RecentFileRecord`，最多 12 条，浏览或双击错误 `path:line` 自动沉淀）；
     - 首页项目卡片提供 **`终端 / AI / 文件 / Git / :端口预览`** 快捷入口：点击后若目标主机已连接则直接复用对应标签秒切，未连接则自动建连并在握手成功后经 `runPendingProjectAction` 自动执行 `cd` 进目录、附着/新建项目 `tmux`、打开指定目录 SFTP / Git Diff 或拉起 `-L` 开发预览隧道；
  3. **统一全局搜索（Command Palette 2.0）**（`components/session/CommandPalette.ets`、`pages/Index.ets`）：
     - 升级 `CommandPalette` 支持单框跨 **9 大类别**实时检索：**项目、活跃会话标签、主机、最近远端文件、未保存草稿、AI 通知、8 大高频设置项（启动页/指纹/草稿隐私/旋屏/语言/生物锁/Neovim/kitty.conf）、运维片段与配色主题**，彻底消除功能增多后找不到设置入口的痛点。
- **验证与实装**：`hvigorw.bat assembleHap --no-daemon` **0 Error（8.89s）**，已通过 `hdc install -r` 实装至 Huawei nova 12 Pro 真机（暂未打 Release Tag）。

## 2026-12-16 · UX-1 落地并真机装包（多标签工作区精准恢复与撤销 + `TabRuntimeContext` 状态解耦 + 64-bit 无碰撞草稿中心 + AI 通知点击直达与消息队列）

### Track B · UX-1（v1.0 发布前日常稳定期核心工程项全部落地）
- **使用技术与根因修复**：
  1. **多标签工作区精准恢复 & 最近关闭标签即时撤销**（`model/WorkspaceState.ets`、`components/session/RecoverySheet.ets`、`pages/Index.ets`）：
     - 彻底修复 `restoreAllSavedTabs()` 过去仅连首标签与异步切标签错位问题：先同步重建全部标签布局与每标签运行上下文，再按显式 `targetTabId` 逐一并发绑定连接所有远程标签（启用生物锁时整批恢复仅验证一次），最后切回上次活跃标签并弹出诚实汇总提示（已恢复标签数 / 已发起连接数 / 已删除主机数）；
     - `RecoverySheet` 新增 **「仅恢复布局」** 与 **「恢复全部」** 双路径，并展示各标签上次保存的 `cwd` 与 `tmuxSession`；
     - 关闭任意标签自动写入 `recentlyClosedTabs`（最多保留 8 条），在底栏上方弹出 5.5 秒 **「已关闭 xxx · [撤销]」** 悬浮条，并在 T1 工作区栏提供 **`↺ 恢复 (N)`** 一键找回原分屏布局与主机连接；
  2. **`Tab / Pane / Session` 运行态解耦与回前台焦点高亮**（`model/WorkspaceState.ets`、`pages/Index.ets`）：
     - 新增 `TabRuntimeContext` 与 `tabRuntimeMap`（按 `tabId` 独立持久化保存 `sftpPath / lastCwd / tmuxSession / activePaneIdx`），切换标签、自动重连（`scheduleAutoReconnect` / `triggerReconnectNow`）均严格绑定目标 `tabId`，杜绝跨标签状态污染；
     - 应用从外部（如微信/浏览器）切回前台时，顶部短暂弹出 1.8 秒 **`当前焦点 · #N label · Pane M`** 提示胶囊，立刻明确输入去向；
  3. **64-bit 无碰撞草稿键 & 统一加密草稿中心**（`services/DraftStore.ets`、`components/session/DraftCenterModal.ets`、`pages/Index.ets`）：
     - 将 SFTP 草稿键由有损截断升级为**双种子 64-bit FNV-1a 哈希**（基于 `hostId + host:port + username + 规范化路径`），彻底消除同主机不同端口、中文目录与超长路径碰撞且严格满足 ArkData 80 字节键长限制；
     - 在 `DraftStore` 新增轻量元数据索引（内容仍保持 HUKS 硬件加密、绝不打日志），构建 **`DraftCenterModal`**（支持按类型/主机筛选、在线解密预览、恢复到输入框、复制导出、单条删除、一键清理 7 天前过期草稿与清空全部），接入 `⌘` 命令面板与设置页；
  4. **AI 系统通知点击直达原会话 & 多条提醒排队消息中心**（`services/AiNotifier.ets`、`entryability/EntryAbility.ets`、`components/session/AiAlertBanner.ets`、`components/session/AiAlertCenterModal.ets`、`pages/Index.ets`）：
     - `AiNotifier.publish()` 为每条系统通知挂载携带 `alertId / tabId / paneIdx / hostId / hostName / kind` 的 HarmonyOS **`WantAgent`**，`EntryAbility` 在 `onCreate`（冷启动）与 `onNewWant`（热切回）统一派发 `pendingAiJumpSeq`，点击系统通知即刻跳转原标签并拉起回复框（原标签已关或冷启动时自动重连原主机）；
     - 废除单槽覆盖，改为最多 40 条的 **`aiAlertList` 队列**（20 秒内同会话同标题自动合并计数 `×N`），`AiAlertBanner` 增加主机胶囊与 **`队列 N`** 快捷入口，新增 **`AiAlertCenterModal`**（未读计数、全部已读、定位会话、直达回复与清空历史）；
  5. **扩容发布前极端场景回归清单**（`docs/PERF_AND_REGRESSION_REPORT.md`、`docs/ROADMAP_UX_V4.md`）：补齐 **T19–T38** 压力测试矩阵。
- **验证与实装**：`hvigorw.bat assembleHap --no-daemon` **0 Error（9.71s）**，签名 HAP **`11.43 MB`**，已通过 `hdc install -r` 实装至 Huawei nova 12 Pro 真机（暂未打 Release Tag）。

## 2026-12-16 · 确立双轨并列演进蓝图（Track A `ROADMAP_V4.md` × Track B `ROADMAP_UX_V4.md`）

- **文档沉淀与双轨规划**（`docs/ROADMAP_UX_V4.md`、`docs/ROADMAP_V4.md`）：
  - 在既有 **Track A · 底层安全与传输引擎线**（`docs/ROADMAP_V4.md`，`Sprint 5A ✅ / 5B / 5C`）基础上，新增并列 **Track B · 产品体验、工作流联动与鸿蒙生态线**（`docs/ROADMAP_UX_V4.md`，`UX-1` → `UX-5`），实现双向交叉索引与阶段协同；
  - 锚定 5 个代码级体验缺口（多标签工作区异步恢复绑定、AI 通知精准点击跳转与队列、SFTP 草稿无碰撞归属键与草稿中心、文件级 Git Diff 与 AI 前后变更对比、多选流式文件传输中心）、3 大系统性风险（真机验证节奏、`Index.ets` 状态归属解耦、渐进式信息架构）与 20 项极端压力场景回归清单（**T19–T38**），明确先完成 **UX-1 稳定期** 再发 `v1.0.0` Release。

## 2026-12-16 · Sprint 5A 落地并真机装包（安全底盘全面加固 + 2FA/OTP 认证 + `known_hosts` 管理 + AI 会话脱离/结束 + Linux D-Bus Keyring 继承）

### Sprint 5A — 安全与传输底盘加固（`docs/ROADMAP_V4.md` S1–S6 全部落地）
- **使用技术与核心升级**：
  1. **升级 `russh 0.66.2` + `russh-sftp 4.0.0`（保持 `ring 0.17.14` 后端）**（`Cargo.toml`、`Cargo.lock`、`crates/ohmykitty-net/src/lib.rs`）：
     - 彻底修复 `russh 0.54.5` 受 2026 年已披露 CVE（`CVE-2026-45542` / `CVE-2026-73430` / `RUSTSEC-2026-0495`）影响的安全隐患，解锁后量子混合密钥交换（PQ-KEX）并适配 `russh 0.66` 新版 `PublicKeyOrCertificate` 签名接口，彻底消除 `future-incompat` 编译告警；同时坚持 `ring` 后端，绕过 `aws-lc-rs` 在 Windows/OHOS 交叉编译下的 CMake/NASM 坑；
  2. **核心协议栈强制零 `unsafe` 内存安全红线**（`crates/ohmykitty-vt/src/lib.rs`、`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-engine/src/lib.rs`）：
     - 吸收 `mosh-rs` 工程范式，在 VT 状态机、SSH/Mosh/SFTP 网络协议栈与终端会话引擎三大核心 crate 显式启用 `#![forbid(unsafe_code)]`，将不可避免的 FFI 严格隔离在渲染与 NAPI 边界层；
  3. **彻底根治跳板机 TOFU 绕过 & 新增 `known_hosts` 指纹管理器**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-net/src/mosh.rs`、`HostStore.ets`、`pages/Index.ets`）：
     - ProxyJump（`-J`）跳板机建连改用完整交互式 `ClientHandler`（跳板机首连同样强制弹窗校验并持久化指纹），`SftpSideChannelHandler` 严禁在无已知指纹时静默返回 `Ok(true)`；Mosh 引导完成后将已校验的 SHA-256 指纹透传给侧信道 SFTP；
     - 设置页新增 **「已信任主机指纹（`known_hosts`）」管理弹窗**，支持查看全部已保存主机与 SHA-256 指纹并按条撤销（解决服务器重装系统后旧指纹阻塞连接的运维痛点）；
  4. **12s TCP 建连超时 & SFTP / Exec 全异步 `tokio::spawn` 防阻塞**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-net/src/mosh.rs`）：
     - 为直连 SSH、ProxyJump 跳板机、SFTP 侧信道与 Mosh 引导统一封装 `tcp_connect_with_timeout(12s)` + `TCP_NODELAY`，弱网/黑洞 IP 不再挂死 60–120 秒；
     - `run_ssh_loop` 中所有 SFTP 读写/上传/下载/目录管理与 `ExecCommand` 均改为通过共享 `Arc<Mutex<Option<Arc<SftpSession>>>>` 在独立 `tokio::spawn` 任务中并发执行，彻底解除传文件/扫 AI 对终端按键写入与 120 FPS 刷屏的阻塞；
  5. **全链路 SSH `keyboard-interactive`（2FA / OTP / PAM）认证**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`pages/Index.ets`）：
     - `authenticate_session()` 在公钥/密码认证后自动接管 `keyboard-interactive` 挑战：对单次 PAM 密码提示自动提交已填密码，对动态验证码/TOTP/堡垒机多步问答经 `TransportEvent::AuthPrompt` + NAPI `respondAuthPrompt` 弹出原生 **2FA / 动态验证码弹窗**（按远端 `echo` 标志自动切换明文/密文输入框）；
  6. **AI 工作台会话退出/脱离闭环 & Linux 桌面 Keyring 自动继承**（`crates/ohmykitty-net/src/ai.rs`、`components/session/AiPanel.ets`、`pages/Index.ets`）：
     - AI 工作台顶部新增 **`脱离 tmux`** 按钮（向终端发送 `Ctrl-b d` 仅让手机端退回普通 Shell，桌面端窗口与后台 AI 进程无损继续运行），每个 AI 会话卡片新增 **`结束` → `确认`（防误触二次确认）** 一键关闭会话；
     - `build_launch_ai_session_command()` 在拉起 `agy` / `claude` / `codex` / `gemini` 前自动探测并导出 `XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"` 及 `DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"`，使 SSH/tmux 会话自动复用 Fedora 桌面已解锁的 GNOME Keyring / KDE Wallet 登录态；
  7. **构建脚本与架构文档**（`docs/ROADMAP_V4.md`、`scripts/build-ohos.ps1`）：
     - 沉淀 v4.0 路线图（涵盖 Sprint 5A 安全加固与 v1.1 的 Sprint 5B/5C 传输层规划），`build-ohos.ps1` 新增可选 `-UseRsproxy` 镜像加速参数。
- **验证与实装**：全库 `cargo test` **28/28 通过**（0 警告、0 `future-incompat`），Release `arm64-v8a` `.so`（**`9.06 MB`**，较升级前反而缩减 ~330 KB）与签名 HAP（**`11.22 MB`**）零报错编译通过，已通过 `hdc install -r` 实装到 nova 12 Pro 真机（按要求暂未发布 GitHub Release）。

## 2026-12-16 · 真机三轮实测 4 项核心交互修复（tmux 侧信道静默切会话 + AI 扫描全兼容 `zsh` + 写 Prompt 取消返回 AI 页 + 自适应标签编号）

### 真机三轮反馈 4 项 Bug 修复
- **使用技术与根因修复**：
  1. **修复在 Codex/AI 对话框内切新会话时命令被输进输入框的问题**（`crates/ohmykitty-net/src/tmux.rs`、`crates/ohmykitty-ohos/src/lib.rs`）：新增 `build_side_channel_switch_command()`，经 SSH `exec` 侧信道按手机当前 PTY 尺寸（`cols × rows`）精准匹配手机自身的 `tmux` 客户端（绝不干扰电脑端窗口），直接执行 `tmux switch-client -c <phone_tty> -t <target>` 瞬间无感切换会话，**零字符注入 PTY**；仅当手机处于普通 Shell 未附着 tmux 时才回退 PTY `attach-session`；
  2. **修复已运行 Codex 但 AI 工作台显示「暂未发现」**（`crates/ohmykitty-net/src/ai.rs`）：原远端探测命令在 `zsh` + `IFS='\t'` 下易受空字段折叠与壳层差异影响，且未匹配 `session_name` 与末行内容；现改用 `sh -c` + 唯一非空白分隔符 `|OMK|` 全量拉取窗格元信息与末尾 5 行预览交由 Rust 解析，综合识别 `session_name / command / window_name / pane_title / tail`（完美覆盖 `node` 包装运行的 Codex / Claude / `agy`）；
  3. **写 Prompt 取消/返回自动回到 AI 工作台**（`components/input/CommandEditor.ets`、`pages/Index.ets`）：记录来源抽屉页 `editorReturnDrawerTab`，从 AI 页点击「写 Prompt」进入编辑框时顶部提供 **`← 返回 AI`** 按钮，点返回或 `✕` 均无缝回到 T1 的 AI 面板并刷新会话列表；发送成功则直达终端；
  4. **删除标签后编号自适应重新计算**（`pages/Index.ets`、`crates/ohmykitty-ohos/src/lib.rs`）：底栏 `T1/T2`、工作区 `#1/#2` 与默认标签名均按当前标签实时序号（1..N）动态重算，删掉 `#1` 后剩余标签即时前移为 `T1 / #1`；Rust 侧新建本地标签的欢迎页编号同步复用最小空闲正整数，不再单调递增。
- **验证与实装**：全库 `cargo test` **28/28 通过**（含 Fedora `node` 包装 Codex 的 `|OMK|` 专项回归单测），Release `.so` + 签名 HAP 构建通过并已通过 `hdc install -r` 实装至 nova 12 Pro 真机。

## 2026-12-16 · 真机二轮实测 5 项精准修复（AI 竖屏防裁切 + 主机搜索框防截断 + `agy` CLI 支持 + 多模式全汉化 + 任意面板点外部关闭不弹键盘）

### 真机二轮反馈 5 项 Bug 修复
- **使用技术与改进**：
  1. **AI 工作台竖屏零裁切重排**（`components/session/AiPanel.ets`）：将顶栏拆分为两行——首行保留标题 + `通知 ON` + `刷新`，第二行以 `layoutWeight(1)` 均分放置 `写 Prompt / Git Diff / 传图给 AI` 三枚主操作键，快捷启动栏横向滚动补齐右侧留白，彻底消除竖屏按钮截断；
  2. **主机搜索框中文垂直居中防截断**（`components/session/HostManagerPanel.ets`）：搜索栏由 `height(30)` 调整为 `height(36)` 并显式清空上下内边距（`padding({ left: 10, right: 10, top: 0, bottom: 0 })`），解决鸿蒙 `TextInput` 默认上下 padding 裁切中文底边的问题；
  3. **Gemini CLI `agy` 命令启动与识别**（`crates/ohmykitty-net/src/ai.rs`、`AiPanel.ets`）：AI 启动与探测引擎全面支持 **`agy`**（同时兼容 `gemini` 回退），并改为通过用户登录交互 Shell（`${SHELL:-bash} -lic`）拉起 `tmux` 新会话，确保 `~/.zshrc` / `~/.bashrc` / `~/.local/bin` 中的 `agy`、`claude`、`codex` 路径 100% 生效；
  4. **多模式编辑框与 T1 抽屉全汉化**（`resources/{base,zh_CN,zh_TW}/element/string.json`、`pages/Index.ets`）：多模式标签汉化为 **`命令模式 / AI 提示词 / 纯文本`**（繁中 `指令模式 / AI 提示詞 / 純文字`），T1 抽屉剩余英文标签统一汉化为 **`重连 / 竖屏·横屏 / 工作区 / + 标签 / 单窗格`**；
  5. **任意面板点外部关闭且绝不唤起键盘**（`pages/Index.ets`）：新增全局透明/半透明拦截遮罩层（`hasDismissiblePanel()` + `dismissActivePanels()`）与画布单击兜底逻辑，打开任意 Panel/弹窗/触控板时单击外部区域均直接收起面板并隐藏键盘，绝不穿透触碰终端或误弹输入法。
- **验证与实装**：`ohmykitty-net` 14/14 单测通过，Release `.so` + `hvigor clean` 全量签名 HAP 构建零报错，已实装并拉起于 nova 12 Pro 真机。

## 2026-12-16 · 真机实测 UI 深度打磨与 4 项关键体验修复（资源 ID 错位根治 + 陀螺仪真全向旋转 + 底部栏大幅减负 + Obsidian Glass 视觉统一）

### 真机首测反馈即时修复与界面美化
- **使用技术与根因修复**：
  1. **彻底修复多行编辑框文字错乱（`CommandEditor` 按钮文案错位）**：定位根因为增量构建时 `hvigor` 缓存的旧 `.abc` 与新增字符串后的 `resources.index` ID 偏移（导致 `撤销`/`清空`/`仅填入`/`发送` 串行显示为 `改为当前`/`输入草稿隐私策略`/`重做`）；执行 `hvigorw.bat clean` 全量清空重建资源索引与 ArkTS 字节码，所有 `$r('app.string.*')` 映射 100% 精准归位；
  2. **修复陀螺仪物理旋转无感应**（`module.json5`、`EntryAbility.ets`、`pages/Index.ets`）：原配置 `auto_rotation_restricted` / `AUTO_ROTATION_RESTRICTED` 在手机系统“方向锁定”开启时会被系统拦截；升级为硬件传感器直驱 **`auto_rotation` / `window.Orientation.AUTO_ROTATION`**（横屏模式升级为 `AUTO_ROTATION_LANDSCAPE` 支持左右 180° 翻转），并在 `onForeground()` 恢复前台时主动重申策略，旋转手机即刻流畅响应；
  3. **底部悬浮工具栏大幅减负瘦身**（`pages/Index.ets`、`CommandPalette.ets`）：左侧固定区由 8 个拥挤图标精简为 **4 个核心胶囊（`T1` / `KB` / `✎` / `⌘`）** + 纤细竖分割线，将场景切换与粘贴移入右侧舒展滚动键轨，把 `⌕ 搜索 / ⊹ 触控板 / ◎ 状态 / Aa 字体` 置顶为 `⌘` 命令面板首行 4 颗快达胶囊，同时任意弹窗打开时自动隐去底栏，彻底消除底部遮挡与视觉拥挤；
  4. **统一 Obsidian Glass 深邃玻璃视觉语言**（`CommandEditor.ets`、`CommandPalette.ets`、`FontTestModal.ets`、`DiagnosticsModal.ets`、`ServerMonitorModal.ets`、`Index.ets`）：去除刺眼的高饱和彩色边框（如 `#89B4FA` 1.5px 粗框）与杂乱系统 Emoji，全站统一深曜石底色（`#F7131522`）、细腻 1px 描边（`#30354D`）、柔和深投影、内凹磨砂输入框（`#0B0D15`）与克制高对比主次按钮层级。
- **验证与实装**：全量 `hvigor clean` + `assembleHap` 零报错编译通过并已实装至 nova 12 Pro 真机。

## 2026-12-16 · Sprint 4E 落地并真机装包（多形态适配、字体对齐/缺字基准测试、GPU 实时诊断与 T01–T18 预发布验收 · 暂不发 Release）

### Sprint 4E — 折叠屏/平板响应布局、字体对齐与挖孔边距校准、窗格交换 & 实时 GPU 诊断
- **使用技术**：
  - **Rust 渲染器安全边距、窗格交换、字体基准图与 GPU 帧耗时遥测**（`crates/ohmykitty-ohos/src/lib.rs`）：
    - 在 `TabSession` 统一引入 `safe_top / safe_left / safe_right` 物理像素安全边距（`setSafePadding` NAPI），`pane_rects`、`update_all_grids` 与触摸 `hit_test_pane` 全链路同步生效，彻底解决横屏前摄挖孔/曲面屏边缘遮字；
    - 新增 `swapSplitPanes` NAPI（一键互换左右/上下两块分屏窗格并保持各自会话与焦点）；
    - 新增 `runFontBenchmark` NAPI，直接向活跃窗格输出 **10/8/8/8 精确等宽标尺**（2:1 中英对齐、Box-Drawing 表格边框、Starship/LazyVim Nerd Font 图标、Emoji 宽字符、粗体/斜体/下划线/反显与 24-bit TrueColor 渐变条），离线可用且不污染远端 Shell；
    - 在 OpenGL ES 3.0 渲染循环采集真实逐帧耗时（`frameCount / lastFrameMs / avgFrameMs / maxFrameMs`），暴露 `getPerfStats` NAPI；
  - **多形态自适应布局引擎**（`services/DeviceLayout.ets`、`model/HostStore.ets`、`pages/Index.ets`）：自动识别 `手机竖屏 / 手机横屏 / 折叠屏展开 / MatePad 大屏多窗` 四类形态并动态调整抽屉与悬浮工具栏宽幅比例，持久化保存用户自定义安全边距；工作区栏新增 **`⇄ 交换`** 分屏按钮；
  - **字体对齐校准面板 & GPU 性能诊断面板**（`components/session/FontTestModal.ets`、`components/session/DiagnosticsModal.ets`、`CommandPalette.ets`）：支持实时调字号/80列适配/顶左右边距、一键渲染对齐测试图、查看实时 GPU 帧耗时与 120Hz 预算着色、勾选真机回归项并一键复制诊断报告；
  - **发布前回归验证报告**（`docs/PERF_AND_REGRESSION_REPORT.md`）：完整沉淀实测包体数据（Release `.so` `9.39 MB` / 签名 `.hap` `11.49 MB` / Rust `13,644` 行 + ArkTS `12,592` 行）与 T01–T18 真机回归验证矩阵；按用户要求**暂不创建 GitHub Release**，先在真机充分体验与微调后再发 v1.0.0。
- **验证与实装**：全库 `cargo test` **28/28 全部通过**，Release `arm64-v8a` `.so`（`9.39 MB`）与签名 HAP（`11.49 MB`）零报错构建通过，已通过 `hdc install -r` 实装到 Huawei nova 12 Pro（`ADA-AL00` · `OpenHarmony-7.0.0.111`）。

## 2026-12-16 · Sprint 4D 落地并真机装包（智能交互与深度运维包：ProxyJump `-J` + 服务器状态监控 + 参数化 Snippets + 扩展实体识别 + 日志过滤跳错 + `~/.ssh/config` 导入）

### Sprint 4D — 智能交互升级、跳板机与深度运维闭环
- **使用技术**：
  - **纯 Rust `ProxyJump (-J)` 跳板机隧道引擎**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`HostStore.ets`、`HostManagerPanel.ets`、`Index.ets`）：在 `SshConfig` 中扩展 `jump_host: Option<Box<SshConfig>>`，先与跳板机建立认证 SSH 会话并打开 `channel_open_direct_tcpip` 直连内网目标端口，再用 `russh::client::connect_stream` 在嵌套隧道流上完成目标机二次 SSH 握手（全程保持外层跳板会话存活），零外部二进制依赖；前端支持主机**分组 / 置顶（★） / 实时筛选**、表单一键绑定已保存主机作为 `-J` 跳板机，并新增 **`services/SshConfigImporter.ets`** 批量解析粘贴的 OpenSSH `~/.ssh/config`（自动解析 `Host / HostName / Port / User / IdentityFile / ProxyJump` 并关联 `jumpHostId`）；
  - **轻量只读服务器状态监控卡片**（`crates/ohmykitty-net/src/monitor.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`components/session/ServerMonitorModal.ets`）：经 SSH/Mosh `exec` 侧通道单次往返采集主机名、运行时长、Load Average、CPU 核心数、内存使用率、根磁盘占用与 `nvidia-smi` GPU 利用率/显存/温度（无 NVIDIA GPU 时诚实省略 GPU 区），通过 T1 标题栏 `📊` 或 `⚡` 命令面板呼出；
  - **参数化运维片段工作台**（`components/session/SnippetsPanel.ets`、`HostStore.ets`）：从 `Index.ets` 抽离并重写片段页，支持 `{{参数}}` 与 `{{参数=默认值}}` 模板语法（内置 `docker logs --tail {{lines=200}} {{container}}`、`grep -rn "{{keyword}}" {{path=.}}` 示例），点击 `填参` 弹出实时预览填参表单，支持**发送执行 ↵** 或**仅填入终端**；
  - **划词浮动操作栏 & 扩展实体识别引擎**（`crates/ohmykitty-vt/src/osc_ext.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`pages/Index.ets`）：
    - 长按拖选复制结束后在工具栏上方弹出**划词快捷栏**：一键 **`🔍 搜索选中` / `✨ 发往 AI 框` / `⇄ 发他窗格`**（分屏模式）；
    - `detect_entity_at_col()` 扩展识别终端中的 **`IP:Port`**（支持复制或一键建 `-L` 本地转发）、**`Git Commit SHA`**（支持一键 `git show --stat` 或复制）、**`#RRGGBB` 色值**（实景色块预览 + 复制）与**内联 `JSON`**（自动 2 空格美化排版 + 复制 / 发往 AI 解析）；
  - **滚动日志一键跳至最近错误 & 过滤日志视图**（`crates/ohmykitty-vt/src/search.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`TerminalSearchBar.ets`、`Index.ets`）：新增 `extract_matching_lines` / `searchFilterLines` NAPI，搜索栏新增 **`最近错误`**（正则匹配 `error|panic|fatal|exception|failed|traceback` 并定位最新命中）与 **`过滤`**（提取所有匹配逻辑行进入纯净日志阅读卡片，支持一键复制全部或直发 AI 排障）。
- **验证与实装**：全库 `cargo test` **28/28 全部通过**（新增 `monitor` 与 `entity` 专项单测），Release `arm64-v8a` `.so` 与签名 HAP 编译通过，并已通过 `hdc install -r` 成功实装并启动于真机（Huawei nova 12 Pro · HarmonyOS 7.0.0.111 · `26K0224319000629`）。

## 2026-12-16 · Sprint 4C 落地（输入与 AI 进阶体验包：4 套场景键盘 + Neovim 多预设 + 局部光标触控板 + 远端 Git Diff 审查 + 选图上传给 AI）

### Sprint 4C — 移动端编码与 AI 协同交互全面进化
- **使用技术**：
  - **4 套场景扩展键盘 & 多 Neovim 预设引擎**（`services/KeyboardPresets.ets`、`model/HostStore.ets`）：悬浮胶囊升级为 `SH / CODE / VIM / AI` 四场景一键循环切换（含专属高亮色）；**编程模式**提供 `{ } [ ] ( ) = ; : < > " ' \``；**AI 编程模式**提供 `Shift+Enter`（CSI-u `\x1b[13;2u` / Alt+Enter `\x1b\r` 自适应换行不提交）、`@ / # !`、`y/n` 与 `^R`；**Vim 模式**内置 `LazyVim / Nvim 默认 / 原生 Vim / AstroNvim / NvChad` 五套预设并支持自定义 Leader Key（`Space` / `,` / `\`），设置页即时生效且持久化；
  - **局部四向光标触控板**（`components/input/CursorTrackpad.ets`）：悬浮栏新增 `⊹` 入口（也可从 `⚡` 命令面板唤起），单指四向滑动像电脑触控板一样精准发送 ANSI 方向键，附带**行首 (`^A`) / 行尾 (`^E`) / 删词 (`^W`)** 与**标准/精细**灵敏度切换；
  - **远端 Git Diff 审查卡片**（`crates/ohmykitty-net/src/ai.rs`、`crates/ohmykitty-ohos/src/lib.rs`、`components/session/GitDiffModal.ets`）：经 SSH/Mosh `exec` 侧通道单次往返抓取分支名、`git status --short`、`--stat` 与限长 90KB 的统一 Diff（暴露 `gitInspectDiff` NAPI），前端按红/绿/青/紫高亮渲染并支持一键 **`问 AI 审查`**；在 AI 工作台顶栏、各 AI 会话卡片（直达该项目 `cwd`）及 `⚡` 命令面板均可一键呼出；
  - **手机选图上传并自动插入 AI Prompt**（`pages/Index.ets`、`AiPanel.ets`、`CommandPalette.ets`）：通过鸿蒙 `@kit.CoreFileKit` `DocumentViewPicker` 筛选 `.png/.jpg/.jpeg/.webp/.gif` 图片，自动在远端创建 `.ohmykitty_uploads/` 目录并经 SFTP 上传，完成后自动带 `@<远端图片路径>` 拉起多行 AI Prompt 编辑框。
- **验证**：全库 `cargo test` **26/26 全部通过**（新增 `git_diff` 解析单测），Release `arm64-v8a` `.so` 与签名 HAP 编译通过。

## 2026-12-16 · 蓝图升级 v3.0 & Sprint 4A + 4B 落地（工程欠账清零 + SFTP 写/上传 + 活跃端口转发与 `localhost:PORT` 一键预览）

### Sprint 4A — 工程欠账清零、主机编辑、全局命令面板（Command Palette）与繁中/多语言切换
- **使用技术**：
  - **新蓝图建档**（`docs/ROADMAP_V3.md`）：将 Roadmap V2 全量工程审计表沉淀为 v3.0 冲刺排期（Sprint 4A → 4E）；
  - **模块化主机管理与编辑已有主机**（`components/session/HostManagerPanel.ets`）：从 `Index.ets` 抽离全部主机列表与表单逻辑，新增**编辑已有主机**（留空密码/私钥自动保留原 HUKS 加密凭据，支持“仅保存修改”或“保存并连接”）与两步删除确认；
  - **全局 Command Palette 与防挤压导航**（`components/session/CommandPalette.ets`、`pages/Index.ets`）：悬浮胶囊新增 `⚡` 快捷入口，一处模糊搜索直达主机、AI 工作台、tmux、SFTP、转发、搜索、分屏、方向、命令片段与主题；T1 抽屉 7 标签栏升级为横向防挤压滑动条，竖屏不再拥挤；
  - **繁体中文与全量设置中文化**（`resources/zh_TW/element/string.json`、`EntryAbility.ets`、`HostStore.ets`）：补齐 `zh_CN` / `zh_TW` / `en_US` 字符串资源，清理设置/片段/转发页残余英文，接入 `@kit.LocalizationKit`（`i18n.System.setAppPreferredLanguage`）支持应用内切换「跟随系统 / 简体中文 / 繁體中文 / English」。

### Sprint 4B — SFTP 完整文件操作/本地上传 + 活跃隧道管理 + 远程开发服务 `localhost:PORT` 一键预览
- **使用技术**：
  - **Rust SFTP 写操作与本地上传**（`crates/ohmykitty-net/src/lib.rs`、`mosh.rs`、`crates/ohmykitty-ohos/src/lib.rs`）：在 SSH 与 Mosh 双协议下新增 `sftpMkdir`、`sftpCreateFile`（防覆盖已有文件）、`sftpRename`、`sftpDelete`（文件/空目录）与 `sftpUploadFile`（`spawn_blocking` 非阻塞读本地缓存二进制上传）；
  - **鸿蒙系统文件选择器上传**（`components/sftp/FileBrowser.ets`、`pages/Index.ets`）：工具栏新增 `+ 文件`、`+ 目录`、`↑ 上传本地文件`（接入 `@kit.CoreFileKit` `picker.DocumentViewPicker` + `fileIo.copyFileSync` 转存并上传，传完自动清理临时缓存）；条目动作条补齐行内 `改名` 与两步确认 `删除`；
  - **活跃端口转发管理与 `localhost:PORT` 一键预览**（`crates/ohmykitty-vt/src/osc_ext.rs`、`crates/ohmykitty-net/src/lib.rs`、`mosh.rs`、`components/session/PortForwardPanel.ets`）：
    - Rust 侧将转发隧道升级为带 ID 跟踪的 `ActiveForward`（绑定端口冲突时自动回退系统分配空闲端口），新增 `listLocalForwards()` 与 `stopLocalForward(id)` NAPI，并在 `PortForwardPanel.ets` 展示活跃隧道列表、一键浏览器预览与单条停止；
    - `parse_local_dev_url()` 精准识别终端中的 `http(s)://localhost:PORT` / `127.0.0.1:PORT` / `0.0.0.0:PORT` / `[::1]:PORT`，双击弹出「远程开发服务预览」卡片，一键创建 `-L` 隧道并在手机浏览器打开！
- **验证**：全库 `cargo test` **25/25 全部通过**（新增 `parse_local_dev_url` 单测），Release `arm64-v8a` `.so` 与签名 HAP 编译通过。

## 2026-12-16 · Sprint 3C 落地（Mobile Development Workspace — AI 工作台 MVP · Roadmap V2 全线收官）

### Sprint 3C — AI CLI 会话发现、一键进入、多行 Prompt 直通 & 等待输入/任务完成提醒
- **使用技术**：
  - **AI CLI 会话发现与状态分类引擎**（`crates/ohmykitty-net/src/ai.rs`、`crates/ohmykitty-ohos/src/lib.rs`）：复用 SSH/Mosh `exec` 侧通道，单次往返扫描远端 `tmux` 全窗格，自动识别主流 CLI Agent（**Claude Code / Codex CLI / Gemini CLI / OpenCode / Aider / Cursor Agent**），仅对命中 AI 窗格抓取末尾 6 行预览；按 `等待输入 → 运行中 → 疑似完成` 排序，并**始终诚实标注「启发式」来源**；同步实现 `classify_osc99_alert()` 对 `OSC 99` 精确通知分类为 `waiting_input` / `completed` / `info`，新增 `aiInspectSessions`、`aiEnterSession`（精确选中 `session:window.pane` 且默认开启桌面尺寸保护）与 `aiLaunchSession`（在当前 `OSC 7` 目录新建 tmux 并启动所选 AI CLI）三个 NAPI 接口；
  - **模块化 AI 工作台与鸿蒙系统通知**（`components/session/AiPanel.ets`、`AiAlertBanner.ets`、`services/AiNotifier.ets`）：
    - 主抽屉新增 **`AI`** 独立标签页，聚焦克制实用的 5 件事：**AI 会话列表**（含末行输出预览与状态徽章）、**一键进入 / 只读旁观**、**一键「发 Prompt」直通多行 `CommandEditor`**、**快速新开 AI 会话**、**等待输入 & 任务完成通知**；
    - 接入鸿蒙原生 `@kit.NotificationKit`（`AiNotifier` 优雅申请权限并推送本地通知，无权限时静默降级至应用内顶部 `AiAlertBanner`）；内置可展开的 **OSC 99 精准 Hook 配置指南**（一键复制等待输入/任务完成 Hook，零误报）。
- **问题与改进**：
  1. 完整打通移动端远程驾驭 Claude Code / Codex / Gemini 等 AI CLI 的闭环：随时扫一眼谁在等确认、一键进窗格回复或发长 Prompt、挂后台等完成提醒；
  2. 新增 3 项 `ohmykitty-net::ai` 专项单测（全库 **24/24** 通过），至此 **Roadmap V2 全部 9 个冲刺（Sprint 0 → 3C）全部落地收官**！

## 2026-12-16 · Sprint 3B 落地（Mobile Development Workspace — OSC 7 与终端 ↔ SFTP 双向联动）

### Sprint 3B — OSC 7 目录实时追踪、模块化 SFTP 双向联动 & 终端路径/报错行号直达定位
- **使用技术**：
  - **OSC 7 解析器与终端路径/报错行号识别引擎**（`crates/ohmykitty-vt/src/osc_ext.rs`）：新增 `OscExtensionEvent::CwdChanged { host, path }`，完整支持 `OSC 7`（`file://host/path`、`file:///path` 及原始 `/path`）与 UTF-8 百分号解码（空格与中文路径零乱码）；新增 `detect_path_at_col()` 与 `resolve_remote_path()`，精准识别 Unix 绝对/相对路径及 Rust/GCC/TypeScript/ArkTS/Python 报错格式（`path:line:col`、`path(line,col)`、`File "...", line N`），自动结合当前窗格 `OSC 7` 目录消解 `./`、`../` 并排除 URL 与 `12/86` 类数字比值误判；
  - **按窗格隔离的 `remote_cwd` 状态与统一命中 NAPI**（`crates/ohmykitty-ohos/src/lib.rs`）：每个分屏窗格独立维护 `remote_cwd`，切标签/切分屏/断线自动同步与清空；新增 `getActiveCwd()` 与 `detectTargetAt(xPx, yPx)`；
  - **模块化 `FileBrowser` 与 `FileEditor` 行号定位**（`components/sftp/FileBrowser.ets`、`FileEditor.ets`、`CommandEditor.ets`、`pages/Index.ets`）：
    - 抽离独立 `FileBrowser.ets`，首次打开文件页自动跟随当前终端 `OSC 7` 目录，顶部与 T1 标题栏提供 `📍 一键跳转终端目录` 与 **`在此开终端`**（安全单引号转义 `cd '<dir>'`）；
    - 文件/文件夹支持点击 `⋯` 或长按展开双向动作条：**`在此开终端` / `插入终端` / `插入 AI 框`（带 `@path` 直接进 AI Prompt 模式）/ `复制路径` / `预览` / `下载`**；
    - 终端双击文件路径或编译报错行弹出快捷操作卡片，可一键 **`SFTP 定位此行`**（`FileEditor` 顶部高亮渲染目标行及上下文行号，并附 **`问 AI 修复此行`** 一键带代码上下文转入 `CommandEditor`）。
- **问题与改进**：
  1. 打通终端、SFTP 文件浏览器与 AI Prompt 多行编辑框之间的三向联动，手机排错与远程改代码不再需要反复手敲长路径；
  2. 新增 2 项 `ohmykitty-vt::osc_ext` 专项单元测试（全库 **21/21** 通过）。

## 2026-12-16 · Sprint 3A 落地（Mobile Development Workspace — `tmux` 图形化会话管理器）

### Sprint 3A — 远端 `tmux` 探测、图形化会话/窗口工作台、桌面端尺寸保护 & 主机自动接入模式
- **使用技术**：
  - **SSH `exec` 侧通道与纯 Rust `tmux` 引擎**（`crates/ohmykitty-net/src/tmux.rs`、`lib.rs`、`mosh.rs`）：新增通用轻量级 `TransportCommand::ExecCommand`（8 秒超时 + 256KB 输出上限），在 **SSH** 与 **Mosh（复用懒加载 SSH 侧通道，空闲断线自动重连）** 下均可无感执行非交互控制命令而不干扰当前终端 PTY；
  - **单次往返探测与安全命令构造**：`build_inspect_command()` 在一次 SSH 往返内同步探测 `tmux` 版本、服务状态、全部 Sessions（窗口数/在线端数/活跃时间）与全部 Windows（索引/名称/活跃态/当前运行命令如 `nvim`/`claude`/`cargo`）；所有参数均经 POSIX 单引号转义与名称合法性校验（拒绝控制符及 `:` / `.` 分隔符）；
  - **桌面端窗口尺寸保护机制**：`tmux_attach_session` 在附着前经侧通道自动设置 `aggressive-resize on` 以及 `window-size largest`（只读观察，对桌面端视口**零干扰**）或 `window-size latest`（交互加入，电脑端获焦立即恢复满屏），**绝不使用 `-d` 踢掉桌面端客户端**；且自动感知 `$TMUX` 环境变量，若已在 tmux 内则使用 `tmux switch-client` 杜绝嵌套报错；
  - **模块化 `TmuxPanel` 组件与主机连接模式**（`components/session/TmuxPanel.ets`、`model/HostStore.ets`、`pages/Index.ets`）：主抽屉新增 `tmux` 独立标签页，支持一键刷新、桌面尺寸保护开关持久化、新建/新建并进入、交互接入、只读观察（`-r`）、点击窗口芯片直达目标窗口、行内重命名、断开客户端（保活后台进程）及两步确认结束会话；主机配置扩展 `tmuxMode`（`普通 Shell / +tmux 自动接入 / +tmux 弹出选单`）与默认会话名，支持 `SSH + tmux` / `Mosh + tmux` 连上即直达工作区。
- **问题与改进**：
  1. 解决手机连上服务器后手敲 `tmux ls` / `tmux a -t ...` 繁琐且易误用 `-d` 挤窄或踢掉电脑端终端窗口的痛点；
  2. Mosh 模式下也可像 SSH 一样无缝图形化管理远端 `tmux` 会话与窗口；
  3. 新增 4 项 `ohmykitty-net::tmux` 单元测试（全库 **19/19** 通过）。

## 2026-12-16 · Sprint 2B 落地（SFTP 数据可靠性 + 全面中文化 + 首次新手引导）

### Sprint 2B — SFTP 防丢稿、保存冲突与差异对比、原子写入、全面中文化与新手引导
- **使用技术**：
  - **SFTP 元数据校验与原子写入引擎**（`crates/ohmykitty-net/src/lib.rs`、`mosh.rs`、`crates/ohmykitty-ohos/src/lib.rs`）：`sftp_read_text_with` 同步返回 `mtime`、64 位 FNV-1a 内容指纹（`fnv1a64_hex`，即便 `mtime` 和文件大小未变也能揪出单字节修改）与 `read_only`（>256KB 大文件自动只读预览）；新增 `sftp_save_file_safe` 先校验远端哈希/时间戳，无冲突时走同目录临时文件写入 → 保留原权限 → 原子 `rename` 替换，若服务端不支持原子替换则安全回退并明确提示；
  - **模块化冲突安全编辑器**（`components/sftp/FileEditor.ets`，同步为 `Index.ets` 瘦身 319 行）：建立完整 6 态编辑状态机（`已加载 / ● 未保存 / 保存中 / ✓ 已保存 / ⚠ 保存失败 / ⚠ 远端冲突`），复用 HUKS 加密 `DraftStore`（按主机+账号+远端路径隔离自动保存草稿，重开自动提示恢复），离开未保存文件两步确认；远端冲突时展示本地/远端修改时间并提供 **`[查看差异]`（行级红绿 Diff + 可选强行覆盖）/ `[另存为]` / `[重新加载]` / `[保留草稿]`**；
  - **全面本地化与新手引导页**（`components/session/OnboardingSheet.ets` + `resources/{base,zh_CN,en_US}/element/string.json`）：将主面板标签（主机/文件/片段/转发/设置）及核心按钮全面接入鸿蒙 `$r('app.string.*')` 资源；首次启动弹出引导页（一键添加首台服务器 / 体验 `fastfetch` 演示 / 新手问答涵盖 SSH vs Mosh、TOFU、tmux 与移动端 Neovim），并可在设置页随时重新打开。
- **问题与改进**：
  1. 彻底消除手机编辑远端配置文件 10 分钟断网丢稿、或覆盖他人修改的高代价风险；
  2. 超过 256KB 的大文件自动切只读预览避免卡顿和误截断写回；
  3. 消除核心导航残留英文，新用户打开应用即可快速上手。

## 2026-12-15 · 战略路线升级 v2.0 & Sprint 0–1C / Sprint 2A 落地

### Sprint 2A — 5 态连接生命周期、7 类精准断因归类、断线保画自动重连 & 工作区恢复中心
- **使用技术**：
  - **Rust 断因分类与无清屏重连**（`crates/ohmykitty-net/src/lib.rs`、`crates/ohmykitty-ohos/src/lib.rs`）：新增 `classify_disconnect_reason()` 精准归类 7 类断开/失败原因（`user` / `network_lost` / `timeout` / `remote_closed` / `host_key_changed` / `auth_failed` / `mosh_unavailable` / `background_drop`）；已建立的远端会话意外断开时进入 `offline_hold`（**完整保留原终端画面且绝不缓存补发离线按键**）；重连成功时不清空回滚区，改为打印诚实分割提示（明确区分 `SSH 已重连·进入新 Shell` 与 `Mosh 已恢复状态`）；新增 `returnToLocal()` 与 `getActiveGridSize()` NAPI；
  - **5 态连接状态机与退避重连卡片**（`components/session/ConnectionBanner.ets`）：明确区分 `Connecting / Connected / Reconnecting / Disconnected / Failed` 五种状态；仅对网络波动/超时/后台中断执行指数退避自动重连（`3s → 5s → 8s → 12s → 15s`），对主动断开、认证失败、主机指纹变化、Mosh 不可用与远端正常退出**停止自动重连并给出可操作提示**；支持 `[立即重连] [取消] [返回本地] [查看详情]`（详情仅展示真实协议、时长、实测行列与底层错误，绝不虚构数据）；
  - **工作区持久化与恢复中心**（`model/WorkspaceState.ets` + `components/session/RecoverySheet.ets`）：标签页、分屏比例与主机绑定自动持久化至 `ohmykitty_workspace_v1`，冷启动或进程被系统回收后弹出「继续上次工作」恢复中心（支持单卡恢复与恢复全部布局，**绝不擅自自动重跑历史命令**）。
- **问题与改进**：
  1. 彻底杜绝“一断线原画面全清”和笼统的 `Connection failed`；
  2. 解决离线期间误敲键盘重连后乱发命令、认证失败死循环重连等问题；
  3. 进程被系统彻底回收后重开应用，可一键回到上次的标签页、分屏比例与主机列表。

### Sprint 1C — 终端全文回滚搜索、独立 GPU 高亮层、稳定历史视口锁定 & 主屏新输出悬浮胶囊
- **使用技术**：
  - **跨软换行与宽字符精准映射搜索引擎**（`crates/ohmykitty-vt/src/search.rs`）：零新增外部下载直接复用 `regex-automata`（SIMD 字面量 + 线性时间无 ReDoS 正则引擎）+ `regex-syntax`；扫描全量 scrollback + 屏幕缓冲区时按 `Flags::WRAPLINE` 合并逻辑行，并把 UTF-8 字节命中区间通过 `CellOrigin` 二分映射回精准 `(grid_line, col_start..=col_end)` 单元格坐标（完整覆盖 CJK/Emoji 双宽字符，零高亮偏移）；非法正则优雅报错绝不崩溃；
  - **独立 GPU 高亮图层**（`crates/ohmykitty-render/src/lib.rs`）：Pass 1 零额外 Draw Call 渲染四层独立高亮——用户 Marker → 普通搜索命中（半透明黄 `#F9E2AF`）→ 当前搜索命中（高对比亮橙 `#FAB387`）→ 自由划选区（蓝）→ 光标，关闭搜索时完好保留用户原有 Markers 并平滑恢复搜索前阅读位置，横竖屏旋转（`resize`）时自动重算匹配并保位；
  - **稳定历史视口锁定与主屏新输出计数**：阅读历史（`display_offset > 0`）期间有新日志进入主屏时锁定阅读位置不跳底并精准累计 `unread_output_lines`，备用屏（Neovim / btop / htop）绝不误统计；
  - **模块化搜索栏与新输出胶囊**：新增 `components/terminal/TerminalSearchBar.ets`（150ms 输入防抖、`Aa`/`.*` 切换、`12/86` 实时计数、`↑`/`↓` 跳转、按标签/窗格独立隔离状态）与 `components/terminal/NewOutputBadge.ets`（`↓ 还有 N 行新输出`，点击一键回底清零）。
- **问题与改进**：
  1. 全面验收覆盖 T08（海量回滚高速搜索）、T09（中文日志精准高亮）、T10（非法正则零崩溃）、T11/T12（翻历史不抢滚底 + 新输出胶囊一键回底清零）、T13（搜索期横竖屏切换恢复命中）、T14（跨标签/分屏搜索状态完全独立）、T18（Neovim 互不干扰）；
  2. 新增 `ohmykitty-vt` 专项单元测试（13/13 全库通过）。

### Sprint 1B — 本地多行命令与 AI Prompt 编辑器 + HUKS 加密草稿箱（`DraftStore`）+ 发送目标锁定防误发
- **使用技术**：
  - **独立多行编辑器组件**（`components/input/CommandEditor.ets`）：基于鸿蒙原生 `TextArea`（完整兼容中文输入法与系统语音转文字），支持 **Command / AI Prompt / Raw Text** 三种模式、半屏/全屏一键切换、实时字数/行数统计、40 步撤销/重做栈、两步防误触清空、官方 `PasteButton` 粘贴，以及显式分离的 **`仅填入`** 与 **`发送 ↵`** 按钮；
  - **隐私优先加密草稿服务**（`services/DraftStore.ets`）：复用于终端按窗格草稿（`pane_<tabId>_<paneIdx>`）及后续 SFTP 编辑器草稿；支持 **HUKS 硬件 AES-256-GCM 加密持久化 / 仅存内存 / 关闭保存** 三种隐私策略与一键清除全部草稿，绝不将用户输入写入调试日志；
  - **发送目标锁定与防误发核对**：Rust 层新增无锁原子 `ACTIVE_PANE_IDX`（`activePaneIndex()`）与校验式投递 NAPI `sendEditorPayload(tabId, paneIdx, text, appendEnter, useBracketed)`；编辑器打开瞬间锁定目标窗格并在顶部展示 `发送至：<主机> / Pane N`，若编辑期间切换标签或窗格则弹出黄色核对条，若原窗格已关闭则拒绝误发并保留草稿；
  - **顺手修复**：修正 `RefreshSplitPanes` 重绘后误发 `SplitMode::None` 同步事件的问题。
- **问题与改进**：
  1. 彻底解决手机输入超长中文 AI Prompt（5000+ 字）或复杂多行 Shell 命令的痛点，悬浮栏一键 `✎` 唤起（T03）；
  2. 编辑中途切去微信或应用异常退出后，加密草稿自动恢复不丢字（T04）；
  3. 编辑期间切换分屏/标签不会把内容误发到错误服务器（T05）。

### Sprint 0 + Sprint 1A — 输入安全、按窗格 Bracketed Paste、生产红线保护、Ctrl 三态、长按连发与四模式方向策略
- **使用技术**：
  - **模块化与多语言底座**：拆分出 `services/InputRouter.ets` 统一输入路由、`components/input/PastePreview.ets`、`components/session/BroadcastBanner.ets`、`components/session/EnvironmentBadge.ets`，并建立鸿蒙原生三套字符串资源 `resources/{base,zh_CN,en_US}/element/string.json`；
  - **按窗格独立 Bracketed Paste（DECSET 2004）**：在 `ohmykitty-vt` 暴露 `TermMode::BRACKETED_PASTE` 与安全编码器 `encode_paste_bytes()`（自动中和粘贴文本内嵌的 `\x1b[201~` 逃逸注入，广播粘贴时按每个窗格各自的 VT 状态独立封包）；
  - **安全广播与 4 级环境标签**：`HostStore` 扩展向后兼容的 `HostEnv = 'default' | 'dev' | 'test' | 'prod'`（旧主机默认 `default`）；Rust 侧 `PaneState.is_prod` 自动拦截生产窗格接收广播，切标签或进后台通过 `onAppBackground()` 自动关闭广播；
  - **三态 Ctrl 与安全长按连发**：`InputRouter` 管理 `off → oneshot (CTRL ●) → locked (CTRL 🔒)` 状态机（320ms 双击判定 + 长按提示 + 切标签/退后台自动归零）；`↑ ↓ ← → BS` 支持 380ms 起步 / 55ms 间隔连发，并在松手、取消、手指移出按钮边界、切窗格或进后台时立即终止；
  - **四模式屏幕方向策略**：`HostStore` 持久化 `OrientationMode`（`system` 跟随系统 / `landscape` 默认横屏 / `portrait` 默认竖屏 / `remember` 记住上次方向），`EntryAbility` 启动即应用并实时记录最近方向。
- **问题与改进**：
  1. 彻底堵住网页复制带换行直接执行、长文本误贴和广播误贴的安全隐患（T01/T02）；
  2. 生产服务器在全屏沉浸模式下也保留顶部红色细线 + `PROD` 徽章，且默认被广播模式排除并由顶部红条清晰提示（T15/T16）；
  3. 解决手机敲组合键繁琐和长按方向/退格误卡死的问题（T06/T07）；
  4. 屏幕方向由用户自主选择 4 种策略并跨重启持久生效（T17）。

### 文档与路线图升级 — 引入《OhmyKitty 产品演进蓝图 v2.0》（`docs/ROADMAP_V2.md`）
- **定位升级**：从“高性能 Kitty 风格终端”正式拓展为 **「OhmyKitty —— 鸿蒙原生的移动远程开发工作台」**（保留 Kitty 专业终端内核，叠加不断线工作流、远程开发联动与移动端 AI 编程接管）。
- **文档更新**：
  - 新增 [docs/ROADMAP_V2.md](ROADMAP_V2.md)：完整沉淀 Top 5 战略目标、十大 P0/P1 痛点规格、口碑细节清单、五大差异化方向（Workspace / tmux 接力 / 服务器状态面板 / 远端 `localhost` 预览 / Command Palette）、信息架构目标、自适应功耗策略、18 项真机测试矩阵与三阶段排期；
  - 更新 [README.md](../README.md) 与 [docs/PROJECT_PLAN.md](PROJECT_PLAN.md)，清晰区分“当前已落地能力”与“下一阶段规划”。

### `06b3508` — SFTP PDF/DOCX/MD/LaTeX 预览、自动横竖屏、SSH/Mosh 丝滑低延迟、息屏长时保活 & Mosh SFTP 旁路
- **使用技术**：
  - **SFTP 多格式预览**：HarmonyOS `@kit.PreviewKit`（`filePreview.openPreview`）+ `@kit.CoreFileKit`（`fileUri.getUriFromPath`）+ `startAbility(viewData)` 兜底；自研轻量 **Markdown / LaTeX 结构化阅读器**（解析标题、`$$...$$`/`\[...\]`/`\begin{equation}` 数学块、代码块、引用与列表，支持 `Read / Edit / Native` 一键切换）；
  - **重力自动旋转**：`module.json5` `orientation: "auto_rotation_restricted"` + `window.Orientation.USER_ROTATION_LANDSCAPE` / `USER_ROTATION_PORTRAIT`（开机仍优先横屏，翻转手机可随系统陀螺仪自动横竖屏切换）；
  - **SSH / Mosh 极速丝滑优化**：`TcpStream::set_nodelay(true)` 禁用 Nagle 算法、读写突发合并（`try_recv` Write/Output Coalescing）、渲染线程 `crossbeam_channel::Select` 零轮询即时唤醒（替代 4ms 固定休眠，包到达 `< 0.05ms` 即刻送帧）；Mosh 端修复 `0xFFFF` 时间戳保留哨兵、收紧未确认重传间隔至 `80ms` 并对服务端新帧实时回 ACK；
  - **息屏/后台长时保活与唤醒自愈**：声明 `ohos.permission.KEEP_BACKGROUND_RUNNING` 与 `backgroundModes: ["dataTransfer"]`，建立远程会话后在前端即申请 `backgroundTaskManager.startBackgroundRunning(DATA_TRANSFER)` 长时任务（辅以 `requestSuspendDelay` 兜底）；`russh` 心跳放宽至 `20s × 15`（5 分钟容忍）；切回前台经 `foregroundSeq` → NAPI `onAppForeground()` 立即触发 Mosh UDP 重绑心跳与 SSH 通道探活，若远端已断开则自动无感重连；
  - **Mosh 透明 SFTP 旁路**：Mosh 协议本身仅承载 UDP 终端状态同步、不包含文件传输通道；新增按需懒加载 SSH SFTP 旁路会话（`open_sftp_side_channel`），复用同主机凭据与指纹校验，使 Mosh 模式下也能直接打开 SFTP 浏览/预览/上传/下载文件。
- **问题与改进**：
  1. SFTP 文件列表新增彩色格式标签（`PDF / DOC / XLS / PPT / MD / TEX / IMG / MED`），点选 PDF/DOCX/Office/图片自动缓存并调用鸿蒙系统原生预览器打开，点选 `.md` / `.tex` 默认以结构化阅读模式呈现并可随时切换编辑或调用系统打开；
  2. 修复横屏锁死导致手机旋转不感应的问题，实现“默认横屏启动 + 物理旋转自动跟随”；
  3. 消除 SSH 键入 40~200ms Nagle 滞顿与渲染线程 4ms 轮询抖动，大幅提升大段代码滚动与快速打字流畅度；
  4. 解决一息屏即断线的问题，息屏期间长时任务维持 Socket 存活，亮屏自动探活并在必要时自动重连；
  5. 降低 Mosh 键入往返延迟，并打通 Mosh 模式下的 SFTP 文件管理体验。

### `466cd51` — Mosh 累积 SSP 差量同步修复 & 默认横屏启动
- **使用技术**：RFC 7253 `AES-128-OCB3`（`ocb3` + `aes`）、纯 Rust Mosh SSP Protobuf（`TransportInstruction` / `ClientBuffers::UserMessage`）、HarmonyOS `window.Orientation.LANDSCAPE`
- **问题与改进**：
  - 修复 Mosh 模式下 `BS` / `Enter` / `Space` 等按键失效问题：原先发送按键时 `old_num` 误填为 `client_state_num - 1` 而不是服务端已确认的 `acked_client_num`，导致状态不连续被 `mosh-server` 丢弃；现改为标准 Mosh SSP **累积状态差量（`acked_client_num → client_state_num`）**，并在建连瞬间立即下发初始 `Resize`、收到服务端新帧时立即回传 ACK，移除误触发的本地假回显。
  - 在 `module.json5` 与 `EntryAbility.ets` 中将启动默认方向设为**横屏优先（Landscape）**，打开即可获得 110+ 列宽屏终端体验，仍可通过 `T1` 顶栏 `Port` / `Land` 一键切换竖屏。

### `910941a` — Neovim / LazyVim 触控鼠标、滚轮、VIM 快捷条 & 横屏 T1 居中
- **使用技术**：Xterm SGR Mouse Protocol（`\x1b[<0;col;rowM/m` 左键单击/双击，`\x1b[<64/65;col;rowM` 滚轮上下）、`alacritty_terminal` `TermMode::MOUSE_MODE` & `TermMode::ALT_SCREEN`、ArkUI `Scroll` 自适应横屏弹窗
- **问题与改进**：
  - 在 `ohmykitty-vt` / `ohmykitty-engine` 暴露 `mouse_mode()` 与 `alt_screen()`；
  - 远端运行 Neovim（LazyVim 默认 `mouse=a`）时，手指单击/双击直接转为 **SGR 鼠标左键点击/双击**（可直接点选/打开 `Explorer` 文件树与跳转代码光标，且不误触软键盘）；
  - 手指上下滑动（含惯性甩滑）在鼠标模式下自动转为 **SGR 滚轮事件**（手指放在代码区滚代码、放在文件树滚目录）；在无鼠标的备用屏工具（`less`/`man`）中自动降级为方向键；
  - 底部悬浮栏新增 **`VIM` 模式一键切换**，提供 LazyVim 专属快捷操作条（`ESC / Tree / Find / Grep / Save / Quit / SaveQ / Undo / Redo / Win / BufX / Top / End / RET`）；
  - 横屏下 `T1` 控制面板改为居中收敛宽度 + 内部 `Scroll` 限高，彻底避免与底部悬浮栏重叠；修复 `Snip` 列表删除按钮 `✕` 被裁切的问题。

### `fd75ad1` — 断开自动回本地终端、横竖屏切换、80 列预设 & 去白闪
- **使用技术**：HarmonyOS `window.getLastWindow().setPreferredOrientation()`、ArkUI `Button({ stateEffect: false })` + 120ms 暗色过渡动画、NAPI `disconnected` 主机同步事件
- **问题与改进**：
  - 修复 SSH/Mosh 连接失败或远端 `exit` 后无法回到本地终端的 Bug：`TransportEvent::Closed` 时立即释放 `ssh_handle`/`net_rx`、打印本地 Starship 提示符并同步重置标签为 `local`（保留 `lastHost` 便于一键 `Reconn`）；
  - 新增 `T1` 顶栏 `Land`/`Port` 一键横竖屏切换、`Style` 页 **`80c`** 一键竖屏 80 列字号适配（最低字号下限放宽至 `16px`），解决竖屏 `fastfetch` 宽度不足问题；
  - 关闭深色分段按钮默认系统白色按压闪光（`stateEffect: false`），并修复顶栏 `✕` 与底栏 `▾` 因默认内边距显示为空方框的问题。

---

## 2026-12-14 · Kitty 高级协议、OMK-IR 自研编译语法、Mosh 引擎与分屏交互

### `41dccf7` — 分屏下按手指落点独立滚动
- **使用技术**：Rust `hit_test_pane` 像素到窗格反算、NAPI `scrollLinesAt(xPx, yPx, delta)`
- **问题与改进**：修复分屏 1 输入时滑动分屏 2 却滚动了分屏 1 的问题；滚动与惯性甩滑均锚定到手指落点所在窗格，不抢夺输入焦点、不关闭键盘。

### `df32407` — OMK-IR 编译型字节码 DSL + Kitty OSC 52/99/7770 + GPU Markers + Broadcast
- **使用技术**：自研两阶段编译器 `crates/ohmykitty-vt/src/omk_lang.rs`（Lexer → 常量折叠 `let` + 宏内联 `macro/run/repeat` + 静态边界校验 → 扁平 `Vec<OmkOp>` 字节码 + 无栈 VM + 微秒级反汇编器）、`crates/ohmykitty-vt/src/osc_ext.rs`（流式 OSC 过滤解析）、GLES3 Pass 1 零额外 Draw Call GPU 高亮
- **新增能力**：
  - **OMK-IR 编译语法**（`omk demo` / `omk run` / `omk disasm` / `@ <stmt>`）：微秒级编译并编排多窗格主题、分屏、标记与命令；
  - **OSC 52**：远端 `vim`/`tmux`/shell 复制自动写入鸿蒙系统剪贴板；
  - **OSC 99**：远端构建完成触发 Kitty 桌面通知胶囊；
  - **OSC 7770**：远端 Linux 脚本反控 OhmyKitty（切主题、开日志高亮、弹通知）；
  - **GPU Markers**（`mark ERROR` / `mark clear`）：实时 GPU 语义高亮；
  - **Broadcast**（`broadcast on|off`）：多窗格并行广播输入。

### `a02ffa2` — 120 FPS 分屏拖动、惯性甩滑 & 分屏一键切焦点不退键盘
- **使用技术**：GLES3 `gl.scissor` + `gl.viewport` 零重排拖动、ArkUI 标量状态分离、Kinetic Fling 指数衰减定时器、NAPI `focusPaneAt() -> bool`
- **问题与改进**：
  - 分屏拖动期间不再逐帧调用 `Term::resize()` 与重建 ArkTS `tabs` 数组，改为纯 GPU 裁剪满帧跟手，松手瞬间一次性重排；
  - 垂直滚屏增加按行高 1:1 跟踪与松手惯性滑行；
  - 点击未激活分屏时切换焦点并**保持键盘不退出**，仅点击已激活分屏才收起键盘。

### `2118131` — 确定性分屏重绘 & 实用本地 Shell 工具箱
- **使用技术**：`PaneState.local_transcript` 确定性重放、独立模块 `crates/ohmykitty-ohos/src/local_shell.rs`（纯 Rust TCP 探测 / DNS / 递归下降算术求值器 / Sakamoto 月历算法）
- **问题与改进**：
  - 彻底解决分屏拖动松手后提示符堆叠错乱的问题；
  - 补齐 `ls`、`ll`、`pwd`、`cd`、`cat`、`echo`、`whoami`、`id`、`env`、`history`、`uptime`、`cal`、`ping`（免 root TCP 探测）、`dig`/`nslookup`、`ip`、`base64`、`uuid`、`calc` 等常用本地命令。

### `f2dea0c` / `34e2028` / `bb286bb` / `ea0604c` / `1233606` — 交互体验精修
- **智能 Tab 补全**：支持命令与二级参数/目录补全、最长公共前缀、青色候选列与重复 Tab 循环切换；
- **键盘避让视口（`setBottomInset`）**：键盘弹起时无 EGL 闪烁收缩渲染高度至悬浮栏上方，打字时可随时上下滑动历史；
- **蓝牙键盘 Kitty 快捷键**：`key_handler.rs` 支持 13 组 `Ctrl+Shift+...`（新建/切换/关闭标签、分屏、循环布局、缩放字号、滚屏）；
- **内置 `fastfetch`**：纯 ASCII Catppuccin Kitty 吉祥物，自动适配宽屏并排 / 窄屏堆叠；
- **彻底清屏**：`clear` / `^L` 发送 `\x1b[2J\x1b[3J\x1b[H` + 清空 Kitty 内联图片 + 回到底部；
- **长按划选优化与 T1 面板视觉重构**：长按仅在真实非空白文字上触发；T1 面板重构为 4 区暗色玻璃分层结构（Header / Workspace / 5 段导航 / 内容卡片）。

### `49d6f2b` — Route 2 & Route 3：纯 Rust Mosh 引擎、Kitty 分屏、GPU 自由划选复制、URL 双击直达
- **使用技术**：`ocb3` + `aes` + `flate2`（纯 Rust Mosh 客户端）、GLES3 `render_grid_in_rect`、VT `SelectionRange`、HarmonyOS `UIAbilityContext.startAbility(viewData)`
- **核心里程碑**：实现零 C 依赖纯 Rust Mosh 弱网漫游引擎、左右/上下多窗格分屏、长按拖拽 GPU 划选复制、双击 `http(s)://` 链接直达系统浏览器。

### `fde32f1` / `2581ad7` — Milestone 4：Nerd Font Starship 提示符、SFTP 浏览器/编辑器、生物识别与品牌化
- **使用技术**：内嵌 `JetBrainsMonoNerdFont-Regular.ttf`（SIL OFL）+ Powerline 圆角胶囊齐高贴合渲染、`russh-sftp v4.0`、`@kit.UserAuthenticationKit` 人脸/指纹锁、鸿蒙官方 `PasteButton` 安全控件、`kitty.conf` 导入器、512×512 Catppuccin 分层图标与平板适配。

### `d4df0ac` / `3979da8` / `b500095` / `a5cf3db` — Milestone 3：同步 IME、性能优化、多标签、Kitty 协议与安全
- **使用技术**：HarmonyOS API 12+ 同步 `onWillInsert`/`onWillDelete` + `SubmitEvent.keepEditableState()`、Release Thin LTO + ASCII `O(1)` 查表 + 连字缓存 + 零分配网格缓冲（4.5MB `.so`）、SSH TOFU `known_hosts` SHA-256 校验、本地端口转发 `-L`、后台 `requestSuspendDelay` 保活、5 套 Kitty 主题、Kitty Keyboard (`CSI u`)、Kitty Graphics (`APC` PNG/RGB/RGBA + GLES3 Pass 3)。

### `5d18c93` / `b067fcb` / `f658b84` — Milestone 1 & 2：核心渲染引擎、真全屏、HUKS 密钥库与鸿蒙真机合龙
- **使用技术**：Cargo Workspace 6-Crate 架构、`alacritty_terminal`、`rustybuzz` + `swash`、`glow` + OpenGL ES 3.0 Instanced Rendering、`russh`（`ring` 后端）、`ohrs`/`napi-ohos` + `OH_NativeXComponent` + EGL 1.4、HUKS 硬件级 AES-256-GCM 密钥库、Termux 风格沉浸全屏、边缘防误触悬浮胶囊 Dock、NDK 蓝牙键盘事件处理。

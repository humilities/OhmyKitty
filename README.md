# OhmyKitty

面向 **HarmonyOS NEXT（鸿蒙）** 的**移动远程开发工作台**——以 Kitty 风格 GPU 终端为底座，融合 SSH / Mosh / SFTP / tmux / Neovim 与移动端 AI 编程工作流。

> 产品演进总蓝图与三阶段路线图已升级沉淀至 [产品演进蓝图 v2.0（ROADMAP_V2.md）](docs/ROADMAP_V2.md)，明确区分**当前已落地能力**与**后续阶段目标**。

## 当前已落地特性（v0.x）

- **低延迟 GPU 渲染引擎**：Rust + `glow` + OpenGL ES 3.0 Instanced Rendering，内嵌 `JetBrainsMonoNerdFont`（支持编程连字、Powerline 圆角胶囊、鸿蒙系统 CJK 回退）、`crossbeam_channel::Select` 零轮询唤醒与同帧输出合并、5 套内置 Kitty 主题 + `kitty.conf` 导入、Kitty Graphics 内联图片（`APC`）与 **GPU 实时关键词高亮（Markers）**。
- **全功能异步网络与保活**：纯 Rust `russh` SSHv2（`TCP_NODELAY`）+ **TOFU `known_hosts` SHA-256 指纹校验** + **SFTP 文件浏览/预览（原生 PreviewKit 支持 PDF/DOCX/Office/图片 + 内置 Markdown/LaTeX 结构化阅读器）/在线编辑/下载/上传** + **本地端口转发（`-L`）** + **纯 Rust Mosh（UDP/SSP + AES-128-OCB3 弱网漫游 + 按需 SSH SFTP 旁路）** + 鸿蒙 `DATA_TRANSFER` 长时后台任务保活与亮屏唤醒探活重连。
- **Neovim / LazyVim 触控体验与自动旋转**：支持横屏优先且跟随陀螺仪自动横竖屏、**Xterm SGR 触控鼠标**（点击文件树/代码光标）、**手指 SGR 滚轮**与一键切换 **`VIM` 快捷操作条**。
- **多标签、可拖拽分屏与 Kitty 协议**：左右/上下分屏 GPU 零重排拖动、各分屏独立滚动、1-tap 切焦点不退键盘、长按文字自由划选复制、双击 URL 唤起浏览器、**OSC 52 远程剪贴板**、**OSC 99 桌面通知**、**Broadcast 广播输入**、蓝牙键盘 13 组 `Ctrl+Shift+...` 快捷键。
- **自研编译型编排语法（OMK-IR）**：两阶段编译器将 `.omk` 脚本编译为扁平字节码（`Vec<OmkOp>`），支持本地 `@` 快捷控制与远端 `OSC 7770` 反向控制（后续将作为 Workspace 工作区编排引擎）。
- **鸿蒙原生安全与输入**：HUKS 硬件级 AES-256-GCM 密钥库、人脸/指纹生物识别门禁、官方 `PasteButton` 安全粘贴控件、API 12+ 同步 IME 代理。

## 下一阶段重点方向（详见 [ROADMAP_V2.md](docs/ROADMAP_V2.md)）

- **阶段一（P0 主力终端）**：会话恢复中心与精确断开原因、多行粘贴安全预览 + Bracketed Paste、终端全文/正则回滚搜索与不抢滚底提示、生产环境视觉隔离（`PROD` 警示）与安全广播、本地多行命令/AI Prompt 编辑框、SFTP 保存冲突保护与草稿恢复、全中文化与四模式方向策略。
- **阶段二（P1 超越竞品）**：`tmux` 图形化集成、多套可自定义扩展键盘与光标触控板、主机分组/标签/OpenSSH 导入/JumpHost、SFTP 完整文件管理与 OSC 7 目录联动、全局 Command Palette、Neovim 多发行版预设。
- **阶段三（P1/P2 破圈壁垒）**：AI 编程移动工作台（Claude Code / Codex CLI / Gemini CLI 接管与通知）、远端 `localhost` 开发服务自动识别一键预览、Workspace 项目工作区与跨设备工作接力。

## 快速构建

```powershell
# 1. 运行核心单元测试（VT / OMK-IR / OSC / Mosh / Font）
cargo test -p ohmykitty-vt -p ohmykitty-net -p ohmykitty-render

# 2. 交叉编译 HarmonyOS arm64-v8a Release .so 并同步到 harmony/entry
.\scripts\build-ohos.ps1

# 3. 使用 DevEco Studio 打开 harmony/ 目录，点击 ▶ Run 部署至鸿蒙真机
```

## 文档导航

- [产品演进蓝图 v2.0（ROADMAP_V2）](docs/ROADMAP_V2.md) — **最新战略指引**：移动远程开发工作台定位、十大 P0/P1 痛点、AI 工作台、三阶段排期与 18 项真机回归矩阵
- [工程演进与变更日志（CHANGELOG）](docs/CHANGELOG.md) — 每次迭代使用的技术、改进点与 Bug 修复记录
- [技术架构与选型文档（ARCHITECTURE）](docs/ARCHITECTURE.md) — 核心技术栈、Workspace 结构与线程模型
- [初版项目计划书（PROJECT_PLAN）](docs/PROJECT_PLAN.md) — 早期架构立项文档（归档参考）
- [鸿蒙环境与真机配置指南（HARMONY_SETUP）](docs/HARMONY_SETUP.md) — DevEco Studio / NDK / 签名配置

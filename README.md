# OhmyKitty

面向 **HarmonyOS NEXT（鸿蒙）** 的高性能 Kitty 风格 GPU 终端（SSH / Mosh / SFTP / Neovim 深度优化）。

## 核心特性

- **120 FPS GPU 渲染引擎**：Rust + `glow` + OpenGL ES 3.0 Instanced Rendering，内嵌 `JetBrainsMonoNerdFont`（支持编程连字、Powerline 圆角胶囊、鸿蒙系统 CJK 回退）、5 套内置 Kitty 主题 + `kitty.conf` 导入、Kitty Graphics 内联图片（`APC`）与 **GPU 实时关键词高亮（Markers）**。
- **全功能异步网络**：纯 Rust `russh` SSHv2 + **TOFU `known_hosts` SHA-256 指纹校验** + **SFTP 文件浏览/预览/在线编辑/下载/上传** + **本地端口转发（`-L`）** + **纯 Rust Mosh（UDP/SSP + AES-128-OCB3 弱网漫游）**。
- **Neovim / LazyVim 专属触控体验**：横屏优先沉浸全屏、**Xterm SGR 触控鼠标**（手指直接点选/打开文件树、跳转代码光标）、**手指 SGR 滚轮**（直接滑动代码与文件树）、一键切换 **`VIM` 快捷操作条**（`Tree / Find / Grep / Save / Quit / Undo / Redo / Win / BufX`）。
- **多标签、可拖拽分屏与 Kitty 协议**：左右/上下分屏 120 FPS 拖拽调节占比、各分屏独立滚动、1-tap 切换焦点不退键盘、长按文字自由划选复制、双击 URL 唤起浏览器、**OSC 52 远程剪贴板同步**、**OSC 99 桌面通知**、**Broadcast 多窗格广播输入**、蓝牙键盘 13 组 `Ctrl+Shift+...` 快捷键。
- **自研编译型编排语法（OMK-IR）**：两阶段编译器将 `.omk` 脚本经编译期常量折叠与宏内联生成扁平字节码（`Vec<OmkOp>`），支持微秒级执行、反汇编（`omk disasm`）、本地 `@` 快捷控制与远端 `OSC 7770` 反向控制。
- **鸿蒙原生安全与体验**：HUKS 硬件级 AES-256-GCM 密钥库、人脸/指纹生物识别门禁、官方 `PasteButton` 安全粘贴控件、API 12+ 同步 IME 代理（回车不退键盘、无退格竞态）。

## 快速构建

```powershell
# 1. 运行核心单元测试（VT / OMK-IR / OSC / Mosh / Font）
cargo test -p ohmykitty-vt -p ohmykitty-net -p ohmykitty-render

# 2. 交叉编译 HarmonyOS arm64-v8a Release .so 并同步到 harmony/entry
.\scripts\build-ohos.ps1

# 3. 使用 DevEco Studio 打开 harmony/ 目录，点击 ▶ Run 部署至鸿蒙真机
```

## 文档导航

- [工程演进与变更日志（CHANGELOG）](docs/CHANGELOG.md) — 每次迭代使用的技术、改进点与 Bug 修复记录
- [技术架构与选型文档（ARCHITECTURE）](docs/ARCHITECTURE.md) — 核心技术栈、Workspace 结构与线程模型
- [项目计划书（PROJECT_PLAN）](docs/PROJECT_PLAN.md) — 产品定位与长期路线图
- [鸿蒙环境与真机配置指南（HARMONY_SETUP）](docs/HARMONY_SETUP.md) — DevEco Studio / NDK / 签名配置

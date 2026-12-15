# OhmyKitty 技术架构与选型文档

本文档记录 OhmyKitty（HarmonyOS NEXT 高性能 Kitty 风格 SSH / Mosh GPU 终端）的核心技术选型、模块架构、协议栈与性能设计，随代码演进持续同步。

---

## 1. 核心技术选型（ADR）

| 领域 | 最终选型 | 决策依据与落地状态 |
|---|---|---|
| **VT 状态机与扩展协议** | **抽象 `TerminalBackend` Trait**<br>`alacritty_terminal` + 自研扩展解析层 | 纯 Rust 实现，零阻力交叉编译至 `aarch64-unknown-linux-ohos`；前置流式过滤器已落地 **Kitty Graphics (`APC`)**、**Kitty Keyboard (`CSI u`)**、**OSC 52（远程剪贴板）**、**OSC 99（桌面通知）**、**OSC 7770（远程控制）**、**Xterm SGR Mouse** 与 **GPU Markers**。 |
| **字体排版与光栅化** | **纯 Rust 排版栈**<br>`rustybuzz` + `swash` + 内嵌 `JetBrainsMonoNerdFont-Regular.ttf` | 彻底规避 FreeType/HarfBuzz C 交叉编译；支持编程连字（带缓存）、Powerline 圆角胶囊（`U+E0B0..E0B7`）齐高贴合渲染、ASCII `O(1)` 零排版快路径，以及鸿蒙系统 CJK 字体自动回退。 |
| **GPU 渲染引擎** | **`glow` + OpenGL ES 3.0 / GL 3.3**<br>三 Pass Instanced Rendering | 极小体积、冷启动快；Pass 1 绘制背景/选区/GPU Marker/焦点顶条，Pass 2 绘制单次 Instanced 字形图集（LRU Glyph Atlas），Pass 3 绘制 Kitty 内联 RGBA/PNG 纹理；支持 `gl.scissor` + `gl.viewport` 多窗格零重排 120 FPS 分屏裁剪。 |
| **网络与远程协议** | **纯 Rust 异步传输栈**<br>`russh`（`ring`、`TCP_NODELAY`）+ `russh-sftp` + 自研纯 Rust **Mosh** | 零 OpenSSL / `libssh2` / `protoc` 外部依赖；支持 SSHv2 PTY、TOFU `known_hosts` SHA-256 校验、本地端口转发（`-L`）、SFTP 浏览/预览（原生 `PreviewKit` 支持 PDF/DOCX/Office/图片 + 内置 Markdown/LaTeX 结构化阅读器）/编辑/下载/上传，以及纯 Rust Mosh（SSH 引导 + RFC 7253 `AES-128-OCB3` + 累积 SSP Protobuf + UDP 漫游重绑 + 按需 SSH SFTP 旁路）。 |
| **自研编译型编排语言** | **OMK-IR（`.omk`）** 两阶段编译器与无栈 VM | `源码 → 词法/语法分析 → 编译期常量折叠（let）+ 宏内联（macro/run/repeat）+ 静态校验 → 扁平 Vec<OmkOp> 字节码`，微秒级编译、零分配执行，支持 `@` 快捷语句与远端 `OSC 7770` 触发。 |
| **鸿蒙原生桥接与安全** | **`napi-ohos` (`ohrs`)** + `OH_NativeXComponent` + EGL 1.4<br>**HUKS** + `UserAuthenticationKit` + `PreviewKit` + `BackgroundTasksKit` | Release Thin LTO 编译为 `arm64-v8a` `.so`；敏感密码/私钥经鸿蒙 HUKS 硬件级 AES-256-GCM 加密，可选人脸/指纹生物识别解锁；支持 `DATA_TRANSFER` 长时后台任务保活与前台唤醒自愈、`USER_ROTATION_LANDSCAPE` 横屏优先+陀螺仪自动旋转、`PreviewKit` 原生文档预览，以及 API 12+ 同步零竞态 IME 代理。 |

---

## 2. 仓库与 Cargo Workspace 结构

```text
Ohmyterminal/
├── Cargo.toml                        # Cargo Workspace 根配置（Release Thin LTO + strip）
├── scripts/
│   └── build-ohos.ps1                # 一键交叉编译 arm64-v8a Release .so 并同步 index.d.ts
├── docs/
│   ├── PROJECT_PLAN.md               # 产品规划与版本路线图
│   ├── ARCHITECTURE.md               # 本技术架构文档
│   ├── CHANGELOG.md                  # 工程演进与每次改动详细记录
│   └── HARMONY_SETUP.md              # DevEco Studio 与真机签名配置指南
├── crates/
│   ├── ohmykitty-vt/                 # TerminalBackend + alacritty_terminal
│   │   ├── kitty_graphics.rs         # Kitty Graphics APC 协议（PNG/RGB/RGBA 分片重组）
│   │   ├── kitty_keyboard.rs         # Kitty Keyboard CSI-u 编码
│   │   ├── osc_ext.rs                # OSC 52 剪贴板 / OSC 99 通知 / OSC 7770 远控解析
│   │   └── omk_lang.rs               # OMK-IR 编译型字节码 DSL 编译器与反汇编器
│   ├── ohmykitty-net/                # 异步网络引擎
│   │   ├── lib.rs                    # russh SSHv2 + TOFU + -L 端口转发 + russh-sftp v4
│   │   └── mosh.rs                   # 纯 Rust Mosh 客户端（AES-128-OCB3 + 累积 SSP）
│   ├── ohmykitty-render/             # 字体排版（rustybuzz/swash）+ LRU 图集 + GLES3 渲染器
│   ├── ohmykitty-engine/             # 平台无关会话核心（组合 VT + Net + Render）
│   ├── ohmykitty-desktop/            # Windows 桌面调试壳（winit + glutin）
│   └── ohmykitty-ohos/               # 鸿蒙 NAPI + XComponent + EGL 桥接层
│       ├── egl.rs                    # EGL 1.4 / GLES 3.0 表面管理
│       ├── key_handler.rs            # NDK 蓝牙键盘 + 13 组 Kitty Ctrl+Shift 快捷键
│       └── local_shell.rs            # 内置纯 Rust 本地 Shell 工具箱（ls/ping/dig/calc 等）
└── harmony/                          # DevEco Studio ArkTS 工程（横屏优先、沉浸全屏、HUKS）
    └── entry/src/main/ets/
        ├── entryability/EntryAbility.ets  # 沉浸全屏、横屏优先、keyboardHeightChange、后台保活
        ├── model/KeyVault.ets             # HUKS AES-256-GCM 硬件密钥库
        ├── model/BiometricAuth.ets        # 人脸/指纹生物识别门禁
        ├── model/HostStore.ets            # 主机/Snippets/主题/known_hosts 持久化
        └── pages/Index.ets                # XComponent 手势、分屏手柄、VIM/Shell 悬浮栏、T1 面板
```

---

## 3. 线程模型与数据流

```text
[UI 主线程 (ArkTS / ArkUI)]
  │  同步 IME (onWillInsert/onWillDelete) / 虚拟键 / VIM 快捷条 / SGR 触控鼠标与滚轮 / 分屏拖动
  ▼  (无锁 crossbeam channel)
[渲染与会话主循环线程 (EGL / OpenGL ES 3.0 · 60/120Hz)]
  ├── 管理多标签页（TabSession）与多窗格分屏（PaneState）
  ├── 执行 OMK-IR 扁平字节码 VM 与本地 Shell 工具箱
  ├── 接收 Tokio 网络线程推送的 SSH/Mosh 字节流 ──▶ 喂入 TerminalBackend
  ├── 抽取 OSC 52/99/7770 与断开同步事件 ──▶ 供 ArkTS 250ms 轮询消费
  └── 仅在 dirty 时更新字形图集，按窗格执行 gl.scissor + 三 Pass Instanced 绘制
  ▲
  │  (无锁 channel)
[异步网络线程 (Tokio 2-worker Runtime)]
  ├── russh SSHv2 PTY / SFTP / -L 本地端口转发
  └── 纯 Rust Mosh UDP/SSP（AES-128-OCB3 加密 + 累积差量同步 + 断网自动重绑 Socket）
```

---

## 4. 关键性能与体验设计要点

1. **渲染热路径零堆分配**：预分配 `grid_index_buf` 与 `run_text_buf`；常规 ASCII 走 `O(1)` 直接字形查表跳过 HarfBuzz 排版，仅含连字候选符号时走带缓存的 `rustybuzz` 排版；Powerline 胶囊符号按 `cell_height` 齐高绘制消除台阶缝隙。
2. **120 FPS 分屏拖动与惯性滚屏**：拖动分屏手柄时仅更新标量 `splitRatio` 与 GPU `gl.scissor` 裁剪边界，不做 `Term::resize()`；松手瞬间一次性重排网格并重放本地提示符或向远端发 `SIGWINCH`。
3. **Neovim / TUI 原生触控体验**：检测 `TermMode::MOUSE_MODE` 后，单击/双击自动转为 Xterm SGR 鼠标点击（不误弹键盘），单指滑动（含惯性甩滑）自动转为 SGR 滚轮事件，并按手指落点精准命中目标分屏。
4. **键盘避让零闪烁**：监听 `keyboardHeightChange` 后通过 `setBottomInset` 收缩可用渲染高度至悬浮栏正上方，无需重建 EGL Surface，确保输入行永远可见且历史区随时可滑动。
5. **零轮询网络唤醒与突发合并**：渲染主循环使用 `crossbeam_channel::Select` 同时监听 UI 输入通道与全部窗格的 SSH/Mosh 网络通道，网络包到达瞬间零延迟唤醒，且同帧突发输出合并送入 VT，兼顾极速交互回显与大吞吐 120Hz 流畅度。
6. **长时后台保活与唤醒自愈**：远程会话激活时注册 `DATA_TRANSFER` 长时后台任务防止息屏断网；亮屏回前台时经 `onAppForeground()` 触发 Mosh UDP 重绑探测与 SSH 探活，若远端连接失效则自动重连。

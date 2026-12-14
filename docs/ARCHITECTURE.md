# OhmyKitty 技术架构与选型文档

本文档记录 OhmyKitty（HarmonyOS NEXT 高性能 Kitty 风格 SSH/Mosh 终端）已敲定的核心技术选型、模块边界与线程模型。

---

## 1. 核心技术选型（ADR）

| 领域 | 最终选型 | 决策依据 |
|---|---|---|
| **VT 状态机** | **抽象 `TerminalBackend` Trait**<br>MVP 采用 `alacritty_terminal` | 纯 Rust 实现，交叉编译到 `aarch64-unknown-linux-ohos` 阻力最低；在解析层预留钩子扩展 Kitty APC（图形）/ CSI（键盘）协议；接口抽象后未来可平滑评估或切换 `libghostty-vt`。 |
| **字体排版与光栅化** | **纯 Rust 排版栈**<br>（`rustybuzz` + `swash` / `cosmic-text`） | 彻底规避 FreeType + HarfBuzz 在鸿蒙 musl NDK 下的 C/C++ 交叉编译维护成本；原生支持连字（Ligatures）与多字体槽位回退（英文 Nerd Font + 鸿蒙系统 `HarmonyOS Sans SC` 中文回退）。 |
| **GPU 渲染后端** | **`glow` + OpenGL ES 3.0**<br>自写 Instanced Rendering Shader | 包体小、冷启动快（目标 <400ms）、直接绑定鸿蒙 `OH_NativeWindow` + EGL，同时无缝兼容 Windows 桌面调试壳的 GL 3.3 / GLES 3.0 上下文。v1.2 按需扩展 Vulkan 后端。 |
| **异步网络引擎** | **`russh` + `tokio`**（纯 Rust 加密套件） | 避免 OpenSSL / `libssh2` 的 C 交叉编译依赖；抽象 `Transport` Trait，MVP 先交付 SSHv2，v1.1 扩展 Mosh UDP/SSP 引擎与 SFTP。 |
| **鸿蒙原生桥接** | **`ohos-rs`（`napi-ohos` + `ohrs`）**<br>+ `OH_NativeXComponent` | Rust 接入 HarmonyOS NEXT NAPI 与 `OH_NativeWindow` 的标准方案，编译产物为 `arm64-v8a` 的 `.so` 动态库。 |
| **工程调试模式** | **Cargo Workspace 双端架构** | 核心引擎与鸿蒙 API 完全解耦，自带 `ohmykitty-desktop` Windows 调试壳实现秒级渲染/SSH 迭代，成熟后一键编译推至鸿蒙真机验收。 |

---

## 2. 仓库与 Cargo Workspace 结构

```text
Ohmyterminal/
├── Cargo.toml                  # Cargo Workspace 根配置
├── docs/
│   ├── PROJECT_PLAN.md         # 产品规划与版本路线图
│   └── ARCHITECTURE.md         # 本技术架构文档
├── crates/
│   ├── ohmykitty-vt/           # TerminalBackend trait + alacritty_terminal 封装 + Kitty 协议扩展点
│   ├── ohmykitty-net/          # Transport trait + russh 异步 SSH 客户端（预留 Mosh）
│   ├── ohmykitty-render/       # 字体回退/连字排版 + LRU Glyph Atlas + glow/GLES3 Instanced 渲染器
│   ├── ohmykitty-engine/       # 组合 VT + Net + Render 的平台无关终端会话核心
│   ├── ohmykitty-desktop/      # Windows 本地调试壳（winit + glutin，秒级迭代）
│   └── ohmykitty-ohos/         # 鸿蒙 NAPI + XComponent + EGL 桥接层（输出 libohmykitty.so）
└── harmony/                    # DevEco Studio ArkTS 工程（UI、隐藏 TextInput IME、虚拟扩展键栏、HUKS）
```

---

## 3. 线程模型与数据流

```text
[UI 主线程 (ArkTS / winit)]
  │  输入事件 (IME 文本 / 虚拟修饰键 / 硬件按键 / Resize / 滚动)
  ▼  (无锁 channel)
[异步网络线程 (Tokio Runtime)]
  ├── russh 写入远端 PTY
  └── russh 读取字节流 ──▶ 喂入 TerminalBackend (更新网格 + 置 dirty 标记)
                              │  (短锁交换 GridSnapshot)
                              ▼
[独立渲染线程 (EGL / OpenGL ES 3.0)]
  └── 按 60/120Hz VSync 驱动，仅在 dirty 时更新字形图集并执行单 Pass Instanced Draw Call
```

### 关键设计约束
1. **UI 线程零阻塞**：NAPI 调用只做轻量事件投递与状态查询，所有网络 I/O、VT 解析与 GPU 渲染均在 Rust 后台线程执行。
2. **字形图集（Glyph Atlas）从第一天支持多字体槽位**：按 `(font_id, glyph_id, subpixel_bin)` 作为缓存键，主等宽字体缺字时自动回退至中文字体与 Emoji 字体，采用 LRU 淘汰策略防止显存溢出。
3. **动态视口防抖（Reflow）**：`XComponent` 尺寸变化（折叠屏展开/键盘弹出）在引擎层做 ~50ms 防抖后再下发 `SIGWINCH` 并触发本地重排。

---

## 4. Phase 1 拆解（接下来立刻执行的里程碑）

* **Milestone 1.1 — 骨架搭建与交叉编译排雷**
  * 初始化 Cargo Workspace 与 6 个 crate 骨架。
  * 安装 Rust `aarch64-unknown-linux-ohos` 目标与 `ohrs` 构建工具，验证 `alacritty_terminal`、`russh`、`rustybuzz`、`swash`、`glow` 能否零报错交叉编译为鸿蒙 `.so`。
  * 在 DevEco Studio 建好 `harmony/` 工程，于鸿蒙 7 真机跑通 `XComponent` + EGL 清屏与 NAPI 双向调用。
* **Milestone 1.2 — 桌面端核心闭环（秒级迭代）**
  * 在 `ohmykitty-desktop` 实现 Glyph Atlas、连字、中英文混排、24-bit 真彩色与光标渲染。
  * 接通 `ohmykitty-net`（`russh`），从 Windows 本地连上真实 Linux 服务器流畅运行 `htop` / `nvim`。
* **Milestone 1.3 — 鸿蒙 7 真机合龙与移动端输入攻关**
  * 将 `ohmykitty-engine` 挂载至 `harmony/` 真机运行。
  * 实现隐藏 `TextInput` 中文 IME 代理、One-shot 状态机虚拟扩展键栏（Ctrl/Alt/Esc/方向键）与双指缩放字号。

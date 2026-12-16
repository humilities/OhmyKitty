<div align="center">

<img src="docs/assets/app_icon_512.png" width="112" height="112" alt="OhmyKitty Logo" />

# OhmyKitty

**HarmonyOS NEXT 原生 GPU 加速移动远程开发工作台**  
*GPU-Accelerated SSHv2 · Mosh · SFTP · tmux · AI CLI Workbench for HarmonyOS NEXT*

[![Release](https://img.shields.io/github/v/release/humilities/OhmyKitty?color=cba6f7&label=Release)](https://github.com/humilities/OhmyKitty/releases)
[![Rust](https://img.shields.io/badge/Core-Pure%20Rust%20%28forbid%20unsafe%29-f38ba8?logo=rust)](Cargo.toml)
[![HarmonyOS](https://img.shields.io/badge/Platform-HarmonyOS%20NEXT%20%28API%2024%2B%29-89b4fa)](harmony/AppScope/app.json5)
[![License](https://img.shields.io/badge/License-MIT%20%2F%20Apache--2.0-a6e3a1)](Cargo.toml)
[![Privacy](https://img.shields.io/badge/Privacy-Zero%20Telemetry%20%C2%B7%20HUKS-94e2d5)](PRIVACY.md)

[简体中文](README.md) · [变更日志](docs/CHANGELOG.md) · [架构设计](docs/ARCHITECTURE.md) · [隐私政策](PRIVACY.md) · [华为应用市场上架指南](docs/APPGALLERY_PUBLISH_GUIDE.md)

</div>

---

## 产品理念

> **离开电脑之后，依然拥有完整的开发环境**——手机负责查看、思考、决策和交互，远程开发机负责计算、运行与构建，AI 负责协助编码。

**OhmyKitty** 专为 **HarmonyOS NEXT（纯血鸿蒙）** 从底层重构：核心虚拟终端、网络加密协议栈与 OpenGL ES 3.0 渲染器全部采用 **纯 Rust（零 GPL 传染、核心协议层 `#![forbid(unsafe_code)]`）** 编写，前端采用 ArkTS Obsidian Glass 旗舰交互设计，让开发者在地铁、通勤与碎片时间中也能在 **3 秒内续上上次工作现场**。

---

## 核心特性一览（v1.0.0）

| 领域 | 旗舰能力 |
|---|---|
| **GPU 渲染与终端核心** | Rust + `alacritty_terminal` + `glow` OpenGL ES 3.0 Instanced Rendering；内嵌 `JetBrainsMonoNerdFont`（连字 / Powerline / 鸿蒙 CJK 2:1 等宽对齐）；`crossbeam_channel::Select` 零轮询唤醒；5 套内置主题 + `kitty.conf` 导入；Kitty Graphics 内联图片（APC）；GPU 实时关键词高亮（Markers）；Warp 风格命令分块；Carbon 一键脱敏快照。 |
| **安全传输与隧道网络** | 纯 Rust **`russh 0.66.2` + `russh-sftp 4.0.0`**，默认协商后量子混合密钥交换 **`mlkem768x25519-sha256`** + ChaCha20-Poly1305 / AES-256-GCM；T1 顶栏点击 **`PQ / OCB3`** 徽章查看协商加密详情；支持密码、HUKS 硬件加密 PEM 私钥、生物识别锁、**2FA / OTP (`keyboard-interactive`)**、SHA-256 `known_hosts` TOFU 管理；支持 **最多 5 跳递归 `ProxyJump`** 及 **`-L` 本地转发 / `-R` 反向映射 / `-D` 纯 Rust RFC 1928 SOCKS5 动态代理**。 |
| **Mosh 弱网原生漫游** | 纯 Rust UDP/SSP（**`AES-128-OCB3`**），Wi-Fi ↔ 5G 切换、熄屏唤醒不断线；基于 `ts_reply` 平滑 RTT 的 **自适应本地预测回显（RTT ≥ 80ms）**；企业/校园网拦截 UDP 60000–61000 时 **3 秒自动提示一键切回 SSH**；Mosh 模式下自动提供 SFTP / tmux / 端口转发 SSH 侧信道。 |
| **AI 编程工作台 & `tmux`** | 自动探测远端 `tmux` 中的 **Claude Code / Codex / Gemini (`agy`) / OpenCode / Aider**；自动注入 Linux 桌面 Keyring（`XDG_RUNTIME_DIR` / `DBUS_SESSION_BUS_ADDRESS`）免重复登录；**桌面尺寸保护**（绝不挤窄电脑端大屏）与只读旁观；**文件级 Git Diff 审查 & 基准快照对比**；变量化 **Prompt 模板库**；**原生 Markdown 阅读模式**；相册传图给 AI；**OSC 99 精准通知队列**支持冷/热启动点击直达原窗格。 |
| **64 KB 流式 SFTP & 生产力** | 64 KB 分块异步流式上传/下载，**10 文件多选批量传输中心**（速率 / ETA / 取消 / 字节偏移断点续传）；FNV-1a 冲突红绿 Diff 与原子保存；路径面包屑、主机目录收藏夹、查找替换及 PDF / DOCX / 图片系统原生预览；3 秒续工作首页、`Project Workspace` 项目工作区、`⌘` 跨 9 类对象全局搜索、`✎` 多行加密编辑器与 `⊹` 光标触控板。 |
| **鸿蒙 NEXT 原生生态** | **2×2 / 2×4 桌面服务卡片（`FormExtensionAbility`）**；**系统分享菜单接收（`ohos.want.action.sendData`）**直传文件或填入 AI Prompt；**通知栏实时传输进度（`LiveViewBridge`）**；**折叠屏三态 & 悬停触控模式**；**口令加密换机备份与一键脱敏诊断**；内置本地 Shell **`man ohmykitty`** 完整手册体系。 |

---

## 系统架构

```mermaid
flowchart TB
    UI["ArkTS Obsidian Glass UI (HarmonyOS NEXT)\nHomeDashboard · T1 Drawer · AI Workbench · SFTP · Form Card · Share Receiver"]
    NAPI["crates/ohmykitty-ohos (NAPI-RS + XComponent + EGL/GLES3 + Local Shell man)"]
    ENG["crates/ohmykitty-engine (#![forbid(unsafe_code)])\nSessionEngine · Unified Controller"]
    VT["crates/ohmykitty-vt (#![forbid(unsafe_code)])\nVT Parser · Scrollback Search · OSC 7/52/99/7770 · OMK-IR Compiler · Command Blocks"]
    NET["crates/ohmykitty-net (#![forbid(unsafe_code)])\nrussh 0.66 PQ-SSH · Multi-Hop ProxyJump · -L/-R/-D SOCKS5 · Mosh OCB3 · 64KB SFTP · tmux/AI"]
    RND["crates/ohmykitty-render\nOpenGL ES 3.0 Instanced Glyph Renderer · Nerd Font · Swash/Rustybuzz"]

    UI <-->|"NAPI Sync/Async + Host Event Bus"| NAPI
    NAPI --> ENG
    ENG --> VT
    ENG --> NET
    ENG --> RND
```

---

## 内置本地 Shell `man` 手册

无需连接远端服务器，在本地终端输入 `man ohmykitty` 即可随时查阅内置彩色手册（支持 TAB 自动补全）：

```sh
man ohmykitty   # 完整功能总览（与首启 5 分区交互指南同步）
man ssh         # 后量子 SSHv2 / 2FA / 多跳 ProxyJump / -L -R -D 隧道
man mosh        # Mosh UDP OCB3 漫游 / 自适应预测回显 / 3s 防火墙降级
man ai          # Claude / Codex / Gemini(agy) / Git Diff / OSC 99 Hook
man sftp        # 64 KB 分块传输中心 / 断点续传 / 冲突 Diff 原子保存
man tmux        # 桌面尺寸保护 / 只读旁观 / 安全脱离
man omk         # OMK-IR 编译型工作区编排语法与 OSC 7770 远端控制
man keys        # 触控手势 / 单手悬浮栏 / 折叠悬停触控 / 蓝牙键盘快捷键
man harmony     # 桌面服务卡片 / 系统分享菜单 / 通知进度 / 换机加密备份
```

---

## 从源码构建

### 环境要求
- **Rust** `1.85+`（Edition 2024），已添加目标 `aarch64-unknown-linux-ohos`
- **DevEco Studio**（HarmonyOS NEXT SDK / OpenHarmony NDK）
- 鸿蒙真机（`arm64-v8a`）与 `hdc` 工具链

### 1. 运行核心 Rust 单元测试（32 / 32）

```powershell
cargo test -p ohmykitty-vt -p ohmykitty-net -p ohmykitty-render -p ohmykitty-engine
```

### 2. 交叉编译 HarmonyOS `arm64-v8a` Release 动态库

```powershell
# 自动编译 libohmykitty_ohos.so 并同步 index.d.ts 到 harmony/entry
.\scripts\build-ohos.ps1
```

### 3. 构建并安装到鸿蒙真机

1. 使用 **DevEco Studio** 打开 `harmony/` 目录；
2. 在 `File → Project Structure → Signing Configs` 配置你的自动调试签名或正式发布签名；
3. 点击 **▶ Run** 或运行 `hvigorw.bat assembleHap --no-daemon` 构建并部署。

---

## 隐私与安全声明

OhmyKitty 是**纯本地客户端开源软件**，不收集任何个人身份信息、不集成任何第三方统计或广告 SDK、不运营任何开发者后端服务器。所有密码与 SSH 私钥均通过鸿蒙 **HUKS 硬件密钥库（AES-256-GCM）** 本地加密，换机备份强制剥离凭据。详见 [隐私政策（PRIVACY.md）](PRIVACY.md)。

---

## 工程文档导航

- [工程演进与变更日志（CHANGELOG.md）](docs/CHANGELOG.md) — 每次迭代的技术选型、核心改进与验证指标
- [性能基准与 T01–T38 回归报告（PERF_AND_REGRESSION_REPORT.md）](docs/PERF_AND_REGRESSION_REPORT.md) — 构建产物实测与发布回归清单
- [Track A 底层安全与传输蓝图（ROADMAP_V4.md）](docs/ROADMAP_V4.md) — `Sprint 5A → 5C` 协议栈加固与隧道网演进
- [Track B 产品体验与鸿蒙生态蓝图（ROADMAP_UX_V4.md）](docs/ROADMAP_UX_V4.md) — `UX-1 → UX-5` 工作流与生态演进
- [华为应用市场上架实操指南（APPGALLERY_PUBLISH_GUIDE.md）](docs/APPGALLERY_PUBLISH_GUIDE.md) — 包名、发布证书、备案、隐私与过审避坑清单
- [技术架构与选型文档（ARCHITECTURE.md）](docs/ARCHITECTURE.md) — Crate 分层、渲染管线与线程模型
- [鸿蒙开发环境配置指南（HARMONY_SETUP.md）](docs/HARMONY_SETUP.md) — NDK 与真机调试环境搭建

---

## 开源许可

本项目采用 **MIT OR Apache-2.0** 双重许可协议（纯清洁开源协议栈，零 GPL 传染）。

# OhmyKitty 上架华为应用市场（HarmonyOS NEXT · AppGallery Connect）实操指南

> **适用范围**：HarmonyOS NEXT / HarmonyOS 5.0–7.0 纯血鸿蒙原生应用上架（个人开发者 & 企业开发者）

---

## 一、上架前的 6 项硬性准入要求

| 序号 | 必备项 | OhmyKitty 当前状态与必须动作 |
|---|---|---|
| **1** | **华为开发者联盟实名认证** | 登录 [华为开发者联盟](https://developer.huawei.com/) 完成个人（身份证 + 人脸）或企业实名认证。个人开发者可正常上架效率/开发工具类应用。 |
| **2** | **正式唯一包名（`bundleName`）** | ⚠️ **当前 `harmony/AppScope/app.json5` 仍为模板默认值 `com.example.myapplication`**，上架前**必须修改**为唯一反向域名（如 `com.humilities.ohmykitty` 或自有域名），并在 AGC 控制台创建同包名应用。 |
| **3** | **正式发布证书 & `.app` 发布包** | 调试用的 `.hap` 不能上架。需在 DevEco Studio 生成 `.p12` + `.csr`，前往 AGC 申请 **发布证书（`.cer`）** 与 **发布 Profile（`.p7b`）**，配置到 `build-profile.json5` 的 Release `signingConfigs`，然后构建 **`.app` App Pack**（`Build -> Build Hap(s)/APP(s) -> Build APP(s)`）。 |
| **4** | **工信部 APP 备案（中国大陆）** | 联网应用面向中国大陆分发须完成工信部 APP 备案（通过云服务商如华为云/阿里云提交，平台勾选 **HarmonyOS** 并填入正式 `bundleName`）。<br>💡 **SSH 客户端特殊说明**：OhmyKitty 不依赖开发者自建后端服务器，所有连接均为用户主动直连自有服务器；提交前可结合 AGC 后台「非境内自建服务器/客户端工具类」指引核对是否需完成主体 APP 备案或单机/客户端说明。 |
| **5** | **软件著作权（软著）或电子版权 + 承诺函** | 个人开发者通常需准备《计算机软件著作权登记证书》（或华为认可的 APP 电子版权认证）以及签字按手印的《个人开发者承诺函》，且**软件全称、开发者姓名**须与 AGC 填写完全一致。 |
| **6** | **隐私政策 & 首启同意机制** | 需准备可公网访问的隐私政策页面（可托管在 GitHub Pages 或 AGC 隐私托管服务）；同时需确认在首次启动弹窗中用户**点击「同意」隐私政策前不发起任何联网或敏感权限调用**，并逐条说明 3 项权限用途：<br>• `ohos.permission.INTERNET`：连接用户指定的 SSH/Mosh 服务器；<br>• `ohos.permission.KEEP_BACKGROUND_RUNNING`：熄屏/切后台保持 SSH/SFTP 传输不断连；<br>• `ohos.permission.ACCESS_BIOMETRIC`：可选指纹/面容解锁本地 HUKS 加密凭据。 |

---

## 二、SSH / 终端工具类应用过审避坑清单

1. **应用简介与截图定位要清晰**：
   - 突出 **「远程开发运维终端、SSH/Mosh 客户端、tmux 协同、SFTP 文件管理、移动端 AI 编程助手」**；
   - **切勿**在应用描述或截图中把 `-D SOCKS5` 宣传为「翻墙 / 代理 / VPN / 科学上网」，统一表述为 **「内网开发调试隧道与本地端口映射（SSH Port Forwarding）」**，避免触发网络代理类专项资质驳回。
2. **审核演示环境（极为重要）**：
   - 审核员测试时不会自带 Linux 服务器。在 AGC 提交审核的「测试备注」中写明：
     1. 无需登录即可在本地沙盒终端体验 `man ohmykitty`、`fastfetch`、主题切换、分屏、多行编辑器等离线能力；
     2. 如需测试远程 SSH / SFTP，可附带一台**限时只读/受限测试账号**（或在审核备注说明测试指引与录屏演示链接），大幅提高一次过审率。
3. **多形态截图 & 图标规范**：
   - 准备 `512×512 PNG` 无圆角透明底/满铺应用图标（替换默认模板图标）；
   - 上传真实真机截图（建议同时准备竖屏、横屏，以及若声明 `tablet` 支持则附带平板截图，展示首页、GPU 终端、AI 工作台、SFTP 编辑器、Git Diff）。
4. **移除 `READ_PASTEBOARD` 潜在警告或说明**：
   - 当前已使用鸿蒙官方安全控件 `PasteButton`（零隐私弹窗读取剪贴板），仅在少数旧路径有 `pasteboard` 读取调用，正式上架前建议统一走 `PasteButton` 以满足最高隐私合规标准。

---

## 三、推荐分步操作路线（从今天到上架成功）

1. **第 1 步（代码侧准备 · 1 天）**：
   - 修改 `harmony/AppScope/app.json5` 中的 `bundleName`（如 `com.humilities.ohmykitty`）与 `vendor`；
   - 设计并替换 `AppScope/resources/base/media/app_icon.png` 与 `entry` 图标；
   - 新增首启「隐私政策与用户协议同意弹窗」并部署 `PRIVACY.md` 至 GitHub Pages；
   - 清理非 `PasteButton` 的直接读剪贴板调用。
2. **第 2 步（资质与 AGC 后台 · 3–15 个工作日）**：
   - 完成华为开发者实名认证；
   - 申请软著 / APP 电子版权证书（加急电子版权一般 3–7 天，国家版权局软著约 30–60 天）；
   - 按 AGC 要求办理鸿蒙平台 APP 备案（如有需要）。
3. **第 3 步（正式签名打包与提审 · 1–2 天）**：
   - AGC 创建应用 → 申请发布证书 `.cer` + 发布 Profile `.p7b`；
   - DevEco Studio 打包 Release `.app` → 上传至 AGC「版本信息」→ 填写权限说明、隐私链接、测试说明 → 提交审核（常规审核约 24 小时）。

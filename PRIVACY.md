# OhmyKitty 隐私政策（Privacy Policy）

**生效日期**：2026 年 12 月 16 日  
**更新日期**：2026 年 12 月 16 日  
**应用名称**：OhmyKitty  
**包名（Bundle Name）**：`com.humilities.ohmykitty`  
**开源仓库与联系途径**：https://github.com/humilities/OhmyKitty

---

## 一、核心隐私承诺（零云端采集）

OhmyKitty 是一款运行在 HarmonyOS NEXT 设备上的**纯本地客户端远程开发与 SSH / Mosh 终端工具**。开发者**不运营任何后端服务器，不收集、不存储、不上传、不共享、不出售**您的任何个人身份信息、服务器地址、登录密码、SSH 私钥、终端输出内容或 SFTP 传输文件。

您的全部配置与凭据仅存储在您自己的设备本地沙盒中，网络连接仅在您主动发起时**直接连接至您指定的目标服务器**。

---

## 二、本地数据存储与安全保护机制

为向您提供正常的远程终端与开发工作台功能，OhmyKitty 会在您设备的本地应用沙盒中保存以下数据：

1. **主机配置与加密凭据**：服务器地址、端口、用户名、跳板机关系等基础配置保存在本地 ArkData Preferences；**密码与 SSH 私钥均通过鸿蒙系统 HUKS（HarmonyOS Universal KeyStore）硬件级安全密钥库（AES-256-GCM）加密存储**，支持绑定系统指纹/面容生物识别门禁。
2. **工作区与输入草稿**：您的多标签工作区布局、项目工作区、命令片段、Prompt 模板与未发送的多行草稿默认仅保存在本地设备；输入草稿提供「HUKS 加密持久化 / 仅内存保存 / 关闭保存」三档隐私策略供随时切换。
3. **主机指纹（`known_hosts`）**：首次连接服务器时由您确认并保存 SHA-256 主机公钥指纹，以防止中间人攻击（MITM），您可随时在应用内「设置 → 已信任主机指纹」查看或单条删除。
4. **便携配置备份与诊断报告**：当您主动使用「换机备份」功能时，应用**强制剥离全部密码与 SSH 私钥**，绝不导出任何明文凭据；使用「脱敏诊断」或「终端快照脱敏」时，应用自动遮罩 IPv4 地址、Bearer Token、API Key 与主机指纹。

---

## 三、系统权限申请与最小化使用说明

OhmyKitty 严格遵循最小必要原则，仅申请以下 3 项 HarmonyOS 系统权限，且在您首次启动同意本隐私政策前不会调用任何敏感权限或发起网络连接：

| 系统权限 | 用途说明 | 是否必须 |
|---|---|---|
| `ohos.permission.INTERNET` | 仅用于在您主动点击连接主机时，建立直连您指定服务器的 SSHv2 / Mosh / SFTP 加密会话。 | 远程连接必需（本地沙盒终端可离线使用） |
| `ohos.permission.KEEP_BACKGROUND_RUNNING` | 仅用于在您存在活跃远程会话或大文件 SFTP 传输期间，在锁屏或切后台时维持长连接与传输不中断。 | 按需启用 |
| `ohos.permission.ACCESS_BIOMETRIC` | 仅用于在您主动开启「生物识别锁」后，通过系统面容/指纹校验解锁本地 HUKS 加密凭据；生物特征数据由鸿蒙系统 TEE 处理，本应用永不获取或存储任何生物特征信息。 | 可选（默认关闭） |

此外，应用使用鸿蒙官方安全控件 **`PasteButton`** 进行剪贴板粘贴、系统 `DocumentViewPicker` 进行文件选择，以及系统通知服务（仅在您授权开启 AI 任务提醒或文件传输进度通知时生效）。

---

## 四、第三方 SDK 与数据共享说明

- **第三方统计/广告/追踪 SDK**：**无（0 个）**。OhmyKitty 不集成任何第三方数据分析、埋点统计、广告推送或社交分享追踪 SDK。
- **数据共享与转让**：我们不会向任何第三方共享、转让或公开披露您的任何数据。

---

## 五、您的权利与数据彻底清除

您对存储在设备本地的全部数据拥有完全控制权：
- **查看与修改**：可随时在应用内编辑或删除任意主机配置、项目工作区、已信任指纹与未发送草稿；
- **关闭或撤回权限**：可随时在鸿蒙系统「设置 → 应用与元服务 → OhmyKitty → 权限」撤回通知或生物识别等权限；
- **彻底清空数据**：卸载 OhmyKitty 或在系统应用管理中点击「清除数据」，即可不可逆地彻底销毁全部本地配置与 HUKS 加密密钥。

---

## 六、未成年人保护

本应用为面向软件开发者与系统运维人员的专业远程开发工具。若您为未满 18 周岁的未成年人，请在监护人同意并指导下阅读本隐私政策及使用本应用。

---

## 七、联系我们

如您对本隐私政策或数据安全有任何疑问、建议或反馈，请通过项目官方 GitHub 仓库提交 Issue：  
https://github.com/humilities/OhmyKitty/issues

---

### English Summary

OhmyKitty (`com.humilities.ohmykitty`) is a local-only, open-source GPU remote development workbench (SSHv2 / Mosh / SFTP / tmux / AI CLI) for HarmonyOS NEXT. **We operate no developer backend servers and collect, transmit, or share zero personal data, zero telemetry, and zero third-party ad/analytics SDKs.** All credentials are encrypted locally via HarmonyOS HUKS hardware keystore (AES-256-GCM), network connections go strictly to user-specified remote hosts, and uninstalling the app permanently removes all local data.

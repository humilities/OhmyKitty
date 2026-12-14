# 鸿蒙 7 真机联调接入指南

Rust 核心引擎（`ohmykitty-ohos`）已内置 `XComponent` + `EGL/OpenGL ES 3.0` + `russh` SSHv2 + 中英文字体回退。按以下 4 步即可在你的鸿蒙 7 真机点亮：

## 1. 在 DevEco Studio 创建 ArkTS 壳子工程
1. 打开 DevEco Studio，点击 **「新建项目」** → 选择 **Empty Ability**。
2. 填写项目配置：
   * **Project name**：`OhmyKitty`
   * **Save location**：`D:\c\Ohmyterminal\harmony`
   * **Bundle name**：按你的签名设置（例如 `com.humilities.ohmykitty`）
3. 点击 **Finish** 等待同步完成。

## 2. 一键编译并自动同步 Rust `.so`
在 `d:\c\Ohmyterminal` 下运行：
```powershell
.\scripts\build-ohos.ps1
```
脚本会自动：
* 将 `ohmykitty-ohos` 编译为 `arm64-v8a` 的 `libohmykitty_ohos.so`；
* 自动复制到 `harmony/entry/libs/arm64-v8a/libohmykitty_ohos.so`；
* 自动生成并复制类型声明到 `harmony/entry/src/main/cpp/types/libohmykitty_ohos/`。

## 3. 配置权限与依赖
1. 在 `harmony/entry/oh-package.json5` 的 `dependencies` 中添加：
   ```json5
   "dependencies": {
     "libohmykitty_ohos.so": "file:./src/main/cpp/types/libohmykitty_ohos"
   }
   ```
2. 在 `harmony/entry/src/main/module.json5` 中添加网络权限（用于 SSH 连接）：
   ```json5
   "requestPermissions": [
     { "name": "ohos.permission.INTERNET" }
   ]
   ```

## 4. 替换首页代码并跑上真机
将 [Index.ets](harmony-starter/Index.ets) 的内容复制到 `harmony/entry/src/main/ets/pages/Index.ets`，连接鸿蒙 7 真机，点击 DevEco Studio 右上角 **▶ Run** 即可看到 OpenGL ES 3.0 渲染的 Catppuccin 终端界面，并可直接点击右上角 **SSH** 按钮连接远程 Linux 服务器！

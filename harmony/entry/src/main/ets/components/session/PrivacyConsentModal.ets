/**
 * AppGallery-Compliant First-Launch Privacy Policy & Permission Consent Modal.
 * Shown strictly BEFORE any network call, auto-reconnect, or sensitive permission request.
 * Users can inspect the full privacy policy inline or open the public GitHub Pages link,
 * and either decline (exiting cleanly via terminateSelf) or consent to continue.
 */
@Component
export struct PrivacyConsentModal {
  @Prop isLandscape: boolean = false;
  @Prop readOnlyMode: boolean = false;

  onOpenPolicyUrl: (url: string) => void = () => {};
  onAccept: () => void = () => {};
  onDeclineAndExit: () => void = () => {};
  onClose: () => void = () => {};

  @State showFullText: boolean = false;

  private readonly policyUrl: string = 'https://humilities.github.io/OhmyKitty/privacy.html';

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.readOnlyMode ? '隐私政策与系统权限说明' : '欢迎使用 OhmyKitty · 隐私保护指引')
            .fontColor('#EEF2FF')
            .fontSize(14.5)
            .fontWeight(FontWeight.Bold)
          Text('纯本地开源客户端 · 零云端数据采集 · 零第三方追踪 SDK')
            .fontColor('#A6E3A1')
            .fontSize(10.5)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.readOnlyMode) {
          Button('返回', { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 10, right: 10 })
            .fontSize(11)
            .fontColor('#BAC2DE')
            .backgroundColor('#1A1D2D')
            .border({ width: 1, color: '#2D324A', radius: 7 })
            .onClick(() => this.onClose())
        }
      }
      .width('100%')

      Scroll() {
        Column({ space: 8 }) {
          Column({ space: 5 }) {
            Text('核心承诺：我们不收集任何个人信息')
              .fontColor('#CBA6F7')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .width('100%')
            Text('OhmyKitty 不运营任何开发者后端服务器，不上传、不共享、不统计您的主机地址、密码、SSH 私钥、终端内容或 SFTP 文件。所有凭据均通过鸿蒙 HUKS 硬件安全芯片（AES-256-GCM）仅加密保存于您本机沙盒。')
              .fontColor('#C6CEE8')
              .fontSize(10.5)
              .lineHeight(16.5)
              .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor('#161826')
          .border({ width: 1, color: '#262A3E', radius: 10 })

          Column({ space: 5 }) {
            Text('系统权限最小化使用说明')
              .fontColor('#94E2D5')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .width('100%')
            Text('• 网络权限 (INTERNET)：仅在您主动点击连接时，直连您指定的 SSH / Mosh / SFTP 服务器。')
              .fontColor('#B8C0D9')
              .fontSize(10.5)
              .lineHeight(16)
              .width('100%')
            Text('• 后台运行 (KEEP_BACKGROUND_RUNNING)：仅在存在活跃远程会话或大文件传输时，熄屏/切后台保持连接不中断。')
              .fontColor('#B8C0D9')
              .fontSize(10.5)
              .lineHeight(16)
              .width('100%')
            Text('• 生物识别 (ACCESS_BIOMETRIC)：可选功能，仅用于本地指纹/面容解锁 HUKS 凭据，应用永不获取任何生物特征数据。')
              .fontColor('#B8C0D9')
              .fontSize(10.5)
              .lineHeight(16)
              .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor('#161826')
          .border({ width: 1, color: '#262A3E', radius: 10 })

          if (this.showFullText) {
            Column({ space: 4 }) {
              Text('完整隐私政策摘要（生效日期：2026-12-16）')
                .fontColor('#F9E2AF')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .width('100%')
              Text('1. 包名：com.humilities.ohmykitty，遵循 MIT / Apache-2.0 开源协议。\n2. 第三方 SDK：0 个（无统计、无广告、无埋点）。\n3. 剪贴板与文件：使用鸿蒙官方 PasteButton 安全控件与系统文件选择器。\n4. 备份安全：换机导出强制剥离一切密码与私钥，支持口令加密与一键脱敏诊断。\n5. 撤回与删除：您可随时在应用内删改数据，或在系统设置撤回权限、卸载应用彻底清除所有本地数据与 HUKS 密钥。')
                .fontColor('#B2B9D4')
                .fontSize(10.5)
                .lineHeight(16.5)
                .width('100%')
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#121420')
            .border({ width: 1, color: '#2A2F46', radius: 10 })
          }

          Row({ space: 8 }) {
            Button(this.showFullText ? '收起条款全文' : '展开完整条款', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .fontSize(10.5)
              .fontColor('#9CC2FF')
              .backgroundColor('#171D30')
              .border({ width: 1, color: '#2B3859', radius: 8 })
              .onClick(() => {
                this.showFullText = !this.showFullText;
              })

            Button('网页查看隐私政策', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .fontSize(10.5)
              .fontColor('#94E2D5')
              .backgroundColor('#152429')
              .border({ width: 1, color: '#2A4A52', radius: 8 })
              .onClick(() => this.onOpenPolicyUrl(this.policyUrl))
          }
          .width('100%')
        }
        .width('100%')
        .padding({ bottom: 4 })
      }
      .align(Alignment.TopStart)
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Off)
      .width('100%')
      .constraintSize({ maxHeight: this.isLandscape ? 150 : 285 })

      if (!this.readOnlyMode) {
        Row({ space: 8 }) {
          Button('不同意并退出', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(35)
            .fontSize(11.5)
            .fontColor('#F38BA8')
            .backgroundColor('#231822')
            .border({ width: 1, color: '#452A38', radius: 9 })
            .onClick(() => this.onDeclineAndExit())

          Button('同意并继续', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1.5)
            .height(35)
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor('#11111B')
            .backgroundColor('#A6E3A1')
            .borderRadius(9)
            .onClick(() => this.onAccept())
        }
        .width('100%')
      }
    }
    .width(this.isLandscape ? '80%' : '92%')
    .constraintSize({ maxWidth: 540 })
    .margin({ top: this.isLandscape ? 12 : 52 })
    .padding(14)
    .backgroundColor('#F9121420')
    .border({ width: 1, color: '#383E5C', radius: 18 })
    .shadow({ radius: 36, color: '#DD000000', offsetX: 0, offsetY: 12 })
  }
}

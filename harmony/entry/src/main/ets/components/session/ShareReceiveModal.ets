export interface IncomingSharePayload {
  uris: string[];
  text: string;
  receivedAt: number;
}

/**
 * UX-5: HarmonyOS System Share Menu Receiver Modal.
 * Routes incoming text, screenshots, logs, or documents straight into
 * SFTP Upload, AI Prompt, Multi-line Command Editor, or Saved Snippets.
 */
@Component
export struct ShareReceiveModal {
  @Prop payload: IncomingSharePayload = { uris: [], text: '', receivedAt: 0 };
  @Prop isRemoteConnected: boolean = false;
  @Prop activeCwd: string = '';

  onUploadUris: (uris: string[]) => void = () => {};
  onSendToAiPrompt: (text: string) => void = () => {};
  onSendToEditor: (text: string) => void = () => {};
  onSaveAsSnippet: (text: string) => void = () => {};
  onClose: () => void = () => {};

  private displayUriName(uri: string): string {
    const parts = uri.split('/');
    const last = parts[parts.length - 1] ?? uri;
    try {
      return decodeURIComponent(last);
    } catch (_) {
      return last;
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('📥 收到系统分享内容')
          .fontColor('#F2F4FF')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)
        Button('取消', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 10, right: 10 })
          .fontSize(11)
          .fontColor('#CDD6F4')
          .backgroundColor('#1E2030')
          .border({ width: 1, color: '#2F3248', radius: 7 })
          .onClick(() => this.onClose())
      }
      .width('100%')

      if (this.payload.uris.length > 0) {
        Column({ space: 4 }) {
          Text(`共收到 ${this.payload.uris.length} 个文件 / 图片`)
            .fontColor('#94E2D5')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .width('100%')
          ForEach(this.payload.uris.slice(0, 5), (u: string, idx: number) => {
            Text(`📄 ${this.displayUriName(u)}`)
              .fontColor('#CDD6F4')
              .fontSize(11)
              .fontFamily('monospace')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }, (u: string, idx: number) => `sh_${idx}_${u}`)
        }
        .width('100%')
        .padding(8)
        .backgroundColor('#181926')
        .border({ width: 1, color: '#2A2C3E', radius: 9 })

        Button(
          this.isRemoteConnected
            ? `上传到远端目录 (${this.activeCwd || '.ohmykitty_uploads'})`
            : '请先连接远程主机后再上传文件',
          { type: ButtonType.Normal, stateEffect: false }
        )
          .width('100%')
          .height(36)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor(this.isRemoteConnected ? '#94E2D5' : '#45475A')
          .borderRadius(9)
          .enabled(this.isRemoteConnected)
          .onClick(() => this.onUploadUris(this.payload.uris))
      }

      if (this.payload.text.length > 0) {
        Text(this.payload.text.length > 260 ? `${this.payload.text.substring(0, 260)}...` : this.payload.text)
          .fontColor('#CDD6F4')
          .fontSize(11)
          .fontFamily('monospace')
          .width('100%')
          .padding(8)
          .backgroundColor('#11121C')
          .border({ width: 1, color: '#2A2C3E', radius: 9 })

        Row({ space: 6 }) {
          Button('填入 AI Prompt', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(34)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#CBA6F7')
            .borderRadius(8)
            .onClick(() => this.onSendToAiPrompt(this.payload.text))

          Button('填入终端编辑', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(34)
            .fontSize(11)
            .fontColor('#11111B')
            .backgroundColor('#89B4FA')
            .borderRadius(8)
            .onClick(() => this.onSendToEditor(this.payload.text))
        }
        .width('100%')

        Button('存为快捷命令片段', { type: ButtonType.Normal, stateEffect: false })
          .width('100%')
          .height(30)
          .fontSize(11)
          .fontColor('#A6E3A1')
          .backgroundColor('#16261C')
          .border({ width: 1, color: '#2E5238', radius: 8 })
          .onClick(() => this.onSaveAsSnippet(this.payload.text))
      }
    }
    .width('90%')
    .constraintSize({ maxWidth: 460 })
    .padding(14)
    .backgroundColor('#141522')
    .border({ width: 1, color: '#383B54', radius: 16 })
    .shadow({ radius: 24, color: '#90000000', offsetY: 8 })
  }
}

import { ConfigBackup, RestoreSummary } from '../../services/ConfigBackup';
import { HostStore } from '../../model/HostStore';
import { ProjectStore } from '../../model/ProjectStore';
import { PromptTemplateStore } from '../../model/PromptTemplateStore';

/**
 * UX-5: Portable Backup / Restore & One-Tap Sanitized Diagnostics Modal.
 */
@Component
export struct BackupRestoreModal {
  hostStore?: HostStore;
  projectStore?: ProjectStore;
  promptStore?: PromptTemplateStore;
  @Prop perfJson: string = '{}';
  @Prop cryptoJson: string = '{}';
  @Prop formFactorLabel: string = '';
  @Prop tabCount: number = 1;
  @Prop isLandscape: boolean = false;

  onCopyText: (text: string, toastMsg: string) => void = () => {};
  onRestored: () => void = () => {};
  onClose: () => void = () => {};

  @State mode: 'export' | 'import' | 'diag' = 'export';
  @State passphrase: string = '';
  @State payloadText: string = '';
  @State statusMsg: string = '';
  @State statusErr: boolean = false;

  aboutToAppear(): void {
    this.generateExport();
  }

  private generateExport(): void {
    if (!this.hostStore || !this.projectStore || !this.promptStore) {
      return;
    }
    this.payloadText = ConfigBackup.exportJson(
      this.hostStore,
      this.projectStore,
      this.promptStore,
      this.passphrase
    );
    this.statusErr = false;
    this.statusMsg = this.passphrase.trim().length > 0
      ? '已生成口令加密备份（所有密码/私钥已剥离，仅含配置与结构）'
      : '已生成明文脱敏备份（已自动剥离密码与私钥，可安全换机导入）';
  }

  private runImport(): void {
    if (!this.hostStore || !this.projectStore || !this.promptStore) {
      return;
    }
    const res: RestoreSummary = ConfigBackup.importJson(
      this.payloadText,
      this.passphrase,
      this.hostStore,
      this.projectStore,
      this.promptStore
    );
    if (res.ok) {
      this.statusErr = false;
      this.statusMsg = `导入完成：${res.hostsImported} 台主机 · ${res.projectsImported} 个项目 · ${res.snippetsImported} 条片段 · ${res.templatesImported} 个模板`;
      this.onRestored();
    } else {
      this.statusErr = true;
      this.statusMsg = res.error;
    }
  }

  private generateDiagnostics(): void {
    const hCount = this.hostStore ? this.hostStore.list().length : 0;
    const pCount = this.projectStore ? this.projectStore.listProjects().length : 0;
    this.payloadText = ConfigBackup.buildSanitizedDiagnostics(
      this.perfJson,
      this.cryptoJson,
      hCount,
      pCount,
      this.tabCount,
      this.formFactorLabel || 'HarmonyOS NEXT'
    );
    this.statusErr = false;
    this.statusMsg = '已生成自动脱敏的诊断报告（IP 与指纹已隐去）';
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('换机迁移 · 配置备份与脱敏诊断')
          .fontColor('#EEF2FF')
          .fontSize(13.5)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)
        Button('返回', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 10, right: 10 })
          .fontSize(11)
          .fontColor('#BAC2DE')
          .backgroundColor('#1A1D2D')
          .border({ width: 1, color: '#2D324A', radius: 7 })
          .onClick(() => this.onClose())
      }
      .width('100%')

      Row({ space: 4 }) {
        Button('导出备份', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(28)
          .fontSize(11)
          .fontWeight(this.mode === 'export' ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.mode === 'export' ? '#11111B' : '#9AA2BE')
          .backgroundColor(this.mode === 'export' ? '#89B4FA' : Color.Transparent)
          .borderRadius(7)
          .onClick(() => {
            this.mode = 'export';
            this.generateExport();
          })

        Button('导入恢复', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(28)
          .fontSize(11)
          .fontWeight(this.mode === 'import' ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.mode === 'import' ? '#11111B' : '#9AA2BE')
          .backgroundColor(this.mode === 'import' ? '#A6E3A1' : Color.Transparent)
          .borderRadius(7)
          .onClick(() => {
            this.mode = 'import';
            this.payloadText = '';
            this.statusMsg = '请将备份 JSON 粘贴到下方文本框后点击「执行导入」';
            this.statusErr = false;
          })

        Button('脱敏诊断', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(28)
          .fontSize(11)
          .fontWeight(this.mode === 'diag' ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.mode === 'diag' ? '#11111B' : '#9AA2BE')
          .backgroundColor(this.mode === 'diag' ? '#CBA6F7' : Color.Transparent)
          .borderRadius(7)
          .onClick(() => {
            this.mode = 'diag';
            this.generateDiagnostics();
          })
      }
      .width('100%')
      .padding(3)
      .backgroundColor('#0F111B')
      .border({ width: 1, color: '#24283D', radius: 9 })

      if (this.mode !== 'diag') {
        Row({ space: 6 }) {
          TextInput({
            placeholder: this.mode === 'export' ? '可选：设置备份加密口令（留空则仅脱敏导出）' : '若为加密备份，请输入解密口令',
            text: this.passphrase
          })
            .type(InputType.Password)
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontColor('#E2E8F8')
            .placeholderColor('#6C7086')
            .backgroundColor('#161724')
            .border({ width: 1, color: '#2A2C3E', radius: 8 })
            .onChange((v: string) => { this.passphrase = v; })

          if (this.mode === 'export') {
            Button('刷新导出', { type: ButtonType.Normal, stateEffect: false })
              .height(34)
              .padding({ left: 10, right: 10 })
              .fontSize(11)
              .fontColor('#11111B')
              .backgroundColor('#94E2D5')
              .borderRadius(8)
              .onClick(() => this.generateExport())
          }
        }
        .width('100%')
      }

      if (this.statusMsg.length > 0) {
        Text(this.statusMsg)
          .fontColor(this.statusErr ? '#F38BA8' : '#A6E3A1')
          .fontSize(11)
          .width('100%')
      }

      TextArea({ text: this.payloadText, placeholder: '备份 JSON 内容...' })
        .width('100%')
        .height(this.isLandscape ? 120 : 210)
        .fontSize(10)
        .fontFamily('monospace')
        .fontColor('#CDD6F4')
        .backgroundColor('#11121C')
        .border({ width: 1, color: '#2A2C3E', radius: 10 })
        .onChange((v: string) => { this.payloadText = v; })

      Row({ space: 8 }) {
        if (this.mode === 'import') {
          Button('执行导入（合并现有配置）', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#A6E3A1')
            .borderRadius(9)
            .onClick(() => this.runImport())
        } else {
          Button(this.mode === 'diag' ? '一键复制脱敏诊断报告' : '一键复制备份 JSON', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#89B4FA')
            .borderRadius(9)
            .onClick(() => {
              this.onCopyText(
                this.payloadText,
                this.mode === 'diag' ? '已复制脱敏诊断报告到剪贴板' : '已复制备份 JSON 到剪贴板'
              );
            })
        }
      }
      .width('100%')
    }
    .width(this.isLandscape ? '72%' : '92%')
    .constraintSize({ maxWidth: 560 })
    .padding(14)
    .backgroundColor('#141522')
    .border({ width: 1, color: '#2E3148', radius: 16 })
    .shadow({ radius: 24, color: '#90000000', offsetY: 8 })
  }
}

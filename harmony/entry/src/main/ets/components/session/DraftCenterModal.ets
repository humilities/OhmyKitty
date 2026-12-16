import { DraftKind, DraftMeta } from '../../services/DraftStore';
import { formatRelativeTime } from '../../model/WorkspaceState';

/**
 * UX-1: Unified Draft Center Modal (Obsidian Glass).
 * Lets users inspect, filter by host/type, preview, restore, copy, delete, or prune
 * all unsaved AI Prompts and SFTP file drafts safely across sessions.
 */
@Component
export struct DraftCenterModal {
  @Prop drafts: DraftMeta[] = [];
  @Prop isLandscape: boolean = false;

  onLoadPreview: (key: string) => Promise<string> = async () => '';
  onRestoreDraft: (meta: DraftMeta, content: string) => void = () => {};
  onCopyDraft: (meta: DraftMeta, content: string) => void = () => {};
  onDeleteDraft: (key: string) => void = () => {};
  onPruneStale: () => void = () => {};
  onClearAll: () => void = () => {};
  onClose: () => void = () => {};

  @State filterKind: 'all' | DraftKind = 'all';
  @State hostQuery: string = '';
  @State expandedKey: string = '';
  @State previewText: string = '';
  @State loadingKey: string = '';
  @State confirmClearAll: boolean = false;

  private filteredDrafts(): DraftMeta[] {
    const q = this.hostQuery.trim().toLowerCase();
    return this.drafts.filter((d: DraftMeta): boolean => {
      if (this.filterKind !== 'all' && d.kind !== this.filterKind) {
        return false;
      }
      if (q.length > 0) {
        return d.hostLabel.toLowerCase().includes(q) ||
          d.targetLabel.toLowerCase().includes(q) ||
          d.hostKey.toLowerCase().includes(q);
      }
      return true;
    });
  }

  private async togglePreview(meta: DraftMeta): Promise<void> {
    if (this.expandedKey === meta.key) {
      this.expandedKey = '';
      this.previewText = '';
      return;
    }
    this.expandedKey = meta.key;
    this.loadingKey = meta.key;
    this.previewText = '';
    try {
      const content = await this.onLoadPreview(meta.key);
      if (this.expandedKey === meta.key) {
        this.previewText = content;
      }
    } catch (_) {
      this.previewText = '';
    }
    this.loadingKey = '';
  }

  private async triggerAction(meta: DraftMeta, mode: 'restore' | 'copy'): Promise<void> {
    const content = (this.expandedKey === meta.key && this.previewText.length > 0)
      ? this.previewText
      : await this.onLoadPreview(meta.key);
    if (mode === 'restore') {
      this.onRestoreDraft(meta, content);
    } else {
      this.onCopyDraft(meta, content);
    }
  }

  build() {
    Column({ space: 10 }) {
      // Header
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('未保存草稿中心')
              .fontColor('#EDF1FF')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
            Text(`${this.drafts.length}`)
              .fontColor('#89B4FA')
              .fontSize(10)
              .fontFamily('monospace')
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .backgroundColor('#1A233A')
              .border({ width: 1, color: '#31446E', radius: 6 })
          }
          Text('HUKS 硬件加密保护 · 按主机与规范路径严格隔离')
            .fontColor('#7A829E')
            .fontSize(10)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(28)
          .height(28)
          .padding(0)
          .fontSize(12)
          .fontColor('#9EA7C4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 8 })
          .onClick(() => this.onClose())
      }
      .width('100%')

      // Filter row
      Row({ space: 6 }) {
        ForEach([
          ['all', '全部'],
          ['prompt', 'Prompt'],
          ['sftp', 'SFTP 文件']
        ], (pair: string[]) => {
          Button(pair[1], { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 10, right: 10 })
            .fontSize(10)
            .fontColor(this.filterKind === pair[0] ? '#11111B' : '#BAC2DE')
            .backgroundColor(this.filterKind === pair[0] ? '#89B4FA' : '#1B1F30')
            .border({ width: 1, color: this.filterKind === pair[0] ? '#89B4FA' : '#2C324A', radius: 7 })
            .onClick(() => {
              this.filterKind = pair[0] as ('all' | DraftKind);
            })
        }, (pair: string[]) => pair[0])

        TextInput({ placeholder: '按主机/路径筛选', text: this.hostQuery })
          .layoutWeight(1)
          .height(28)
          .padding({ left: 8, right: 8, top: 0, bottom: 0 })
          .fontSize(11)
          .fontColor('#EDF1FF')
          .placeholderColor('#636B87')
          .backgroundColor('#0B0D15')
          .border({ width: 1, color: '#282E45', radius: 7 })
          .onChange((v: string) => {
            this.hostQuery = v;
          })
      }
      .width('100%')

      // List
      if (this.filteredDrafts().length === 0) {
        Column({ space: 6 }) {
          Text(this.drafts.length === 0 ? '暂无未保存草稿' : '没有匹配筛选条件的草稿')
            .fontColor('#9EA7C4')
            .fontSize(12)
          Text('在命令/AI 编辑器或 SFTP 文件编辑器中未发送/未保存的内容会自动加密暂存至此。')
            .fontColor('#6C738F')
            .fontSize(10)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding({ top: 24, bottom: 24, left: 12, right: 12 })
        .backgroundColor('#141724')
        .border({ width: 1, color: '#23283B', radius: 10 })
      } else {
        Scroll() {
          Column({ space: 7 }) {
            ForEach(this.filteredDrafts(), (meta: DraftMeta) => {
              Column({ space: 6 }) {
                Row({ space: 6 }) {
                  Text(meta.kind === 'sftp' ? 'SFTP' : 'PROMPT')
                    .fontColor(meta.kind === 'sftp' ? '#94E2D5' : '#CBA6F7')
                    .fontSize(9)
                    .fontFamily('monospace')
                    .fontWeight(FontWeight.Bold)
                    .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                    .backgroundColor('#10121C')
                    .border({ width: 1, color: meta.kind === 'sftp' ? '#2A4A4D' : '#3E3059', radius: 5 })

                  Column({ space: 1 }) {
                    Text(meta.targetLabel)
                      .fontColor('#EDF1FF')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${meta.hostLabel} · ${meta.charCount} 字 · ${formatRelativeTime(meta.updatedAt)}`)
                      .fontColor('#7A829E')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  .onClick(() => this.togglePreview(meta))

                  Button(this.expandedKey === meta.key ? '收起' : '预览', { type: ButtonType.Normal, stateEffect: false })
                    .height(24)
                    .padding({ left: 7, right: 7 })
                    .fontSize(9)
                    .fontColor('#BAC2DE')
                    .backgroundColor('#23273A')
                    .borderRadius(6)
                    .onClick(() => this.togglePreview(meta))
                }
                .width('100%')

                if (this.expandedKey === meta.key) {
                  Text(
                    this.loadingKey === meta.key
                      ? '正在解密草稿...'
                      : (this.previewText.length > 0 ? this.previewText.slice(0, 600) : '（草稿内容为空或已过期）')
                  )
                    .fontColor('#CDD6F4')
                    .fontSize(10)
                    .fontFamily('monospace')
                    .width('100%')
                    .padding(8)
                    .backgroundColor('#0B0D15')
                    .border({ width: 1, color: '#24293D', radius: 7 })
                    .maxLines(8)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }

                Row({ space: 6 }) {
                  Button(meta.kind === 'sftp' ? '填入编辑器' : '恢复到输入框', { type: ButtonType.Normal, stateEffect: false })
                    .height(24)
                    .padding({ left: 8, right: 8 })
                    .fontSize(9)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#11111B')
                    .backgroundColor('#A6E3A1')
                    .borderRadius(6)
                    .onClick(() => this.triggerAction(meta, 'restore'))

                  Button('复制导出', { type: ButtonType.Normal, stateEffect: false })
                    .height(24)
                    .padding({ left: 8, right: 8 })
                    .fontSize(9)
                    .fontColor('#89B4FA')
                    .backgroundColor('#1A233A')
                    .border({ width: 1, color: '#2E4069', radius: 6 })
                    .onClick(() => this.triggerAction(meta, 'copy'))

                  Blank()

                  Button('删除', { type: ButtonType.Normal, stateEffect: false })
                    .height(24)
                    .padding({ left: 8, right: 8 })
                    .fontSize(9)
                    .fontColor('#F38BA8')
                    .backgroundColor('#2D1B24')
                    .border({ width: 1, color: '#522C3D', radius: 6 })
                    .onClick(() => {
                      if (this.expandedKey === meta.key) {
                        this.expandedKey = '';
                        this.previewText = '';
                      }
                      this.onDeleteDraft(meta.key);
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(9)
              .backgroundColor('#191C2B')
              .border({ width: 1, color: '#262B40', radius: 10 })
            }, (meta: DraftMeta) => `${meta.key}_${meta.updatedAt}`)
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.isLandscape ? 190 : 320 })
      }

      // Footer cleanup actions
      if (this.drafts.length > 0) {
        Row({ space: 8 }) {
          Button('清理 7 天前过期草稿', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(30)
            .fontSize(10)
            .fontColor('#CDD6F4')
            .backgroundColor('#1C2032')
            .border({ width: 1, color: '#2E344D', radius: 8 })
            .onClick(() => this.onPruneStale())

          Button(this.confirmClearAll ? '再次点击确认清空' : '清空全部', { type: ButtonType.Normal, stateEffect: false })
            .height(30)
            .padding({ left: 12, right: 12 })
            .fontSize(10)
            .fontColor(this.confirmClearAll ? '#11111B' : '#F38BA8')
            .backgroundColor(this.confirmClearAll ? '#F38BA8' : '#2D1B24')
            .border({ width: 1, color: '#522C3D', radius: 8 })
            .onClick(() => {
              if (!this.confirmClearAll) {
                this.confirmClearAll = true;
                return;
              }
              this.confirmClearAll = false;
              this.expandedKey = '';
              this.previewText = '';
              this.onClearAll();
            })
        }
        .width('100%')
      }
    }
    .width('92%')
    .constraintSize({ maxWidth: 520 })
    .margin({ top: this.isLandscape ? 14 : 52 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}

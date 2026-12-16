import { TimelineEvent, TimelineEventKind } from '../../model/ProjectStore';

/**
 * UX-3: Project Task Timeline Modal (Obsidian Glass).
 * Lightweight metadata-only activity log grouped chronologically (今天 / 昨天 / 更早)
 * so developers switching across projects immediately recall what happened last.
 */
@Component
export struct TaskTimelineModal {
  @Prop events: TimelineEvent[] = [];
  @Prop isLandscape: boolean = false;

  onClearTimeline: () => void = () => {};
  onClose: () => void = () => {};

  @State filterText: string = '';

  private filteredEvents(): TimelineEvent[] {
    const q = this.filterText.trim().toLowerCase();
    if (!q) {
      return this.events;
    }
    return this.events.filter((e: TimelineEvent) =>
      e.hostName.toLowerCase().includes(q) ||
      e.projectName.toLowerCase().includes(q) ||
      e.summary.toLowerCase().includes(q) ||
      e.detail.toLowerCase().includes(q)
    );
  }

  private kindLabel(kind: TimelineEventKind): string {
    switch (kind) {
      case 'connect': return '连接';
      case 'ai_launch': return 'AI 启动';
      case 'ai_alert': return 'AI 提醒';
      case 'prompt': return 'Prompt';
      case 'sftp_edit': return '文件';
      case 'git_review': return 'Git';
      case 'upload': return '传图/传文件';
      default: return '事件';
    }
  }

  private kindColor(kind: TimelineEventKind): string {
    switch (kind) {
      case 'connect': return '#89B4FA';
      case 'ai_launch': return '#CBA6F7';
      case 'ai_alert': return '#FAB387';
      case 'prompt': return '#CBA6F7';
      case 'sftp_edit': return '#94E2D5';
      case 'git_review': return '#A6E3A1';
      case 'upload': return '#F9E2AF';
      default: return '#BAC2DE';
    }
  }

  private formatClock(ts: number): string {
    const d = new Date(ts);
    const hh = `${d.getHours()}`.padStart(2, '0');
    const mm = `${d.getMinutes()}`.padStart(2, '0');
    const now = new Date();
    const sameDay = d.getFullYear() === now.getFullYear() &&
      d.getMonth() === now.getMonth() &&
      d.getDate() === now.getDate();
    if (sameDay) {
      return `今天 ${hh}:${mm}`;
    }
    return `${d.getMonth() + 1}/${d.getDate()} ${hh}:${mm}`;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 1 }) {
          Text(`项目任务时间线 (${this.events.length})`)
            .fontColor('#EDF1FF')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
          Text('仅记录轻量元数据（连接 / AI / Prompt / 文件 / Git），便于跨天回溯')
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

      TextInput({ placeholder: '按主机、项目或事件内容筛选...', text: this.filterText })
        .width('100%')
        .height(32)
        .padding({ left: 10, right: 10, top: 0, bottom: 0 })
        .fontSize(11)
        .fontColor('#EDF1FF')
        .placeholderColor('#636B87')
        .backgroundColor('#0B0D15')
        .border({ width: 1, color: '#282E45', radius: 8 })
        .onChange((v: string) => {
          this.filterText = v;
        })

      if (this.filteredEvents().length === 0) {
        Text('暂无匹配的活动记录。连接主机、发 AI Prompt、审查 Git Diff 或编辑文件后会自动沉淀。')
          .fontColor('#7A829E')
          .fontSize(11)
          .padding(20)
          .textAlign(TextAlign.Center)
          .width('100%')
          .backgroundColor('#141724')
          .border({ width: 1, color: '#23283B', radius: 10 })
      } else {
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.filteredEvents(), (ev: TimelineEvent) => {
              Row({ space: 8 }) {
                Text(this.kindLabel(ev.kind))
                  .fontColor(this.kindColor(ev.kind))
                  .fontSize(9)
                  .fontWeight(FontWeight.Medium)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor('#10121C')
                  .border({ width: 1, color: '#24293D', radius: 5 })

                Column({ space: 1 }) {
                  Text(ev.summary)
                    .fontColor('#EDF1FF')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(
                    `${ev.hostName}${ev.projectName ? ` · ${ev.projectName}` : ''}${ev.detail ? ` · ${ev.detail}` : ''}`
                  )
                    .fontColor('#7A829E')
                    .fontSize(9)
                    .fontFamily('monospace')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text(this.formatClock(ev.timestamp))
                  .fontColor('#6C738F')
                  .fontSize(9)
                  .fontFamily('monospace')
              }
              .width('100%')
              .padding({ left: 9, right: 9, top: 7, bottom: 7 })
              .backgroundColor('#181B2B')
              .border({ width: 1, color: '#252A3F', radius: 9 })
            }, (ev: TimelineEvent) => ev.id)
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.isLandscape ? 190 : 320 })

        Row() {
          Blank()
          Button('清空时间线', { type: ButtonType.Normal, stateEffect: false })
            .height(28)
            .padding({ left: 10, right: 10 })
            .fontSize(10)
            .fontColor('#F38BA8')
            .backgroundColor('#2D1B24')
            .border({ width: 1, color: '#522C3D', radius: 7 })
            .onClick(() => this.onClearTimeline())
        }
        .width('100%')
      }
    }
    .width('92%')
    .constraintSize({ maxWidth: 540 })
    .margin({ top: this.isLandscape ? 12 : 48 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}

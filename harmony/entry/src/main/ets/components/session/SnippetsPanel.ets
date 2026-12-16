import { CommandSnippet } from '../../model/HostStore';

interface SnippetParamField {
  key: string;
  defaultValue: string;
}

/**
 * Sprint 4D: Modular Command Snippets Panel with Parameterized Templates (`{{var}}` / `{{var=default}}`).
 * - Instant one-tap execution for static snippets
 * - Interactive parameter fill-in modal for parameterized templates (send with Enter or fill-only)
 */
@Component
export struct SnippetsPanel {
  @Prop snippets: CommandSnippet[] = [];

  onRunCommand: (command: string, appendEnter: boolean) => void = () => {};
  onAddSnippet: (label: string, command: string) => void = () => {};
  onRemoveSnippet: (id: string) => void = () => {};
  onStatusMessage: (msg: string) => void = () => {};

  @State newLabel: string = '';
  @State newCmd: string = '';

  // Parameterized template fill-in state
  @State activeTemplate: CommandSnippet | null = null;
  @State paramFields: SnippetParamField[] = [];
  @State paramValues: string[] = [];

  private extractParams(command: string): SnippetParamField[] {
    const out: SnippetParamField[] = [];
    const seen: string[] = [];
    const re = /\{\{\s*([a-zA-Z0-9_\u4e00-\u9fa5-]+)(?:=([^}]*))?\s*\}\}/g;
    let m: RegExpExecArray | null = re.exec(command);
    while (m !== null) {
      const key = (m[1] ?? '').trim();
      const defVal = (m[2] ?? '').trim();
      if (key.length > 0 && seen.indexOf(key) < 0) {
        seen.push(key);
        out.push({ key, defaultValue: defVal });
      }
      m = re.exec(command);
    }
    return out;
  }

  private hasParams(command: string): boolean {
    return /\{\{\s*[a-zA-Z0-9_\u4e00-\u9fa5-]+(?:=[^}]*)?\s*\}\}/.test(command);
  }

  private openTemplateFill(snip: CommandSnippet): void {
    const fields = this.extractParams(snip.command);
    if (fields.length === 0) {
      this.onRunCommand(snip.command, true);
      return;
    }
    this.activeTemplate = snip;
    this.paramFields = fields;
    this.paramValues = fields.map((f: SnippetParamField): string => f.defaultValue);
  }

  private renderResolvedCommand(): string {
    if (!this.activeTemplate) {
      return '';
    }
    let resolved = this.activeTemplate.command.replace(/[\r\n]+$/g, '');
    for (let i = 0; i < this.paramFields.length; i++) {
      const field = this.paramFields[i];
      const val = (this.paramValues[i] ?? '').trim() || field.defaultValue;
      const escapedKey = field.key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const pattern = new RegExp(`\\{\\{\\s*${escapedKey}(?:=[^}]*)?\\s*\\}\\}`, 'g');
      resolved = resolved.replace(pattern, val);
    }
    return resolved;
  }

  private executeTemplate(appendEnter: boolean): void {
    const cmd = this.renderResolvedCommand();
    if (!cmd.trim()) {
      this.onStatusMessage('请先填写参数');
      return;
    }
    this.activeTemplate = null;
    this.paramFields = [];
    this.paramValues = [];
    this.onRunCommand(cmd, appendEnter);
  }

  build() {
    Column({ space: 8 }) {
      // Parameter Fill-in Sub-panel when a parameterized snippet is selected
      if (this.activeTemplate !== null) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Text(`填写参数 · ${this.activeTemplate.label}`)
              .fontColor('#CBA6F7')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Button('返回', { type: ButtonType.Normal, stateEffect: false })
              .height(24)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#9399B2')
              .backgroundColor('#242638')
              .borderRadius(6)
              .onClick(() => {
                this.activeTemplate = null;
                this.paramFields = [];
                this.paramValues = [];
              })
          }
          .width('100%')

          ForEach(this.paramFields, (field: SnippetParamField, idx: number) => {
            Row({ space: 8 }) {
              Text(field.key)
                .fontColor('#89B4FA')
                .fontSize(11)
                .fontFamily('monospace')
                .width(78)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              TextInput({
                placeholder: field.defaultValue.length > 0 ? `默认: ${field.defaultValue}` : `输入 ${field.key}`,
                text: this.paramValues[idx] ?? ''
              })
                .layoutWeight(1)
                .height(32)
                .fontSize(12)
                .fontFamily('monospace')
                .fontColor('#E2E8F8')
                .placeholderColor('#6C7086')
                .backgroundColor('#11121B')
                .border({ width: 1, color: '#313244', radius: 8 })
                .onChange((v: string) => {
                  const next = this.paramValues.slice();
                  next[idx] = v;
                  this.paramValues = next;
                })
            }
            .width('100%')
          }, (f: SnippetParamField, idx: number) => `param_${idx}_${f.key}`)

          Text(this.renderResolvedCommand())
            .width('100%')
            .fontColor('#A6E3A1')
            .fontSize(10)
            .fontFamily('monospace')
            .padding(8)
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#282A3D', radius: 7 })
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Row({ space: 8 }) {
            Button('仅填入终端', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(32)
              .fontSize(11)
              .fontColor('#CDD6F4')
              .backgroundColor('#242638')
              .border({ width: 1, color: '#3B3F5C', radius: 8 })
              .onClick(() => this.executeTemplate(false))

            Button('发送执行 ↵', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(32)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#A6E3A1')
              .borderRadius(8)
              .onClick(() => this.executeTemplate(true))
          }
          .width('100%')
        }
        .width('100%')
        .padding(10)
        .backgroundColor('#1B1C2A')
        .border({ width: 1, color: '#CBA6F7', radius: 11 })
      } else {
        // Snippet List
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.snippets, (snip: CommandSnippet) => {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Row({ space: 5 }) {
                    Text(snip.label)
                      .fontColor('#E2E8F8')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (this.hasParams(snip.command)) {
                      Text('{{参数}}')
                        .fontColor('#CBA6F7')
                        .fontSize(9)
                        .fontFamily('monospace')
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .backgroundColor('#231F36')
                        .borderRadius(4)
                    }
                  }
                  Text(snip.command.trim())
                    .fontColor('#7F849C')
                    .fontSize(10)
                    .fontFamily('monospace')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button(this.hasParams(snip.command) ? '填参' : $r('app.string.snip_run'), {
                  type: ButtonType.Normal,
                  stateEffect: false
                })
                  .height(26)
                  .padding({ left: 10, right: 10 })
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#11111B')
                  .backgroundColor(this.hasParams(snip.command) ? '#CBA6F7' : '#89B4FA')
                  .borderRadius(6)
                  .onClick(() => this.openTemplateFill(snip))

                Button('✕', { type: ButtonType.Normal, stateEffect: false })
                  .width(26)
                  .height(26)
                  .padding(0)
                  .fontSize(10)
                  .fontColor('#9399B2')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 6 })
                  .onClick(() => this.onRemoveSnippet(snip.id))
              }
              .width('100%')
              .padding({ left: 10, right: 8, top: 7, bottom: 7 })
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 9 })
            }, (s: CommandSnippet) => `${s.id}_${s.label}_${s.command}`)
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: 155 })

        // Add new snippet (supports {{var}} / {{var=default}})
        Column({ space: 5 }) {
          Row({ space: 6 }) {
            TextInput({ placeholder: '标签（如查日志）', text: this.newLabel })
              .layoutWeight(1)
              .height(32)
              .fontSize(11)
              .fontColor('#E2E8F8')
              .placeholderColor('#6C7086')
              .backgroundColor('#161724')
              .border({ width: 1, color: '#2A2C3E', radius: 8 })
              .onChange((v: string) => { this.newLabel = v; })

            TextInput({ placeholder: '命令，支持 {{参数=默认值}}', text: this.newCmd })
              .layoutWeight(2)
              .height(32)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor('#E2E8F8')
              .placeholderColor('#6C7086')
              .backgroundColor('#161724')
              .border({ width: 1, color: '#2A2C3E', radius: 8 })
              .onChange((v: string) => { this.newCmd = v; })

            Button('+', { type: ButtonType.Normal, stateEffect: false })
              .width(32)
              .height(32)
              .padding(0)
              .fontSize(15)
              .fontColor('#11111B')
              .backgroundColor('#A6E3A1')
              .borderRadius(8)
              .onClick(() => {
                if (this.newCmd.trim().length === 0) {
                  this.onStatusMessage('请输入片段命令');
                  return;
                }
                this.onAddSnippet(this.newLabel, this.newCmd);
                this.newLabel = '';
                this.newCmd = '';
              })
          }
          .width('100%')

          Text('提示：使用 {{变量}} 或 {{变量=默认值}} 创建参数化运维模板')
            .fontColor('#6C7086')
            .fontSize(9)
            .width('100%')
        }
        .width('100%')
      }
    }
    .width('100%')
  }
}

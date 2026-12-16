import ohmykitty from 'libohmykitty_ohos.so';
import { PromptTemplate } from '../../model/PromptTemplateStore';

interface TemplateVarDef {
  name: string;
  defaultVal: string;
}

interface GitShortResp {
  ok: boolean;
  isRepo?: boolean;
  branch?: string;
  statusLines?: string[];
  statSummary?: string;
}

/**
 * UX-3: Prompt Template Library Modal (Obsidian Glass).
 * Supports reusable templates with `{{var=default}}` fields, toggleable live context attachments
 * (Git status / terminal selection / recent terminal output), full pre-send preview, and custom CRUD.
 */
@Component
export struct PromptLibraryModal {
  @Prop templates: PromptTemplate[] = [];
  @Prop isRemoteConnected: boolean = false;
  @Prop activeCwd: string = '';
  @Prop selectedTerminalText: string = '';
  @Prop isLandscape: boolean = false;

  onFillEditor: (assembled: string) => void = () => {};
  onSendNow: (assembled: string) => void = () => {};
  onSaveCustom: (tpl: PromptTemplate) => void = () => {};
  onDeleteCustom: (id: string) => void = () => {};
  onClose: () => void = () => {};

  @State activeTpl: PromptTemplate | null = null;
  @State varDefs: TemplateVarDef[] = [];
  @State varValues: string[] = [];
  @State attachGit: boolean = false;
  @State attachSel: boolean = false;
  @State attachOut: boolean = false;
  @State gitContextText: string = '';
  @State recentOutputText: string = '';

  // New custom template form
  @State showCreateForm: boolean = false;
  @State newName: string = '';
  @State newCategory: string = '自定义';
  @State newBody: string = '';
  @State newAttachGit: boolean = true;

  private extractVars(body: string): TemplateVarDef[] {
    const out: TemplateVarDef[] = [];
    const seen: string[] = [];
    const rx = /\{\{\s*([a-zA-Z0-9_\u4e00-\u9fa5-]+)(?:=([^}]*))?\s*\}\}/g;
    let m: RegExpExecArray | null = rx.exec(body);
    while (m !== null) {
      const name = m[1];
      const defVal = m[2] !== undefined ? m[2] : '';
      if (!seen.includes(name)) {
        seen.push(name);
        out.push({ name: name, defaultVal: defVal });
      }
      m = rx.exec(body);
    }
    return out;
  }

  private selectTemplate(tpl: PromptTemplate): void {
    this.activeTpl = tpl;
    this.varDefs = this.extractVars(tpl.body);
    this.varValues = this.varDefs.map((v: TemplateVarDef) => v.defaultVal);
    this.attachGit = tpl.attachGitStatus && this.isRemoteConnected;
    this.attachSel = tpl.attachSelection && this.selectedTerminalText.length > 0;
    this.attachOut = tpl.attachRecentOutput;
    this.gitContextText = '';
    this.recentOutputText = '';
    if (this.attachGit) {
      this.loadGitContext();
    }
    if (this.attachOut) {
      this.loadRecentOutput();
    }
  }

  private loadGitContext(): void {
    if (!this.isRemoteConnected) {
      this.gitContextText = '';
      return;
    }
    try {
      const raw = ohmykitty.gitInspectDiff(this.activeCwd.length > 0 ? this.activeCwd : undefined);
      const res = JSON.parse(raw) as GitShortResp;
      if (res.ok && res.isRepo) {
        const lines = (res.statusLines ?? []).slice(0, 20).join('\n');
        this.gitContextText = `分支: ${res.branch ?? ''}\n${lines || '(无改动)'}${res.statSummary ? `\n${res.statSummary}` : ''}`;
      }
    } catch (_) {
      this.gitContextText = '';
    }
  }

  private loadRecentOutput(): void {
    try {
      const raw = ohmykitty.getRecentScreenText(40);
      this.recentOutputText = raw.trim().slice(-2400);
    } catch (_) {
      this.recentOutputText = '';
    }
  }

  private assemblePrompt(): string {
    if (!this.activeTpl) {
      return '';
    }
    let text = this.activeTpl.body;
    for (let i = 0; i < this.varDefs.length; i++) {
      const v = this.varDefs[i];
      const val = (this.varValues[i] ?? '').trim() || v.defaultVal;
      const escaped = v.name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const rx = new RegExp(`\\{\\{\\s*${escaped}(?:=[^}]*)?\\s*\\}\\}`, 'g');
      text = text.replace(rx, val);
    }
    const blocks: string[] = [text];
    if (this.attachGit && this.gitContextText.length > 0) {
      blocks.push(`\n[当前 Git 状态]\n\`\`\`\n${this.gitContextText}\n\`\`\``);
    }
    if (this.attachSel && this.selectedTerminalText.length > 0) {
      blocks.push(`\n[选中文本]\n\`\`\`\n${this.selectedTerminalText.slice(0, 1500)}\n\`\`\``);
    }
    if (this.attachOut && this.recentOutputText.length > 0) {
      blocks.push(`\n[最近终端输出]\n\`\`\`\n${this.recentOutputText}\n\`\`\``);
    }
    return blocks.join('\n');
  }

  private handleSaveNew(): void {
    const cleanName = this.newName.trim();
    const cleanBody = this.newBody.trim();
    if (!cleanName || !cleanBody) {
      return;
    }
    const tpl: PromptTemplate = {
      id: `pt_custom_${Date.now()}`,
      name: cleanName,
      category: this.newCategory.trim() || '自定义',
      body: cleanBody,
      attachGitStatus: this.newAttachGit,
      attachSelection: false,
      attachRecentOutput: false,
      builtin: false
    };
    this.onSaveCustom(tpl);
    this.newName = '';
    this.newBody = '';
    this.showCreateForm = false;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        if (this.activeTpl !== null || this.showCreateForm) {
          Button('← 返回', { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#89B4FA')
            .backgroundColor('#1A233A')
            .border({ width: 1, color: '#2E4069', radius: 7 })
            .onClick(() => {
              this.activeTpl = null;
              this.showCreateForm = false;
            })
        }
        Text(
          this.showCreateForm
            ? '新建 Prompt 模板'
            : (this.activeTpl ? this.activeTpl.name : `AI Prompt 模板库 (${this.templates.length})`)
        )
          .fontColor('#EDF1FF')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.activeTpl === null && !this.showCreateForm) {
          Button('+ 新建', { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 9, right: 9 })
            .fontSize(10)
            .fontColor('#11111B')
            .backgroundColor('#CBA6F7')
            .borderRadius(7)
            .onClick(() => {
              this.showCreateForm = true;
            })
        }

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

      if (this.showCreateForm) {
        Column({ space: 8 }) {
          TextInput({ placeholder: '模板名称（如：重构模块 / 写迁移脚本）', text: this.newName })
            .width('100%')
            .height(34)
            .padding({ left: 10, right: 10, top: 0, bottom: 0 })
            .fontSize(12)
            .fontColor('#EDF1FF')
            .placeholderColor('#636B87')
            .backgroundColor('#0B0D15')
            .border({ width: 1, color: '#282E45', radius: 8 })
            .onChange((v: string) => { this.newName = v; })

          TextArea({
            placeholder: '模板内容（支持 {{变量=默认值}} 占位符）...',
            text: this.newBody
          })
            .width('100%')
            .height(120)
            .fontSize(12)
            .fontColor('#EDF1FF')
            .placeholderColor('#636B87')
            .backgroundColor('#0B0D15')
            .border({ width: 1, color: '#282E45', radius: 8 })
            .onChange((v: string) => { this.newBody = v; })

          Row({ space: 8 }) {
            Button(this.newAttachGit ? '☑ 默认附加 Git 状态' : '☐ 默认附加 Git 状态', {
              type: ButtonType.Normal,
              stateEffect: false
            })
              .height(28)
              .padding({ left: 10, right: 10 })
              .fontSize(10)
              .fontColor(this.newAttachGit ? '#A6E3A1' : '#9EA7C4')
              .backgroundColor('#181B2B')
              .border({ width: 1, color: '#2B314A', radius: 7 })
              .onClick(() => { this.newAttachGit = !this.newAttachGit; })
            Blank()
            Button('保存模板', { type: ButtonType.Normal, stateEffect: false })
              .height(30)
              .padding({ left: 14, right: 14 })
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#A6E3A1')
              .borderRadius(8)
              .onClick(() => this.handleSaveNew())
          }
          .width('100%')
        }
        .width('100%')
      } else if (this.activeTpl === null) {
        // Template Catalog List
        Scroll() {
          Column({ space: 7 }) {
            ForEach(this.templates, (tpl: PromptTemplate) => {
              Row({ space: 8 }) {
                Text(tpl.category)
                  .fontColor('#CBA6F7')
                  .fontSize(9)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor('#1C172B')
                  .borderRadius(5)
                Column({ space: 2 }) {
                  Text(tpl.name)
                    .fontColor('#EDF1FF')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(tpl.body.replace(/\n/g, ' '))
                    .fontColor('#7A829E')
                    .fontSize(10)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (!tpl.builtin) {
                  Button('删', { type: ButtonType.Normal, stateEffect: false })
                    .height(24)
                    .padding({ left: 7, right: 7 })
                    .fontSize(9)
                    .fontColor('#F38BA8')
                    .backgroundColor('#2D1B24')
                    .borderRadius(6)
                    .onClick(() => this.onDeleteCustom(tpl.id))
                }
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#181B2B')
              .border({ width: 1, color: '#272C42', radius: 10 })
              .onClick(() => this.selectTemplate(tpl))
            }, (tpl: PromptTemplate) => tpl.id)
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.isLandscape ? 210 : 350 })
      } else {
        // Fill Variables + Context Checkboxes + Live Preview
        Scroll() {
          Column({ space: 8 }) {
            if (this.varDefs.length > 0) {
              ForEach(this.varDefs, (v: TemplateVarDef, idx: number) => {
                Column({ space: 3 }) {
                  Text(`变量 · ${v.name}`)
                    .fontColor('#9EA7C4')
                    .fontSize(10)
                    .width('100%')
                  TextInput({ placeholder: v.defaultVal || v.name, text: this.varValues[idx] ?? '' })
                    .width('100%')
                    .height(32)
                    .padding({ left: 10, right: 10, top: 0, bottom: 0 })
                    .fontSize(11)
                    .fontColor('#EDF1FF')
                    .placeholderColor('#636B87')
                    .backgroundColor('#0B0D15')
                    .border({ width: 1, color: '#282E45', radius: 7 })
                    .onChange((val: string) => {
                      const next = this.varValues.slice();
                      next[idx] = val;
                      this.varValues = next;
                    })
                }
                .width('100%')
              }, (v: TemplateVarDef, idx: number) => `pv_${idx}_${v.name}`)
            }

            // Context Attachment Switches
            Text('附加上下文（发送前可完整预览）')
              .fontColor('#9EA7C4')
              .fontSize(10)
              .width('100%')
            Row({ space: 6 }) {
              Button(this.attachGit ? '☑ Git 状态' : '☐ Git 状态', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(27)
                .fontSize(10)
                .fontColor(this.attachGit ? '#A6E3A1' : '#8A93B2')
                .backgroundColor(this.attachGit ? '#172920' : '#181B2B')
                .border({ width: 1, color: this.attachGit ? '#2B4E3B' : '#282E45', radius: 7 })
                .onClick(() => {
                  this.attachGit = !this.attachGit;
                  if (this.attachGit && !this.gitContextText) {
                    this.loadGitContext();
                  }
                })

              Button(this.attachSel ? '☑ 选中文本' : '☐ 选中文本', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(27)
                .fontSize(10)
                .fontColor(this.attachSel ? '#89B4FA' : '#8A93B2')
                .backgroundColor(this.attachSel ? '#1A233A' : '#181B2B')
                .border({ width: 1, color: this.attachSel ? '#2E4069' : '#282E45', radius: 7 })
                .onClick(() => {
                  this.attachSel = !this.attachSel;
                })

              Button(this.attachOut ? '☑ 最近输出' : '☐ 最近输出', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(27)
                .fontSize(10)
                .fontColor(this.attachOut ? '#F9E2AF' : '#8A93B2')
                .backgroundColor(this.attachOut ? '#262218' : '#181B2B')
                .border({ width: 1, color: this.attachOut ? '#4D442A' : '#282E45', radius: 7 })
                .onClick(() => {
                  this.attachOut = !this.attachOut;
                  if (this.attachOut && !this.recentOutputText) {
                    this.loadRecentOutput();
                  }
                })
            }
            .width('100%')

            // Pre-send Preview
            Text(`发送前预览（${this.assemblePrompt().length} 字）`)
              .fontColor('#9EA7C4')
              .fontSize(10)
              .width('100%')
            Text(this.assemblePrompt())
              .fontColor('#CDD6F4')
              .fontSize(10)
              .fontFamily('monospace')
              .width('100%')
              .padding(9)
              .backgroundColor('#0B0D15')
              .border({ width: 1, color: '#24293D', radius: 8 })
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.isLandscape ? 190 : 310 })

        Row({ space: 8 }) {
          Button('填入 AI 编辑框', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(34)
            .fontSize(11)
            .fontColor('#EDF1FF')
            .backgroundColor('#23283D')
            .border({ width: 1, color: '#343B59', radius: 9 })
            .onClick(() => this.onFillEditor(this.assemblePrompt()))

          Button('直接发送 ↵', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(34)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#CBA6F7')
            .borderRadius(9)
            .onClick(() => this.onSendNow(this.assemblePrompt()))
        }
        .width('100%')
      }
    }
    .width('92%')
    .constraintSize({ maxWidth: 540 })
    .margin({ top: this.isLandscape ? 12 : 46 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}

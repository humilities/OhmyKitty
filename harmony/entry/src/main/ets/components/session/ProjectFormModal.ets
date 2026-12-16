import { HostProfile } from '../../model/HostStore';
import { ProjectAiTool, ProjectWorkspace } from '../../model/ProjectStore';

/**
 * UX-2: Create / Edit Project Workspace Modal (Obsidian Glass).
 * Binds Host + WorkDir + tmux + default AI CLI + Dev Port + Split Layout into one reusable project.
 */
@Component
export struct ProjectFormModal {
  @Prop hosts: HostProfile[] = [];
  @Prop editingProject: ProjectWorkspace | null = null;
  @Prop defaultHostId: string = '';
  @Prop defaultWorkDir: string = '';
  @Prop isLandscape: boolean = false;

  onSave: (project: ProjectWorkspace) => void = () => {};
  onDelete: (id: string) => void = () => {};
  onClose: () => void = () => {};

  @State name: string = '';
  @State hostId: string = '';
  @State workDir: string = '';
  @State tmuxSession: string = '';
  @State defaultAiTool: ProjectAiTool = '';
  @State devPortText: string = '';
  @State splitMode: 'none' | 'h' | 'v' = 'none';
  @State accentColor: string = '#89B4FA';
  @State notes: string = '';
  @State pinned: boolean = false;
  @State errorHint: string = '';

  private readonly palette: string[] = [
    '#89B4FA', '#CBA6F7', '#A6E3A1', '#FAB387', '#94E2D5', '#F38BA8', '#F9E2AF'
  ];

  aboutToAppear(): void {
    const p = this.editingProject;
    if (p) {
      this.name = p.name;
      this.hostId = p.hostId;
      this.workDir = p.workDir;
      this.tmuxSession = p.tmuxSession;
      this.defaultAiTool = p.defaultAiTool;
      this.devPortText = p.devPort > 0 ? `${p.devPort}` : '';
      this.splitMode = p.splitMode;
      this.accentColor = p.accentColor || '#89B4FA';
      this.notes = p.notes || '';
      this.pinned = p.pinned;
    } else {
      this.hostId = this.defaultHostId || (this.hosts.length > 0 ? this.hosts[0].id : '');
      this.workDir = this.defaultWorkDir || '~/';
      const base = this.workDir.split('/').filter((s: string) => s.length > 0).pop() ?? '';
      if (base && base !== '~') {
        this.name = base;
      }
    }
  }

  private handleSave(): void {
    const cleanName = this.name.trim();
    if (!cleanName) {
      this.errorHint = '请输入项目名称';
      return;
    }
    if (!this.hostId && this.hosts.length > 0) {
      this.hostId = this.hosts[0].id;
    }
    if (!this.hostId) {
      this.errorHint = '请先在主机管理中添加至少一台远程主机';
      return;
    }
    const parsedPort = parseInt(this.devPortText.trim(), 10);
    const devPort = (!isNaN(parsedPort) && parsedPort > 0 && parsedPort <= 65535) ? parsedPort : 0;
    const project: ProjectWorkspace = {
      id: this.editingProject ? this.editingProject.id : `proj_${Date.now()}_${Math.floor(Math.random() * 1000)}`,
      name: cleanName,
      hostId: this.hostId,
      workDir: this.workDir.trim() || '~',
      tmuxSession: this.tmuxSession.trim(),
      defaultAiTool: this.defaultAiTool,
      devPort: devPort,
      splitMode: this.splitMode,
      accentColor: this.accentColor,
      notes: this.notes.trim(),
      pinned: this.pinned,
      lastOpenedAt: this.editingProject ? this.editingProject.lastOpenedAt : Date.now()
    };
    this.onSave(project);
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.editingProject ? '编辑项目工作区' : '新建项目工作区')
          .fontColor('#EDF1FF')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)

        Button(this.pinned ? '★ 已置顶' : '☆ 置顶', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor(this.pinned ? '#11111B' : '#F9E2AF')
          .backgroundColor(this.pinned ? '#F9E2AF' : '#242019')
          .border({ width: 1, color: '#4A4028', radius: 7 })
          .onClick(() => {
            this.pinned = !this.pinned;
          })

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

      Scroll() {
        Column({ space: 8 }) {
          // Project Name + Accent Color
          Text('项目名称 & 标识色')
            .fontColor('#9EA7C4')
            .fontSize(10)
            .width('100%')
          TextInput({ placeholder: '例如：OhmyKitty / Backend API', text: this.name })
            .width('100%')
            .height(34)
            .padding({ left: 10, right: 10, top: 0, bottom: 0 })
            .fontSize(12)
            .fontColor('#EDF1FF')
            .placeholderColor('#636B87')
            .backgroundColor('#0B0D15')
            .border({ width: 1, color: '#282E45', radius: 8 })
            .onChange((v: string) => {
              this.name = v;
              this.errorHint = '';
            })

          Row({ space: 8 }) {
            ForEach(this.palette, (hex: string) => {
              Row()
                .width(22)
                .height(22)
                .borderRadius(11)
                .backgroundColor(hex)
                .border({
                  width: this.accentColor === hex ? 2.5 : 1,
                  color: this.accentColor === hex ? '#FFFFFF' : '#30354D',
                  radius: 11
                })
                .onClick(() => {
                  this.accentColor = hex;
                })
            }, (hex: string) => hex)
          }
          .width('100%')

          // Bind Host
          Text('绑定主机')
            .fontColor('#9EA7C4')
            .fontSize(10)
            .width('100%')
          if (this.hosts.length === 0) {
            Text('请先在「主机」页添加远程主机后再创建项目。')
              .fontColor('#F38BA8')
              .fontSize(10)
              .width('100%')
          } else {
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.hosts, (h: HostProfile) => {
                  Button(h.name, { type: ButtonType.Normal, stateEffect: false })
                    .height(28)
                    .padding({ left: 10, right: 10 })
                    .fontSize(10)
                    .fontColor(this.hostId === h.id ? '#11111B' : '#CDD6F4')
                    .backgroundColor(this.hostId === h.id ? '#89B4FA' : '#1B1F30')
                    .border({ width: 1, color: this.hostId === h.id ? '#89B4FA' : '#2C324A', radius: 7 })
                    .onClick(() => {
                      this.hostId = h.id;
                      this.errorHint = '';
                    })
                }, (h: HostProfile) => h.id)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }

          // Work Directory
          Text('默认工作目录（终端 / SFTP / Git Diff 自动定位）')
            .fontColor('#9EA7C4')
            .fontSize(10)
            .width('100%')
          TextInput({ placeholder: '~/projects/my-app', text: this.workDir })
            .width('100%')
            .height(34)
            .padding({ left: 10, right: 10, top: 0, bottom: 0 })
            .fontSize(12)
            .fontFamily('monospace')
            .fontColor('#EDF1FF')
            .placeholderColor('#636B87')
            .backgroundColor('#0B0D15')
            .border({ width: 1, color: '#282E45', radius: 8 })
            .onChange((v: string) => {
              this.workDir = v;
            })

          // tmux Session & Dev Port
          Row({ space: 8 }) {
            Column({ space: 4 }) {
              Text('关联 tmux 会话（可选）')
                .fontColor('#9EA7C4')
                .fontSize(10)
                .width('100%')
              TextInput({ placeholder: '例如 dev-main', text: this.tmuxSession })
                .width('100%')
                .height(32)
                .padding({ left: 8, right: 8, top: 0, bottom: 0 })
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#EDF1FF')
                .placeholderColor('#636B87')
                .backgroundColor('#0B0D15')
                .border({ width: 1, color: '#282E45', radius: 8 })
                .onChange((v: string) => {
                  this.tmuxSession = v;
                })
            }
            .layoutWeight(1)

            Column({ space: 4 }) {
              Text('开发预览端口（可选）')
                .fontColor('#9EA7C4')
                .fontSize(10)
                .width('100%')
              TextInput({ placeholder: '如 3000 / 5173', text: this.devPortText })
                .width('100%')
                .height(32)
                .padding({ left: 8, right: 8, top: 0, bottom: 0 })
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#EDF1FF')
                .placeholderColor('#636B87')
                .backgroundColor('#0B0D15')
                .border({ width: 1, color: '#282E45', radius: 8 })
                .type(InputType.Number)
                .onChange((v: string) => {
                  this.devPortText = v;
                })
            }
            .width(120)
          }
          .width('100%')

          // Default AI Tool
          Text('默认 AI CLI 工具')
            .fontColor('#9EA7C4')
            .fontSize(10)
            .width('100%')
          Scroll() {
            Row({ space: 6 }) {
              ForEach([
                ['', '不指定'],
                ['claude', 'Claude'],
                ['codex', 'Codex'],
                ['agy', 'Gemini (agy)'],
                ['opencode', 'OpenCode'],
                ['aider', 'Aider']
              ], (pair: string[]) => {
                Button(pair[1], { type: ButtonType.Normal, stateEffect: false })
                  .height(26)
                  .padding({ left: 9, right: 9 })
                  .fontSize(10)
                  .fontColor(this.defaultAiTool === pair[0] ? '#11111B' : '#BAC2DE')
                  .backgroundColor(this.defaultAiTool === pair[0] ? '#CBA6F7' : '#1B1F30')
                  .border({ width: 1, color: this.defaultAiTool === pair[0] ? '#CBA6F7' : '#2C324A', radius: 7 })
                  .onClick(() => {
                    this.defaultAiTool = pair[0] as ProjectAiTool;
                  })
              }, (pair: string[]) => pair[0])
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          // Default Split Layout
          Text('默认布局')
            .fontColor('#9EA7C4')
            .fontSize(10)
            .width('100%')
          Row({ space: 6 }) {
            ForEach([
              ['none', '单窗格'],
              ['h', '左右分屏'],
              ['v', '上下分屏']
            ], (pair: string[]) => {
              Button(pair[1], { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(26)
                .fontSize(10)
                .fontColor(this.splitMode === pair[0] ? '#11111B' : '#BAC2DE')
                .backgroundColor(this.splitMode === pair[0] ? '#94E2D5' : '#1B1F30')
                .border({ width: 1, color: this.splitMode === pair[0] ? '#94E2D5' : '#2C324A', radius: 7 })
                .onClick(() => {
                  this.splitMode = pair[0] as ('none' | 'h' | 'v');
                })
            }, (pair: string[]) => pair[0])
          }
          .width('100%')

          // Notes
          Text('项目备注（可选）')
            .fontColor('#9EA7C4')
            .fontSize(10)
            .width('100%')
          TextInput({ placeholder: '例如：Rust + HarmonyOS 核心仓库', text: this.notes })
            .width('100%')
            .height(32)
            .padding({ left: 10, right: 10, top: 0, bottom: 0 })
            .fontSize(11)
            .fontColor('#EDF1FF')
            .placeholderColor('#636B87')
            .backgroundColor('#0B0D15')
            .border({ width: 1, color: '#282E45', radius: 8 })
            .onChange((v: string) => {
              this.notes = v;
            })
        }
      }
      .align(Alignment.TopStart)
      .constraintSize({ maxHeight: this.isLandscape ? 210 : 370 })

      if (this.errorHint.length > 0) {
        Text(this.errorHint)
          .fontColor('#F38BA8')
          .fontSize(10)
          .width('100%')
      }

      Row({ space: 8 }) {
        if (this.editingProject) {
          Button('删除', { type: ButtonType.Normal, stateEffect: false })
            .height(34)
            .padding({ left: 12, right: 12 })
            .fontSize(11)
            .fontColor('#F38BA8')
            .backgroundColor('#2D1B24')
            .border({ width: 1, color: '#522C3D', radius: 9 })
            .onClick(() => {
              if (this.editingProject) {
                this.onDelete(this.editingProject.id);
              }
            })
        }

        Button('取消', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(34)
          .fontSize(11)
          .fontColor('#CDD6F4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 9 })
          .onClick(() => this.onClose())

        Button('保存项目', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(34)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#A6E3A1')
          .borderRadius(9)
          .onClick(() => this.handleSave())
      }
      .width('100%')
    }
    .width('92%')
    .constraintSize({ maxWidth: 520 })
    .margin({ top: this.isLandscape ? 10 : 38 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}

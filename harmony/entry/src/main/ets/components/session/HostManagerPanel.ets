import { AuthType, HostEnv, HostProfile, ProtocolType, TmuxConnectMode } from '../../model/HostStore';
import { KeyVault } from '../../model/KeyVault';
import { parseSshConfigText } from '../../services/SshConfigImporter';

/**
 * Sprint 4A + 4D: Modular Host Manager with:
 * - Full Host Editing (preserves HUKS secret when left blank)
 * - Grouping, Pinning (★), and Instant Search
 * - Pure-Rust ProxyJump (-J) bastion host binding
 * - OpenSSH `~/.ssh/config` bulk paste importer
 */
@Component
export struct HostManagerPanel {
  @Prop savedHosts: HostProfile[] = [];
  @Prop forceAddForm: boolean = false;

  onConnectHost: (profile: HostProfile) => void = () => {};
  onSaveHost: (profile: HostProfile, connectNow: boolean, rawSecretOverride: string) => void = () => {};
  onDeleteHost: (id: string) => void = () => {};
  onTogglePin: (id: string) => void = () => {};
  onImportHosts: (profiles: HostProfile[]) => void = () => {};
  onStatusMessage: (msg: string) => void = () => {};

  @State showForm: boolean = false;
  @State showImport: boolean = false;
  @State importText: string = '';
  @State searchQuery: string = '';
  @State activeGroup: string = '全部';

  @State editingId: string = '';
  @State existingEncryptedSecret: string = '';
  @State confirmDeleteId: string = '';

  @State aliasName: string = '';
  @State host: string = '';
  @State port: string = '22';
  @State username: string = 'root';
  @State authType: AuthType = 'password';
  @State protocolType: ProtocolType = 'ssh';
  @State hostEnv: HostEnv = 'default';
  @State hostGroup: string = '';
  @State hostPinned: boolean = false;
  @State jumpHostId: string = '';
  @State tmuxMode: TmuxConnectMode = 'none';
  @State tmuxSessionName: string = '';
  @State password: string = '';
  @State privateKeyPem: string = '';

  aboutToAppear(): void {
    if (this.forceAddForm || this.savedHosts.length === 0) {
      this.startNewHost();
    }
  }

  private envColor(env?: HostEnv): string {
    if (env === 'prod') return '#F38BA8';
    if (env === 'dev') return '#A6E3A1';
    if (env === 'test') return '#89B4FA';
    return '#7F849C';
  }

  private envTagText(env?: HostEnv): string {
    if (env === 'prod') return 'PROD';
    if (env === 'dev') return 'DEV';
    if (env === 'test') return 'TEST';
    return '';
  }

  private groupList(): string[] {
    const groups: string[] = ['全部'];
    for (const h of this.savedHosts) {
      const g = (h.group ?? '').trim();
      if (g.length > 0 && groups.indexOf(g) < 0) {
        groups.push(g);
      }
    }
    return groups;
  }

  private filteredHosts(): HostProfile[] {
    const q = this.searchQuery.trim().toLowerCase();
    const list = this.savedHosts.filter((h: HostProfile): boolean => {
      if (this.activeGroup !== '全部' && (h.group ?? '').trim() !== this.activeGroup) {
        return false;
      }
      if (!q) {
        return true;
      }
      return (
        h.name.toLowerCase().includes(q) ||
        h.host.toLowerCase().includes(q) ||
        h.username.toLowerCase().includes(q) ||
        (h.group ?? '').toLowerCase().includes(q)
      );
    });
    // Pinned hosts always stay at the top
    const pinned: HostProfile[] = [];
    const regular: HostProfile[] = [];
    for (const h of list) {
      if (h.pinned) {
        pinned.push(h);
      } else {
        regular.push(h);
      }
    }
    return pinned.concat(regular);
  }

  private jumpCandidates(): HostProfile[] {
    return this.savedHosts.filter((h: HostProfile): boolean => h.id !== this.editingId);
  }

  private jumpHostLabel(jumpId?: string): string {
    if (!jumpId) {
      return '';
    }
    const found = this.savedHosts.find((h: HostProfile): boolean => h.id === jumpId);
    return found ? found.name : '';
  }

  private startNewHost(): void {
    this.editingId = '';
    this.existingEncryptedSecret = '';
    this.aliasName = '';
    this.host = '';
    this.port = '22';
    this.username = 'root';
    this.authType = 'password';
    this.protocolType = 'ssh';
    this.hostEnv = 'default';
    this.hostGroup = '';
    this.hostPinned = false;
    this.jumpHostId = '';
    this.tmuxMode = 'none';
    this.tmuxSessionName = '';
    this.password = '';
    this.privateKeyPem = '';
    this.showImport = false;
    this.showForm = true;
  }

  private startEditHost(item: HostProfile): void {
    this.editingId = item.id;
    this.existingEncryptedSecret = item.encryptedSecret;
    this.aliasName = item.name;
    this.host = item.host;
    this.port = `${item.port}`;
    this.username = item.username;
    this.authType = item.authType;
    this.protocolType = item.protocol ?? 'ssh';
    this.hostEnv = item.env ?? 'default';
    this.hostGroup = item.group ?? '';
    this.hostPinned = !!item.pinned;
    this.jumpHostId = item.jumpHostId ?? '';
    this.tmuxMode = item.tmuxMode ?? 'none';
    this.tmuxSessionName = item.tmuxSession ?? '';
    this.password = '';
    this.privateKeyPem = '';
    this.confirmDeleteId = '';
    this.showImport = false;
    this.showForm = true;
  }

  private async submitForm(connectNow: boolean): Promise<void> {
    const h = this.host.trim();
    if (!h) {
      this.onStatusMessage('请输入主机地址或 IP');
      return;
    }
    const u = this.username.trim() || 'root';
    const p = parseInt(this.port, 10) || 22;
    const rawSecret = this.authType === 'key' ? this.privateKeyPem.trim() : this.password;

    let encrypted = this.existingEncryptedSecret;
    if (rawSecret.length > 0) {
      try {
        encrypted = await KeyVault.encryptSecret(rawSecret);
      } catch (err) {
        this.onStatusMessage(`HUKS 加密失败: ${JSON.stringify(err)}`);
        return;
      }
    } else if (!this.editingId) {
      encrypted = '';
    }

    const profile: HostProfile = {
      id: this.editingId.length > 0 ? this.editingId : `${Date.now()}`,
      name: this.aliasName.trim() || `${u}@${h}`,
      host: h,
      port: p,
      username: u,
      authType: this.authType,
      protocol: this.protocolType,
      env: this.hostEnv,
      group: this.hostGroup.trim() || undefined,
      pinned: this.hostPinned,
      jumpHostId: this.protocolType === 'ssh' && this.jumpHostId.length > 0 ? this.jumpHostId : undefined,
      tmuxMode: this.tmuxMode,
      tmuxSession: this.tmuxSessionName.trim() || undefined,
      encryptedSecret: encrypted,
    };

    this.showForm = false;
    this.editingId = '';
    this.password = '';
    this.privateKeyPem = '';
    this.onSaveHost(profile, connectNow, rawSecret);
  }

  private runSshConfigImport(): void {
    const raw = this.importText.trim();
    if (!raw) {
      this.onStatusMessage('请先粘贴 ~/.ssh/config 内容');
      return;
    }
    const parsed = parseSshConfigText(raw, this.savedHosts);
    if (parsed.length === 0) {
      this.onStatusMessage('未识别到有效 Host 配置（已跳过通配符 Host *）');
      return;
    }
    this.onImportHosts(parsed);
    this.importText = '';
    this.showImport = false;
    this.showForm = false;
    this.onStatusMessage(`已导入 ${parsed.length} 台主机（可点「编辑」补充密码/私钥）`);
  }

  build() {
    Column({ space: 8 }) {
      // Header bar with Import + New/List toggle
      Row({ space: 6 }) {
        Text(this.showImport
          ? '导入 ~/.ssh/config · 自动解析 ProxyJump'
          : (this.showForm
            ? (this.editingId.length > 0 ? '编辑服务器 · HUKS 加密保存' : '新建服务器 · HUKS 加密保存')
            : '已保存服务器 · HUKS 硬件加密'))
          .fontColor('#6C7086')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Button(this.showImport ? '取消导入' : '导入 config', {
          type: ButtonType.Normal,
          stateEffect: false
        })
          .height(24)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor(this.showImport ? '#F9E2AF' : '#A6E3A1')
          .backgroundColor(this.showImport ? '#2D281D' : '#1E2E24')
          .border({ width: 1, color: this.showImport ? '#5A4A28' : '#355A3E', radius: 6 })
          .onClick(() => {
            this.showImport = !this.showImport;
            if (this.showImport) {
              this.showForm = false;
            }
          })

        if (this.savedHosts.length > 0) {
          Button(this.showForm ? $r('app.string.btn_saved_list') : $r('app.string.btn_new_host'), {
            type: ButtonType.Normal,
            stateEffect: false
          })
            .height(24)
            .padding({ left: 9, right: 9 })
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#89B4FA')
            .backgroundColor('#24304A')
            .border({ width: 1, color: '#3B4E75', radius: 6 })
            .onClick(() => {
              this.showImport = false;
              if (this.showForm) {
                this.showForm = false;
                this.editingId = '';
              } else {
                this.startNewHost();
              }
            })
        }
      }
      .width('100%')

      // OpenSSH ~/.ssh/config Import Panel
      if (this.showImport) {
        Column({ space: 8 }) {
          TextArea({
            placeholder: '粘贴 OpenSSH config 内容，例如：\nHost bastion\n  HostName 1.2.3.4\n  User ubuntu\nHost prod-gpu\n  HostName 10.0.1.8\n  ProxyJump bastion',
            text: this.importText
          })
            .width('100%')
            .height(110)
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor('#E2E8F8')
            .placeholderColor('#6C7086')
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#2F3248', radius: 9 })
            .onChange((v: string) => { this.importText = v; })

          Button('解析并批量导入主机', { type: ButtonType.Normal, stateEffect: false })
            .width('100%')
            .height(34)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#A6E3A1')
            .borderRadius(9)
            .onClick(() => this.runSshConfigImport())
        }
        .width('100%')
        .padding(10)
        .backgroundColor('#1B1C2A')
        .border({ width: 1, color: '#355A3E', radius: 11 })
      } else if (!this.showForm && this.savedHosts.length > 0) {
        // Search + Group filter bar
        if (this.savedHosts.length > 1 || this.groupList().length > 1) {
          Column({ space: 6 }) {
            TextInput({ placeholder: '按名称 / IP / 用户名 / 分组筛选主机...', text: this.searchQuery })
              .width('100%')
              .height(36)
              .padding({ left: 10, right: 10, top: 0, bottom: 0 })
              .fontSize(12)
              .fontColor('#E2E8F8')
              .placeholderColor('#6C7086')
              .backgroundColor('#11131D')
              .border({ width: 1, color: '#282C42', radius: 9 })
              .onChange((v: string) => { this.searchQuery = v; })

            if (this.groupList().length > 1) {
              Scroll() {
                Row({ space: 5 }) {
                  ForEach(this.groupList(), (grp: string) => {
                    Button(grp, { type: ButtonType.Normal, stateEffect: false })
                      .height(22)
                      .padding({ left: 8, right: 8 })
                      .fontSize(10)
                      .fontColor(this.activeGroup === grp ? '#11111B' : '#9399B2')
                      .backgroundColor(this.activeGroup === grp ? '#89B4FA' : '#161724')
                      .border({ width: 1, color: this.activeGroup === grp ? '#89B4FA' : '#2A2C3E', radius: 6 })
                      .onClick(() => { this.activeGroup = grp; })
                  }, (g: string) => g)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
          }
          .width('100%')
        }

        // Saved Hosts List
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.filteredHosts(), (item: HostProfile) => {
              Row({ space: 5 }) {
                // Pin toggle button
                Button(item.pinned ? '★' : '☆', { type: ButtonType.Normal, stateEffect: false })
                  .width(24)
                  .height(28)
                  .padding(0)
                  .fontSize(13)
                  .fontColor(item.pinned ? '#F9E2AF' : '#585B70')
                  .backgroundColor(Color.Transparent)
                  .onClick(() => this.onTogglePin(item.id))

                Column({ space: 3 }) {
                  Row({ space: 4 }) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(4)
                      .backgroundColor(this.envColor(item.env))
                    Text(item.name)
                      .fontColor('#E2E8F8')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (this.envTagText(item.env).length > 0) {
                      Text(this.envTagText(item.env))
                        .fontColor(item.env === 'prod' ? '#11111B' : this.envColor(item.env))
                        .fontSize(9)
                        .fontWeight(FontWeight.Bold)
                        .fontFamily('monospace')
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .backgroundColor(item.env === 'prod' ? '#F38BA8' : '#141520')
                        .borderRadius(4)
                    }
                    Text(item.protocol === 'mosh' ? 'MOSH' : 'SSH')
                      .fontColor(item.protocol === 'mosh' ? '#94E2D5' : '#89B4FA')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .backgroundColor('#141520')
                      .borderRadius(4)
                    if (this.jumpHostLabel(item.jumpHostId).length > 0) {
                      Text(`-J ${this.jumpHostLabel(item.jumpHostId)}`)
                        .fontColor('#F9E2AF')
                        .fontSize(9)
                        .fontFamily('monospace')
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .backgroundColor('#2B261C')
                        .borderRadius(4)
                        .maxLines(1)
                    }
                    if (item.tmuxMode && item.tmuxMode !== 'none') {
                      Text(item.tmuxMode === 'auto' ? '+TMUX' : 'TMUX?')
                        .fontColor('#CBA6F7')
                        .fontSize(9)
                        .fontFamily('monospace')
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .backgroundColor('#221E33')
                        .borderRadius(4)
                    }
                  }
                  Text(`${item.username}@${item.host}:${item.port} · ${item.authType === 'key' ? '私钥' : '密码'}${item.group ? ' · #' + item.group : ''}`)
                    .fontColor('#7F849C')
                    .fontSize(10)
                    .fontFamily('monospace')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button($r('app.string.btn_connect'), { type: ButtonType.Normal, stateEffect: false })
                  .height(28)
                  .padding({ left: 9, right: 9 })
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#11111B')
                  .backgroundColor('#89B4FA')
                  .borderRadius(7)
                  .onClick(() => this.onConnectHost(item))

                Button($r('app.string.btn_edit'), { type: ButtonType.Normal, stateEffect: false })
                  .height(28)
                  .padding({ left: 7, right: 7 })
                  .fontSize(10)
                  .fontColor('#CDD6F4')
                  .backgroundColor('#1E2030')
                  .border({ width: 1, color: '#2F3248', radius: 7 })
                  .onClick(() => this.startEditHost(item))

                Button(this.confirmDeleteId === item.id ? '确认' : '✕', {
                  type: ButtonType.Normal,
                  stateEffect: false
                })
                  .height(28)
                  .padding({ left: this.confirmDeleteId === item.id ? 7 : 7, right: this.confirmDeleteId === item.id ? 7 : 7 })
                  .fontSize(10)
                  .fontColor(this.confirmDeleteId === item.id ? '#11111B' : '#9399B2')
                  .backgroundColor(this.confirmDeleteId === item.id ? '#F38BA8' : '#161724')
                  .border({ width: 1, color: this.confirmDeleteId === item.id ? '#F38BA8' : '#2A2C3E', radius: 7 })
                  .onClick(() => {
                    if (this.confirmDeleteId === item.id) {
                      this.confirmDeleteId = '';
                      this.onDeleteHost(item.id);
                    } else {
                      this.confirmDeleteId = item.id;
                    }
                  })
              }
              .width('100%')
              .padding({ left: 5, right: 8, top: 8, bottom: 8 })
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: item.pinned ? '#4A432D' : '#282A3D', radius: 10 })
            }, (item: HostProfile) => `${item.id}_${item.name}_${item.host}_${item.port}_${item.env}_${item.protocol}_${item.tmuxMode}_${item.pinned}_${item.group}_${item.jumpHostId}`)
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: 185 })
      } else if (this.showForm || this.savedHosts.length === 0) {
        Scroll() {
          Column({ space: 8 }) {
            // Row 1: Protocol & Auth toggles
            Row({ space: 8 }) {
              Row({ space: 2 }) {
                Button('SSH', { type: ButtonType.Normal, stateEffect: false })
                  .layoutWeight(1)
                  .height(26)
                  .padding(0)
                  .fontSize(11)
                  .fontWeight(this.protocolType === 'ssh' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.protocolType === 'ssh' ? '#E2E8F8' : '#7F849C')
                  .backgroundColor(this.protocolType === 'ssh' ? '#2A2D42' : Color.Transparent)
                  .borderRadius(7)
                  .onClick(() => { this.protocolType = 'ssh'; })

                Button('Mosh', { type: ButtonType.Normal, stateEffect: false })
                  .layoutWeight(1)
                  .height(26)
                  .padding(0)
                  .fontSize(11)
                  .fontWeight(this.protocolType === 'mosh' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.protocolType === 'mosh' ? '#94E2D5' : '#7F849C')
                  .backgroundColor(this.protocolType === 'mosh' ? '#22363A' : Color.Transparent)
                  .borderRadius(7)
                  .onClick(() => { this.protocolType = 'mosh'; })
              }
              .layoutWeight(1)
              .padding(3)
              .backgroundColor('#11121B')
              .border({ width: 1, color: '#26283A', radius: 9 })

              Row({ space: 2 }) {
                Button('密码', { type: ButtonType.Normal, stateEffect: false })
                  .layoutWeight(1)
                  .height(26)
                  .padding(0)
                  .fontSize(11)
                  .fontWeight(this.authType === 'password' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.authType === 'password' ? '#E2E8F8' : '#7F849C')
                  .backgroundColor(this.authType === 'password' ? '#2A2D42' : Color.Transparent)
                  .borderRadius(7)
                  .onClick(() => { this.authType = 'password'; })

                Button('私钥', { type: ButtonType.Normal, stateEffect: false })
                  .layoutWeight(1)
                  .height(26)
                  .padding(0)
                  .fontSize(11)
                  .fontWeight(this.authType === 'key' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.authType === 'key' ? '#E2E8F8' : '#7F849C')
                  .backgroundColor(this.authType === 'key' ? '#2A2D42' : Color.Transparent)
                  .borderRadius(7)
                  .onClick(() => { this.authType = 'key'; })
              }
              .layoutWeight(1)
              .padding(3)
              .backgroundColor('#11121B')
              .border({ width: 1, color: '#26283A', radius: 9 })
            }
            .width('100%')

            // Row 1.5: Host Environment Tag
            Row({ space: 2 }) {
              ForEach(['default', 'dev', 'test', 'prod'] as HostEnv[], (envOpt: HostEnv) => {
                Button(
                  envOpt === 'default' ? $r('app.string.env_default') :
                  (envOpt === 'dev' ? $r('app.string.env_dev') :
                  (envOpt === 'test' ? $r('app.string.env_test') : $r('app.string.env_prod'))),
                  { type: ButtonType.Normal, stateEffect: false }
                )
                  .layoutWeight(1)
                  .height(26)
                  .padding(0)
                  .fontSize(11)
                  .fontWeight(this.hostEnv === envOpt ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(
                    this.hostEnv === envOpt
                      ? (envOpt === 'prod' ? '#11111B' : this.envColor(envOpt))
                      : '#7F849C'
                  )
                  .backgroundColor(
                    this.hostEnv === envOpt
                      ? (envOpt === 'prod' ? '#F38BA8' : '#26293D')
                      : Color.Transparent
                  )
                  .borderRadius(7)
                  .onClick(() => { this.hostEnv = envOpt; })
              })
            }
            .width('100%')
            .padding(3)
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#26283A', radius: 9 })

            // Row 1.6: tmux mode
            Row({ space: 2 }) {
              ForEach(['none', 'auto', 'ask'] as TmuxConnectMode[], (tm: TmuxConnectMode) => {
                Button(
                  tm === 'none' ? '普通 Shell' : (tm === 'auto' ? '+tmux 自动接入' : '+tmux 弹出选单'),
                  { type: ButtonType.Normal, stateEffect: false }
                )
                  .layoutWeight(1)
                  .height(26)
                  .padding(0)
                  .fontSize(10)
                  .fontWeight(this.tmuxMode === tm ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.tmuxMode === tm ? '#94E2D5' : '#7F849C')
                  .backgroundColor(this.tmuxMode === tm ? '#22363A' : Color.Transparent)
                  .borderRadius(7)
                  .onClick(() => { this.tmuxMode = tm; })
              })
            }
            .width('100%')
            .padding(3)
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#26283A', radius: 9 })

            if (this.tmuxMode === 'auto') {
              TextInput({ placeholder: '默认 tmux 会话名（留空接入首个或新建 main）', text: this.tmuxSessionName })
                .width('100%')
                .height(34)
                .fontSize(12)
                .fontColor('#E2E8F8')
                .placeholderColor('#6C7086')
                .backgroundColor('#161724')
                .border({ width: 1, color: '#2A2C3E', radius: 9 })
                .onChange((v) => { this.tmuxSessionName = v; })
            }

            // Alias + Group
            Row({ space: 8 }) {
              TextInput({ placeholder: '别名（如 GPU 算力机）', text: this.aliasName })
                .layoutWeight(3)
                .height(34)
                .fontSize(12)
                .fontColor('#E2E8F8')
                .placeholderColor('#6C7086')
                .backgroundColor('#161724')
                .border({ width: 1, color: '#2A2C3E', radius: 9 })
                .onChange((v) => { this.aliasName = v; })

              TextInput({ placeholder: '分组（如 实验室）', text: this.hostGroup })
                .layoutWeight(2)
                .height(34)
                .fontSize(12)
                .fontColor('#E2E8F8')
                .placeholderColor('#6C7086')
                .backgroundColor('#161724')
                .border({ width: 1, color: '#2A2C3E', radius: 9 })
                .onChange((v) => { this.hostGroup = v; })
            }

            // Host + Port
            Row({ space: 8 }) {
              TextInput({ placeholder: '主机地址 / IP', text: this.host })
                .layoutWeight(3)
                .height(34)
                .fontSize(12)
                .fontColor('#E2E8F8')
                .placeholderColor('#6C7086')
                .backgroundColor('#161724')
                .border({ width: 1, color: '#2A2C3E', radius: 9 })
                .onChange((v) => { this.host = v; })

              TextInput({ placeholder: '22', text: this.port })
                .layoutWeight(1)
                .height(34)
                .fontSize(12)
                .fontColor('#E2E8F8')
                .backgroundColor('#161724')
                .border({ width: 1, color: '#2A2C3E', radius: 9 })
                .onChange((v) => { this.port = v; })
            }

            // Username + Password
            Row({ space: 8 }) {
              TextInput({ placeholder: '用户名', text: this.username })
                .layoutWeight(1)
                .height(34)
                .fontSize(12)
                .fontColor('#E2E8F8')
                .placeholderColor('#6C7086')
                .backgroundColor('#161724')
                .border({ width: 1, color: '#2A2C3E', radius: 9 })
                .onChange((v) => { this.username = v; })

              if (this.authType === 'password') {
                TextInput({
                  placeholder: this.editingId.length > 0 ? '留空保留原密码' : '密码（HUKS 加密）',
                  text: this.password
                })
                  .type(InputType.Password)
                  .layoutWeight(2)
                  .height(34)
                  .fontSize(12)
                  .fontColor('#E2E8F8')
                  .placeholderColor('#6C7086')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 9 })
                  .onChange((v) => { this.password = v; })
              }
            }

            // ProxyJump (-J) bastion selector (SSH mode only, when other saved hosts exist)
            if (this.protocolType === 'ssh' && this.jumpCandidates().length > 0) {
              Column({ space: 4 }) {
                Text('跳板机 ProxyJump (-J · 可选)')
                  .fontColor('#7F849C')
                  .fontSize(10)
                  .width('100%')
                Scroll() {
                  Row({ space: 5 }) {
                    Button('直连', { type: ButtonType.Normal, stateEffect: false })
                      .height(24)
                      .padding({ left: 8, right: 8 })
                      .fontSize(10)
                      .fontColor(this.jumpHostId.length === 0 ? '#11111B' : '#9399B2')
                      .backgroundColor(this.jumpHostId.length === 0 ? '#89B4FA' : '#161724')
                      .border({ width: 1, color: this.jumpHostId.length === 0 ? '#89B4FA' : '#2A2C3E', radius: 6 })
                      .onClick(() => { this.jumpHostId = ''; })

                    ForEach(this.jumpCandidates(), (cand: HostProfile) => {
                      Button(`经由 ${cand.name}`, { type: ButtonType.Normal, stateEffect: false })
                        .height(24)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor(this.jumpHostId === cand.id ? '#11111B' : '#F9E2AF')
                        .backgroundColor(this.jumpHostId === cand.id ? '#F9E2AF' : '#242019')
                        .border({ width: 1, color: this.jumpHostId === cand.id ? '#F9E2AF' : '#4A4028', radius: 6 })
                        .onClick(() => { this.jumpHostId = cand.id; })
                    }, (c: HostProfile) => `jump_${c.id}_${c.name}`)
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }
              .width('100%')
            }

            if (this.authType === 'key') {
              TextArea({
                placeholder: this.editingId.length > 0
                  ? '留空保留原 HUKS 私钥；粘贴新私钥将覆盖...'
                  : '粘贴 OpenSSH / PEM 私钥（HUKS 硬件加密保存）...',
                text: this.privateKeyPem
              })
                .width('100%')
                .height(64)
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#E2E8F8')
                .placeholderColor('#6C7086')
                .backgroundColor('#161724')
                .border({ width: 1, color: '#2A2C3E', radius: 9 })
                .onChange((v) => { this.privateKeyPem = v; })
            }

            Row({ space: 8 }) {
              if (this.editingId.length > 0) {
                Button('仅保存修改', { type: ButtonType.Normal, stateEffect: false })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(12)
                  .fontColor('#CDD6F4')
                  .backgroundColor('#242638')
                  .border({ width: 1, color: '#3B3F5C', radius: 9 })
                  .onClick(() => this.submitForm(false))
              }

              Button(
                this.editingId.length > 0
                  ? '保存并连接'
                  : (this.protocolType === 'mosh' ? '加密保存并 Mosh 连接' : '加密保存并 SSH 连接'),
                { type: ButtonType.Normal, stateEffect: false }
              )
                .layoutWeight(1)
                .height(36)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .backgroundColor('#89B4FA')
                .fontColor('#11111B')
                .borderRadius(9)
                .onClick(() => this.submitForm(true))
            }
            .width('100%')
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: 235 })
        .width('100%')
        .padding(10)
        .backgroundColor('#1B1C2A')
        .border({ width: 1, color: '#282A3D', radius: 12 })
      }
    }
    .width('100%')
  }
}

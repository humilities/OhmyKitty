import { AuthType, HostEnv, HostProfile, ProtocolType, TmuxConnectMode } from '../../model/HostStore';
import { KeyVault } from '../../model/KeyVault';

/**
 * Sprint 4A: Modular Host Manager with Full Host Editing (preserves HUKS secret when left blank)
 * and 2-tap delete confirmation.
 */
@Component
export struct HostManagerPanel {
  @Prop savedHosts: HostProfile[] = [];
  @Prop forceAddForm: boolean = false;

  onConnectHost: (profile: HostProfile) => void = () => {};
  onSaveHost: (profile: HostProfile, connectNow: boolean, rawSecretOverride: string) => void = () => {};
  onDeleteHost: (id: string) => void = () => {};
  onStatusMessage: (msg: string) => void = () => {};

  @State showForm: boolean = false;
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
    this.tmuxMode = 'none';
    this.tmuxSessionName = '';
    this.password = '';
    this.privateKeyPem = '';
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
    this.tmuxMode = item.tmuxMode ?? 'none';
    this.tmuxSessionName = item.tmuxSession ?? '';
    this.password = '';
    this.privateKeyPem = '';
    this.confirmDeleteId = '';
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

  build() {
    Column({ space: 10 }) {
      if (this.savedHosts.length > 0) {
        Row() {
          Text(this.showForm
            ? (this.editingId.length > 0 ? '编辑服务器 · HUKS 加密保存' : '新建服务器 · HUKS 加密保存')
            : '已保存服务器 · HUKS 硬件加密')
            .fontColor('#6C7086')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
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
              if (this.showForm) {
                this.showForm = false;
                this.editingId = '';
              } else {
                this.startNewHost();
              }
            })
        }
        .width('100%')
      }

      if (!this.showForm && this.savedHosts.length > 0) {
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.savedHosts, (item: HostProfile) => {
              Row({ space: 6 }) {
                Column({ space: 3 }) {
                  Row({ space: 5 }) {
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
                  Text(`${item.username}@${item.host}:${item.port} · ${item.authType === 'key' ? '私钥' : '密码'}`)
                    .fontColor('#7F849C')
                    .fontSize(11)
                    .fontFamily('monospace')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button($r('app.string.btn_connect'), { type: ButtonType.Normal, stateEffect: false })
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#11111B')
                  .backgroundColor('#89B4FA')
                  .borderRadius(7)
                  .onClick(() => this.onConnectHost(item))

                Button($r('app.string.btn_edit'), { type: ButtonType.Normal, stateEffect: false })
                  .height(28)
                  .padding({ left: 8, right: 8 })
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
                  .padding({ left: this.confirmDeleteId === item.id ? 7 : 8, right: this.confirmDeleteId === item.id ? 7 : 8 })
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
              .padding(9)
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 10 })
            }, (item: HostProfile) => `${item.id}_${item.name}_${item.host}_${item.port}_${item.env}_${item.protocol}_${item.tmuxMode}`)
          }
        }
        .constraintSize({ maxHeight: 195 })
      }

      if (this.showForm || this.savedHosts.length === 0) {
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

          // Alias
          TextInput({ placeholder: '别名（可选，例如：开发环境 / 生产服务器）', text: this.aliasName })
            .width('100%')
            .height(34)
            .fontSize(12)
            .fontColor('#E2E8F8')
            .placeholderColor('#6C7086')
            .backgroundColor('#161724')
            .border({ width: 1, color: '#2A2C3E', radius: 9 })
            .onChange((v) => { this.aliasName = v; })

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

          if (this.authType === 'key') {
            TextArea({
              placeholder: this.editingId.length > 0
                ? '留空保留原 HUKS 私钥；粘贴新私钥将覆盖...'
                : '粘贴 OpenSSH / PEM 私钥（HUKS 硬件加密保存）...',
              text: this.privateKeyPem
            })
              .width('100%')
              .height(68)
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
        .width('100%')
        .padding(10)
        .backgroundColor('#1B1C2A')
        .border({ width: 1, color: '#282A3D', radius: 12 })
      }
    }
    .width('100%')
  }
}

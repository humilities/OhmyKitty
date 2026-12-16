interface GuideFeatureItem {
  title: string;
  desc: string;
  tag: string;
  accent: string;
}

interface FaqItem {
  q: string;
  a: string;
}

type GuideSectionId = 'core' | 'net' | 'ai' | 'harmony' | 'faq';

/**
 * v1.0.0 Flagship First-Launch Interactive Feature Guide (Obsidian Glass).
 * Mirrors the built-in local shell `man ohmykitty` manual so users can explore all
 * capabilities visually on first launch or reopen anytime from Settings / Command Palette.
 */
@Component
export struct OnboardingSheet {
  @Prop isLandscape: boolean = false;
  @State activeSection: GuideSectionId = 'core';

  onAddFirstHost: () => void = () => {};
  onRunManManual: () => void = () => {};
  onRunDemo: () => void = () => {};
  onDismiss: () => void = () => {};

  private readonly coreItems: GuideFeatureItem[] = [
    {
      title: '3 秒续工作首页 & T1 控制台',
      desc: '首页一键恢复上次多标签工作区、项目工作区与最近远端文件；底栏 T1 固定顶栏与 7 标签，打开任意子界面返回后均精准回到原标签。',
      tag: '工作流',
      accent: '#89B4FA'
    },
    {
      title: '多行加密编辑器 (✎) & 精准触控板 (⊹)',
      desc: '输入长中文命令或 AI Prompt 时自动 HUKS 硬件加密保存草稿；四向滑动触控板微调 Neovim / Shell 光标，底栏支持左手/居中/右手贴边。',
      tag: '输入体验',
      accent: '#CBA6F7'
    },
    {
      title: '全局搜索 (⌘) · 命令分块 · 脱敏快照',
      desc: '单框搜项目/会话/主机/文件/草稿/设置；Warp 风格命令分块可折叠复制；Carbon 快照支持一键隐藏 IP / Token 安全分享。',
      tag: '生产力',
      accent: '#94E2D5'
    }
  ];

  private readonly netItems: GuideFeatureItem[] = [
    {
      title: '后量子 SSHv2 & 2FA / OTP 验证',
      desc: '纯 Rust 零 unsafe 协议栈（russh 0.66），默认协商 mlkem768x25519 后量子密钥交换；支持密码、HUKS 私钥、生物锁、动态验证码与 known_hosts 管理。',
      tag: '安全',
      accent: '#A6E3A1'
    },
    {
      title: '5 跳 ProxyJump & -L / -R / -D 全功能隧道',
      desc: '主机间链式绑定最多 5 跳跳板机（每跳独立 TOFU 校验）；转发页支持本地预览 (-L)、反向映射 (-R) 与纯 Rust RFC 1928 动态 SOCKS5 (-D)。',
      tag: '隧道网',
      accent: '#89B4FA'
    },
    {
      title: 'Mosh 弱网漫游 · 预测回显 · 3s 自动降级',
      desc: 'AES-128-OCB3 加密 UDP 同步，Wi-Fi/5G 切换不断线；高延迟自动开启本地预测回显；校园/企业网拦截 UDP 时 3 秒自动提示切回 SSH。',
      tag: '弱网',
      accent: '#FAB387'
    }
  ];

  private readonly aiItems: GuideFeatureItem[] = [
    {
      title: 'AI CLI 会话发现 & 桌面尺寸保护',
      desc: '自动扫描远端 tmux 中的 Claude / Codex / Gemini(agy) / OpenCode / Aider；自动继承 Linux 桌面 Keyring 免重复登录，并保护电脑大屏不被挤窄。',
      tag: 'AI 台',
      accent: '#CBA6F7'
    },
    {
      title: '文件级 Git Diff 审查 & 基准对比',
      desc: '按未暂存/已暂存/未追踪分组，按需加载单文件 Diff，支持点击行号直跳 SFTP 编辑器、选块问 AI 与「记基准」前后变更对比。',
      tag: '审查',
      accent: '#A6E3A1'
    },
    {
      title: 'Prompt 模板库 · 阅读模式 · 传图 & OSC 99',
      desc: '内置 6 套变量模板并可附带 Git/终端上下文；原生 Markdown 阅读长回复；相册传图自动填 @路径；系统通知排队点击直达原窗格。',
      tag: '接力',
      accent: '#F9E2AF'
    }
  ];

  private readonly harmonyItems: GuideFeatureItem[] = [
    {
      title: '64 KB 分块流式 SFTP 传输中心',
      desc: '多选最多 10 文件异步分块上传/下载，通知栏实时进度条、断点续传、冲突红绿 Diff 原子写，支持路径面包屑、收藏夹与原生预览 PDF/DOCX。',
      tag: 'SFTP',
      accent: '#94E2D5'
    },
    {
      title: '桌面服务卡片 & 系统分享菜单',
      desc: '长按图标添加 2×2 / 2×4 鸿蒙桌面卡片一键续工作；图库/文件/浏览器/微信「分享到 OhmyKitty」直接上传远端或填入 AI Prompt。',
      tag: '生态',
      accent: '#89B4FA'
    },
    {
      title: '折叠悬停触控 & 加密换机迁移',
      desc: '折叠屏半折叠/手动开启悬停模式（上屏终端 + 下屏触控板）；换机备份强制剥离密码与私钥，支持可选口令加密与一键脱敏诊断报告。',
      tag: '跨设备',
      accent: '#A6E3A1'
    }
  ];

  private readonly faqs: FaqItem[] = [
    {
      q: '如何在终端内随时再次查阅完整功能手册？',
      a: '在本地 Shell 直接输入 man ohmykitty（支持 TAB 自动补全专题：man ssh / man mosh / man ai / man sftp / man tmux / man omk / man keys / man harmony），或随时在「T1 → 设置 → 功能说明」重新打开本指南。'
    },
    {
      q: 'SSH 和 Mosh 有什么区别？',
      a: 'SSH 基于 TCP，适合稳定网络、-R 反向转发和直连 SFTP；Mosh 基于 UDP 加密同步，地铁/切网/熄屏不断线，且 OhmyKitty 已为 Mosh 自动提供 SFTP / tmux / -L / -D 的 SSH 侧信道。'
    },
    {
      q: '为什么推荐在服务器配合 tmux 使用？',
      a: 'SSH 断线重连会开新 Shell；配合 tmux 后，手机彻底退后台或关机也不影响远端编译、Neovim 和 AI 编程会话，回来一键无损接管。'
    },
    {
      q: '已保存密码和私钥安全吗？',
      a: '全部敏感凭据经鸿蒙 HUKS 硬件安全芯片加密存储，支持生物识别锁；配置备份默认强制剥离一切密码与私钥，永不明文落盘或写入日志。'
    }
  ];

  private currentItems(): GuideFeatureItem[] {
    if (this.activeSection === 'net') return this.netItems;
    if (this.activeSection === 'ai') return this.aiItems;
    if (this.activeSection === 'harmony') return this.harmonyItems;
    return this.coreItems;
  }

  build() {
    Column({ space: 10 }) {
      // Header
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('OhmyKitty v1.0 功能说明')
              .fontColor('#EEF2FF')
              .fontSize(14.5)
              .fontWeight(FontWeight.Bold)
            Text('man ohmykitty')
              .fontColor('#94E2D5')
              .fontSize(9.5)
              .fontFamily('monospace')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor('#152429')
              .border({ width: 1, color: '#27464F', radius: 5 })
          }
          Text('鸿蒙原生 GPU 远程开发工作台 · 完整手册已同步内置于本地 Shell man 命令')
            .fontColor('#8C94B0')
            .fontSize(10.5)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(26)
          .height(26)
          .padding(0)
          .fontSize(11)
          .fontColor('#9399B2')
          .backgroundColor('#1A1D2D')
          .border({ width: 1, color: '#2D324A', radius: 7 })
          .onClick(() => this.onDismiss())
      }
      .width('100%')

      // Recessed 5-Section Guide Tabs
      Scroll() {
        Row({ space: 4 }) {
          ForEach([
            ['core', '终端与交互'],
            ['net', 'SSH / Mosh'],
            ['ai', 'AI 与 tmux'],
            ['harmony', 'SFTP 与鸿蒙'],
            ['faq', 'FAQ']
          ], (pair: string[]) => {
            Button(pair[1], { type: ButtonType.Normal, stateEffect: false })
              .height(27)
              .padding({ left: 10, right: 10 })
              .fontSize(10.5)
              .fontWeight(this.activeSection === pair[0] ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeSection === pair[0] ? '#EEF2FF' : '#858CA6')
              .backgroundColor(this.activeSection === pair[0] ? '#262B42' : Color.Transparent)
              .border({
                width: this.activeSection === pair[0] ? 1 : 0,
                color: '#3F476E',
                radius: 7
              })
              .onClick(() => {
                this.activeSection = pair[0] as GuideSectionId;
              })
          }, (pair: string[]) => pair[0])
        }
        .padding(3)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .backgroundColor('#0F111B')
      .border({ width: 1, color: '#23273B', radius: 9 })

      // Scrollable Top-Aligned Feature / FAQ Cards
      Scroll() {
        Column({ space: 8 }) {
          if (this.activeSection === 'faq') {
            ForEach(this.faqs, (item: FaqItem) => {
              Column({ space: 4 }) {
                Text(item.q)
                  .fontColor('#F9E2AF')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .width('100%')
                Text(item.a)
                  .fontColor('#C6CEE8')
                  .fontSize(10.5)
                  .lineHeight(16.5)
                  .width('100%')
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#161826')
              .border({ width: 1, color: '#262A3E', radius: 10 })
            }, (item: FaqItem) => item.q)
          } else {
            ForEach(this.currentItems(), (item: GuideFeatureItem) => {
              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  Row()
                    .width(6)
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor(item.accent)
                  Text(item.title)
                    .fontColor('#EEF2FF')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Bold)
                    .layoutWeight(1)
                  Text(item.tag)
                    .fontColor(item.accent)
                    .fontSize(9)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .backgroundColor('#11131F')
                    .border({ width: 1, color: '#262A3E', radius: 5 })
                }
                .width('100%')

                Text(item.desc)
                  .fontColor('#B2B9D4')
                  .fontSize(10.5)
                  .lineHeight(16.5)
                  .width('100%')
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#161826')
              .border({ width: 1, color: '#262A3E', radius: 10 })
            }, (item: GuideFeatureItem) => item.title)
          }
        }
        .width('100%')
        .padding({ bottom: 4 })
      }
      .align(Alignment.TopStart)
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Off)
      .width('100%')
      .constraintSize({ maxHeight: this.isLandscape ? 145 : 275 })

      // Action Footer
      Row({ space: 6 }) {
        Button('终端看 man', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(33)
          .fontSize(11)
          .fontColor('#94E2D5')
          .backgroundColor('#152429')
          .border({ width: 1, color: '#2A4A52', radius: 9 })
          .onClick(() => this.onRunManManual())

        Button('添加主机', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(33)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor('#11111B')
          .backgroundColor('#89B4FA')
          .borderRadius(9)
          .onClick(() => this.onAddFirstHost())

        Button('开始使用', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(33)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor('#11111B')
          .backgroundColor('#CBA6F7')
          .borderRadius(9)
          .onClick(() => this.onDismiss())
      }
      .width('100%')
    }
    .width(this.isLandscape ? '80%' : '92%')
    .constraintSize({ maxWidth: 560 })
    .margin({ top: this.isLandscape ? 12 : 48 })
    .padding(14)
    .backgroundColor('#F8121420')
    .border({ width: 1, color: '#383E5C', radius: 18 })
    .shadow({ radius: 34, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}

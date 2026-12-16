import { CommandSnippet, HostProfile } from '../../model/HostStore';
import { ProjectWorkspace, RecentFileRecord } from '../../model/ProjectStore';
import { DraftMeta } from '../../services/DraftStore';
import { AiAlertItem } from '../../services/AiNotifier';

export interface SearchTabEntry {
  id: number;
  displayNum: number;
  label: string;
  hostName: string;
}

export interface PaletteAction {
  id: string;
  category: string;
  title: string;
  subtitle: string;
  accent: string;
  kind: 'project' | 'host' | 'tab' | 'recent_file' | 'draft' | 'snippet' | 'theme' | 'setting' | 'action';
  payload: string;
}

/**
 * Sprint 4A + UX-2: Unified Global Search (Command Palette 2.0).
 * Single search box across Projects, Hosts, Open Sessions, Recent SFTP Files,
 * Unsaved Drafts, AI Alerts, Snippets, Themes, Settings, and Workbench Actions.
 */
@Component
export struct CommandPalette {
  @Prop projects: ProjectWorkspace[] = [];
  @Prop hosts: HostProfile[] = [];
  @Prop snippets: CommandSnippet[] = [];
  @Prop openTabs: SearchTabEntry[] = [];
  @Prop recentFiles: RecentFileRecord[] = [];
  @Prop drafts: DraftMeta[] = [];
  @Prop aiAlerts: AiAlertItem[] = [];
  @Prop activeCwd: string = '';
  @Prop isLandscape: boolean = false;

  onExecute: (action: PaletteAction) => void = () => {};
  onClose: () => void = () => {};

  @State query: string = '';

  private hostNameById(hostId: string): string {
    const found = this.hosts.find((h: HostProfile) => h.id === hostId);
    return found ? found.name : '主机';
  }

  private buildAllItems(): PaletteAction[] {
    const items: PaletteAction[] = [];

    // 1. Project Workspaces (highest priority when searching!)
    for (let i = 0; i < this.projects.length; i++) {
      const p = this.projects[i];
      items.push({
        id: `proj_${p.id}`,
        category: '项目',
        title: p.name,
        subtitle: `${this.hostNameById(p.hostId)} · ${p.workDir}${p.tmuxSession ? ` · tmux:${p.tmuxSession}` : ''}`,
        accent: p.accentColor || '#CBA6F7',
        kind: 'project',
        payload: p.id
      });
    }

    // 2. Active Open Sessions / Tabs
    for (let i = 0; i < this.openTabs.length; i++) {
      const t = this.openTabs[i];
      items.push({
        id: `tab_${t.id}`,
        category: '会话',
        title: `切换到 #${t.displayNum} ${t.label}`,
        subtitle: t.hostName.length > 0 ? `活动远程会话 · ${t.hostName}` : '本地终端标签',
        accent: '#94E2D5',
        kind: 'tab',
        payload: `${t.id}`
      });
    }

    // 3. Saved Hosts
    for (let i = 0; i < this.hosts.length; i++) {
      const h = this.hosts[i];
      items.push({
        id: `host_${h.id}`,
        category: h.env === 'prod' ? 'PROD 主机' : '主机',
        title: `连接 ${h.name}`,
        subtitle: `${(h.protocol ?? 'ssh').toUpperCase()} · ${h.username}@${h.host}:${h.port}`,
        accent: h.env === 'prod' ? '#F38BA8' : '#89B4FA',
        kind: 'host',
        payload: h.id
      });
    }

    // 4. Core Workbench Actions
    items.push({
      id: 'act_home',
      category: '导航',
      title: '打开 OhmyKitty 首页（3 秒续工作）',
      subtitle: '继续上次工作、项目工作区、常用设备与最近文件',
      accent: '#89B4FA',
      kind: 'action',
      payload: 'open_home'
    });
    items.push({
      id: 'act_new_project',
      category: '项目',
      title: '新建项目工作区（Project Workspace）',
      subtitle: '绑定主机、默认目录、tmux、AI 工具与预览端口',
      accent: '#CBA6F7',
      kind: 'action',
      payload: 'create_project'
    });
    items.push({
      id: 'act_ai',
      category: '工作台',
      title: '打开 AI 工作台（Claude / Codex / Gemini）',
      subtitle: '扫描远端 AI 会话、一键进入、脱离 tmux 与通知配置',
      accent: '#CBA6F7',
      kind: 'action',
      payload: 'open_ai'
    });
    items.push({
      id: 'act_ai_alerts',
      category: 'AI',
      title: `打开 AI 消息中心（${this.aiAlerts.length} 条通知）`,
      subtitle: '查看所有等待确认/已完成提醒并一键定位会话',
      accent: '#FAB387',
      kind: 'action',
      payload: 'open_ai_alerts'
    });
    items.push({
      id: 'act_draft_center',
      category: '草稿',
      title: `打开未保存草稿中心（${this.drafts.length} 条）`,
      subtitle: '浏览、恢复、导出或清理 HUKS 加密草稿',
      accent: '#89B4FA',
      kind: 'action',
      payload: 'open_draft_center'
    });
    items.push({
      id: 'act_tmux',
      category: '工作台',
      title: '打开 tmux 图形化会话管理',
      subtitle: '新建 / 加入 / 只读观察 / 保护桌面尺寸',
      accent: '#94E2D5',
      kind: 'action',
      payload: 'open_tmux'
    });
    items.push({
      id: 'act_sftp',
      category: '工作台',
      title: this.activeCwd.length > 0 ? `打开 SFTP 文件浏览（${this.activeCwd}）` : '打开 SFTP 远程文件浏览器',
      subtitle: '预览、编辑、上传、新建与双向路径联动',
      accent: '#89B4FA',
      kind: 'action',
      payload: 'open_sftp'
    });
    items.push({
      id: 'act_backup',
      category: '迁移',
      title: '换机迁移 · 配置备份恢复与脱敏诊断',
      subtitle: '安全导出/导入主机、项目、片段与 Prompt 模板（自动剥离私钥）',
      accent: '#A6E3A1',
      kind: 'action',
      payload: 'open_backup'
    });
    items.push({
      id: 'act_fold_hover',
      category: '适配',
      title: '切换折叠屏悬停触控模式（上屏终端 / 下屏触控板）',
      subtitle: '适配折叠屏半折叠悬停与 MatePad 大屏操作体验',
      accent: '#94E2D5',
      kind: 'action',
      payload: 'toggle_fold_hover'
    });
    items.push({
      id: 'act_crypto_info',
      category: '安全',
      title: '查看当前连接加密套件与后量子 KEX 详情',
      subtitle: 'Inspect SSHv2 / ML-KEM-768 / ChaCha20 / Mosh OCB3 与跳板跳数',
      accent: '#F9E2AF',
      kind: 'action',
      payload: 'show_crypto_info'
    });
    items.push({
      id: 'act_feature_guide',
      category: '手册',
      title: '打开 OhmyKitty v1.0 功能说明（同 man ohmykitty）',
      subtitle: '交互式查看全量功能、快捷键、AI 工作台与鸿蒙生态指南',
      accent: '#CBA6F7',
      kind: 'action',
      payload: 'open_feature_guide'
    });
    items.push({
      id: 'act_prompt',
      category: '输入',
      title: '打开多行命令 / AI Prompt 编辑器',
      subtitle: '支持中文长提示词、语音输入与加密草稿',
      accent: '#CBA6F7',
      kind: 'action',
      payload: 'open_editor'
    });
    items.push({
      id: 'act_prompt_lib',
      category: 'AI',
      title: '打开 AI Prompt 模板库（支持变量与上下文预览）',
      subtitle: '代码审查 / 排错 / 写测试 / Commit，自动附加 Git 与终端输出',
      accent: '#CBA6F7',
      kind: 'action',
      payload: 'open_prompt_library'
    });
    items.push({
      id: 'act_reading_mode',
      category: '阅读',
      title: '打开 AI 原生 Markdown 阅读模式',
      subtitle: '独立排版、代码块单独复制、表格横滚与字号缩放',
      accent: '#94E2D5',
      kind: 'action',
      payload: 'open_reading_mode'
    });
    items.push({
      id: 'act_cmd_blocks',
      category: '终端',
      title: '打开命令分块视图（Warp 风格命令卡片）',
      subtitle: '按命令折叠输出、独立复制命令/输出、收藏片段或生成快照',
      accent: '#A6E3A1',
      kind: 'action',
      payload: 'open_command_blocks'
    });
    items.push({
      id: 'act_snapshot',
      category: '分享',
      title: '生成终端快照 & 一键脱敏分享（Carbon 风格）',
      subtitle: '自动遮罩 IP / Token / 密钥，支持主题边框与 Markdown 导出',
      accent: '#F9E2AF',
      kind: 'action',
      payload: 'open_snapshot'
    });
    items.push({
      id: 'act_transfers',
      category: '文件',
      title: '打开文件传输中心（批量上传 / 进度 / 断点续传）',
      subtitle: '64 KB 分块异步流式传输，支持暂停取消与续传',
      accent: '#89B4FA',
      kind: 'action',
      payload: 'open_transfer_center'
    });
    items.push({
      id: 'act_timeline',
      category: '项目',
      title: '查看项目任务时间线（Task Timeline）',
      subtitle: '按时间回溯连接、AI 任务、Prompt、文件编辑与 Git 审查记录',
      accent: '#F9E2AF',
      kind: 'action',
      payload: 'open_timeline'
    });
    items.push({
      id: 'act_git_diff',
      category: 'AI / Git',
      title: '查看远端 Git Diff（审查代码改动）',
      subtitle: '红绿 Diff 审查 + 一键问 AI Review',
      accent: '#A6E3A1',
      kind: 'action',
      payload: 'open_git_diff'
    });
    items.push({
      id: 'act_upload_img',
      category: 'AI',
      title: '手机选图上传远端并插入 AI Prompt',
      subtitle: '上传真机截图至服务器并自动填入 @路径',
      accent: '#F9E2AF',
      kind: 'action',
      payload: 'upload_image_ai'
    });
    items.push({
      id: 'act_trackpad',
      category: '输入',
      title: '打开局部光标触控板（⊹）',
      subtitle: '四向滑动精准移动终端/Neovim 光标',
      accent: '#94E2D5',
      kind: 'action',
      payload: 'open_trackpad'
    });
    items.push({
      id: 'act_search',
      category: '终端',
      title: '终端全文回滚搜索（支持正则与中文）',
      subtitle: '独立 GPU 高亮层，退出还原阅读位置',
      accent: '#F9E2AF',
      kind: 'action',
      payload: 'open_search'
    });
    items.push({
      id: 'act_fwd',
      category: '网络',
      title: '端口转发管理（-L 隧道与开发预览）',
      subtitle: '查看活跃隧道、停止转发或新建本地映射',
      accent: '#A6E3A1',
      kind: 'action',
      payload: 'open_forward'
    });
    items.push({
      id: 'act_monitor',
      category: '运维',
      title: '查看服务器状态监控（CPU / RAM / GPU）',
      subtitle: '轻量只读采集远端负载、内存、磁盘与显存',
      accent: '#94E2D5',
      kind: 'action',
      payload: 'open_server_monitor'
    });
    items.push({
      id: 'act_font_test',
      category: '显示',
      title: '字体对齐 · 缺字测试与挖孔边距校准',
      subtitle: '2:1 中英网格测试、Nerd Font 图标、安全区微调',
      accent: '#CBA6F7',
      kind: 'action',
      payload: 'open_font_test'
    });
    items.push({
      id: 'act_diag',
      category: '诊断',
      title: 'GPU 性能诊断与真机回归自检清单',
      subtitle: '实时帧耗时（ms）、网格尺寸与 T01–T38 验收表',
      accent: '#A6E3A1',
      kind: 'action',
      payload: 'open_diagnostics'
    });
    items.push({
      id: 'act_swap_pane',
      category: '分屏',
      title: '交换左右 / 上下分屏窗格位置',
      subtitle: '保留会话状态，即时互换两块窗格',
      accent: '#89B4FA',
      kind: 'action',
      payload: 'swap_split_panes'
    });
    items.push({
      id: 'act_split_h',
      category: '分屏',
      title: '左右分屏（Horizontal Split）',
      subtitle: '双窗格并行终端，拖动分割条调整比例',
      accent: '#89B4FA',
      kind: 'action',
      payload: 'split_h'
    });
    items.push({
      id: 'act_split_v',
      category: '分屏',
      title: '上下分屏（Vertical Split）',
      subtitle: '竖屏手机友好的上下双终端布局',
      accent: '#89B4FA',
      kind: 'action',
      payload: 'split_v'
    });
    items.push({
      id: 'act_rotate',
      category: '视图',
      title: '切换横屏 / 竖屏方向',
      subtitle: '立即翻转并保持陀螺仪自动感应',
      accent: '#94E2D5',
      kind: 'action',
      payload: 'toggle_orientation'
    });
    items.push({
      id: 'act_guide',
      category: '帮助',
      title: '打开新手指南 & 常见问答',
      subtitle: 'SSH vs Mosh、TOFU、tmux 与移动端 Neovim',
      accent: '#F9E2AF',
      kind: 'action',
      payload: 'open_guide'
    });

    // 5. Recent SFTP Files
    for (let i = 0; i < this.recentFiles.length; i++) {
      const f = this.recentFiles[i];
      items.push({
        id: `file_${f.id}`,
        category: '文件',
        title: f.remotePath,
        subtitle: `最近文件 · ${f.hostName}`,
        accent: '#94E2D5',
        kind: 'recent_file',
        payload: f.id
      });
    }

    // 6. Unsaved Drafts
    for (let i = 0; i < this.drafts.length; i++) {
      const d = this.drafts[i];
      items.push({
        id: `draft_${d.key}`,
        category: '草稿',
        title: d.targetLabel,
        subtitle: `${d.kind === 'sftp' ? 'SFTP 草稿' : 'Prompt 草稿'} · ${d.hostLabel} · ${d.charCount} 字`,
        accent: '#F9E2AF',
        kind: 'draft',
        payload: d.key
      });
    }

    // 7. Searchable Settings Entries (so users never lose any setting!)
    const settingsEntries: string[][] = [
      ['open_settings', '启动页面设置（首页 / 上次工作区 / 主机 / AI / 终端）', '设置打开 App 后的默认落地页'],
      ['open_known_hosts', '已信任主机指纹管理（known_hosts）', '查看或撤销已保存的 SSH/Mosh 服务器 SHA-256 指纹'],
      ['open_settings', '草稿隐私策略（HUKS 加密 / 仅内存 / 关闭）', '控制 Prompt 与 SFTP 未保存草稿的存储方式'],
      ['open_settings', '屏幕旋转与陀螺仪方向策略', '跟随陀螺仪 / 锁定横屏 / 锁定竖屏 / 记住上次'],
      ['open_settings', '界面语言设置（简中 / 繁中 / English）', '应用内切换显示语言'],
      ['open_settings', '生物识别锁（面容 / 指纹解锁 SSH 凭据）', '连接服务器前要求生物认证'],
      ['open_settings', 'Neovim 预设与 Leader 键配置', 'LazyVim / AstroNvim / NvChad / Vim 快捷栏适配'],
      ['open_kitty_conf', '导入 kitty.conf 自定义配色主题', '粘贴桌面 Kitty 配置即时应用色板']
    ];
    for (let i = 0; i < settingsEntries.length; i++) {
      const se = settingsEntries[i];
      items.push({
        id: `set_${i}_${se[0]}`,
        category: '设置',
        title: se[1],
        subtitle: se[2],
        accent: '#BAC2DE',
        kind: 'setting',
        payload: se[0]
      });
    }

    // 8. Command Snippets
    for (let i = 0; i < this.snippets.length; i++) {
      const s = this.snippets[i];
      items.push({
        id: `snip_${s.id}`,
        category: '片段',
        title: s.label,
        subtitle: s.command.trim(),
        accent: '#A6E3A1',
        kind: 'snippet',
        payload: s.command
      });
    }

    // 9. Built-in Themes
    const themeList: string[][] = [
      ['catppuccin', 'Catppuccin Mocha', '#CBA6F7'],
      ['dracula', 'Dracula', '#FF79C6'],
      ['tokyo-night', 'Tokyo Night', '#7AA2F7'],
      ['nord', 'Nord', '#88C0D0'],
      ['gruvbox', 'Gruvbox', '#FE8019']
    ];
    for (let i = 0; i < themeList.length; i++) {
      const t = themeList[i];
      items.push({
        id: `theme_${t[0]}`,
        category: '主题',
        title: `切换主题：${t[1]}`,
        subtitle: t[0],
        accent: t[2],
        kind: 'theme',
        payload: t[0]
      });
    }

    return items;
  }

  private filteredItems(): PaletteAction[] {
    const all = this.buildAllItems();
    const q = this.query.trim().toLowerCase();
    if (!q) {
      return all.slice(0, 16);
    }
    return all.filter((it: PaletteAction) =>
      it.title.toLowerCase().includes(q) ||
      it.subtitle.toLowerCase().includes(q) ||
      it.category.toLowerCase().includes(q)
    ).slice(0, 24);
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('⌘')
          .fontColor('#B4BEFE')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
        TextInput({ placeholder: '全局搜索：项目、主机、会话、文件、草稿、设置、片段...', text: this.query })
          .layoutWeight(1)
          .height(36)
          .padding({ left: 10, right: 10, top: 0, bottom: 0 })
          .fontSize(12)
          .fontColor('#EDF1FF')
          .placeholderColor('#636B87')
          .backgroundColor('#0C0E17')
          .border({ width: 1, color: '#2C324A', radius: 10 })
          .onChange((v: string) => {
            this.query = v;
          })
        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(32)
          .height(32)
          .padding(0)
          .fontSize(12)
          .fontColor('#9EA7C4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 9 })
          .onClick(() => this.onClose())
      }
      .width('100%')

      // Quick-Access 4-chip strip
      if (this.query.trim().length === 0) {
        Row({ space: 6 }) {
          Button('⌂ 首页', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(28)
            .padding(0)
            .fontSize(10)
            .fontColor('#89B4FA')
            .backgroundColor('#1A233A')
            .border({ width: 1, color: '#31446E', radius: 8 })
            .onClick(() => this.onExecute({
              id: 'q_home', category: '导航', title: '首页', subtitle: '', accent: '#89B4FA', kind: 'action', payload: 'open_home'
            }))

          Button('⌕ 搜索', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(28)
            .padding(0)
            .fontSize(10)
            .fontColor('#F9E2AF')
            .backgroundColor('#23211B')
            .border({ width: 1, color: '#453F2B', radius: 8 })
            .onClick(() => this.onExecute({
              id: 'q_search', category: '终端', title: '搜索', subtitle: '', accent: '#F9E2AF', kind: 'action', payload: 'open_search'
            }))

          Button('⊹ 触控板', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(28)
            .padding(0)
            .fontSize(10)
            .fontColor('#94E2D5')
            .backgroundColor('#18262A')
            .border({ width: 1, color: '#2C4A52', radius: 8 })
            .onClick(() => this.onExecute({
              id: 'q_trackpad', category: '输入', title: '触控板', subtitle: '', accent: '#94E2D5', kind: 'action', payload: 'open_trackpad'
            }))

          Button('◎ 状态', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(28)
            .padding(0)
            .fontSize(10)
            .fontColor('#A6E3A1')
            .backgroundColor('#172920')
            .border({ width: 1, color: '#2B4E3B', radius: 8 })
            .onClick(() => this.onExecute({
              id: 'q_mon', category: '运维', title: '监控', subtitle: '', accent: '#A6E3A1', kind: 'action', payload: 'open_server_monitor'
            }))
        }
        .width('100%')
      }

      Scroll() {
        Column({ space: 6 }) {
          ForEach(this.filteredItems(), (item: PaletteAction) => {
            Row({ space: 8 }) {
              Text(item.category)
                .fontColor(item.accent)
                .fontSize(9)
                .fontWeight(FontWeight.Medium)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .backgroundColor('#11131E')
                .border({ width: 1, color: '#24283B', radius: 6 })

              Column({ space: 2 }) {
                Text(item.title)
                  .fontColor('#EDF1FF')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(item.subtitle)
                  .fontColor('#7A829E')
                  .fontSize(10)
                  .fontFamily('monospace')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .backgroundColor('#191C2B')
            .border({ width: 1, color: '#262B40', radius: 10 })
            .onClick(() => this.onExecute(item))
          }, (it: PaletteAction) => it.id)
        }
      }
      .align(Alignment.TopStart)
      .constraintSize({ maxHeight: this.isLandscape ? 210 : 340 })
    }
    .width('92%')
    .constraintSize({ maxWidth: 540 })
    .margin({ top: this.isLandscape ? 14 : 56 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 18 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}

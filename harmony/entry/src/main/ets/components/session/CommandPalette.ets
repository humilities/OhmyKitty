import { CommandSnippet, HostProfile } from '../../model/HostStore';

export interface PaletteAction {
  id: string;
  category: string;
  title: string;
  subtitle: string;
  accent: string;
  kind: 'host' | 'snippet' | 'theme' | 'action';
  payload: string;
}

/**
 * Sprint 4A: Global Command Palette (VS Code / Kitty style unified quick-jump).
 * Solves T1 drawer crowding by offering instant fuzzy search across Hosts,
 * AI Workbench, tmux, SFTP, Port Forwards, Snippets, Themes, and Terminal Actions.
 */
@Component
export struct CommandPalette {
  @Prop hosts: HostProfile[] = [];
  @Prop snippets: CommandSnippet[] = [];
  @Prop activeCwd: string = '';
  @Prop isLandscape: boolean = false;

  onExecute: (action: PaletteAction) => void = () => {};
  onClose: () => void = () => {};

  @State query: string = '';

  private buildAllItems(): PaletteAction[] {
    const items: PaletteAction[] = [];

    // 1. Core Workbench Actions
    items.push({
      id: 'act_ai',
      category: '工作台',
      title: '打开 AI 工作台（Claude / Codex / Gemini）',
      subtitle: '扫描远端 AI 会话、一键进入与通知配置',
      accent: '#CBA6F7',
      kind: 'action',
      payload: 'open_ai'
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
      id: 'act_prompt',
      category: '输入',
      title: '打开多行命令 / AI Prompt 编辑器',
      subtitle: '支持中文长提示词、语音输入与加密草稿',
      accent: '#CBA6F7',
      kind: 'action',
      payload: 'open_editor'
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
      subtitle: '实时帧耗时（ms）、网格尺寸与 T01–T12 验收表',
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
      id: 'act_ai_alerts',
      category: 'AI',
      title: '打开 AI 消息中心（通知队列与历史）',
      subtitle: '查看所有等待确认/已完成提醒并一键定位会话',
      accent: '#FAB387',
      kind: 'action',
      payload: 'open_ai_alerts'
    });
    items.push({
      id: 'act_draft_center',
      category: '草稿',
      title: '打开未保存草稿中心（Prompt / SFTP）',
      subtitle: '浏览、恢复、导出或清理 HUKS 加密草稿',
      accent: '#89B4FA',
      kind: 'action',
      payload: 'open_draft_center'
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

    // 2. Saved Hosts
    for (const h of this.hosts) {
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

    // 3. Command Snippets
    for (const s of this.snippets) {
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

    // 4. Built-in Themes
    const themeList: string[][] = [
      ['catppuccin', 'Catppuccin Mocha', '#CBA6F7'],
      ['dracula', 'Dracula', '#FF79C6'],
      ['tokyo-night', 'Tokyo Night', '#7AA2F7'],
      ['nord', 'Nord', '#88C0D0'],
      ['gruvbox', 'Gruvbox', '#FE8019']
    ];
    for (const t of themeList) {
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
      return all.slice(0, 14);
    }
    return all.filter((it) =>
      it.title.toLowerCase().includes(q) ||
      it.subtitle.toLowerCase().includes(q) ||
      it.category.toLowerCase().includes(q)
    ).slice(0, 18);
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('⌘')
          .fontColor('#B4BEFE')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
        TextInput({ placeholder: '搜索主机、tmux、AI、SFTP、片段、主题或操作...', text: this.query })
          .layoutWeight(1)
          .height(36)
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

      // Quick-Access 4-chip strip (replaces noisy dock buttons cleanly)
      if (this.query.trim().length === 0) {
        Row({ space: 6 }) {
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
            .fontColor('#89B4FA')
            .backgroundColor('#1A233A')
            .border({ width: 1, color: '#31446E', radius: 8 })
            .onClick(() => this.onExecute({
              id: 'q_mon', category: '运维', title: '监控', subtitle: '', accent: '#89B4FA', kind: 'action', payload: 'open_server_monitor'
            }))

          Button('Aa 字体', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(28)
            .padding(0)
            .fontSize(10)
            .fontColor('#CBA6F7')
            .backgroundColor('#231E34')
            .border({ width: 1, color: '#42365E', radius: 8 })
            .onClick(() => this.onExecute({
              id: 'q_font', category: '显示', title: '字体', subtitle: '', accent: '#CBA6F7', kind: 'action', payload: 'open_font_test'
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
      .constraintSize({ maxHeight: this.isLandscape ? 210 : 340 })
    }
    .width('92%')
    .constraintSize({ maxWidth: 520 })
    .margin({ top: this.isLandscape ? 14 : 60 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 18 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}

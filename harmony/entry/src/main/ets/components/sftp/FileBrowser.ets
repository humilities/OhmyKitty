export interface SftpEntryItem {
  name: string;
  isDir: boolean;
  size: number;
}

/**
 * Sprint 3B: Modular SFTP File Browser with Bidirectional Terminal ↔ SFTP Linking.
 *
 * - Syncs with active pane's OSC 7 `terminalCwd` (one-tap jump to terminal's working directory)
 * - Supports "在此开终端" (`cd '<path>'`) on current folder or any subfolder
 * - Expandable per-entry action bar (tap `⋯` or long-press any file/folder):
 *   Copy Full Path / Insert Path to Terminal / Insert Path into AI Prompt Editor / Download
 */
@Component
export struct FileBrowser {
  @Prop currentPath: string = '.';
  @Prop terminalCwd: string = '';
  @Prop entries: SftpEntryItem[] = [];
  @Prop bookmarks: string[] = [];
  @Prop busy: boolean = false;
  @Prop isRemoteConnected: boolean = false;

  @State expandedEntryName: string = '';
  @State createMode: '' | 'file' | 'dir' = '';
  @State createName: string = '';
  @State renamingEntry: string = '';
  @State renameDraft: string = '';
  @State confirmDeleteEntry: string = '';

  onNavigate: (path: string) => void = () => {};
  onToggleBookmark: (dirPath: string) => void = () => {};
  onOpenTransferCenter: () => void = () => {};
  onOpenEntry: (entry: SftpEntryItem) => void = () => {};
  onOpenTerminalHere: (dirPath: string) => void = () => {};
  onCopyPath: (fullPath: string) => void = () => {};
  onInsertToTerminal: (fullPath: string) => void = () => {};
  onInsertToAiEditor: (fullPath: string) => void = () => {};
  onDownloadFile: (fullPath: string) => void = () => {};
  onCreateItem: (fullPath: string, isDir: boolean) => void = () => {};
  onRenameItem: (oldPath: string, newPath: string) => void = () => {};
  onDeleteItem: (fullPath: string, isDir: boolean) => void = () => {};
  onUploadLocalFile: (targetDir: string) => void = () => {};

  private parentRemotePath(p: string): string {
    const clean = p.replace(/\/+$/, '');
    if (!clean || clean === '/' || clean === '.') {
      return '/';
    }
    const idx = clean.lastIndexOf('/');
    if (idx <= 0) {
      return '/';
    }
    return clean.slice(0, idx);
  }

  private joinRemotePath(base: string, name: string): string {
    if (!base || base === '.') {
      return name;
    }
    if (base.endsWith('/')) {
      return `${base}${name}`;
    }
    return `${base}/${name}`;
  }

  private fileExtension(name: string): string {
    const idx = name.lastIndexOf('.');
    if (idx <= 0 || idx === name.length - 1) {
      return '';
    }
    return name.slice(idx + 1).toLowerCase();
  }

  private badgeText(entry: SftpEntryItem): string {
    if (entry.isDir) {
      return '[D]';
    }
    const ext = this.fileExtension(entry.name);
    if (ext === 'pdf') return 'PDF';
    if (ext === 'doc' || ext === 'docx') return 'DOC';
    if (ext === 'xls' || ext === 'xlsx' || ext === 'csv') return 'XLS';
    if (ext === 'ppt' || ext === 'pptx') return 'PPT';
    if (ext === 'md' || ext === 'markdown') return 'MD ';
    if (ext === 'tex' || ext === 'latex' || ext === 'bib') return 'TEX';
    if (ext === 'png' || ext === 'jpg' || ext === 'jpeg' || ext === 'gif' || ext === 'webp' || ext === 'svg') return 'IMG';
    if (ext === 'mp4' || ext === 'mkv' || ext === 'mp3' || ext === 'wav') return 'MED';
    return ' · ';
  }

  private badgeColor(entry: SftpEntryItem): string {
    if (entry.isDir) {
      return '#89B4FA';
    }
    const ext = this.fileExtension(entry.name);
    if (ext === 'pdf') return '#F38BA8';
    if (ext === 'doc' || ext === 'docx') return '#89B4FA';
    if (ext === 'xls' || ext === 'xlsx' || ext === 'csv') return '#A6E3A1';
    if (ext === 'ppt' || ext === 'pptx') return '#F9E2AF';
    if (ext === 'md' || ext === 'markdown') return '#94E2D5';
    if (ext === 'tex' || ext === 'latex' || ext === 'bib') return '#CBA6F7';
    if (ext === 'png' || ext === 'jpg' || ext === 'jpeg' || ext === 'gif' || ext === 'webp' || ext === 'svg') return '#FAB387';
    return '#6C7086';
  }

  private pathBreadcrumbs(): string[][] {
    const clean = this.currentPath.trim();
    if (!clean || clean === '.' || clean === '/') {
      return [['/', '/']];
    }
    const isAbs = clean.startsWith('/');
    const parts = clean.split('/').filter((s: string) => s.length > 0);
    const out: string[][] = isAbs ? [['/', '/']] : [];
    let acc = '';
    for (let i = 0; i < parts.length; i++) {
      acc = isAbs ? `${acc}/${parts[i]}` : (acc.length > 0 ? `${acc}/${parts[i]}` : parts[i]);
      out.push([parts[i], acc]);
    }
    return out;
  }

  private shortBookmark(p: string): string {
    const parts = p.split('/').filter((s: string) => s.length > 0);
    return parts.length > 0 ? parts[parts.length - 1] : '/';
  }

  private formatBytes(bytes: number): string {
    if (bytes < 1024) {
      return `${bytes}B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)}K`;
    }
    return `${(bytes / (1024 * 1024)).toFixed(1)}M`;
  }

  build() {
    Column({ space: 8 }) {
      // Top path bar: parent + current path + open terminal here + reload
      Row({ space: 6 }) {
        Button('..', { type: ButtonType.Normal, stateEffect: false })
          .height(28)
          .padding({ left: 9, right: 9 })
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor('#CDD6F4')
          .backgroundColor('#161724')
          .border({ width: 1, color: '#2A2C3E', radius: 7 })
          .onClick(() => {
            this.expandedEntryName = '';
            this.onNavigate(this.parentRemotePath(this.currentPath));
          })

        Text(this.currentPath)
          .fontColor('#BAC2DE')
          .fontSize(11)
          .fontFamily('monospace')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.isRemoteConnected && this.currentPath.length > 0 && this.currentPath !== '.') {
          Button('在此开终端', { type: ButtonType.Normal, stateEffect: false })
            .height(28)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#94E2D5')
            .backgroundColor('#1A2C30')
            .border({ width: 1, color: '#2F555D', radius: 7 })
            .onClick(() => this.onOpenTerminalHere(this.currentPath))
        }

        Button(this.busy ? '...' : $r('app.string.btn_reload'), { type: ButtonType.Normal, stateEffect: false })
          .height(28)
          .padding({ left: 9, right: 9 })
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#89B4FA')
          .borderRadius(7)
          .onClick(() => {
            this.expandedEntryName = '';
            this.onNavigate(this.currentPath);
          })
      }
      .width('100%')

      // UX-4: Clickable Path Breadcrumb Bar + Bookmark Toggle
      if (this.isRemoteConnected && this.currentPath.length > 0 && this.currentPath !== '.') {
        Row({ space: 5 }) {
          Scroll() {
            Row({ space: 4 }) {
              ForEach(this.pathBreadcrumbs(), (crumb: string[], idx: number) => {
                Button(idx === 0 ? crumb[0] : `/ ${crumb[0]}`, { type: ButtonType.Normal, stateEffect: false })
                  .height(22)
                  .padding({ left: 6, right: 6 })
                  .fontSize(10)
                  .fontFamily('monospace')
                  .fontColor(idx === this.pathBreadcrumbs().length - 1 ? '#89B4FA' : '#9EA7C4')
                  .backgroundColor('#131522')
                  .border({ width: 1, color: '#24293D', radius: 5 })
                  .onClick(() => {
                    this.expandedEntryName = '';
                    this.onNavigate(crumb[1]);
                  })
              }, (crumb: string[]) => crumb[1])
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1)

          Button(this.bookmarks.includes(this.currentPath) ? '★' : '☆', {
            type: ButtonType.Normal,
            stateEffect: false
          })
            .width(24)
            .height(22)
            .padding(0)
            .fontSize(12)
            .fontColor(this.bookmarks.includes(this.currentPath) ? '#F9E2AF' : '#7A829E')
            .backgroundColor('#181B2B')
            .border({ width: 1, color: '#2B314A', radius: 5 })
            .onClick(() => this.onToggleBookmark(this.currentPath))
        }
        .width('100%')
      }

      // UX-4: Saved Folder Bookmarks Strip
      if (this.isRemoteConnected && this.bookmarks.length > 0) {
        Scroll() {
          Row({ space: 5 }) {
            ForEach(this.bookmarks, (bm: string) => {
              Button(`★ ${this.shortBookmark(bm)}`, { type: ButtonType.Normal, stateEffect: false })
                .height(22)
                .padding({ left: 7, right: 7 })
                .fontSize(9)
                .fontFamily('monospace')
                .fontColor(this.currentPath === bm ? '#11111B' : '#F9E2AF')
                .backgroundColor(this.currentPath === bm ? '#F9E2AF' : '#242018')
                .border({ width: 1, color: '#4A4028', radius: 6 })
                .onClick(() => {
                  this.expandedEntryName = '';
                  this.onNavigate(bm);
                })
            }, (bm: string) => `bm_${bm}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      // SFTP Write & Upload Toolbar (+ File / + Folder / Multi-Upload / Transfer Center)
      if (this.isRemoteConnected) {
        Row({ space: 6 }) {
          Button('+ 文件', { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor(this.createMode === 'file' ? '#11111B' : '#CDD6F4')
            .backgroundColor(this.createMode === 'file' ? '#89B4FA' : '#161724')
            .border({ width: 1, color: '#2A2C3E', radius: 6 })
            .onClick(() => {
              this.createMode = this.createMode === 'file' ? '' : 'file';
              this.createName = '';
            })

          Button('+ 目录', { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor(this.createMode === 'dir' ? '#11111B' : '#89B4FA')
            .backgroundColor(this.createMode === 'dir' ? '#89B4FA' : '#161724')
            .border({ width: 1, color: '#2A2C3E', radius: 6 })
            .onClick(() => {
              this.createMode = this.createMode === 'dir' ? '' : 'dir';
              this.createName = '';
            })

          Button('↑ 批量上传', { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#A6E3A1')
            .backgroundColor('#192A22')
            .border({ width: 1, color: '#325641', radius: 6 })
            .onClick(() => this.onUploadLocalFile(this.currentPath))

          Button('传输中心', { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#94E2D5')
            .backgroundColor('#17262A')
            .border({ width: 1, color: '#2B4A52', radius: 6 })
            .onClick(() => this.onOpenTransferCenter())

          Blank()
        }
        .width('100%')

        if (this.createMode !== '') {
          Row({ space: 6 }) {
            TextInput({
              placeholder: this.createMode === 'dir' ? '输入新目录名...' : '输入新文件名（如 notes.md）...',
              text: this.createName
            })
              .layoutWeight(1)
              .height(30)
              .fontSize(11)
              .fontColor('#E2E8F8')
              .placeholderColor('#6C7086')
              .backgroundColor('#12131C')
              .border({ width: 1, color: '#89B4FA', radius: 7 })
              .onChange((v: string) => { this.createName = v; })

            Button('创建', { type: ButtonType.Normal, stateEffect: false })
              .height(30)
              .padding({ left: 10, right: 10 })
              .fontSize(10)
              .fontColor('#11111B')
              .backgroundColor('#A6E3A1')
              .borderRadius(7)
              .onClick(() => {
                const name = this.createName.trim();
                if (name.length > 0 && !name.includes('/')) {
                  const full = this.joinRemotePath(this.currentPath, name);
                  const isDir = this.createMode === 'dir';
                  this.createMode = '';
                  this.createName = '';
                  this.onCreateItem(full, isDir);
                }
              })

            Button('取消', { type: ButtonType.Normal, stateEffect: false })
              .height(30)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#9399B2')
              .backgroundColor('#161724')
              .borderRadius(7)
              .onClick(() => {
                this.createMode = '';
                this.createName = '';
              })
          }
          .width('100%')
        }
      }

      // OSC 7 Terminal CWD quick sync strip
      if (this.terminalCwd.length > 0 && this.terminalCwd !== this.currentPath) {
        Row({ space: 6 }) {
          Text(`📍 终端当前目录：${this.terminalCwd}`)
            .fontColor('#94E2D5')
            .fontSize(10)
            .fontFamily('monospace')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Button('一键跳转', { type: ButtonType.Normal, stateEffect: false })
            .height(22)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#11111B')
            .backgroundColor('#94E2D5')
            .borderRadius(6)
            .onClick(() => {
              this.expandedEntryName = '';
              this.onNavigate(this.terminalCwd);
            })
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .backgroundColor('#162428')
        .border({ width: 1, color: '#2C4D54', radius: 8 })
      }

      if (this.entries.length === 0) {
        Text('连接 SSH 或 Mosh 后点击刷新，即可浏览代码、PDF、DOCX、Markdown 与 LaTeX；长按或点 ⋯ 可插入路径到终端或 AI 编辑框。')
          .fontColor('#6C7086')
          .fontSize(11)
          .padding(10)
      } else {
        Scroll() {
          Column({ space: 5 }) {
            ForEach(this.entries, (entry: SftpEntryItem) => {
              Column({ space: 5 }) {
                Row({ space: 8 }) {
                  Text(this.badgeText(entry))
                    .fontColor(this.badgeColor(entry))
                    .fontSize(10)
                    .fontWeight(FontWeight.Bold)
                    .fontFamily('monospace')
                    .width(26)

                  Text(entry.name)
                    .fontColor(entry.isDir ? '#89B4FA' : '#E2E8F8')
                    .fontSize(12)
                    .fontFamily('monospace')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if (!entry.isDir) {
                    Text(this.formatBytes(entry.size))
                      .fontColor('#6C7086')
                      .fontSize(10)
                      .fontFamily('monospace')
                  }

                  Button(this.expandedEntryName === entry.name ? '▴' : '⋯', {
                    type: ButtonType.Normal,
                    stateEffect: false
                  })
                    .height(22)
                    .width(26)
                    .padding(0)
                    .fontSize(11)
                    .fontColor(this.expandedEntryName === entry.name ? '#94E2D5' : '#7F849C')
                    .backgroundColor(this.expandedEntryName === entry.name ? '#1A2C30' : '#1E2030')
                    .borderRadius(6)
                    .onClick(() => {
                      this.expandedEntryName = this.expandedEntryName === entry.name ? '' : entry.name;
                    })
                }
                .width('100%')
                .onClick(() => this.onOpenEntry(entry))
                .gesture(
                  LongPressGesture({ duration: 350 })
                    .onAction(() => {
                      this.expandedEntryName = entry.name;
                    })
                )

                // Bidirectional Quick Actions Strip
                if (this.expandedEntryName === entry.name) {
                  Scroll() {
                    Row({ space: 5 }) {
                      if (entry.isDir) {
                        Button('在此开终端', { type: ButtonType.Normal, stateEffect: false })
                          .height(24)
                          .padding({ left: 8, right: 8 })
                          .fontSize(10)
                          .fontColor('#11111B')
                          .backgroundColor('#94E2D5')
                          .borderRadius(6)
                          .onClick(() => {
                            this.expandedEntryName = '';
                            this.onOpenTerminalHere(this.joinRemotePath(this.currentPath, entry.name));
                          })
                      } else {
                        Button('预览', { type: ButtonType.Normal, stateEffect: false })
                          .height(24)
                          .padding({ left: 8, right: 8 })
                          .fontSize(10)
                          .fontColor('#11111B')
                          .backgroundColor('#89B4FA')
                          .borderRadius(6)
                          .onClick(() => {
                            this.expandedEntryName = '';
                            this.onOpenEntry(entry);
                          })
                      }

                      Button('插入终端', { type: ButtonType.Normal, stateEffect: false })
                        .height(24)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor('#A6E3A1')
                        .backgroundColor('#1D2E25')
                        .border({ width: 1, color: '#325641', radius: 6 })
                        .onClick(() => {
                          this.expandedEntryName = '';
                          this.onInsertToTerminal(this.joinRemotePath(this.currentPath, entry.name));
                        })

                      Button('插入 AI 框', { type: ButtonType.Normal, stateEffect: false })
                        .height(24)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor('#CBA6F7')
                        .backgroundColor('#26203A')
                        .border({ width: 1, color: '#4B3C70', radius: 6 })
                        .onClick(() => {
                          this.expandedEntryName = '';
                          this.onInsertToAiEditor(this.joinRemotePath(this.currentPath, entry.name));
                        })

                      Button('复制路径', { type: ButtonType.Normal, stateEffect: false })
                        .height(24)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor('#CDD6F4')
                        .backgroundColor('#242638')
                        .borderRadius(6)
                        .onClick(() => {
                          this.expandedEntryName = '';
                          this.onCopyPath(this.joinRemotePath(this.currentPath, entry.name));
                        })

                      if (!entry.isDir) {
                        Button('下载', { type: ButtonType.Normal, stateEffect: false })
                          .height(24)
                          .padding({ left: 8, right: 8 })
                          .fontSize(10)
                          .fontColor('#F9E2AF')
                          .backgroundColor('#29241A')
                          .borderRadius(6)
                          .onClick(() => {
                            this.expandedEntryName = '';
                            this.onDownloadFile(this.joinRemotePath(this.currentPath, entry.name));
                          })
                      }

                      Button('改名', { type: ButtonType.Normal, stateEffect: false })
                        .height(24)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor('#CDD6F4')
                        .backgroundColor('#242638')
                        .borderRadius(6)
                        .onClick(() => {
                          this.renamingEntry = entry.name;
                          this.renameDraft = entry.name;
                          this.confirmDeleteEntry = '';
                        })

                      Button(this.confirmDeleteEntry === entry.name ? '确认删除?' : '删除', {
                        type: ButtonType.Normal,
                        stateEffect: false
                      })
                        .height(24)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor(this.confirmDeleteEntry === entry.name ? '#11111B' : '#F38BA8')
                        .backgroundColor(this.confirmDeleteEntry === entry.name ? '#F38BA8' : '#2B1F29')
                        .border({ width: 1, color: '#5A3444', radius: 6 })
                        .onClick(() => {
                          if (this.confirmDeleteEntry === entry.name) {
                            this.confirmDeleteEntry = '';
                            this.expandedEntryName = '';
                            this.onDeleteItem(this.joinRemotePath(this.currentPath, entry.name), entry.isDir);
                          } else {
                            this.confirmDeleteEntry = entry.name;
                          }
                        })
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }

                // Inline Rename Row
                if (this.renamingEntry === entry.name) {
                  Row({ space: 6 }) {
                    TextInput({ text: this.renameDraft, placeholder: '输入新名称' })
                      .layoutWeight(1)
                      .height(28)
                      .fontSize(11)
                      .fontColor('#E2E8F8')
                      .backgroundColor('#12131C')
                      .border({ width: 1, color: '#89B4FA', radius: 6 })
                      .onChange((v: string) => { this.renameDraft = v; })

                    Button('确定', { type: ButtonType.Normal, stateEffect: false })
                      .height(28)
                      .padding({ left: 9, right: 9 })
                      .fontSize(10)
                      .fontColor('#11111B')
                      .backgroundColor('#A6E3A1')
                      .borderRadius(6)
                      .onClick(() => {
                        const next = this.renameDraft.trim();
                        if (next.length > 0 && next !== entry.name && !next.includes('/')) {
                          const oldFull = this.joinRemotePath(this.currentPath, entry.name);
                          const newFull = this.joinRemotePath(this.currentPath, next);
                          this.renamingEntry = '';
                          this.expandedEntryName = '';
                          this.onRenameItem(oldFull, newFull);
                        } else {
                          this.renamingEntry = '';
                        }
                      })

                    Button('取消', { type: ButtonType.Normal, stateEffect: false })
                      .height(28)
                      .padding({ left: 8, right: 8 })
                      .fontSize(10)
                      .fontColor('#9399B2')
                      .backgroundColor('#161724')
                      .borderRadius(6)
                      .onClick(() => {
                        this.renamingEntry = '';
                      })
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding({ left: 9, right: 9, top: 7, bottom: 7 })
              .backgroundColor(this.expandedEntryName === entry.name ? '#1E2030' : '#161724')
              .border({
                width: 1,
                color: this.expandedEntryName === entry.name ? '#454968' : '#26283A',
                radius: 8
              })
            }, (e: SftpEntryItem) => `${this.currentPath}_${e.name}_${e.isDir}_${e.size}`)
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: 225 })
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor('#1B1C2A')
    .border({ width: 1, color: '#282A3D', radius: 12 })
  }
}

import ohmykitty from 'libohmykitty_ohos.so';
import { LiveViewBridge } from '../../services/LiveViewBridge';

export interface TransferItemInfo {
  id: number;
  direction: 'upload' | 'download';
  localPath: string;
  remotePath: string;
  bytesDone: number;
  totalBytes: number;
  speedBps: number;
  status: 'running' | 'done' | 'cancelled' | 'failed';
  error: string;
}

interface TransferPollResponse {
  ok: boolean;
  items?: TransferItemInfo[];
}

/**
 * UX-4: Unified Chunked Async File Transfer Center Modal (Obsidian Glass).
 * Displays live 64 KB chunked upload/download progress bars, speed, ETA,
 * pause/cancel, byte-offset resume retry, and one-tap jump to remote folder.
 */
@Component
export struct TransferCenterModal {
  @Prop isLandscape: boolean = false;

  onLocateRemoteDir: (remoteDir: string) => void = () => {};
  onUploadMore: () => void = () => {};
  onToast: (msg: string) => void = () => {};
  onClose: () => void = () => {};

  @State items: TransferItemInfo[] = [];

  private pollTimer: number = -1;

  aboutToAppear(): void {
    this.pollNow();
    this.pollTimer = setInterval(() => {
      this.pollNow();
    }, 450);
  }

  aboutToDisappear(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private pollNow(): void {
    try {
      const raw = ohmykitty.sftpPollTransfers();
      const res = JSON.parse(raw) as TransferPollResponse;
      if (res.ok && Array.isArray(res.items)) {
        this.items = res.items;
        const active = res.items.find((x: TransferItemInfo) => x.status === 'running');
        if (active) {
          LiveViewBridge.updateTransferProgress(
            active.direction,
            this.baseName(active.remotePath),
            this.percent(active),
            `${this.formatBytes(active.speedBps)}/s`
          );
        } else if (res.items.length > 0 && res.items[0].status === 'done') {
          LiveViewBridge.updateTransferProgress(
            res.items[0].direction,
            this.baseName(res.items[0].remotePath),
            100,
            '已完成'
          );
        }
      }
    } catch (_) {
      // ignore
    }
  }

  private baseName(path: string): string {
    const parts = path.split('/').filter((s: string) => s.length > 0);
    return parts.length > 0 ? parts[parts.length - 1] : path;
  }

  private parentDir(path: string): string {
    const clean = path.replace(/\/+$/, '');
    const idx = clean.lastIndexOf('/');
    return idx > 0 ? clean.slice(0, idx) : '/';
  }

  private formatBytes(b: number): string {
    if (b < 1024) return `${b} B`;
    if (b < 1024 * 1024) return `${(b / 1024).toFixed(1)} KB`;
    if (b < 1024 * 1024 * 1024) return `${(b / (1024 * 1024)).toFixed(1)} MB`;
    return `${(b / (1024 * 1024 * 1024)).toFixed(2)} GB`;
  }

  private percent(it: TransferItemInfo): number {
    if (it.status === 'done') return 100;
    if (it.totalBytes <= 0) return 0;
    return Math.min(100, Math.round((it.bytesDone / it.totalBytes) * 100));
  }

  private etaText(it: TransferItemInfo): string {
    if (it.status !== 'running' || it.speedBps <= 0 || it.totalBytes <= it.bytesDone) {
      return '';
    }
    const remSec = Math.ceil((it.totalBytes - it.bytesDone) / it.speedBps);
    if (remSec < 60) return `剩余 ${remSec}s`;
    return `剩余 ${Math.floor(remSec / 60)}m${remSec % 60}s`;
  }

  private resumeTransfer(it: TransferItemInfo): void {
    try {
      ohmykitty.sftpStartTransfer(it.direction, it.localPath, it.remotePath, it.bytesDone);
      this.onToast(`已从 ${this.formatBytes(it.bytesDone)} 断点续传 ${this.baseName(it.remotePath)}`);
      this.pollNow();
    } catch (_) {
      this.onToast('断点续传启动失败');
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 1 }) {
          Text(`文件传输中心 (${this.items.length})`)
            .fontColor('#EDF1FF')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
          Text('64 KB 分块异步流式传输 · 传大文件不阻塞 120 FPS 终端')
            .fontColor('#7A829E')
            .fontSize(10)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('+ 批量上传', { type: ButtonType.Normal, stateEffect: false })
          .height(28)
          .padding({ left: 10, right: 10 })
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#A6E3A1')
          .borderRadius(8)
          .onClick(() => this.onUploadMore())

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

      if (this.items.length === 0) {
        Column({ space: 6 }) {
          Text('暂无文件传输任务')
            .fontColor('#9EA7C4')
            .fontSize(12)
          Text('支持多选本地文件批量异步上传，随时暂停、取消或断点续传，传输期间可照常操作终端。')
            .fontColor('#6C738F')
            .fontSize(10)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding({ top: 24, bottom: 24, left: 12, right: 12 })
        .backgroundColor('#141724')
        .border({ width: 1, color: '#23283B', radius: 10 })
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.items, (it: TransferItemInfo) => {
              Column({ space: 6 }) {
                Row({ space: 6 }) {
                  Text(it.direction === 'upload' ? '↑ 上传' : '↓ 下载')
                    .fontColor(it.direction === 'upload' ? '#A6E3A1' : '#89B4FA')
                    .fontSize(9)
                    .fontWeight(FontWeight.Bold)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .backgroundColor('#10121C')
                    .borderRadius(5)

                  Text(this.baseName(it.remotePath))
                    .fontColor('#EDF1FF')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  Text(`${this.percent(it)}%`)
                    .fontColor(
                      it.status === 'done' ? '#A6E3A1' :
                      (it.status === 'failed' || it.status === 'cancelled' ? '#F38BA8' : '#89B4FA')
                    )
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontWeight(FontWeight.Bold)
                }
                .width('100%')

                Progress({ value: this.percent(it), total: 100, type: ProgressType.Linear })
                  .width('100%')
                  .height(5)
                  .color(
                    it.status === 'done' ? '#A6E3A1' :
                    (it.status === 'failed' || it.status === 'cancelled' ? '#F38BA8' : '#89B4FA')
                  )
                  .backgroundColor('#0D0F18')

                Row({ space: 6 }) {
                  Text(
                    `${this.formatBytes(it.bytesDone)} / ${this.formatBytes(it.totalBytes)}` +
                    (it.status === 'running' ? ` · ${this.formatBytes(it.speedBps)}/s ${this.etaText(it)}` : '')
                  )
                    .fontColor('#8A93B2')
                    .fontSize(9)
                    .fontFamily('monospace')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if (it.status === 'running') {
                    Button('暂停/取消', { type: ButtonType.Normal, stateEffect: false })
                      .height(24)
                      .padding({ left: 8, right: 8 })
                      .fontSize(9)
                      .fontColor('#F38BA8')
                      .backgroundColor('#2D1B24')
                      .border({ width: 1, color: '#522C3D', radius: 6 })
                      .onClick(() => {
                        ohmykitty.sftpCancelTransfer(it.id);
                        this.pollNow();
                      })
                  } else if (it.status === 'cancelled' || it.status === 'failed') {
                    Button('断点续传', { type: ButtonType.Normal, stateEffect: false })
                      .height(24)
                      .padding({ left: 8, right: 8 })
                      .fontSize(9)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#11111B')
                      .backgroundColor('#FAB387')
                      .borderRadius(6)
                      .onClick(() => this.resumeTransfer(it))
                  } else {
                    Button('定位目录', { type: ButtonType.Normal, stateEffect: false })
                      .height(24)
                      .padding({ left: 8, right: 8 })
                      .fontSize(9)
                      .fontColor('#94E2D5')
                      .backgroundColor('#17262A')
                      .border({ width: 1, color: '#2B4A52', radius: 6 })
                      .onClick(() => this.onLocateRemoteDir(this.parentDir(it.remotePath)))
                  }
                }
                .width('100%')

                if (it.error.length > 0 && it.status !== 'done') {
                  Text(it.error)
                    .fontColor('#F38BA8')
                    .fontSize(9)
                    .width('100%')
                }
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#181B2B')
              .border({ width: 1, color: '#262B40', radius: 10 })
            }, (it: TransferItemInfo) => `tr_${it.id}_${it.bytesDone}_${it.status}`)
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.isLandscape ? 200 : 340 })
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

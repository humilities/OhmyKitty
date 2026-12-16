import { notificationManager } from '@kit.NotificationKit';

/**
 * UX-5: HarmonyOS Live View / Persistent Progress Notification Bridge.
 * Displays live SFTP transfer progress (percentage + filename) or ongoing AI task status
 * in the HarmonyOS notification shade, gracefully degrading if notification permission is off.
 */
export class LiveViewBridge {
  private static readonly TRANSFER_NOTIFY_ID = 4201;
  private static readonly AI_LIVE_NOTIFY_ID = 4202;
  private static lastTransferPushMs: number = 0;

  public static async updateTransferProgress(
    direction: 'upload' | 'download',
    fileName: string,
    percent: number,
    speedLabel: string
  ): Promise<void> {
    const now = Date.now();
    // Throttle updates to max 1/sec unless complete (100%)
    if (percent < 100 && now - LiveViewBridge.lastTransferPushMs < 950) {
      return;
    }
    LiveViewBridge.lastTransferPushMs = now;
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        return;
      }
      const clamped = Math.max(0, Math.min(100, Math.round(percent)));
      const verb = direction === 'upload' ? 'SFTP 上传' : 'SFTP 下载';
      const title = clamped >= 100 ? `${verb}已完成 · ${fileName}` : `${verb}中 ${clamped}% · ${fileName}`;
      const text = clamped >= 100
        ? `文件 ${fileName} 已安全传输完成`
        : `${speedLabel} · 点击返回 OhmyKitty 传输中心查看`;

      const req: notificationManager.NotificationRequest = {
        id: LiveViewBridge.TRANSFER_NOTIFY_ID,
        isOngoing: clamped < 100,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: title,
            text: text,
            additionalText: 'OhmyKitty 传输'
          }
        },
        template: {
          name: 'downloadTemplate',
          data: {
            title: title,
            fileName: fileName,
            progressValue: clamped,
            progressMaxValue: 100
          }
        }
      };
      await notificationManager.publish(req);
    } catch (_) {
      // Gracefully ignore when template or permission is unavailable
    }
  }

  public static clearTransferProgress(): void {
    try {
      notificationManager.cancel(LiveViewBridge.TRANSFER_NOTIFY_ID).catch(() => {});
    } catch (_) {
      // ignore
    }
  }

  public static async publishAiLiveStatus(hostName: string, summary: string, running: boolean): Promise<void> {
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        return;
      }
      if (!running) {
        await notificationManager.cancel(LiveViewBridge.AI_LIVE_NOTIFY_ID);
        return;
      }
      const req: notificationManager.NotificationRequest = {
        id: LiveViewBridge.AI_LIVE_NOTIFY_ID,
        isOngoing: true,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: `OhmyKitty AI · ${hostName}`,
            text: summary,
            additionalText: '后台运行中'
          }
        }
      };
      await notificationManager.publish(req);
    } catch (_) {
      // ignore
    }
  }
}

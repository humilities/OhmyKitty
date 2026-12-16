import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';

export type AiAlertKind = 'waiting_input' | 'completed' | 'info';

export interface AiAlertItem {
  id: number;
  kind: AiAlertKind;
  title: string;
  body: string;
  source: 'osc99' | 'heuristic';
  tabId: number;
}

/**
 * Safe HarmonyOS NotificationKit bridge for Sprint 3C AI Workbench alerts
 * (Waiting-for-input & Task-completed notifications). Never throws if user denies permission.
 */
export class AiNotifier {
  private static nextId: number = 3100;

  public static async requestPermission(context?: common.UIAbilityContext): Promise<boolean> {
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (enabled) {
        return true;
      }
      if (context) {
        await notificationManager.requestEnableNotification(context);
      } else {
        await notificationManager.requestEnableNotification();
      }
      return await notificationManager.isNotificationEnabled();
    } catch (_) {
      return false;
    }
  }

  public static async publish(kind: AiAlertKind, title: string, body: string): Promise<void> {
    if (kind === 'info') {
      return;
    }
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        return;
      }
      const id = AiNotifier.nextId++;
      const labelTitle = title.trim().length > 0
        ? title.trim()
        : (kind === 'waiting_input' ? 'AI 等待输入确认' : 'AI 任务已完成');
      const textBody = body.trim().length > 0
        ? body.trim()
        : (kind === 'waiting_input' ? '请回到 OhmyKitty 查看并回复确认。' : '远端任务已返回完成信号。');
      const req: notificationManager.NotificationRequest = {
        id: id,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: labelTitle,
            text: textBody,
            additionalText: 'OhmyKitty AI'
          }
        }
      };
      await notificationManager.publish(req);
    } catch (_) {
      // Gracefully ignore when device notification policy restricts local alerts
    }
  }
}

import { common, wantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';

export type AiAlertKind = 'waiting_input' | 'completed' | 'info';

export interface AiAlertItem {
  id: number;
  kind: AiAlertKind;
  title: string;
  body: string;
  source: 'osc99' | 'heuristic';
  tabId: number;
  paneIdx: number;
  hostId: string;
  hostName: string;
  createdAt: number;
  read: boolean;
  repeatCount: number;
}

export interface AiNotificationTarget {
  alertId: number;
  tabId: number;
  paneIdx: number;
  hostId: string;
  hostName: string;
  kind: AiAlertKind;
}

/**
 * Safe HarmonyOS NotificationKit bridge for Sprint 3C + UX-1 AI Workbench alerts.
 * - Attaches a WantAgent with target session metadata so tapping the system notification
 *   foregrounds or cold-starts OhmyKitty and jumps straight to the target tab & pane.
 * - Never throws if user denies permission or device restricts local alerts.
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

  public static async publish(
    kind: AiAlertKind,
    title: string,
    body: string,
    context?: common.UIAbilityContext,
    target?: AiNotificationTarget,
    hideBodyOnLockScreen: boolean = false
  ): Promise<void> {
    if (kind === 'info') {
      return;
    }
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        return;
      }
      const id = AiNotifier.nextId++;
      const hostPrefix = (!hideBodyOnLockScreen && target && target.hostName.length > 0) ? `[${target.hostName}] ` : '';
      const labelTitle = hideBodyOnLockScreen
        ? (kind === 'waiting_input' ? 'OhmyKitty · AI 等待确认' : 'OhmyKitty · AI 任务更新')
        : (title.trim().length > 0
            ? `${hostPrefix}${title.trim()}`
            : `${hostPrefix}${kind === 'waiting_input' ? 'AI 等待输入确认' : 'AI 任务已完成'}`);
      const textBody = hideBodyOnLockScreen
        ? '已开启隐私保护，点击解锁进入 OhmyKitty 查看详情。'
        : (body.trim().length > 0
            ? body.trim()
            : (kind === 'waiting_input' ? '点击通知立即回到对应会话回复确认。' : '远端任务已返回完成信号，点击查看结果。'));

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

      if (context && target) {
        try {
          const info: wantAgent.WantAgentInfo = {
            wants: [
              {
                bundleName: context.abilityInfo.bundleName,
                abilityName: context.abilityInfo.name,
                parameters: {
                  'omkAction': 'open_ai_alert',
                  'alertId': target.alertId,
                  'tabId': target.tabId,
                  'paneIdx': target.paneIdx,
                  'hostId': target.hostId,
                  'hostName': target.hostName,
                  'kind': target.kind
                }
              }
            ],
            actionType: wantAgent.OperationType.START_ABILITY,
            requestCode: id,
            actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
          };
          req.wantAgent = await wantAgent.getWantAgent(info);
        } catch (_) {
          // Proceed with plain notification if WantAgent creation is restricted
        }
      }

      await notificationManager.publish(req);
    } catch (_) {
      // Gracefully ignore when device notification policy restricts local alerts
    }
  }
}

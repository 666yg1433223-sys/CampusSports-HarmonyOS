import { common, Want } from '@kit.AbilityKit';
import wantAgent from '@ohos.app.ability.wantAgent';
import { BusinessError } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { Logger } from '../common/utils/Logger';
import { EventItemDao } from '../data/EventItemDao';

const NOTIFY_TAG: string = 'NotificationService';

/**
 * 本地通知服务：仅在本机展示系统通知，不涉及跨设备推送。
 * 审核结果、赛程生成成功后由页面触发，点击通知可跳转到对应页面。
 */
export class NotificationService {
  private static readonly AUDIT_NOTIFY_ID_BASE: number = 1001;
  private static readonly SCHEDULE_NOTIFY_ID: number = 2001;

  /** 按官方规范申请通知授权（首次会弹系统授权框，非首次直接返回）。 */
  public static async requestPermission(context: common.UIAbilityContext): Promise<void> {
    try {
      await notificationManager.requestEnableNotification(context);
      Logger.info(NOTIFY_TAG, 'Notification permission requested.');
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.error(NOTIFY_TAG, `requestEnableNotification failed, code=${error.code}, msg=${error.message}`);
    }
  }

  /** 报名审核通过/驳回后发送本地通知，点击跳转到赛事详情页。 */
  public static async publishAuditResult(context: common.UIAbilityContext, registrationId: number,
    studentName: string, itemName: string, approved: boolean, eventItemId: number): Promise<void> {
    const itemDao: EventItemDao = new EventItemDao();
    const item = await itemDao.findById(eventItemId);
    const eventId: number = item === null ? 0 : item.eventId;
    const title: string = approved ? '报名审核通过' : '报名审核驳回';
    const text: string = approved
      ? `同学「${studentName}」报名的「${itemName}」已通过审核，可继续参赛。`
      : `同学「${studentName}」报名的「${itemName}」未通过审核，可联系管理员了解原因。`;
    await NotificationService.publish(context, NotificationService.AUDIT_NOTIFY_ID_BASE + registrationId,
      title, text, 'pages/EventDetailPage', eventId);
  }

  /** 赛程生成成功后发送本地通知，点击跳转到排程页。 */
  public static async publishScheduleGenerated(context: common.UIAbilityContext, eventId: number,
    eventName: string, matchCount: number): Promise<void> {
    const title: string = '赛程已生成';
    const text: string = `「${eventName}」赛程生成成功，共 ${matchCount} 场，可在赛程页查看。`;
    await NotificationService.publish(context, NotificationService.SCHEDULE_NOTIFY_ID,
      title, text, 'pages/AdminSchedulePage', eventId);
  }

  private static async publish(context: common.UIAbilityContext, id: number, title: string,
    text: string, targetPage: string, eventId: number): Promise<void> {
    try {
      const uri: string = `campus://notification?page=${targetPage}&eventId=${eventId}`;
      const targetWant: Want = {
        bundleName: 'com.campus.sports',
        abilityName: 'EntryAbility',
        uri: uri
      };
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [
          targetWant
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: id
      };
      const agent = await wantAgent.getWantAgent(wantAgentInfo);
      const request: notificationManager.NotificationRequest = {
        id: id,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: title,
            text: text
          }
        },
        wantAgent: agent
      };
      await notificationManager.publish(request);
      Logger.info(NOTIFY_TAG, `Notification published, id=${id}, title=${title}`);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.error(NOTIFY_TAG, `Publish notification failed, id=${id}, code=${error.code}, msg=${error.message}`);
    }
  }
}

import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { EventAnnouncement } from '../model/EventAnnouncement';
import { DBHelper } from '../data/DBHelper';
import { EventAnnouncementDao } from '../data/EventAnnouncementDao';
import { User } from '../model/User';
import { AuthService } from './AuthService';
import { OperationLogService } from './OperationLogService';

const ANNOUNCEMENT_TAG: string = 'AnnouncementService';

/** 公告保存结果，message 为面向用户的提示文案。 */
export interface AnnouncementSaveResult {
  success: boolean;
  message: string;
}

/**
 * 赛事公告业务服务：公告列表/发布/编辑/删除。
 * 页面只调用本服务，不直接访问 Dao；标题与内容必填校验统一在本层完成。
 */
export class AnnouncementService {
  public static async getAnnouncementsByEvent(context: common.Context,
    eventId: number): Promise<Array<EventAnnouncement>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<EventAnnouncement>>('AnnouncementService', 'getAnnouncementsByEvent', [eventId]);
    }
    await AnnouncementService.ensureReady(context);
    return await new EventAnnouncementDao().findByEventId(eventId);
  }

  public static async createAnnouncement(context: common.Context, eventId: number,
    title: string, content: string): Promise<AnnouncementSaveResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<AnnouncementSaveResult>('AnnouncementService', 'createAnnouncement', [eventId, title, content]);
    }
    const error: string = AnnouncementService.validate(title, content);
    if (error !== '') {
      return { success: false, message: error };
    }
    await AnnouncementService.ensureReady(context);
    const announcement: EventAnnouncement = new EventAnnouncement();
    announcement.eventId = eventId;
    announcement.title = title.trim();
    announcement.content = content.trim();
    announcement.createTime = DateTimeUtil.currentMinuteText();
    await new EventAnnouncementDao().insertAnnouncement(announcement);
    Logger.info(ANNOUNCEMENT_TAG, `Announcement created for event ${eventId}.`);
    return { success: true, message: '公告发布成功' };
  }

  public static async updateAnnouncement(context: common.Context,
    announcement: EventAnnouncement): Promise<AnnouncementSaveResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<AnnouncementSaveResult>('AnnouncementService', 'updateAnnouncement', [announcement]);
    }
    const error: string = AnnouncementService.validate(announcement.title, announcement.content);
    if (error !== '') {
      return { success: false, message: error };
    }
    await AnnouncementService.ensureReady(context);
    announcement.title = announcement.title.trim();
    announcement.content = announcement.content.trim();
    const updatedCount: number = await new EventAnnouncementDao().updateAnnouncement(announcement);
    Logger.info(ANNOUNCEMENT_TAG, `Announcement ${announcement.id} updated, affected rows: ${updatedCount}`);
    return { success: true, message: '公告保存成功' };
  }

  public static async deleteAnnouncement(context: common.Context, announcementId: number): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('AnnouncementService', 'deleteAnnouncement', [announcementId]);
    }
    await AnnouncementService.ensureReady(context);
    const dao: EventAnnouncementDao = new EventAnnouncementDao();
    const announcement: EventAnnouncement | null = await dao.findById(announcementId);
    const deletedCount: number = await dao.deleteById(announcementId);
    if (deletedCount > 0) {
      const operator: User | null = await AuthService.getCurrentUser(context);
      const target: string = announcement === null ? `公告#${announcementId}` :
        `公告「${announcement.title}」（赛事#${announcement.eventId}）`;
      await OperationLogService.record(context, operator,
        OperationLogService.ACTION_DELETE_ANNOUNCEMENT, target, '删除公告');
    }
    Logger.info(ANNOUNCEMENT_TAG, `Announcement ${announcementId} deleted, affected rows: ${deletedCount}`);
    return deletedCount > 0;
  }

  /**
   * 置顶/取消置顶公告：置顶公告在管理端与学生端均优先展示。
   */
  public static async setAnnouncementTop(context: common.Context,
    announcementId: number, isTop: boolean): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('AnnouncementService', 'setAnnouncementTop', [announcementId, isTop]);
    }
    await AnnouncementService.ensureReady(context);
    const updatedCount: number = await new EventAnnouncementDao().updateTopStatus(announcementId, isTop);
    Logger.info(ANNOUNCEMENT_TAG, `Announcement ${announcementId} isTop=${isTop}, affected rows: ${updatedCount}`);
    return updatedCount > 0;
  }

  /**
   * 公告校验：标题与内容均不允许为空（中文提示）。
   */
  public static validate(title: string, content: string): string {
    if (title.trim() === '') {
      return '请输入公告标题';
    }
    if (content.trim() === '') {
      return '请输入公告内容';
    }
    return '';
  }

  private static async ensureReady(context: common.Context): Promise<void> {
    await DBHelper.getInstance().init(context);
  }
}

import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { EventTimeSlot } from '../model/EventTimeSlot';
import { Venue } from '../model/Venue';
import { DBHelper } from '../data/DBHelper';
import { EventTimeSlotDao } from '../data/EventTimeSlotDao';
import { VenueDao } from '../data/VenueDao';

const VENUE_TAG: string = 'VenueService';
const DATE_PATTERN: RegExp = /^(\d{4})-(\d{2})-(\d{2})$/;
const TIME_PATTERN: RegExp = /^(\d{2}):(\d{2})$/;

/** 场地保存/删除结果，message 为面向管理员的提示文案。 */
export interface VenueSaveResult {
  success: boolean;
  message: string;
}

export interface VenueDeleteResult {
  success: boolean;
  message: string;
  referencedCount: number;
}

/** 赛事时间段保存结果。 */
export interface TimeSlotSaveResult {
  success: boolean;
  message: string;
}

/** 赛事时间段展示项：时间段字段 + 场地名称。 */
export interface EventTimeSlotItem {
  id: number;
  eventId: number;
  venueId: number;
  venueName: string;
  slotDate: string;
  startTime: string;
  endTime: string;
}

/**
 * 场地与赛事可用时间段业务服务。
 * 页面只调用本服务，不直接访问 Dao；删除场地前检查时间段引用。
 */
export class VenueService {
  public static async getVenues(context: common.Context): Promise<Array<Venue>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<Venue>>('VenueService', 'getVenues', []);
    }
    await VenueService.ensureReady(context);
    return await new VenueDao().findAll();
  }

  public static async saveVenue(context: common.Context, venue: Venue): Promise<VenueSaveResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<VenueSaveResult>('VenueService', 'saveVenue', [venue]);
    }
    await VenueService.ensureReady(context);
    if (venue.name.trim() === '') {
      return { success: false, message: '场地名称不能为空' };
    }
    venue.name = venue.name.trim();
    venue.location = venue.location.trim();
    const venueDao: VenueDao = new VenueDao();
    if (venue.id > 0) {
      await venueDao.updateVenue(venue);
      Logger.info(VENUE_TAG, `Venue ${venue.id} updated.`);
    } else {
      venue.id = await venueDao.insertVenue(venue);
      Logger.info(VENUE_TAG, `Venue created, id: ${venue.id}`);
    }
    return { success: true, message: '' };
  }

  /**
   * 删除场地前检查 event_time_slot 引用；被引用时不删除并返回提示。
   */
  public static async deleteVenue(context: common.Context, venueId: number): Promise<VenueDeleteResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<VenueDeleteResult>('VenueService', 'deleteVenue', [venueId]);
    }
    await VenueService.ensureReady(context);
    const slotDao: EventTimeSlotDao = new EventTimeSlotDao();
    const referencedCount: number = await slotDao.countByVenueId(venueId);
    if (referencedCount > 0) {
      return {
        success: false,
        message: `该场地已被 ${referencedCount} 个赛事时间段引用，无法删除`,
        referencedCount: referencedCount
      };
    }
    const deletedCount: number = await new VenueDao().deleteById(venueId);
    Logger.info(VENUE_TAG, `Venue ${venueId} deleted, affected rows: ${deletedCount}`);
    return {
      success: deletedCount > 0,
      message: deletedCount > 0 ? '' : '场地不存在或已被删除',
      referencedCount: 0
    };
  }

  public static async getEventTimeSlots(context: common.Context,
    eventId: number): Promise<Array<EventTimeSlotItem>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<EventTimeSlotItem>>('VenueService', 'getEventTimeSlots', [eventId]);
    }
    await VenueService.ensureReady(context);
    const slots: Array<EventTimeSlot> = await new EventTimeSlotDao().findByEventId(eventId);
    const venues: Array<Venue> = await new VenueDao().findAll();
    const items: Array<EventTimeSlotItem> = [];
    for (const slot of slots) {
      const item: EventTimeSlotItem = {
        id: slot.id,
        eventId: slot.eventId,
        venueId: slot.venueId,
        venueName: VenueService.findVenueName(venues, slot.venueId),
        slotDate: slot.slotDate,
        startTime: slot.startTime,
        endTime: slot.endTime
      };
      items.push(item);
    }
    return items;
  }

  public static async saveEventTimeSlot(context: common.Context,
    slot: EventTimeSlot): Promise<TimeSlotSaveResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<TimeSlotSaveResult>('VenueService', 'saveEventTimeSlot', [slot]);
    }
    await VenueService.ensureReady(context);
    const validateMessage: string = VenueService.validateTimeSlot(slot);
    if (validateMessage !== '') {
      return { success: false, message: validateMessage };
    }
    const slotId: number = await new EventTimeSlotDao().insertTimeSlot(slot);
    Logger.info(VENUE_TAG, `Time slot created, id: ${slotId}, event: ${slot.eventId}, venue: ${slot.venueId}`);
    return { success: true, message: '' };
  }

  public static async deleteEventTimeSlot(context: common.Context, slotId: number): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('VenueService', 'deleteEventTimeSlot', [slotId]);
    }
    await VenueService.ensureReady(context);
    const deletedCount: number = await new EventTimeSlotDao().deleteById(slotId);
    Logger.info(VENUE_TAG, `Time slot ${slotId} deleted, affected rows: ${deletedCount}`);
    return deletedCount > 0;
  }

  public static async deleteEventTimeSlotsByEvent(context: common.Context, eventId: number): Promise<number> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<number>('VenueService', 'deleteEventTimeSlotsByEvent', [eventId]);
    }
    await VenueService.ensureReady(context);
    const deletedCount: number = await new EventTimeSlotDao().deleteByEventId(eventId);
    Logger.info(VENUE_TAG, `Time slots of event ${eventId} deleted, affected rows: ${deletedCount}`);
    return deletedCount;
  }

  private static validateTimeSlot(slot: EventTimeSlot): string {
    if (slot.eventId <= 0) {
      return '赛事信息无效，请重新进入';
    }
    if (slot.venueId <= 0) {
      return '请选择场地';
    }
    if (!VenueService.isValidDateText(slot.slotDate)) {
      return '日期格式应为 yyyy-MM-dd';
    }
    if (!VenueService.isValidTimeText(slot.startTime)) {
      return '开始时间格式应为 HH:mm';
    }
    if (!VenueService.isValidTimeText(slot.endTime)) {
      return '结束时间格式应为 HH:mm';
    }
    if (VenueService.timeToMinutes(slot.startTime) >= VenueService.timeToMinutes(slot.endTime)) {
      return '开始时间必须早于结束时间';
    }
    return '';
  }

  private static isValidDateText(text: string): boolean {
    const match: RegExpExecArray | null = DATE_PATTERN.exec(text);
    if (match === null) {
      return false;
    }
    const month: number = Number(match[2]);
    const day: number = Number(match[3]);
    return month >= 1 && month <= 12 && day >= 1 && day <= 31;
  }

  private static isValidTimeText(text: string): boolean {
    const match: RegExpExecArray | null = TIME_PATTERN.exec(text);
    if (match === null) {
      return false;
    }
    const hour: number = Number(match[1]);
    const minute: number = Number(match[2]);
    return hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59;
  }

  private static timeToMinutes(text: string): number {
    const match: RegExpExecArray | null = TIME_PATTERN.exec(text);
    if (match === null) {
      return -1;
    }
    return Number(match[1]) * 60 + Number(match[2]);
  }

  private static findVenueName(venues: Array<Venue>, venueId: number): string {
    for (const venue of venues) {
      if (venue.id === venueId) {
        return venue.name;
      }
    }
    return '未知场地';
  }

  private static async ensureReady(context: common.Context): Promise<void> {
    await DBHelper.getInstance().init(context);
  }
}

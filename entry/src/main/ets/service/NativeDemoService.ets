import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from '../common/utils/Logger';
import { LiveMatchPolicy } from '../common/utils/LiveMatchPolicy';
import { UserDao } from '../data/UserDao';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { EventTimeSlot } from '../model/EventTimeSlot';
import { Schedule } from '../model/Schedule';
import { User } from '../model/User';
import { AuthService } from './AuthService';
import { EventService } from './EventService';
import { LiveViewService } from './LiveViewService';
import { RegistrationService } from './RegistrationService';
import { ScheduleService } from './ScheduleService';
import { TimeSlotInput, VenueInput } from './ScheduleAlgorithm';
import { VenueService } from './VenueService';

const DEMO_STORE: string = 'campus_native_demo';
const DEMO_MARKER: string = '本机原生能力演示专用（native-demo-v1），可通过测试入口单独清理。';

export class NativeDemoResult {
  public success: boolean = false;
  public scheduleId: number = 0;
  public ownerId: number = 0;
  public message: string = '';
}

/** 管理员测试夹具：使用预置学生走真实报名/审核/排程，不重置业务库或切换会话。 */
export class NativeDemoService {
  private static isBusy: boolean = false;

  public static async prepare(context: common.UIAbilityContext,
    isPageVisible: () => boolean): Promise<NativeDemoResult> {
    // 页面重建也共用这一把锁，直到系统启动请求结束才允许清理赛事。
    return await NativeDemoService.run(async (): Promise<NativeDemoResult> => {
      const result: NativeDemoResult = await NativeDemoService.prepareNow(context);
      if (result.success) {
        const user = await AuthService.getCurrentUser(context);
        if (isPageVisible() && user !== null && user.enabled && user.role === User.ROLE_ADMIN &&
          user.id === result.ownerId) {
          const systemMessage: string = await LiveViewService.follow(context, result.scheduleId);
          result.message += `\n系统结果：${systemMessage}`;
        } else {
          result.message += '\n已保留演示赛，页面或账号已变化，未自动关注。';
        }
      }
      return result;
    });
  }

  public static async clear(context: common.Context): Promise<NativeDemoResult> {
    return await NativeDemoService.run(async (): Promise<NativeDemoResult> =>
      await NativeDemoService.clearNow(context));
  }

  private static async run(action: () => Promise<NativeDemoResult>): Promise<NativeDemoResult> {
    if (NativeDemoService.isBusy) {
      return NativeDemoService.result('演示数据正在准备或清理，请稍后重试');
    }
    NativeDemoService.isBusy = true;
    try {
      return await action();
    } finally {
      NativeDemoService.isBusy = false;
    }
  }

  private static async prepareNow(context: common.Context): Promise<NativeDemoResult> {
    const user: User | null = await AuthService.getCurrentUser(context);
    if (user === null || !user.enabled || user.role !== User.ROLE_ADMIN) {
      return NativeDemoService.result('仅管理员可准备演示比赛');
    }
    const store = await preferences.getPreferences(context, DEMO_STORE);
    const storedId: number = Number(await store.get('eventId', 0));
    const storedEvent = storedId > 0 ? await EventService.getEventDetail(context, storedId) : null;
    if (storedEvent !== null) {
      if (storedEvent.description !== DEMO_MARKER || storedEvent.createdBy !== user.id) {
        return NativeDemoService.result('演示记录与赛事归属不一致，已保留数据，请检查后重试');
      }
      const schedules = await ScheduleService.getScheduleByEvent(context, storedId);
      const match = schedules.find((item: Schedule): boolean =>
        LiveMatchPolicy.canFollow(item.matchTime, item.status, Date.now()));
      return match === undefined ? NativeDemoService.result('已有演示赛已过期或不完整，请先清理演示赛再准备') :
        NativeDemoService.result(`复用已有演示赛，开赛时间 ${match.matchTime}`, match.id, user.id);
    }

    const students: Array<User> = [];
    for (const account of ['20230001', '20230002']) {
      const student = await new UserDao().findByAccount(account);
      if (student === null || !student.enabled || student.role !== User.ROLE_STUDENT) {
        return NativeDemoService.result(`预置测试账号 ${account} 不可用，未修改任何赛事`);
      }
      students.push(student);
    }
    const venues = await VenueService.getVenues(context);
    if (venues.length === 0) {
      return NativeDemoService.result('请先准备一个可用场地，未修改任何赛事');
    }
    let start: Date = new Date(Date.now() + 5 * 60 * 1000);
    let end: Date = new Date(start.getTime() + 10 * 60 * 1000);
    if (start.getDate() !== end.getDate()) {
      start = new Date(end.getFullYear(), end.getMonth(), end.getDate(), 0, 0);
      end = new Date(start.getTime() + 10 * 60 * 1000);
    }
    const event: Event = new Event();
    event.name = '实况窗演示赛（测试）';
    event.description = DEMO_MARKER;
    event.createdBy = user.id;
    event.startTime = NativeDemoService.minuteText(start);
    event.endTime = NativeDemoService.minuteText(end);
    event.registerDeadline = event.startTime;
    event.status = Event.STATUS_REGISTERING;
    let eventId: number = 0;
    try {
      // 先取得新赛事 ID，失败恢复也只会涉及这一场新建赛事。
      eventId = await EventService.createEvent(context, event);
      await store.put('eventId', eventId);
      await store.flush();
      const item: EventItem = new EventItem();
      item.name = '篮球对阵体验';
      item.type = EventItem.TYPE_TEAM;
      item.maxParticipants = 2;
      item.teamSizeLimit = 1;
      await EventService.saveEventItems(context, eventId, [item]);
      const items = await EventService.getItemsByEvent(context, eventId);
      if (items.length !== 1) {
        throw new Error('演示项目创建失败');
      }
      const registrationIds: Array<number> = [];
      const teamIds: Array<string> = [];
      const names: Array<string> = ['蓝队（演示）', '橙队（演示）'];
      for (let index: number = 0; index < students.length; index++) {
        const registration = await RegistrationService.createTeam(context, items[0].id, students[index].id, names[index]);
        if (!registration.success || registration.registration === null || registration.registration.teamId === null) {
          throw new Error(registration.message);
        }
        registrationIds.push(registration.registration.id);
        teamIds.push(String(registration.registration.teamId));
      }
      const audit = await RegistrationService.batchAuditRegistrations(context, registrationIds, true);
      if (audit.successCount !== 2) {
        throw new Error('演示报名未全部审核通过');
      }
      await EventService.updateEventStatus(context, eventId, Event.STATUS_CLOSED);
      await EventService.updateEventStatus(context, eventId, Event.STATUS_ONGOING);
      const slot: EventTimeSlot = new EventTimeSlot();
      slot.eventId = eventId;
      slot.venueId = venues[0].id;
      slot.slotDate = event.startTime.substring(0, 10);
      slot.startTime = event.startTime.substring(11);
      slot.endTime = event.endTime.substring(11);
      const savedSlot = await VenueService.saveEventTimeSlot(context, slot);
      if (!savedSlot.success) {
        throw new Error(savedSlot.message);
      }
      const venue: VenueInput = { id: String(venues[0].id), name: venues[0].name };
      const timeSlot: TimeSlotInput = { venueId: venue.id, date: slot.slotDate,
        startTime: slot.startTime, endTime: slot.endTime };
      const generated = await ScheduleService.generateAndSaveScheduleByEventItem(
        context, eventId, items[0].id, teamIds, [venue], [timeSlot]);
      if (!generated.success) {
        throw new Error(generated.message);
      }
      const schedules = await ScheduleService.getScheduleByEvent(context, eventId);
      if (schedules.length !== 1) {
        throw new Error('演示赛程数量异常');
      }
      Logger.info('NativeDemoService', `Demo ready event=${eventId}, schedule=${schedules[0].id}, time=${event.startTime}`);
      return NativeDemoService.result(`演示赛已准备：蓝队对橙队，${event.startTime} 开赛。原有赛事已保留。`, schedules[0].id, user.id);
    } catch (err) {
      Logger.error('NativeDemoService', `Prepare demo failed: ${String(err)}`);
      if (eventId > 0) {
        const owned = await EventService.getEventDetail(context, eventId);
        if (owned !== null && owned.description === DEMO_MARKER && owned.createdBy === user.id) {
          await EventService.deleteEvent(context, eventId);
          if (Number(await store.get('eventId', 0)) === eventId) {
            await store.delete('eventId');
            await store.flush();
          }
        }
      }
      return NativeDemoService.result(`演示赛未准备完成：${String(err)}`);
    }
  }

  private static async clearNow(context: common.Context): Promise<NativeDemoResult> {
    const user = await AuthService.getCurrentUser(context);
    if (user === null || !user.enabled || user.role !== User.ROLE_ADMIN) {
      return NativeDemoService.result('仅管理员可清理演示比赛');
    }
    const store = await preferences.getPreferences(context, DEMO_STORE);
    const eventId: number = Number(await store.get('eventId', 0));
    const event = eventId > 0 ? await EventService.getEventDetail(context, eventId) : null;
    if (event !== null) {
      if (event.description !== DEMO_MARKER || event.createdBy !== user.id) {
        return NativeDemoService.result('演示记录与赛事归属不一致，已保留数据');
      }
      const schedules = await ScheduleService.getScheduleByEvent(context, eventId);
      const followed: number = AppStorage.get<number>('liveFollowScheduleId') ?? 0;
      if (AppStorage.get<boolean>('liveFollowStopPending') === true) {
        return NativeDemoService.result('有待结束的实况窗，请先在设置中重试结束，再清理演示赛');
      }
      if (schedules.some((item: Schedule): boolean => item.id === followed)) {
        await LiveViewService.stop(context);
        if (AppStorage.get<boolean>('liveFollowStopPending') === true) {
          return NativeDemoService.result('系统尚未结束实况窗，请重试结束后再清理演示赛');
        }
      }
      await EventService.deleteEvent(context, eventId);
    }
    await store.delete('eventId');
    await store.flush();
    return NativeDemoService.result('实况窗演示赛已清理，其他赛事和账号已保留');
  }

  private static result(message: string, scheduleId: number = 0, ownerId: number = 0): NativeDemoResult {
    const result: NativeDemoResult = new NativeDemoResult();
    result.success = scheduleId > 0;
    result.scheduleId = scheduleId;
    result.ownerId = ownerId;
    result.message = message;
    return result;
  }

  private static minuteText(date: Date): string {
    const pad = (value: number): string => value.toString().padStart(2, '0');
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ` +
      `${pad(date.getHours())}:${pad(date.getMinutes())}`;
  }
}

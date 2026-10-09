import { common } from '@kit.AbilityKit';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { EventPresentation } from '../common/utils/EventPresentation';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { Registration } from '../model/Registration';
import { Schedule } from '../model/Schedule';
import { User } from '../model/User';
import { AuthService } from './AuthService';
import { EventService } from './EventService';
import { MyRegistrationItem, MyScheduledMatch, RegistrationService } from './RegistrationService';

export class PersonalEventItem {
  public registrationId: number = 0;
  public eventId: number = 0;
  public eventName: string = '';
  public itemName: string = '';
  public teamName: string = '';
  /** 体育类别（basketball 等），用于现有体育图标，不是 individual/team。 */
  public projectType: string = '';
  public status: string = 'unknown';
  public statusLabel: string = '状态待确认';
  public dateText: string = '';
  public venueName: string = '';
  public rejectReason: string = '';
}

export class PersonalUpcomingMatch {
  public eventId: number = 0;
  public eventName: string = '';
  public projectType: string = '';
  public timeText: string = '';
  public venueName: string = '';
  public teamName: string = '';
  public statusLabel: string = '';
  public scheduleId: number = 0;
}

/** 个人中心只读汇总：使用既有报名/赛程服务，不查询被学生端隐藏的赛程。 */
export class PersonalEventsService {
  public static async getMyEvents(context: common.Context): Promise<Array<PersonalEventItem>> {
    const user: User | null = await PersonalEventsService.currentUser(context);
    if (user === null) {
      return [];
    }
    const registrations: Array<MyRegistrationItem> =
      await RegistrationService.getMyRegistrationItems(context, user.id);
    const events: Array<Event> = await EventService.getEventList(context);
    const matches: Array<MyScheduledMatch> = await RegistrationService.getMyScheduledMatches(context, user.id);
    if (!await PersonalEventsService.isSameUser(context, user)) {
      return [];
    }
    return registrations.map((registration: MyRegistrationItem): PersonalEventItem => {
      const event: Event | undefined = events.find((item: Event): boolean => item.id === registration.eventId);
      const view: PersonalEventItem = new PersonalEventItem();
      view.registrationId = registration.registrationId;
      view.eventId = registration.eventId;
      view.eventName = event === undefined ? (registration.eventName || '赛事已不可用') :
        EventPresentation.displayName(event);
      view.itemName = registration.itemName || '项目已不可用';
      view.teamName = registration.teamName;
      view.projectType = event === undefined ? 'general' : PersonalEventsService.sportKind(event, registration);
      view.status = PersonalEventsService.registrationStatus(registration.status, event);
      view.statusLabel = PersonalEventsService.statusLabel(view.status);
      view.dateText = event === undefined ? '时间待确认' : EventPresentation.dateRange(event);
      view.rejectReason = registration.rejectReason;
      const match: MyScheduledMatch | undefined = matches.find((item: MyScheduledMatch): boolean =>
        item.eventId === view.eventId && item.eventItemId === registration.eventItemId);
      view.venueName = match === undefined ? '' : match.venueName;
      return view;
    });
  }

  public static async getUpcomingMatch(context: common.Context): Promise<PersonalUpcomingMatch | null> {
    const user: User | null = await PersonalEventsService.currentUser(context);
    if (user === null) {
      return null;
    }
    const registrations: Array<MyRegistrationItem> =
      await RegistrationService.getMyRegistrationItems(context, user.id);
    const matches: Array<MyScheduledMatch> = await RegistrationService.getMyScheduledMatches(context, user.id);
    const events: Array<Event> = await EventService.getEventList(context);
    if (!await PersonalEventsService.isSameUser(context, user)) {
      return null;
    }
    const now: number = Math.floor(Date.now() / 60000) * 60000;
    const upcoming: Array<MyScheduledMatch> = matches.filter((match: MyScheduledMatch): boolean => {
      const time: number | null = DateTimeUtil.parseLocalMinuteText(match.matchTime);
      return match.status === Schedule.STATUS_SCHEDULED && time !== null && time >= now &&
        events.some((event: Event): boolean => event.id === match.eventId && event.status === Event.STATUS_ONGOING) &&
        registrations.some((registration: MyRegistrationItem): boolean =>
          registration.status === Registration.STATUS_APPROVED && registration.eventItemId === match.eventItemId);
    });
    upcoming.sort((left: MyScheduledMatch, right: MyScheduledMatch): number =>
      left.matchTime === right.matchTime ? left.scheduleId - right.scheduleId :
        (left.matchTime < right.matchTime ? -1 : 1));
    if (upcoming.length > 0) {
      const match: MyScheduledMatch = upcoming[0];
      const event: Event | undefined = events.find((item: Event): boolean => item.id === match.eventId);
      const registration: MyRegistrationItem | undefined = registrations.find((item: MyRegistrationItem): boolean =>
        item.eventItemId === match.eventItemId && item.status === Registration.STATUS_APPROVED);
      if (event !== undefined && registration !== undefined) {
        const view: PersonalUpcomingMatch = PersonalEventsService.upcomingFromRegistration(event, registration);
        view.scheduleId = match.scheduleId;
        view.timeText = match.matchTime;
        view.venueName = match.venueName;
        view.statusLabel = '待参赛';
        return view;
      }
    }
    // 只有还没有可见赛程的有效报名才回退，已过期/已完赛对阵不会伪装成“待公布”。
    const candidates: Array<PersonalUpcomingMatch> = [];
    const orderedEvents: Array<Event> = events.slice().sort((left: Event, right: Event): number => {
      const leftTime: number = DateTimeUtil.parseLocalMinuteText(left.startTime) ?? Number.MAX_SAFE_INTEGER;
      const rightTime: number = DateTimeUtil.parseLocalMinuteText(right.startTime) ?? Number.MAX_SAFE_INTEGER;
      return leftTime - rightTime;
    });
    for (const event of orderedEvents) {
      const end: number | null = DateTimeUtil.parseLocalMinuteText(event.endTime);
      if (event.status === Event.STATUS_FINISHED || (end !== null && end < now) ||
        !PersonalEventsService.isActiveEventStatus(event.status)) {
        continue;
      }
      const registration: MyRegistrationItem | undefined = registrations.find((item: MyRegistrationItem): boolean =>
        item.eventId === event.id && item.status === Registration.STATUS_APPROVED &&
          !matches.some((match: MyScheduledMatch): boolean => match.eventItemId === item.eventItemId));
      if (registration !== undefined) {
        candidates.push(PersonalEventsService.upcomingFromRegistration(event, registration));
      }
    }
    return candidates.length > 0 ? candidates[0] : null;
  }

  private static upcomingFromRegistration(event: Event, registration: MyRegistrationItem): PersonalUpcomingMatch {
    const view: PersonalUpcomingMatch = new PersonalUpcomingMatch();
    view.eventId = event.id;
    view.eventName = EventPresentation.displayName(event);
    view.projectType = PersonalEventsService.sportKind(event, registration);
    view.timeText = '赛程待公布';
    view.teamName = registration.teamName;
    view.statusLabel = event.status === Event.STATUS_ONGOING ? '进行中' : '待参赛';
    return view;
  }

  private static sportKind(event: Event, registration: MyRegistrationItem): string {
    const item: EventItem = new EventItem();
    item.name = registration.itemName;
    item.type = registration.projectType;
    return EventPresentation.sportKind(event, [item]);
  }

  private static registrationStatus(status: string, event: Event | undefined): string {
    if (status === Registration.STATUS_REJECTED) {
      return 'rejected';
    }
    if (status === Registration.STATUS_PENDING) {
      return 'pending';
    }
    if (status !== Registration.STATUS_APPROVED || event === undefined) {
      return 'unknown';
    }
    if (event.status === Event.STATUS_ONGOING) {
      return 'ongoing';
    }
    if (event.status === Event.STATUS_FINISHED) {
      return 'finished';
    }
    return PersonalEventsService.isActiveEventStatus(event.status) ? 'upcoming' : 'unknown';
  }

  private static isActiveEventStatus(status: string): boolean {
    return status === Event.STATUS_NOT_STARTED || status === Event.STATUS_REGISTERING ||
      status === Event.STATUS_CLOSED || status === Event.STATUS_ONGOING;
  }

  private static statusLabel(status: string): string {
    switch (status) {
      case 'pending': return '审核中';
      case 'upcoming': return '待参赛';
      case 'ongoing': return '进行中';
      case 'finished': return '已结束';
      case 'rejected': return '已驳回';
      default: return '状态待确认';
    }
  }

  private static async currentUser(context: common.Context): Promise<User | null> {
    const user: User | null = await AuthService.getCurrentUser(context);
    return user !== null && user.id > 0 && user.enabled ? user : null;
  }

  private static async isSameUser(context: common.Context, expected: User): Promise<boolean> {
    const current: User | null = await PersonalEventsService.currentUser(context);
    return current !== null && current.id === expected.id && current.account === expected.account;
  }
}

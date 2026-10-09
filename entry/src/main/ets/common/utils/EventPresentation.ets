import { Event } from '../../model/Event';
import { EventItem } from '../../model/EventItem';
import { DateTimeUtil } from './DateTimeUtil';

/** Read-only presentation helpers; persisted names, dates and event status stay unchanged. */
export class EventPresentation {
  public static isDemo(event: Event): boolean {
    return /^\s*\[演示\]/.test(event.name);
  }

  public static displayName(event: Event): string {
    const name: string = event.name.replace(/^\s*\[演示\]\s*/, '').trim();
    return name.length > 0 ? name : '未命名赛事';
  }

  public static displayDescription(event: Event): string {
    if (EventPresentation.isDemo(event) && event.description.startsWith('[多校演示-v1:')) {
      return '本地演示赛事，用于体验学校切换、报名状态、比赛对阵和成绩展示。';
    }
    return event.description;
  }

  /** A shared pictogram is meaningful only when every identified sport agrees. */
  public static sportKind(event: Event, items: EventItem[]): string {
    const kinds: string[] = [];
    EventPresentation.collectSports(event.name, kinds);
    items.forEach((item: EventItem) => {
      EventPresentation.collectSports(item.name, kinds);
    });
    return kinds.length === 1 ? kinds[0] : 'general';
  }

  public static sportLabel(kind: string): string {
    switch (kind) {
      case 'basketball': return '篮球';
      case 'football': return '足球';
      case 'badminton': return '羽毛球';
      case 'table_tennis': return '乒乓球';
      case 'volleyball': return '排球';
      case 'tennis': return '网球';
      case 'running': return '田径';
      case 'swimming': return '游泳';
      case 'skipping': return '跳绳';
      default: return '体育赛事';
    }
  }

  public static dateRange(event: Event): string {
    const start: Date | null = EventPresentation.parseDate(event.startTime);
    const end: Date | null = EventPresentation.parseDate(event.endTime);
    if (start === null && end === null) {
      return '时间待定';
    }
    if (start === null && end !== null) {
      return `截至${EventPresentation.monthDay(end)}`;
    }
    if (start !== null && end === null) {
      return `${EventPresentation.monthDay(start)}起`;
    }
    if (start === null || end === null || end.getTime() < start.getTime()) {
      return '时间待定';
    }
    if (start.getFullYear() !== end.getFullYear()) {
      return `${start.getFullYear()}年${EventPresentation.monthDay(start)}—` +
        `${end.getFullYear()}年${EventPresentation.monthDay(end)}`;
    }
    if (start.getMonth() !== end.getMonth()) {
      return `${EventPresentation.monthDay(start)}—${EventPresentation.monthDay(end)}`;
    }
    if (start.getDate() !== end.getDate()) {
      return `${EventPresentation.monthDay(start)}—${end.getDate()}日`;
    }
    return EventPresentation.monthDay(start);
  }

  public static deadlineLabel(event: Event): string {
    switch (event.status) {
      case Event.STATUS_REGISTERING: {
        const deadline: Date | null = EventPresentation.parseDate(event.registerDeadline);
        if (deadline === null) {
          return '截止时间待定';
        }
        const start: Date | null = EventPresentation.parseDate(event.startTime);
        const year: string = start !== null && deadline.getFullYear() !== start.getFullYear() ?
          `${deadline.getFullYear()}年` : '';
        return `${year}${EventPresentation.monthDay(deadline)}截止`;
      }
      case Event.STATUS_NOT_STARTED: return '报名未开始';
      case Event.STATUS_CLOSED: return '报名已截止';
      case Event.STATUS_ONGOING: return '比赛进行中';
      case Event.STATUS_FINISHED: return '赛事已结束';
      default: return '状态待确认';
    }
  }

  /** Bring current opportunities forward without changing the service's list order. */
  public static orderForDiscovery(events: Event[]): Event[] {
    const ordered: Event[] = events.slice();
    ordered.sort((left: Event, right: Event) => {
      const statusOrder: number = EventPresentation.discoveryPriority(left.status) -
        EventPresentation.discoveryPriority(right.status);
      if (statusOrder !== 0) {
        return statusOrder;
      }
      const leftStart: Date | null = EventPresentation.parseDate(left.startTime);
      const rightStart: Date | null = EventPresentation.parseDate(right.startTime);
      if (leftStart !== null && rightStart === null) {
        return -1;
      }
      if (leftStart === null && rightStart !== null) {
        return 1;
      }
      if (leftStart !== null && rightStart !== null && leftStart.getTime() !== rightStart.getTime()) {
        return leftStart.getTime() - rightStart.getTime();
      }
      return left.id - right.id;
    });
    return ordered;
  }

  /** Actual ongoing events lead, followed by registering events; no invented popularity. */
  public static selectFeatured(events: Event[]): Event | null {
    const eligible: Event[] = events.filter((event: Event) =>
      event.status === Event.STATUS_ONGOING || event.status === Event.STATUS_REGISTERING);
    eligible.sort((left: Event, right: Event) => {
      const leftOngoing: number = left.status === Event.STATUS_ONGOING ? 0 : 1;
      const rightOngoing: number = right.status === Event.STATUS_ONGOING ? 0 : 1;
      if (leftOngoing !== rightOngoing) {
        return leftOngoing - rightOngoing;
      }
      const leftDemo: number = EventPresentation.isDemo(left) ? 1 : 0;
      const rightDemo: number = EventPresentation.isDemo(right) ? 1 : 0;
      if (leftDemo !== rightDemo) {
        return leftDemo - rightDemo;
      }
      const leftStart: Date | null = EventPresentation.parseDate(left.startTime);
      const rightStart: Date | null = EventPresentation.parseDate(right.startTime);
      if (leftStart !== null && rightStart === null) {
        return -1;
      }
      if (leftStart === null && rightStart !== null) {
        return 1;
      }
      if (leftStart !== null && rightStart !== null && leftStart.getTime() !== rightStart.getTime()) {
        return leftStart.getTime() - rightStart.getTime();
      }
      return left.id - right.id;
    });
    return eligible.length > 0 ? eligible[0] : null;
  }

  private static discoveryPriority(status: string): number {
    switch (status) {
      case Event.STATUS_ONGOING: return 0;
      case Event.STATUS_REGISTERING: return 1;
      case Event.STATUS_NOT_STARTED: return 2;
      case Event.STATUS_CLOSED: return 3;
      case Event.STATUS_FINISHED: return 4;
      default: return 5;
    }
  }

  private static parseDate(value: string): Date | null {
    const normalized: string = /^\d{4}-\d{2}-\d{2}$/.test(value) ? `${value} 00:00` : value;
    const time: number | null = DateTimeUtil.parseLocalMinuteText(normalized);
    return time === null ? null : new Date(time);
  }

  private static monthDay(date: Date): string {
    return `${date.getMonth() + 1}月${date.getDate()}日`;
  }

  private static collectSports(name: string, kinds: string[]): void {
    if (/篮球|basketball/i.test(name)) {
      EventPresentation.addKind('basketball', kinds);
    }
    if (/足球|football|soccer/i.test(name)) {
      EventPresentation.addKind('football', kinds);
    }
    if (/羽毛球|羽球|badminton/i.test(name)) {
      EventPresentation.addKind('badminton', kinds);
    }
    if (/乒乓|table[ _-]?tennis|ping[ _-]?pong/i.test(name)) {
      EventPresentation.addKind('table_tennis', kinds);
    }
    if (/排球|volleyball/i.test(name)) {
      EventPresentation.addKind('volleyball', kinds);
    }
    const withoutTableTennis: string = name.replace(/table[ _-]?tennis/gi, '');
    if (/网球|tennis/i.test(withoutTableTennis)) {
      EventPresentation.addKind('tennis', kinds);
    }
    if (/田径|短跑|长跑|跑步|马拉松|接力跑|\d+\s*米跑|running|sprint|marathon/i.test(name)) {
      EventPresentation.addKind('running', kinds);
    }
    if (/游泳|自由泳|蛙泳|仰泳|蝶泳|swimming/i.test(name)) {
      EventPresentation.addKind('swimming', kinds);
    }
    if (/跳绳|skipping|jump[ _-]?rope/i.test(name)) {
      EventPresentation.addKind('skipping', kinds);
    }
  }

  private static addKind(kind: string, kinds: string[]): void {
    if (kinds.indexOf(kind) < 0) {
      kinds.push(kind);
    }
  }
}

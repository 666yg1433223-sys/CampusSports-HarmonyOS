import { User } from '../../model/User';

export class EntryRouteRequest {
  public targetPage: string = '';
  public eventId: number = 0;
  public tabIndex: number = 0;
  public ownerId: number = 0;
}

export class EntryRouteResolution {
  public status: string = 'reject';
  public route: EntryRouteRequest = new EntryRouteRequest();
}

/** 通知、服务卡片与实况窗共用的纯路由边界；不访问登录存储或 UI。 */
export class EntryRoutePolicy {
  public static parseParameters(parameters: Record<string, Object> | undefined): EntryRouteRequest | null {
    if (parameters === undefined) {
      return null;
    }
    let fields: Record<string, Object> = parameters;
    const nested: Object | undefined = parameters['params'];
    if (nested !== undefined) {
      try {
        const decoded: Object = typeof nested === 'string' ? JSON.parse(nested) : nested;
        if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
          return null;
        }
        fields = decoded as Record<string, Object>;
      } catch (err) {
        return null;
      }
    }
    if (typeof fields['targetPage'] !== 'string') {
      return null;
    }
    return EntryRoutePolicy.parseFields(fields['targetPage'] as string,
      EntryRoutePolicy.parameterText(fields['eventId']), EntryRoutePolicy.parameterText(fields['tabIndex']),
      EntryRoutePolicy.parameterText(fields['ownerId']));
  }

  public static parseFields(targetPage: string, eventText: string = '', tabText: string = '',
    ownerText: string = ''): EntryRouteRequest | null {
    const allowed: Array<string> = ['pages/Index', 'pages/EventDetailPage', 'pages/AdminSchedulePage',
      'pages/MySchedulePage', 'pages/ResultPage'];
    if (!allowed.includes(targetPage)) {
      return null;
    }
    const eventId: number = EntryRoutePolicy.readInteger(eventText);
    const tabIndex: number = EntryRoutePolicy.readInteger(tabText);
    const ownerId: number = EntryRoutePolicy.readInteger(ownerText);
    if (eventId < 0 || tabIndex < 0 || tabIndex > 3 || ownerId < 0) {
      return null;
    }
    if ((targetPage === 'pages/EventDetailPage' || targetPage === 'pages/AdminSchedulePage') && eventId === 0) {
      return null;
    }
    if (targetPage !== 'pages/Index' && tabText !== '') {
      return null;
    }
    const route: EntryRouteRequest = new EntryRouteRequest();
    route.targetPage = targetPage;
    route.eventId = eventId;
    // 旧入口的“我的赛事”(2) 与“我的”(3) 统一进入新的个人赛事页。
    // 在校验后归一化，避免把越界输入误当成有效入口；重复解析也保持相同结果。
    route.tabIndex = tabIndex === 3 ? 2 : tabIndex;
    route.ownerId = ownerId;
    return route;
  }

  public static parseUri(uri: string): EntryRouteRequest | null {
    const prefix: string = 'campus://notification?';
    if (!uri.startsWith(prefix)) {
      return null;
    }
    const values: Record<string, string> = {};
    const seen: Array<string> = [];
    try {
      const invalid: boolean = uri.substring(prefix.length).split('&').some((field: string): boolean => {
        const separator: number = field.indexOf('=');
        if (separator <= 0) {
          return true;
        }
        const key: string = decodeURIComponent(field.substring(0, separator));
        if (!['page', 'eventId', 'tabIndex', 'ownerId'].includes(key) || seen.includes(key)) {
          return true;
        }
        seen.push(key);
        values[key] = decodeURIComponent(field.substring(separator + 1));
        return false;
      });
      if (invalid) {
        return null;
      }
      return EntryRoutePolicy.parseFields(values['page'] ?? '', values['eventId'] ?? '',
        values['tabIndex'] ?? '', values['ownerId'] ?? '');
    } catch (err) {
      // 不合法的 URI 转义属于输入拒绝，不触发页面跳转。
      return null;
    }
  }

  public static resolve(route: EntryRouteRequest, userId: number, role: string): EntryRouteResolution {
    const result: EntryRouteResolution = new EntryRouteResolution();
    const validated: EntryRouteRequest | null = EntryRoutePolicy.parseFields(route.targetPage,
      route.eventId.toString(), route.targetPage === 'pages/Index' ? route.tabIndex.toString() : '',
      route.ownerId.toString());
    if (validated === null) {
      return result;
    }
    if (userId === 0) {
      result.status = 'defer';
      return result;
    }
    if (!Number.isSafeInteger(userId) || userId < 0 ||
      ![User.ROLE_ADMIN, User.ROLE_TEACHER, User.ROLE_STUDENT].includes(role)) {
      return result;
    }
    if (validated.ownerId > 0 && validated.ownerId !== userId) {
      return result;
    }
    if (validated.targetPage === 'pages/MySchedulePage' && role !== User.ROLE_STUDENT) {
      return result;
    }
    if (validated.targetPage === 'pages/AdminSchedulePage' && role === User.ROLE_STUDENT) {
      validated.targetPage = 'pages/EventDetailPage';
    }
    result.status = 'ready';
    result.route = validated;
    return result;
  }

  public static isNewVersion(version: number, consumedVersion: number): boolean {
    return Number.isSafeInteger(version) && version > 0 && version > consumedVersion;
  }

  private static readInteger(value: string): number {
    if (value === '') {
      return 0;
    }
    if (!/^\d+$/.test(value)) {
      return -1;
    }
    const parsed: number = Number(value);
    return Number.isSafeInteger(parsed) ? parsed : -1;
  }

  private static parameterText(value: Object | undefined): string {
    if (value === undefined) {
      return '';
    }
    if (typeof value === 'string' || typeof value === 'number') {
      return value.toString();
    }
    return 'invalid';
  }
}

import { Event } from '../../model/Event';
import { User } from '../../model/User';

/** 只读取赛事与学生档案，不接收首页浏览学校。 */
export class RegistrationEligibility {
  public static scopeMessage(event: Event, user: User): string {
    if (event.scope === Event.SCOPE_ALL) {
      return '';
    }
    if (event.scope !== Event.SCOPE_SCHOOL && event.scope !== Event.SCOPE_COLLEGE &&
      event.scope !== Event.SCOPE_CLASS) {
      return '赛事参赛范围待确认，暂不能报名';
    }
    const hostSchool: string = event.hostSchool.trim();
    if (hostSchool === '') {
      return '赛事主办学校待确认，暂不能报名';
    }
    if (user.school.trim() !== hostSchool) {
      return `该赛事仅限${hostSchool}学生，您的所属学校不符合报名范围`;
    }
    if (event.scope === Event.SCOPE_SCHOOL) {
      return '';
    }
    const allowed: Array<string> = RegistrationEligibility.splitScopeValue(event.scopeValue);
    if (allowed.length === 0) {
      return '赛事参赛范围待确认，暂不能报名';
    }
    const affiliation: string = event.scope === Event.SCOPE_COLLEGE ? user.college.trim() : user.className.trim();
    return allowed.includes(affiliation) ? '' : `该赛事仅限${event.scopeValue}，您的所属信息不符合报名范围`;
  }

  public static scopeLabel(event: Event): string {
    if (event.scope === Event.SCOPE_ALL) {
      return '面向各校学生';
    }
    if (event.hostSchool.trim() === '') {
      return '主办学校待确认';
    }
    if (event.scope === Event.SCOPE_SCHOOL) {
      return `仅限${event.hostSchool}`;
    }
    if (event.scope === Event.SCOPE_COLLEGE || event.scope === Event.SCOPE_CLASS) {
      return `${event.hostSchool} · ${event.scopeValue.trim() === '' ? '范围待确认' : event.scopeValue}`;
    }
    return '范围待确认';
  }

  private static splitScopeValue(value: string): Array<string> {
    const result: Array<string> = [];
    for (const part of value.replace(/，/g, ',').split(',')) {
      const name: string = part.trim();
      if (name !== '') {
        result.push(name);
      }
    }
    return result;
  }
}

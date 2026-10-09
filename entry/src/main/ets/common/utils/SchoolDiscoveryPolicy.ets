import { Event } from '../../model/Event';

export type SchoolDiscoveryChannel = 'campus' | 'inter';

/** 浏览筛选与报名资格分离：此策略不修改用户学校，也不授予报名资格。 */
export class SchoolDiscoveryPolicy {
  public static matches(event: Event, school: string, channel: SchoolDiscoveryChannel): boolean {
    const selectedSchool: string = school.trim();
    if (selectedSchool === '' || event.hostSchool.trim() === '') {
      return false;
    }
    if (channel === 'inter') {
      return event.isInterSchool && event.scope === Event.SCOPE_ALL;
    }
    return !event.isInterSchool && event.hostSchool.trim() === selectedSchool;
  }
}

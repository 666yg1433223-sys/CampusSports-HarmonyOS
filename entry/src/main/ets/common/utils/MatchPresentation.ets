import { Event } from '../../model/Event';

/** Only generated multi-school fixtures may omit their repeated school prefix on match cards. */
export class MatchPresentation {
  public static isMultiSchoolDemo(event: Event): boolean {
    const school: string = event.hostSchool.trim();
    return school !== '' && event.name.startsWith('[演示]') &&
      (event.description.startsWith(`[多校演示-v1:${school}:ongoing]\n`) ||
        event.description.startsWith(`[多校演示-v1:${school}:finished]\n`));
  }

  public static teamName(name: string, school: string, isMultiSchoolDemo: boolean): string {
    if (!isMultiSchoolDemo || school.trim() === '') {
      return name;
    }
    const prefix: string = school.trim().replace('（演示）', '');
    if (name === `${prefix}蓝队（演示）`) {
      return '蓝队';
    }
    if (name === `${prefix}橙队（演示）`) {
      return '橙队';
    }
    return name;
  }
}

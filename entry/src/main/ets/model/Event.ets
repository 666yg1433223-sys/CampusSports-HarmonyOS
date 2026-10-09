/**
 * 赛事实体，字段与《毕设数据字典》一致。
 */
export class Event {
  public static readonly STATUS_NOT_STARTED: string = 'not_started';
  public static readonly STATUS_REGISTERING: string = 'registering';
  public static readonly STATUS_CLOSED: string = 'closed';
  public static readonly STATUS_ONGOING: string = 'ongoing';
  public static readonly STATUS_FINISHED: string = 'finished';
  /** 参赛范围：不限 */
  public static readonly SCOPE_ALL: string = 'all';
  /** 参赛范围：仅本校 */
  public static readonly SCOPE_SCHOOL: string = 'school';
  /** 参赛范围：仅指定学院 */
  public static readonly SCOPE_COLLEGE: string = 'college';
  /** 参赛范围：仅指定班级 */
  public static readonly SCOPE_CLASS: string = 'class';

  public id: number = 0;
  public name: string = '';
  public description: string = '';
  /** 随包示意封面的资源键；空字符串表示按比赛项目自动匹配。 */
  public coverKey: string = '';
  /** 比赛规则（默认空） */
  public rule: string = '';
  /** 性别组：男子/女子/混合/不限（默认空表示未设置） */
  public genderGroup: string = '';
  /** 参赛范围：all / school / college / class */
  public scope: string = 'all';
  /** 参赛范围值：学院名或班级名，多个用逗号分隔；all/school 时为空 */
  public scopeValue: string = '';
  /** 主办学校；浏览学校的切换不修改赛事归属。 */
  public hostSchool: string = '';
  /** 校际赛事需显式发布；scope=all 本身不代表校际。 */
  public isInterSchool: boolean = false;
  public startTime: string = '';
  public endTime: string = '';
  public registerDeadline: string = '';
  public status: string = Event.STATUS_NOT_STARTED;
  public createdBy: number = 0;
}

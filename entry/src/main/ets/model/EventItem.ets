/**
 * 赛事项目实体：个人项目或团体项目。
 */
export class EventItem {
  public static readonly TYPE_INDIVIDUAL: string = 'individual';
  public static readonly TYPE_TEAM: string = 'team';

  public id: number = 0;
  public eventId: number = 0;
  public name: string = '';
  public type: string = EventItem.TYPE_INDIVIDUAL;
  /** 比赛形式与报名名单上限独立保存；空串保留旧版自定义项目。 */
  public formatCode: string = '';
  public maxParticipants: number = 0;
  public teamSizeLimit: number = 1;
}

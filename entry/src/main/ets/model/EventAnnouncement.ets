/**
 * 赛事公告实体：管理员针对某场赛事发布的公告。
 */
export class EventAnnouncement {
  public id: number = 0;
  public eventId: number = 0;
  public title: string = '';
  public content: string = '';
  public createTime: string = '';
  /** 是否置顶（1=置顶，0=普通） */
  public isTop: boolean = false;
}

/**
 * 赛事可用时间段实体，字段与《毕设数据字典》一致。
 * slotDate 格式 yyyy-MM-dd，startTime/endTime 格式 HH:mm。
 */
export class EventTimeSlot {
  public id: number = 0;
  public eventId: number = 0;
  public venueId: number = 0;
  public slotDate: string = '';
  public startTime: string = '';
  public endTime: string = '';
}

/**
 * 操作日志实体，字段与《毕设数据字典》operation_log 表一致。
 */
export class OperationLog {
  public id: number = 0;
  /** 操作人用户 id（未知时 0） */
  public operatorId: number = 0;
  /** 操作人姓名 */
  public operatorName: string = '';
  /** 操作人角色：student / teacher / admin */
  public role: string = '';
  /** 操作类型标识（英文小写，界面显示时转中文） */
  public action: string = '';
  /** 操作对象说明（谁/什么对象） */
  public target: string = '';
  /** 操作详情（驳回原因、比分等） */
  public detail: string = '';
  /** 操作时间，格式 yyyy-MM-dd HH:mm */
  public createTime: string = '';
}

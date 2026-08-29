/**
 * 报名记录实体。
 */
export class Registration {
  public static readonly STATUS_PENDING: string = 'pending';
  public static readonly STATUS_APPROVED: string = 'approved';
  public static readonly STATUS_REJECTED: string = 'rejected';

  public id: number = 0;
  public eventItemId: number = 0;
  public userId: number = 0;
  public teamId: number | null = null;
  public status: string = Registration.STATUS_PENDING;
  public createdAt: string = '';
  /** 驳回原因（待审核/已通过时为空） */
  public rejectReason: string = '';
}

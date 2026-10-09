import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { User } from '../model/User';
import { OperationLog } from '../model/OperationLog';
import { DBHelper } from '../data/DBHelper';
import { OperationLogDao } from '../data/OperationLogDao';

const OP_LOG_TAG: string = 'OperationLogService';

/**
 * 操作日志业务服务：
 * - 关键操作埋点统一走 record()，写入失败只记日志、绝不影响原业务结果（埋点容错）；
 * - getLogs() 供管理员操作日志页按时间倒序展示。
 */
export class OperationLogService {
  /** 报名审核通过 */
  public static readonly ACTION_AUDIT_APPROVE: string = 'audit_approve';
  /** 报名审核驳回（带原因） */
  public static readonly ACTION_AUDIT_REJECT: string = 'audit_reject';
  /** 删除赛事 */
  public static readonly ACTION_DELETE_EVENT: string = 'delete_event';
  /** 删除公告 */
  public static readonly ACTION_DELETE_ANNOUNCEMENT: string = 'delete_announcement';
  /** 录入比赛比分 */
  public static readonly ACTION_RECORD_SCORE: string = 'record_score';
  /** 修改比赛比分 */
  public static readonly ACTION_UPDATE_SCORE: string = 'update_score';
  /** 启用账号 */
  public static readonly ACTION_USER_ENABLE: string = 'user_enable';
  /** 禁用账号 */
  public static readonly ACTION_USER_DISABLE: string = 'user_disable';

  /**
   * 写入一条操作日志。整个方法内部 try/catch，任何失败都不向外抛出，
   * 保证业务操作（审核/删除/改分/启停账号）不会因日志失败而受影响。
   */
  public static async record(context: common.Context, operator: User | null, action: string,
    target: string, detail: string): Promise<void> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<void>('OperationLogService', 'record', [operator, action, target, detail]);
    }
    try {
      await DBHelper.getInstance().init(context);
      const log: OperationLog = new OperationLog();
      log.operatorId = operator === null ? 0 : operator.id;
      log.operatorName = operator === null ? '未知用户' : operator.name;
      log.role = operator === null ? '' : operator.role;
      log.action = action;
      log.target = target;
      log.detail = detail;
      log.createTime = DateTimeUtil.currentMinuteText();
      await new OperationLogDao().insertLog(log);
      Logger.info(OP_LOG_TAG, `Operation log recorded: ${action}, target: ${target}`);
    } catch (err) {
      Logger.error(OP_LOG_TAG, `Record operation log failed (business result unaffected): ${JSON.stringify(err)}`);
    }
  }

  /**
   * 查询全部操作日志（时间倒序），供管理员操作日志页展示。
   */
  public static async getLogs(context: common.Context): Promise<Array<OperationLog>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<OperationLog>>('OperationLogService', 'getLogs', []);
    }
    await DBHelper.getInstance().init(context);
    return await new OperationLogDao().findAll();
  }

  /** 操作类型中文标签，供日志页展示。 */
  public static getActionLabel(action: string): string {
    if (action === OperationLogService.ACTION_AUDIT_APPROVE) {
      return '报名审核通过';
    }
    if (action === OperationLogService.ACTION_AUDIT_REJECT) {
      return '报名审核驳回';
    }
    if (action === OperationLogService.ACTION_DELETE_EVENT) {
      return '删除赛事';
    }
    if (action === OperationLogService.ACTION_DELETE_ANNOUNCEMENT) {
      return '删除公告';
    }
    if (action === OperationLogService.ACTION_RECORD_SCORE) {
      return '录入比分';
    }
    if (action === OperationLogService.ACTION_UPDATE_SCORE) {
      return '修改比分';
    }
    if (action === OperationLogService.ACTION_USER_ENABLE) {
      return '启用账号';
    }
    if (action === OperationLogService.ACTION_USER_DISABLE) {
      return '禁用账号';
    }
    return action;
  }

  /** 操作人角色中文标签，供日志页展示。 */
  public static getRoleLabel(role: string): string {
    if (role === User.ROLE_ADMIN) {
      return '管理员';
    }
    if (role === User.ROLE_TEACHER) {
      return '教师';
    }
    if (role === User.ROLE_STUDENT) {
      return '学生';
    }
    return '未知';
  }
}

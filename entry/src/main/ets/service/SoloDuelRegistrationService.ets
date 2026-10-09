import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { AuthService } from './AuthService';
import { EventService } from './EventService';
import { RegistrationResult, RegistrationService } from './RegistrationService';
import { SportFormatPolicy } from '../common/utils/SportFormatPolicy';
import { DBHelper } from '../data/DBHelper';
import { EventItemDao } from '../data/EventItemDao';
import { User } from '../model/User';

/** 单打用一人参赛单位复用现有对阵与审核流程，学生无需创建队伍。 */
export class SoloDuelRegistrationService {
  private static registrationQueue: Promise<void> = Promise.resolve();

  public static async register(context: common.Context, itemId: number, userId: number): Promise<RegistrationResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<RegistrationResult>('SoloDuelRegistrationService', 'register', [itemId, userId]);
    }
    const operation: Promise<RegistrationResult> = SoloDuelRegistrationService.registrationQueue.then(() =>
      SoloDuelRegistrationService.registerCurrentStudent(context, itemId, userId));
    SoloDuelRegistrationService.registrationQueue = operation.then((): void => {}, (): void => {});
    return operation;
  }

  private static async registerCurrentStudent(context: common.Context, itemId: number,
    userId: number): Promise<RegistrationResult> {
    const rejected: RegistrationResult = new RegistrationResult();
    const user: User | null = await AuthService.getCurrentUser(context);
    if (user === null || user.id !== userId || user.role !== User.ROLE_STUDENT || !user.enabled) {
      rejected.message = '请使用当前学生账号报名';
      return rejected;
    }
    if (user.name.trim() === '') {
      rejected.message = '请先在个人资料中填写姓名';
      return rejected;
    }
    await DBHelper.getInstance().init(context);
    const item = await new EventItemDao().findById(itemId);
    if (item === null || !SportFormatPolicy.isSoloDuel(item) || item.teamSizeLimit !== 1) {
      rejected.message = '该项目不支持单打报名，请重新打开赛事';
      return rejected;
    }
    // 与详情入口使用同一赛事状态读取，过期或受限报名由原报名规则拒绝。
    await EventService.getEventDetail(context, item.eventId);
    const current: User | null = await AuthService.getCurrentUser(context);
    if (current === null || current.id !== user.id || current.account !== user.account) {
      rejected.message = '账号已切换，请重新报名';
      return rejected;
    }
    const result: RegistrationResult = await RegistrationService.createTeam(context, item.id, user.id, user.name);
    if (result.success) {
      result.message = '报名成功，等待审核';
    }
    return result;
  }
}

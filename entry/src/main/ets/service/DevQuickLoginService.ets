import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { User } from '../model/User';
import { AuthService, LoginResult } from './AuthService';
import { UserService } from './UserService';
import { RemoteGateway } from '../data/RemoteGateway';

const DEV_LOGIN_TAG: string = 'DevQuickLoginService';

/**
 * 开发快捷登录服务（仅开发阶段使用，正式界面不可见）：
 * 管理员/教师/学生一键登录，教师账号缺失时自动补建后走真实登录流程。
 */
export class DevQuickLoginService {
  /** 管理员开发账号 */
  public static readonly ADMIN_ACCOUNT: string = 'admin';
  /** 教师开发账号 */
  public static readonly TEACHER_ACCOUNT: string = 'T20230001';
  /** 学生开发账号 */
  public static readonly STUDENT_ACCOUNT: string = '20230001';
  /** 开发账号统一密码 */
  public static readonly DEFAULT_PASSWORD: string = '123456';
  /** 教师账号缺失时补建的姓名 */
  public static readonly TEACHER_NAME: string = '开发教师';

  /**
   * 一键登录：按角色取对应开发账号并调用 AuthService 真实登录流程。
   * 教师账号不存在时先自动补建；学生账号不存在或被禁用时返回中文提示。
   */
  public static async quickLogin(context: common.Context, role: string): Promise<LoginResult> {
    await AuthService.ensureReady(context);
    let account: string = '';
    if (role === User.ROLE_ADMIN) {
      account = DevQuickLoginService.ADMIN_ACCOUNT;
    } else if (role === User.ROLE_TEACHER) {
      if (!RemoteGateway.isEnabled()) {
        const ensureResult = await UserService.ensureDevAccountExists(context,
          DevQuickLoginService.TEACHER_ACCOUNT, DevQuickLoginService.TEACHER_NAME,
          DevQuickLoginService.DEFAULT_PASSWORD, User.ROLE_TEACHER);
        if (!ensureResult.success) {
          const failed: LoginResult = new LoginResult();
          failed.message = ensureResult.message;
          return failed;
        }
      }
      account = DevQuickLoginService.TEACHER_ACCOUNT;
    } else if (role === User.ROLE_STUDENT) {
      account = DevQuickLoginService.STUDENT_ACCOUNT;
    } else {
      const invalid: LoginResult = new LoginResult();
      invalid.message = '开发快捷登录角色不合法';
      return invalid;
    }
    Logger.info(DEV_LOGIN_TAG, `Dev quick login, role=${role}, account=${account}`);
    return await AuthService.login(context, account, DevQuickLoginService.DEFAULT_PASSWORD);
  }
}

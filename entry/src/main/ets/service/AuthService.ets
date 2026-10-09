import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from '../common/utils/Logger';
import { PasswordUtil } from '../common/utils/PasswordUtil';
import { User } from '../model/User';
import { DBHelper } from '../data/DBHelper';
import { SeedData } from '../data/SeedData';
import { UserDao } from '../data/UserDao';
import { RemoteGateway } from '../data/RemoteGateway';

const AUTH_TAG: string = 'AuthService';
const PREFERENCES_NAME: string = 'campus_sports_preferences';
const KEY_CURRENT_USER_ID: string = 'current_user_id';

/**
 * 登录结果：success 为是否成功，message 为可展示的原因。
 */
export class LoginResult {
  public success: boolean = false;
  public message: string = '';
  public user: User | null = null;
}

/**
 * 认证服务：登录校验、密码加密比对、登录态保存与清除、当前用户获取。
 */
export class AuthService {
  /**
   * 是否为管理员（赛事/审核/账号/公告/测试数据等管理操作仅管理员可用）。
   */
  public static isAdmin(user: User | null): boolean {
    return user !== null && user.role === User.ROLE_ADMIN;
  }

  /**
   * 是否为教师。
   */
  public static isTeacher(user: User | null): boolean {
    return user !== null && user.role === User.ROLE_TEACHER;
  }

  /**
   * 是否可查看管理类只读页面（赛事列表/审核列表/名单/统计/结果）。
   */
  public static canViewAdminPages(user: User | null): boolean {
    return AuthService.isAdmin(user) || AuthService.isTeacher(user);
  }

  /**
   * 是否可录入/修改比分（管理员与教师均可）。
   */
  public static canEditScores(user: User | null): boolean {
    return AuthService.isAdmin(user) || AuthService.isTeacher(user);
  }

  /**
   * 账号密码登录：成功后保存登录态并返回用户。
   */
  public static async login(context: common.Context, account: string, password: string): Promise<LoginResult> {
    const result: LoginResult = new LoginResult();
    const normalizedAccount: string = account.trim();
    if (normalizedAccount === '') {
      result.message = '请输入账号';
      return result;
    }
    if (password === '') {
      result.message = '请输入密码';
      return result;
    }

    await AuthService.ensureReady(context);
    if (RemoteGateway.isEnabled()) {
      try {
        result.user = await RemoteGateway.login(context, normalizedAccount, password);
        result.success = true;
        result.message = '登录成功';
      } catch (err) {
        result.message = (err as Error).message || '无法连接服务器，请检查网络与服务器设置';
      }
      return result;
    }
    const userDao: UserDao = new UserDao();
    const user: User | null = await userDao.findByAccount(normalizedAccount);
    if (user === null) {
      result.message = '账号不存在，请检查后重试';
      return result;
    }

    const hashedPassword: string = await PasswordUtil.hashPassword(password);
    if (user.password !== hashedPassword) {
      result.message = '密码错误，请重新输入';
      return result;
    }
    if (!user.enabled) {
      result.message = '该账号已被禁用，请联系管理员';
      return result;
    }

    await AuthService.saveCurrentUserId(context, user.id);
    result.success = true;
    result.message = '登录成功';
    result.user = user;
    Logger.info(AUTH_TAG, `Login succeeded, user id: ${user.id}`);
    return result;
  }

  /**
   * 获取当前登录用户；未登录或登录态失效时返回 null。
   */
  public static async getCurrentUser(context: common.Context): Promise<User | null> {
    await AuthService.ensureReady(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.getCurrentUser(context);
    }
    const userId: number | null = await AuthService.getCurrentUserId(context);
    if (userId === null) {
      return null;
    }
    const userDao: UserDao = new UserDao();
    const user: User | null = await userDao.findById(userId);
    if (user === null || !user.enabled) {
      await AuthService.clearCurrentUserId(context);
      return null;
    }
    return user;
  }

  /**
   * 退出登录：清除本地登录态。
   */
  public static async logout(context: common.Context): Promise<void> {
    await RemoteGateway.logout(context);
    Logger.info(AUTH_TAG, 'Logged out, login state cleared.');
  }

  public static async ensureReady(context: common.Context): Promise<void> {
    await RemoteGateway.initialize(context);
    await DBHelper.getInstance().init(context);
    await SeedData.ensureSeedData();
  }

  private static async getPreferences(context: common.Context): Promise<preferences.Preferences> {
    return await preferences.getPreferences(context, PREFERENCES_NAME);
  }

  private static async getCurrentUserId(context: common.Context): Promise<number | null> {
    const authPreferences: preferences.Preferences = await AuthService.getPreferences(context);
    const value: preferences.ValueType = await authPreferences.get(KEY_CURRENT_USER_ID, -1);
    if (typeof value !== 'number' || value < 0) {
      return null;
    }
    return value;
  }

  private static async saveCurrentUserId(context: common.Context, userId: number): Promise<void> {
    const authPreferences: preferences.Preferences = await AuthService.getPreferences(context);
    await authPreferences.put(KEY_CURRENT_USER_ID, userId);
    await authPreferences.flush();
  }

  private static async clearCurrentUserId(context: common.Context): Promise<void> {
    const authPreferences: preferences.Preferences = await AuthService.getPreferences(context);
    await authPreferences.delete(KEY_CURRENT_USER_ID);
    await authPreferences.flush();
  }
}

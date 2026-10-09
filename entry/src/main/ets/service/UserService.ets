import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { User } from '../model/User';
import { UserDao } from '../data/UserDao';
import { AuthService } from './AuthService';
import { PasswordUtil } from '../common/utils/PasswordUtil';
import { OperationLogService } from './OperationLogService';

const USER_SERVICE_TAG: string = 'UserService';

/**
 * 资料结果：success 为是否成功，message 为可展示原因。
 */
export class ProfileResult {
  public success: boolean = false;
  public message: string = '';
}

/**
 * 批量导入结果：成功条数、失败条数、逐行错误信息。
 */
export class BatchImportResult {
  public success: boolean = false;
  public message: string = '';
  public successCount: number = 0;
  public failureCount: number = 0;
  public errors: Array<string> = [];
}

/**
 * 用户资料服务：当前用户资料查看与修改（账号不可改）。
 */
export class UserService {
  /**
   * 新增账号：账号唯一、姓名/密码必填、角色合法；新增后立即可用。
   */
  public static async createUser(context: common.Context, account: string, name: string,
    password: string, role: string, school: string, college: string,
    className: string): Promise<ProfileResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<ProfileResult>('UserService', 'createUser', [account, name, password, role, school, college, className]);
    }
    const result: ProfileResult = new ProfileResult();
    const trimmedAccount: string = account.trim();
    const trimmedName: string = name.trim();
    const trimmedSchool: string = school.trim() === '' ? '南宁学院' : school.trim();
    const trimmedCollege: string = college.trim();
    const trimmedClassName: string = className.trim();
    if (trimmedAccount === '') {
      result.message = '账号不能为空';
      return result;
    }
    if (trimmedName === '') {
      result.message = '姓名不能为空';
      return result;
    }
    if (password === '') {
      result.message = '密码不能为空';
      return result;
    }
    if (!UserService.isValidRole(role)) {
      result.message = '角色不合法，请选择学生/教师/管理员';
      return result;
    }
    await AuthService.ensureReady(context);
    const userDao: UserDao = new UserDao();
    if (await userDao.findByAccount(trimmedAccount) !== null) {
      result.message = `账号“${trimmedAccount}”已存在，不能重复添加`;
      return result;
    }
    const user: User = new User();
    user.account = trimmedAccount;
    user.name = trimmedName;
    user.password = await PasswordUtil.hashPassword(password);
    user.role = role;
    user.school = trimmedSchool;
    user.college = trimmedCollege;
    user.className = trimmedClassName;
    user.enabled = true;
    await userDao.insertUser(user);
    result.success = true;
    result.message = `账号“${trimmedAccount}”已创建`;
    Logger.info(USER_SERVICE_TAG, `User created: ${trimmedAccount}, role=${role}`);
    return result;
  }

  /**
   * 确保开发账号存在（仅供开发快捷登录使用）：账号不存在时自动创建并启用，
   * 已存在时不修改任何信息。学校/学院/班级保持默认，不参与本方法逻辑。
   */
  public static async ensureDevAccountExists(context: common.Context, account: string,
    name: string, password: string, role: string): Promise<ProfileResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      const unavailable: ProfileResult = new ProfileResult();
      unavailable.message = '联网模式不自动创建开发账号，请使用已导入的账号登录';
      return unavailable;
    }
    const result: ProfileResult = new ProfileResult();
    await AuthService.ensureReady(context);
    const userDao: UserDao = new UserDao();
    if (await userDao.findByAccount(account) !== null) {
      result.success = true;
      result.message = `开发账号“${account}”已存在`;
      return result;
    }
    const user: User = new User();
    user.account = account;
    user.name = name;
    user.password = await PasswordUtil.hashPassword(password);
    user.role = role;
    user.enabled = true;
    await userDao.insertUser(user);
    result.success = true;
    result.message = `开发账号“${account}”已创建`;
    Logger.info(USER_SERVICE_TAG, `Dev account created: ${account}, role=${role}`);
    return result;
  }

  /**
   * 批量导入：每行一个账号，字段用逗号或空格分隔；跳过空行，重复账号拦截。
   * 格式：账号 姓名 密码 角色 学校 学院 班级（学校缺省“南宁学院”，学院/班级可省略）。
   */
  public static async batchCreateUsers(context: common.Context,
    text: string): Promise<BatchImportResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<BatchImportResult>('UserService', 'batchCreateUsers', [text]);
    }
    const result: BatchImportResult = new BatchImportResult();
    await AuthService.ensureReady(context);
    const userDao: UserDao = new UserDao();
    const lines: Array<string> = text.split(/\r?\n/);
    const seenAccounts: Set<string> = new Set();
    let createdCount: number = 0;
    for (let index: number = 0; index < lines.length; index++) {
      const lineNumber: number = index + 1;
      const fields: Array<string> = UserService.parseImportLine(lines[index]);
      if (fields.length === 0) {
        continue;
      }
      if (fields.length < 4) {
        result.failureCount++;
        result.errors.push(`第${lineNumber}行：字段不足（至少需要 账号 姓名 密码 角色）`);
        continue;
      }
      const account: string = fields[0];
      const name: string = fields[1];
      const password: string = fields[2];
      const role: string = fields[3];
      const school: string = fields.length > 4 && fields[4] !== '' ? fields[4] : '南宁学院';
      const college: string = fields.length > 5 ? fields[5] : '';
      const className: string = fields.length > 6 ? fields[6] : '';
      if (!UserService.isValidRole(role)) {
        result.failureCount++;
        result.errors.push(`第${lineNumber}行：角色“${role}”不合法（学生/教师/管理员）`);
        continue;
      }
      if (seenAccounts.has(account)) {
        result.failureCount++;
        result.errors.push(`第${lineNumber}行：账号“${account}”在本批中重复`);
        continue;
      }
      if (await userDao.findByAccount(account) !== null) {
        result.failureCount++;
        result.errors.push(`第${lineNumber}行：账号“${account}”已存在`);
        continue;
      }
      seenAccounts.add(account);
      const user: User = new User();
      user.account = account;
      user.name = name;
      user.password = await PasswordUtil.hashPassword(password);
      user.role = role;
      user.school = school;
      user.college = college;
      user.className = className;
      user.enabled = true;
      await userDao.insertUser(user);
      createdCount++;
    }
    result.successCount = createdCount;
    result.failureCount = result.errors.length;
    result.success = result.failureCount === 0;
    result.message = `批量导入完成：成功 ${result.successCount} 条，失败 ${result.failureCount} 条`;
    Logger.info(USER_SERVICE_TAG, result.message);
    return result;
  }

  /**
   * 获取全部账号（按 id 升序）。
   */
  public static async findAllUsers(context: common.Context): Promise<Array<User>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<User>>('UserService', 'findAllUsers', []);
    }
    await AuthService.ensureReady(context);
    return await new UserDao().findAll();
  }

  /**
   * 启用/禁用账号。
   */
  public static async setUserEnabled(context: common.Context,
    userId: number, enabled: boolean): Promise<ProfileResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<ProfileResult>('UserService', 'setUserEnabled', [userId, enabled]);
    }
    const result: ProfileResult = new ProfileResult();
    await AuthService.ensureReady(context);
    const userDao: UserDao = new UserDao();
    const targetUser = await userDao.findById(userId);
    await userDao.updateEnabled(userId, enabled);
    const operator = await AuthService.getCurrentUser(context);
    const target: string = targetUser === null ? `账号#${userId}` :
      `账号 ${targetUser.account}（${targetUser.name}）`;
    await OperationLogService.record(context, operator,
      enabled ? OperationLogService.ACTION_USER_ENABLE : OperationLogService.ACTION_USER_DISABLE,
      target, enabled ? '启用账号' : '禁用账号');
    result.success = true;
    result.message = enabled ? '账号已启用' : '账号已禁用';
    Logger.info(USER_SERVICE_TAG, `User ${userId} enabled=${enabled}`);
    return result;
  }

  private static isValidRole(role: string): boolean {
    return role === User.ROLE_STUDENT || role === User.ROLE_TEACHER || role === User.ROLE_ADMIN;
  }

  /**
   * 解析批量导入行：优先按逗号切分；无逗号时按空白切分。
   */
  private static parseImportLine(line: string): Array<string> {
    const trimmed: string = line.trim();
    if (trimmed === '') {
      return [];
    }
    let rawFields: Array<string>;
    if (trimmed.indexOf(',') >= 0) {
      rawFields = trimmed.split(',');
    } else {
      rawFields = trimmed.split(/\s+/);
    }
    const fields: Array<string> = [];
    for (const field of rawFields) {
      const value: string = field.trim();
      if (value !== '') {
        fields.push(value);
      }
    }
    return fields;
  }

  /**
   * 获取当前登录用户完整资料。
   */
  public static async getCurrentProfile(context: common.Context): Promise<User | null> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<User | null>('UserService', 'getCurrentProfile', []);
    }
    return await AuthService.getCurrentUser(context);
  }

  /**
   * 修改当前用户的姓名/学院/班级，账号与角色保持不变。
   */
  public static async updateCurrentProfile(context: common.Context,
    name: string, college: string, className: string): Promise<ProfileResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<ProfileResult>('UserService', 'updateCurrentProfile', [name, college, className]);
    }
    const result: ProfileResult = new ProfileResult();
    const trimmedName: string = name.trim();
    const trimmedCollege: string = college.trim();
    const trimmedClassName: string = className.trim();
    if (trimmedName === '') {
      result.message = '姓名不能为空';
      return result;
    }
    const current: User | null = await AuthService.getCurrentUser(context);
    if (current === null) {
      result.message = '登录状态已失效，请重新登录';
      return result;
    }
    current.name = trimmedName;
    current.college = trimmedCollege;
    current.className = trimmedClassName;
    await new UserDao().updateUser(current);
    result.success = true;
    result.message = '资料已保存';
    Logger.info(USER_SERVICE_TAG, `Profile updated, user id: ${current.id}`);
    return result;
  }

  /**
   * 修改当前用户密码：校验旧密码正确、新密码不少于 6 位，修改后立即生效。
   */
  public static async changePassword(context: common.Context,
    oldPassword: string, newPassword: string): Promise<ProfileResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<ProfileResult>('UserService', 'changePassword', [oldPassword, newPassword]);
    }
    const result: ProfileResult = new ProfileResult();
    if (oldPassword === '') {
      result.message = '请输入旧密码';
      return result;
    }
    if (newPassword.length < 6) {
      result.message = '新密码不能少于6位';
      return result;
    }
    const current: User | null = await AuthService.getCurrentUser(context);
    if (current === null) {
      result.message = '登录状态已失效，请重新登录';
      return result;
    }
    const oldHashed: string = await PasswordUtil.hashPassword(oldPassword);
    if (current.password !== oldHashed) {
      result.message = '旧密码不正确';
      return result;
    }
    current.password = await PasswordUtil.hashPassword(newPassword);
    await new UserDao().updateUser(current);
    result.success = true;
    result.message = '密码修改成功，下次登录请使用新密码';
    Logger.info(USER_SERVICE_TAG, `Password changed, user id: ${current.id}`);
    return result;
  }
}

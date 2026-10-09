import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { http } from '@kit.NetworkKit';
import { User } from '../model/User';
import { Logger } from '../common/utils/Logger';

const REMOTE_PREFERENCES: string = 'campus_sports_remote';
const AUTH_PREFERENCES: string = 'campus_sports_preferences';
const USER_CACHE_MS: number = 3000;

export type RemoteArgument = Object | string | number | boolean | null;

class RemoteEnvelope<T> {
  public data: T | null = null;
  public error: string = '';
}

class RemoteLoginRequest {
  public account: string = '';
  public password: string = '';
}

class RemoteLoginData {
  public token: string = '';
  public user: User | null = null;
}

class RemoteRpcRequest {
  public service: string = '';
  public method: string = '';
  public args: Array<RemoteArgument> = [];
}

class RemoteHealthData {
  public status: string = '';
  public database: string = '';
}

class RemoteRequestError extends Error {
  public status: number;

  constructor(message: string, status: number) {
    super(message);
    this.status = status;
  }
}

/** 联网配置和会话只存放在专用偏好中；在线失败绝不回退读取本地业务数据。 */
export class RemoteGateway {
  public static readonly DEFAULT_BASE_URL: string = 'http://127.0.0.1:8787';
  private static enabled: boolean = false;
  private static baseUrl: string = RemoteGateway.DEFAULT_BASE_URL;
  private static token: string = '';
  private static store: preferences.Preferences | null = null;
  private static initialization: Promise<void> | null = null;
  private static sessionVersion: number = 0;
  private static cachedUser: User | null = null;
  private static userCheckedAt: number = 0;
  private static userRequest: Promise<User | null> | null = null;
  private static sessionWrites: Promise<void> = Promise.resolve();

  public static async initialize(context: common.Context): Promise<void> {
    if (RemoteGateway.store !== null) {
      return;
    }
    let pending: Promise<void> | null = RemoteGateway.initialization;
    if (pending === null) {
      pending = RemoteGateway.loadConfiguration(context);
      RemoteGateway.initialization = pending;
    }
    try {
      await pending;
    } finally {
      RemoteGateway.initialization = null;
    }
  }

  public static isEnabled(): boolean {
    return RemoteGateway.enabled;
  }

  public static getBaseUrl(): string {
    return RemoteGateway.baseUrl;
  }

  /** 在保存配置前检查服务器和数据库，不发送登录凭证、不改变当前模式。 */
  public static async checkConnection(url: string): Promise<string> {
    const baseUrl: string = RemoteGateway.normalizeUrl(url);
    const request: http.HttpRequest = http.createHttp();
    let response: http.HttpResponse;
    try {
      response = await request.request(`${baseUrl}/api/health`, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 5000,
        readTimeout: 5000
      });
    } catch (err) {
      throw new Error('无法连接服务器，请检查服务是否启动、地址和网络连接');
    } finally {
      request.destroy();
    }
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new Error('服务器或数据库暂不可用，请检查后重试');
    }
    let envelope: RemoteEnvelope<RemoteHealthData>;
    try {
      envelope = JSON.parse(response.result as string) as RemoteEnvelope<RemoteHealthData>;
    } catch (err) {
      throw new Error('该地址不是有效的校园体育服务器');
    }
    if (envelope === null || envelope.data === null || envelope.data.status !== 'ok' ||
      envelope.data.database !== 'mysql') {
      throw new Error('服务器数据库状态异常，请检查后重试');
    }
    return '已连接服务器，MySQL 数据库运行正常';
  }

  /** 调用者切换配置后返回登录页；新旧模式和不同服务器不可共享身份。 */
  public static async configure(context: common.Context, url: string, enabled: boolean): Promise<void> {
    await RemoteGateway.initialize(context);
    const normalizedUrl: string = RemoteGateway.normalizeUrl(url);
    if (normalizedUrl === RemoteGateway.baseUrl && enabled === RemoteGateway.enabled) {
      return;
    }
    await RemoteGateway.logout(context);
    const store: preferences.Preferences = await RemoteGateway.getStore(context);
    await store.put('base_url', normalizedUrl);
    await store.put('enabled', enabled);
    await store.flush();
    RemoteGateway.baseUrl = normalizedUrl;
    RemoteGateway.enabled = enabled;
    RemoteGateway.sessionVersion++;
  }

  public static async login(context: common.Context, account: string, password: string): Promise<User> {
    await RemoteGateway.initialize(context);
    const version: number = await RemoteGateway.clearSession(context);
    if (version !== RemoteGateway.sessionVersion) {
      throw new Error('连接或账号已切换，请重新登录');
    }
    const body: RemoteLoginRequest = new RemoteLoginRequest();
    body.account = account;
    body.password = password;
    const result: RemoteLoginData = await RemoteGateway.request<RemoteLoginData>(
      '/api/login', http.RequestMethod.POST, JSON.stringify(body), '');
    if (result === null || typeof result.user !== 'object' || result.user === null ||
      typeof result.token !== 'string' || result.token === '') {
      throw new Error('服务器登录响应无效，请重试');
    }
    if (!result.user.enabled) {
      throw new Error('该账号已被禁用，请联系管理员');
    }
    const user: User = result.user;
    user.password = '';
    await RemoteGateway.writeSession(async (): Promise<void> => {
      const store: preferences.Preferences = await RemoteGateway.getStore(context);
      if (version !== RemoteGateway.sessionVersion) {
        throw new Error('连接或账号已切换，请重新登录');
      }
      await store.put('token', result.token);
      await store.flush();
    });
    if (version !== RemoteGateway.sessionVersion) {
      throw new Error('连接或账号已切换，请重新登录');
    }
    RemoteGateway.token = result.token;
    RemoteGateway.cachedUser = user;
    RemoteGateway.userCheckedAt = Date.now();
    return user;
  }

  public static async getCurrentUser(context: common.Context): Promise<User | null> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.token === '') {
      return null;
    }
    if (RemoteGateway.cachedUser !== null && Date.now() - RemoteGateway.userCheckedAt < USER_CACHE_MS) {
      return RemoteGateway.cachedUser;
    }
    let pending: Promise<User | null> | null = RemoteGateway.userRequest;
    if (pending === null) {
      pending = RemoteGateway.fetchCurrentUser(context);
      RemoteGateway.userRequest = pending;
    }
    try {
      return await pending;
    } finally {
      if (RemoteGateway.userRequest === pending) {
        RemoteGateway.userRequest = null;
      }
    }
  }

  /** 即使服务器暂时离线，退出操作也必须清除本机凭证。 */
  public static async logout(context: common.Context): Promise<void> {
    await RemoteGateway.initialize(context);
    const previousToken: string = RemoteGateway.token;
    await RemoteGateway.clearSession(context);
    if (RemoteGateway.enabled && previousToken !== '') {
      try {
        await RemoteGateway.request<void>('/api/logout', http.RequestMethod.POST, '', previousToken);
      } catch (err) {
        Logger.warn('RemoteGateway', 'Server logout unavailable; local session has been cleared.');
      }
    }
  }

  public static async call<T>(service: string, method: string, args: Array<RemoteArgument>): Promise<T> {
    const body: RemoteRpcRequest = new RemoteRpcRequest();
    body.service = service;
    body.method = method;
    body.args = args;
    const result: T = await RemoteGateway.request<T>('/api/rpc', http.RequestMethod.POST,
      JSON.stringify(body), RemoteGateway.token);
    if (service === 'UserService' && (method === 'updateCurrentProfile' || method === 'setUserEnabled' ||
      method === 'changePassword')) {
      RemoteGateway.cachedUser = null;
      RemoteGateway.userCheckedAt = 0;
    }
    return result;
  }

  private static async fetchCurrentUser(context: common.Context): Promise<User | null> {
    try {
      const user: User = await RemoteGateway.request<User>('/api/me', http.RequestMethod.GET, '', RemoteGateway.token);
      if (user === null || !user.enabled) {
        await RemoteGateway.clearSession(context);
        return null;
      }
      user.password = '';
      RemoteGateway.cachedUser = user;
      RemoteGateway.userCheckedAt = Date.now();
      return user;
    } catch (err) {
      if ((err as RemoteRequestError).status === 401) {
        await RemoteGateway.clearSession(context);
        return null;
      }
      if (err instanceof Error) {
        throw err;
      }
      throw new Error('读取在线登录状态失败，请检查服务器连接');
    }
  }

  private static async request<T>(path: string, method: http.RequestMethod, body: string,
    token: string): Promise<T> {
    if (!RemoteGateway.enabled) {
      throw new Error('联网模式未开启');
    }
    const version: number = RemoteGateway.sessionVersion;
    const request: http.HttpRequest = http.createHttp();
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Accept': 'application/json'
    };
    if (token !== '') {
      headers['Authorization'] = `Bearer ${token}`;
    }
    const options: http.HttpRequestOptions = {
      method: method,
      header: headers,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 5000,
      readTimeout: 15000
    };
    if (body !== '') {
      options.extraData = body;
    }
    let response: http.HttpResponse;
    try {
      response = await request.request(`${RemoteGateway.baseUrl}${path}`, options);
    } catch (err) {
      throw new Error('无法连接服务器，请检查服务是否启动、地址和网络连接');
    } finally {
      request.destroy();
    }
    if (version !== RemoteGateway.sessionVersion) {
      throw new Error('连接或账号已切换，请重新操作');
    }
    let envelope: RemoteEnvelope<T>;
    try {
      envelope = JSON.parse(response.result as string) as RemoteEnvelope<T>;
    } catch (err) {
      throw new Error('服务器返回了无法识别的数据');
    }
    if (response.responseCode < 200 || response.responseCode >= 300) {
      if (response.responseCode === 401) {
        RemoteGateway.sessionVersion++;
        RemoteGateway.token = '';
        RemoteGateway.cachedUser = null;
        RemoteGateway.userCheckedAt = 0;
        await RemoteGateway.writeSession(async (): Promise<void> => {
          const store: preferences.Preferences | null = RemoteGateway.store;
          if (store !== null) {
            await store.delete('token');
            await store.flush();
          }
        });
      }
      const message: string = typeof envelope.error === 'string' && envelope.error !== '' ?
        envelope.error : `服务器请求失败（${response.responseCode}）`;
      throw new RemoteRequestError(message, response.responseCode);
    }
    return envelope.data as T;
  }

  private static async loadConfiguration(context: common.Context): Promise<void> {
    const store: preferences.Preferences = await preferences.getPreferences(context, REMOTE_PREFERENCES);
    const enabled: preferences.ValueType = await store.get('enabled', false);
    const url: preferences.ValueType = await store.get('base_url', RemoteGateway.DEFAULT_BASE_URL);
    const token: preferences.ValueType = await store.get('token', '');
    RemoteGateway.baseUrl = RemoteGateway.normalizeUrl(typeof url === 'string' ? url : RemoteGateway.DEFAULT_BASE_URL);
    RemoteGateway.enabled = enabled === true;
    RemoteGateway.token = RemoteGateway.enabled && typeof token === 'string' ? token : '';
    RemoteGateway.store = store;
  }

  private static async getStore(context: common.Context): Promise<preferences.Preferences> {
    await RemoteGateway.initialize(context);
    return RemoteGateway.store as preferences.Preferences;
  }

  private static async clearSession(context: common.Context): Promise<number> {
    RemoteGateway.sessionVersion++;
    const version: number = RemoteGateway.sessionVersion;
    RemoteGateway.token = '';
    RemoteGateway.cachedUser = null;
    RemoteGateway.userCheckedAt = 0;
    RemoteGateway.userRequest = null;
    await RemoteGateway.writeSession(async (): Promise<void> => {
      const store: preferences.Preferences = await RemoteGateway.getStore(context);
      await store.delete('token');
      await store.flush();
      const localAuth: preferences.Preferences = await preferences.getPreferences(context, AUTH_PREFERENCES);
      await localAuth.delete('current_user_id');
      await localAuth.flush();
    });
    return version;
  }

  private static async writeSession(operation: () => Promise<void>): Promise<void> {
    const pending: Promise<void> = RemoteGateway.sessionWrites.then(operation);
    RemoteGateway.sessionWrites = pending.then((): void => {}, (): void => {});
    await pending;
  }

  private static normalizeUrl(url: string): string {
    const normalized: string = url.trim().replace(/\/+$/, '');
    if (!/^https?:\/\/[^\s\/?#@]+(:\d+)?$/i.test(normalized)) {
      throw new Error('请输入服务器地址，例如 http://127.0.0.1:8787');
    }
    return normalized;
  }
}

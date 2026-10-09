import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { DBHelper } from '../data/DBHelper';
import { EventDao } from '../data/EventDao';
import { UserDao } from '../data/UserDao';
import { RemoteGateway } from '../data/RemoteGateway';
import { Event } from '../model/Event';
import { User } from '../model/User';
import { UiDemoDataService } from './UiDemoDataService';
import { SchoolCatalog } from '../common/utils/SchoolCatalog';
import { AuthService } from './AuthService';
import { EventService } from './EventService';

const AUTH_PREFERENCES: string = 'campus_sports_preferences';
const DISCOVERY_PREFERENCES: string = 'campus_sports_school_discovery';

export class SchoolDiscoveryState {
  public schools: Array<string> = [];
  public selectedSchool: string = '';
  public homeSchool: string = '';
  public userId: number = 0;
}

/** 本地学校目录与按账号保存的浏览偏好，不修改学生所属学校或登录状态。 */
export class SchoolDiscoveryService {
  public static async load(context: common.Context): Promise<SchoolDiscoveryState> {
    await RemoteGateway.initialize(context);
    if (!RemoteGateway.isEnabled()) {
      await DBHelper.getInstance().init(context);
      await UiDemoDataService.configureSchoolPreview(context);
    }
    const state: SchoolDiscoveryState = new SchoolDiscoveryState();
    const user: User | null = await SchoolDiscoveryService.currentUser(context);
    state.userId = user === null ? 0 : user.id;
    state.homeSchool = user === null ? '' : user.school.trim();
    const schools: Set<string> = new Set();
    SchoolDiscoveryService.addSchool(schools, state.homeSchool);
    SchoolCatalog.names().forEach((school: string): void => SchoolDiscoveryService.addSchool(schools, school));
    if (!RemoteGateway.isEnabled()) {
      const users: Array<User> = await new UserDao().findAll();
      users.forEach((item: User): void => SchoolDiscoveryService.addSchool(schools, item.school));
      schools.add(UiDemoDataService.TECH_SCHOOL);
      schools.add(UiDemoDataService.SPORTS_SCHOOL);
    }
    const events: Array<Event> = RemoteGateway.isEnabled() ?
      await EventService.getEventList(context) : await new EventDao().findAll();
    events.forEach((event: Event): void => SchoolDiscoveryService.addSchool(schools, event.hostSchool));
    state.schools = Array.from(schools);
    const settings: preferences.Preferences = await preferences.getPreferences(context, DISCOVERY_PREFERENCES);
    const saved: preferences.ValueType = await settings.get(SchoolDiscoveryService.selectionKey(state.userId), '');
    state.selectedSchool = typeof saved === 'string' && schools.has(saved) ? saved :
      (state.homeSchool !== '' ? state.homeSchool : state.schools[0] ?? '');
    return state;
  }

  public static async saveSelection(context: common.Context, school: string, userId: number): Promise<void> {
    const normalizedSchool: string = school.trim();
    if (normalizedSchool === '') {
      throw new Error('请选择学校');
    }
    const state: SchoolDiscoveryState = await SchoolDiscoveryService.load(context);
    if (state.userId !== userId) {
      throw new Error('登录账号已变化，请重新选择学校');
    }
    if (!state.schools.includes(normalizedSchool)) {
      throw new Error('此学校当前不可选，请重新选择');
    }
    const settings: preferences.Preferences = await preferences.getPreferences(context, DISCOVERY_PREFERENCES);
    await settings.put(SchoolDiscoveryService.selectionKey(userId), normalizedSchool);
    await settings.flush();
  }

  private static async currentUser(context: common.Context): Promise<User | null> {
    if (RemoteGateway.isEnabled()) {
      return await AuthService.getCurrentUser(context);
    }
    const auth: preferences.Preferences = await preferences.getPreferences(context, AUTH_PREFERENCES);
    const id: preferences.ValueType = await auth.get('current_user_id', -1);
    if (typeof id !== 'number' || id <= 0) {
      return null;
    }
    const user: User | null = await new UserDao().findById(id);
    return user !== null && user.enabled ? user : null;
  }

  private static addSchool(schools: Set<string>, value: string): void {
    const school: string = value.trim();
    if (school !== '') {
      schools.add(school);
    }
  }

  private static selectionKey(userId: number): string {
    return RemoteGateway.isEnabled() ?
      `selected_school_online_${RemoteGateway.getBaseUrl()}_${userId}` : `selected_school_${userId}`;
  }
}

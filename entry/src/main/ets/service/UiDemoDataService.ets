import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { DBHelper } from '../data/DBHelper';
import { RemoteGateway } from '../data/RemoteGateway';
import { EventDao } from '../data/EventDao';
import { UserDao } from '../data/UserDao';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { User } from '../model/User';
import { EventService } from './EventService';

const UI_DEMO_TAG: string = 'UiDemoDataService';

interface UiDemoEventDefinition {
  name: string;
  marker: string;
  description: string;
  itemName: string;
  teamSize: number;
  capacity: number;
}

export class UiDemoDataResult {
  public success: boolean = false;
  public created: number = 0;
  public skipped: number = 0;
  public latestEventName: string = '';
  public message: string = '';
}

/** 管理员手动补充列表素材：只追加赛事与项目，已有记录一律保留。 */
export class UiDemoDataService {
  public static readonly TECH_SCHOOL: string = '示范理工学院（演示）';
  public static readonly SPORTS_SCHOOL: string = '示范体育学院（演示）';
  private static isBusy: boolean = false;
  private static readonly EVENTS: Array<UiDemoEventDefinition> = [
    { name: '[演示]校园三人篮球邀请赛', marker: '[列表演示·篮球]',
      description: '三人组队的校园篮球交流活动，体验小队协作与半场对抗。',
      itemName: '三人篮球', teamSize: 3, capacity: 16 },
    { name: '[演示]周末羽毛球单打赛', marker: '[列表演示·羽毛球]',
      description: '面向羽毛球爱好者的单打交流活动，欢迎不同水平的同学参与。',
      itemName: '羽毛球单打', teamSize: 1, capacity: 32 },
    { name: '[演示]五人制足球交流赛', marker: '[列表演示·足球]',
      description: '以五人制足球为项目的小场地交流活动，强调配合与体育精神。',
      itemName: '五人制足球', teamSize: 5, capacity: 12 },
    { name: '[演示]乒乓球新秀挑战赛', marker: '[列表演示·乒乓球]',
      description: '面向校园乒乓球爱好者的个人单打活动，感受快速攻防的乐趣。',
      itemName: '乒乓球单打', teamSize: 1, capacity: 32 },
    { name: '[演示]校园排球友谊赛', marker: '[列表演示·排球]',
      description: '六人组队参与的排球友谊活动，在传接与配合中体验团队运动。',
      itemName: '六人制排球', teamSize: 6, capacity: 12 },
    { name: '[演示]网球单打体验赛', marker: '[列表演示·网球]',
      description: '网球爱好者的单打体验活动，展示发球、移动与底线对抗。',
      itemName: '网球单打', teamSize: 1, capacity: 16 },
    { name: '[演示]田径800米公开赛', marker: '[列表演示·田径]',
      description: '围绕800米跑开展的个人田径活动，体验节奏控制与耐力挑战。',
      itemName: '800米跑', teamSize: 1, capacity: 32 },
    { name: '[演示]自由泳50米体验赛', marker: '[列表演示·游泳]',
      description: '以50米自由泳为项目的个人游泳活动，感受水上运动的节奏。',
      itemName: '50米自由泳', teamSize: 1, capacity: 24 },
    { name: '[演示]一分钟跳绳挑战赛', marker: '[列表演示·跳绳]',
      description: '一分钟个人跳绳体验活动，以轻量运动感受协调性与节奏感。',
      itemName: '一分钟跳绳', teamSize: 1, capacity: 32 }
  ];

  public static async append(context: common.Context, operatorId: number): Promise<UiDemoDataResult> {
    const result: UiDemoDataResult = new UiDemoDataResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '补充演示数据前，请先切换到“本机演示”';
      return result;
    }
    if (UiDemoDataService.isBusy) {
      result.message = '列表演示赛事正在补充，请稍后查看';
      return result;
    }
    UiDemoDataService.isBusy = true;
    try {
      const db: DBHelper = DBHelper.getInstance();
      await db.init(context);
      // 使用页面已校验的登录用户 ID 复核权限，不调用会补录预置账号的初始化入口。
      const operator: User | null = await new UserDao().findById(operatorId);
      if (operator === null || !operator.enabled || operator.role !== User.ROLE_ADMIN) {
        result.message = '仅已启用的管理员可补充列表演示赛事';
        return result;
      }
      // getEventList 会自动截止旧赛事；只在事务开始前读取已有记录进行查重。
      const existing: Array<Event> = await new EventDao().findAll();
      result.latestEventName = existing.length > 0 ? existing[0].name : '无';
      const today: Date = new Date();
      await db.runInTransaction(async (): Promise<void> => {
        for (let index: number = 0; index < UiDemoDataService.EVENTS.length; index++) {
          const definition: UiDemoEventDefinition = UiDemoDataService.EVENTS[index];
          if (existing.some((event: Event): boolean => event.name === definition.name ||
            event.description.startsWith(definition.marker))) {
            result.skipped++;
            continue;
          }
          const event: Event = UiDemoDataService.createEvent(definition, index, today, operator.id);
          event.hostSchool = UiDemoDataService.previewHostSchool(index, operator.school);
          event.isInterSchool = UiDemoDataService.previewInterSchool(index);
          const item: EventItem = UiDemoDataService.createItem(definition);
          const eventId: number = await EventService.createEventWithItems(context, event, [item]);
          // 创建接口已等待赛事和项目写入；读连接在提交前可能看不到这些新行。
          if (eventId <= 0) {
            throw new Error('列表演示赛事创建失败');
          }
          result.created++;
          result.latestEventName = event.name;
        }
      });
      result.success = true;
      result.message = result.created === 0 ? '9 个列表演示赛事已存在，本次未重复添加' :
        `已补充 ${result.created} 个演示赛事，保留 ${result.skipped} 个已存在的演示赛事；可返回赛事页查看`;
    } catch (err) {
      Logger.error(UI_DEMO_TAG, `Append list demos failed: ${String(err)}`);
      result.created = 0;
      result.latestEventName = '';
      result.message = '补充失败，请稍后重试；重复操作会跳过已存在的演示赛事';
    } finally {
      UiDemoDataService.isBusy = false;
    }
    return result;
  }

  /** 只为已存在、名称及原始说明标记均匹配的界面演示赛补充学校信息。 */
  public static async configureSchoolPreview(context: common.Context): Promise<void> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      throw new Error('配置演示学校前，请先切换到“本机演示”');
    }
    const db: DBHelper = DBHelper.getInstance();
    await db.init(context);
    const dao: EventDao = new EventDao();
    const existing: Array<Event> = await dao.findAll();
    const users: Array<User> = await new UserDao().findAll();
    for (let index: number = 0; index < UiDemoDataService.EVENTS.length; index++) {
      const definition: UiDemoEventDefinition = UiDemoDataService.EVENTS[index];
      const events: Array<Event> = existing.filter((event: Event): boolean =>
        event.name === definition.name && event.description.startsWith(`${definition.marker} `) &&
        event.description.includes('这是本地界面演示赛事，并非正式活动通知；未生成报名、赛程或成绩。'));
      for (const event of events) {
        const creator: User | undefined = users.find((user: User): boolean => user.id === event.createdBy);
        if (creator === undefined || creator.school.trim() === '') {
          continue;
        }
        const hostSchool: string = UiDemoDataService.previewHostSchool(index, creator.school);
        const isInterSchool: boolean = UiDemoDataService.previewInterSchool(index);
        if (event.hostSchool !== hostSchool || event.isInterSchool !== isInterSchool) {
          await dao.updateSchoolMetadata(event.id, hostSchool, isInterSchool);
        }
      }
    }
  }

  private static previewHostSchool(index: number, creatorSchool: string): string {
    if (index === 6 || index === 7) {
      return UiDemoDataService.TECH_SCHOOL;
    }
    if (index === 8) {
      return UiDemoDataService.SPORTS_SCHOOL;
    }
    return creatorSchool.trim();
  }

  private static previewInterSchool(index: number): boolean {
    return index === 2 || index === 7;
  }

  private static createEvent(definition: UiDemoEventDefinition, index: number,
    today: Date, operatorId: number): Event {
    const dayOffset: number = 12 + index * 4;
    const event: Event = new Event();
    event.name = definition.name;
    event.description = `${definition.marker} ${definition.description}\n` +
      '这是本地界面演示赛事，并非正式活动通知；未生成报名、赛程或成绩。';
    event.rule = '演示项目仅用于查看列表和详情；正式活动的比赛规则与安排以主办方公告为准。';
    event.genderGroup = '不限';
    event.scope = Event.SCOPE_ALL;
    event.createdBy = operatorId;
    event.startTime = UiDemoDataService.futureTime(today, dayOffset, 9);
    event.endTime = UiDemoDataService.futureTime(today, dayOffset, 18);
    event.registerDeadline = UiDemoDataService.futureTime(today, dayOffset - 3, 18);
    event.status = index < 6 ? Event.STATUS_REGISTERING : Event.STATUS_NOT_STARTED;
    return event;
  }

  private static createItem(definition: UiDemoEventDefinition): EventItem {
    const item: EventItem = new EventItem();
    item.name = definition.itemName;
    item.type = definition.teamSize > 1 ? EventItem.TYPE_TEAM : EventItem.TYPE_INDIVIDUAL;
    item.maxParticipants = definition.capacity;
    item.teamSizeLimit = definition.teamSize;
    return item;
  }

  private static futureTime(today: Date, dayOffset: number, hour: number): string {
    const date: Date = new Date(today.getFullYear(), today.getMonth(), today.getDate() + dayOffset, hour, 0);
    const pad = (value: number): string => value < 10 ? `0${value}` : `${value}`;
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${pad(hour)}:00`;
  }
}

import { Logger } from '../common/utils/Logger';
import { PasswordUtil } from '../common/utils/PasswordUtil';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { User } from '../model/User';
import { Venue } from '../model/Venue';
import { EventDao } from './EventDao';
import { EventItemDao } from './EventItemDao';
import { UserDao } from './UserDao';
import { VenueDao } from './VenueDao';

const SEED_TAG: string = 'SeedData';

/**
 * 预置测试账号：学生 20230001~20230006/123456、管理员 admin/123456。
 * 首次启动自动写入；已有数据库会按账号补录缺失账号（幂等），密码以加盐哈希存储。
 */
export class SeedData {
  private static readonly STUDENT_ACCOUNTS: Array<string> = [
    '20230001', '20230002', '20230003', '20230004', '20230005', '20230006',
    '20230007', '20230008'
  ];
  private static readonly STUDENT_PASSWORD: string = '123456';
  private static readonly ADMIN_ACCOUNT: string = 'admin';
  private static readonly ADMIN_PASSWORD: string = '123456';

  public static async ensureSeedData(): Promise<void> {
    const userDao: UserDao = new UserDao();
    for (let index = 0; index < SeedData.STUDENT_ACCOUNTS.length; index++) {
      const studentName: string = index === 0 ? '测试学生' : `测试学生${index + 1}`;
      await SeedData.insertStudentIfMissing(userDao, SeedData.STUDENT_ACCOUNTS[index], studentName);
    }
    await SeedData.insertAdminIfMissing(userDao);
    if (await userDao.countUsers() > 0) {
      Logger.info(SEED_TAG, 'Seed users ensured.');
    }

    const venueDao: VenueDao = new VenueDao();
    const venueCount: number = await venueDao.countVenues();
    if (venueCount === 0) {
      await SeedData.insertVenues(venueDao);
      Logger.info(SEED_TAG, 'Seed venues inserted.');
    }

    const eventDao: EventDao = new EventDao();
    const eventCount: number = await eventDao.countEvents();
    if (eventCount === 0) {
      await SeedData.insertSampleEvent(eventDao);
      Logger.info(SEED_TAG, 'Seed sample event inserted.');
    }
  }

  private static async insertVenues(venueDao: VenueDao): Promise<void> {
    await SeedData.insertVenue(venueDao, '1号篮球场', '东区操场');
    await SeedData.insertVenue(venueDao, '2号篮球场', '东区操场');
    await SeedData.insertVenue(venueDao, '1号羽毛球馆', '体育馆一层');
    await SeedData.insertVenue(venueDao, '田径场', '西区操场');
  }

  private static async insertVenue(venueDao: VenueDao, name: string, location: string): Promise<void> {
    const venue: Venue = new Venue();
    venue.name = name;
    venue.location = location;
    await venueDao.insertVenue(venue);
  }

  private static async insertSampleEvent(eventDao: EventDao): Promise<void> {
    const admin: User | null = await new UserDao().findByAccount('admin');
    const event: Event = new Event();
    event.name = '2026 秋季校园篮球赛';
    event.description = '示例赛事：面向全校学生的篮球赛，可个人报名或组队报名。';
    event.startTime = '2026-10-10 09:00';
    event.endTime = '2026-10-20 18:00';
    event.registerDeadline = '2026-10-01 18:00';
    event.status = Event.STATUS_REGISTERING;
    event.createdBy = admin === null ? 0 : admin.id;
    const eventId: number = await eventDao.insertEvent(event);

    const itemDao: EventItemDao = new EventItemDao();
    const basketball: EventItem = new EventItem();
    basketball.eventId = eventId;
    basketball.name = '男子篮球（个人）';
    basketball.type = EventItem.TYPE_INDIVIDUAL;
    basketball.maxParticipants = 32;
    await itemDao.insertEventItem(basketball);

    const basketballTeam: EventItem = new EventItem();
    basketballTeam.eventId = eventId;
    basketballTeam.name = '男子篮球（团体）';
    basketballTeam.type = EventItem.TYPE_TEAM;
    basketballTeam.maxParticipants = 8;
    basketballTeam.teamSizeLimit = 5;
    await itemDao.insertEventItem(basketballTeam);
  }

  private static async insertStudentIfMissing(userDao: UserDao, account: string, name: string): Promise<void> {
    const existing: User | null = await userDao.findByAccount(account);
    if (existing !== null) {
      return;
    }
    const student: User = new User();
    student.account = account;
    student.password = await PasswordUtil.hashPassword(SeedData.STUDENT_PASSWORD);
    student.name = name;
    student.role = User.ROLE_STUDENT;
    await userDao.insertUser(student);
  }

  private static async insertAdminIfMissing(userDao: UserDao): Promise<void> {
    const existing: User | null = await userDao.findByAccount(SeedData.ADMIN_ACCOUNT);
    if (existing !== null) {
      return;
    }
    const admin: User = new User();
    admin.account = SeedData.ADMIN_ACCOUNT;
    admin.password = await PasswordUtil.hashPassword(SeedData.ADMIN_PASSWORD);
    admin.name = '测试管理员';
    admin.role = User.ROLE_ADMIN;
    await userDao.insertUser(admin);
  }
}

import { relationalStore } from '@kit.ArkData';
import { EventAnnouncement } from '../model/EventAnnouncement';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'event_announcement';
const COLUMNS: Array<string> = ['id', 'event_id', 'title', 'content', 'create_time', 'is_top'];

/**
 * 赛事公告表数据访问对象。
 */
export class EventAnnouncementDao {
  public async insertAnnouncement(announcement: EventAnnouncement): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_id: announcement.eventId,
      title: announcement.title,
      content: announcement.content,
      create_time: announcement.createTime,
      is_top: announcement.isTop ? 1 : 0
    };
    return await store.insert(TABLE_NAME, values);
  }

  /**
   * 更新公告标题与内容；发布时间 create_time 保持不变。
   */
  public async updateAnnouncement(announcement: EventAnnouncement): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      title: announcement.title,
      content: announcement.content
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', announcement.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  /**
   * 更新公告置顶状态（不触碰标题/内容/发布时间）。
   */
  public async updateTopStatus(id: number, isTop: boolean): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      is_top: isTop ? 1 : 0
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.update(values, predicates);
  }

  public async findById(id: number): Promise<EventAnnouncement | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstAnnouncement(resultSet);
  }

  /**
   * 查询某赛事的公告列表：置顶优先，同置顶按发布时间倒序（同一分钟按 id 倒序）。
   */
  public async findByEventId(eventId: number): Promise<Array<EventAnnouncement>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_id', eventId);
    predicates.orderByDesc('is_top');
    predicates.orderByDesc('create_time');
    predicates.orderByDesc('id');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const announcements: Array<EventAnnouncement> = [];
    try {
      while (resultSet.goToNextRow()) {
        announcements.push(this.readCurrentAnnouncement(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return announcements;
  }

  private readFirstAnnouncement(resultSet: relationalStore.ResultSet): EventAnnouncement | null {
    let announcement: EventAnnouncement | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        announcement = this.readCurrentAnnouncement(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return announcement;
  }

  private readCurrentAnnouncement(resultSet: relationalStore.ResultSet): EventAnnouncement {
    const announcement: EventAnnouncement = new EventAnnouncement();
    announcement.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    announcement.eventId = resultSet.getLong(resultSet.getColumnIndex('event_id'));
    announcement.title = resultSet.getString(resultSet.getColumnIndex('title'));
    announcement.content = resultSet.getString(resultSet.getColumnIndex('content'));
    announcement.createTime = resultSet.getString(resultSet.getColumnIndex('create_time'));
    announcement.isTop = resultSet.getLong(resultSet.getColumnIndex('is_top')) > 0;
    return announcement;
  }
}

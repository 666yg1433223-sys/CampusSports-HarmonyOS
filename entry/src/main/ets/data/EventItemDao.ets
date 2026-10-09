import { relationalStore } from '@kit.ArkData';
import { EventItem } from '../model/EventItem';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'event_item';
const COLUMNS: Array<string> = ['id', 'event_id', 'name', 'type', 'format_code', 'max_participants', 'team_size_limit'];

/**
 * 赛事项目表数据访问对象。
 */
export class EventItemDao {
  public async insertEventItem(item: EventItem): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_id: item.eventId,
      name: item.name,
      type: item.type,
      format_code: item.formatCode,
      max_participants: item.maxParticipants,
      team_size_limit: item.teamSizeLimit
    };
    return await store.insert(TABLE_NAME, values);
  }

  public async updateEventItem(item: EventItem): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_id: item.eventId,
      name: item.name,
      type: item.type,
      format_code: item.formatCode,
      max_participants: item.maxParticipants,
      team_size_limit: item.teamSizeLimit
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', item.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  public async findById(id: number): Promise<EventItem | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstItem(resultSet);
  }

  public async findByEventId(eventId: number): Promise<Array<EventItem>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_id', eventId);
    predicates.orderByAsc('id');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const items: Array<EventItem> = [];
    try {
      while (resultSet.goToNextRow()) {
        items.push(this.readCurrentItem(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return items;
  }

  private readFirstItem(resultSet: relationalStore.ResultSet): EventItem | null {
    let item: EventItem | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        item = this.readCurrentItem(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return item;
  }

  private readCurrentItem(resultSet: relationalStore.ResultSet): EventItem {
    const item: EventItem = new EventItem();
    item.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    item.eventId = resultSet.getLong(resultSet.getColumnIndex('event_id'));
    item.name = resultSet.getString(resultSet.getColumnIndex('name'));
    item.type = resultSet.getString(resultSet.getColumnIndex('type'));
    item.formatCode = resultSet.getString(resultSet.getColumnIndex('format_code'));
    item.maxParticipants = resultSet.getLong(resultSet.getColumnIndex('max_participants'));
    item.teamSizeLimit = resultSet.getLong(resultSet.getColumnIndex('team_size_limit'));
    return item;
  }
}

import { relationalStore } from '@kit.ArkData';
import { Venue } from '../model/Venue';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'venue';
const COLUMNS: Array<string> = ['id', 'name', 'location'];

/**
 * 场地表数据访问对象。
 */
export class VenueDao {
  public async insertVenue(venue: Venue): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      name: venue.name,
      location: venue.location
    };
    return await store.insert(TABLE_NAME, values);
  }

  public async updateVenue(venue: Venue): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      name: venue.name,
      location: venue.location
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', venue.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  public async findById(id: number): Promise<Venue | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstVenue(resultSet);
  }

  public async findAll(): Promise<Array<Venue>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.orderByAsc('id');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const venues: Array<Venue> = [];
    try {
      while (resultSet.goToNextRow()) {
        venues.push(this.readCurrentVenue(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return venues;
  }

  public async countVenues(): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS count FROM venue');
    let count: number = 0;
    try {
      if (resultSet.goToFirstRow()) {
        count = resultSet.getLong(resultSet.getColumnIndex('count'));
      }
    } finally {
      resultSet.close();
    }
    return count;
  }

  private readFirstVenue(resultSet: relationalStore.ResultSet): Venue | null {
    let venue: Venue | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        venue = this.readCurrentVenue(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return venue;
  }

  private readCurrentVenue(resultSet: relationalStore.ResultSet): Venue {
    const venue: Venue = new Venue();
    venue.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    venue.name = resultSet.getString(resultSet.getColumnIndex('name'));
    venue.location = resultSet.getString(resultSet.getColumnIndex('location'));
    return venue;
  }
}

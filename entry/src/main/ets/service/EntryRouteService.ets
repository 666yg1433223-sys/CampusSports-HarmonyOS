import { Want } from '@kit.AbilityKit';
import { EntryRoutePolicy, EntryRouteRequest } from '../common/utils/EntryRoutePolicy';

export class EntryRouteDelivery {
  public version: number = 0;
  public route: EntryRouteRequest = new EntryRouteRequest();
}

/** 只保存外部入口请求，由 Index 在登录后唯一消费。 */
export class EntryRouteService {
  public static readonly VERSION_KEY: string = 'entryRouteVersion';
  private static readonly REQUEST_KEY: string = 'entryRouteRequest';

  public static storeWant(want: Want): void {
    const uri: string = want.uri ?? '';
    const route: EntryRouteRequest | null = uri !== '' ? EntryRoutePolicy.parseUri(uri) :
      EntryRoutePolicy.parseParameters(want.parameters);
    if (route === null) {
      return;
    }
    AppStorage.setOrCreate(EntryRouteService.REQUEST_KEY, route);
    const version: number = AppStorage.get<number>(EntryRouteService.VERSION_KEY) ?? 0;
    AppStorage.setOrCreate(EntryRouteService.VERSION_KEY, version + 1);
  }

  public static peek(): EntryRouteDelivery | null {
    const route: EntryRouteRequest | undefined = AppStorage.get<EntryRouteRequest>(EntryRouteService.REQUEST_KEY);
    if (route === undefined || route.targetPage === '') {
      return null;
    }
    const delivery: EntryRouteDelivery = new EntryRouteDelivery();
    delivery.route = route;
    delivery.version = AppStorage.get<number>(EntryRouteService.VERSION_KEY) ?? 0;
    return delivery;
  }

  public static isCurrent(version: number): boolean {
    return (AppStorage.get<number>(EntryRouteService.VERSION_KEY) ?? 0) === version;
  }

  public static consume(version: number): void {
    if (EntryRouteService.isCurrent(version)) {
      AppStorage.setOrCreate(EntryRouteService.REQUEST_KEY, new EntryRouteRequest());
    }
  }

  public static clearForLogout(): void {
    AppStorage.setOrCreate(EntryRouteService.REQUEST_KEY, new EntryRouteRequest());
    const version: number = AppStorage.get<number>(EntryRouteService.VERSION_KEY) ?? 0;
    AppStorage.setOrCreate(EntryRouteService.VERSION_KEY, version + 1);
  }

}

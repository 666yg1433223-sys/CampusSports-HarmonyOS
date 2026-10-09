import { describe, it, expect } from '@ohos/hypium';
import { EntryRoutePolicy, EntryRouteRequest } from '../main/ets/common/utils/EntryRoutePolicy';
import { User } from '../main/ets/model/User';

function requireRoute(route: EntryRouteRequest | null): EntryRouteRequest {
  if (route === null) {
    throw new Error('Expected a valid route fixture');
  }
  return route;
}

export default function entryRoutePolicyTest() {
  describe('EntryRoutePolicy', () => {
    it('indexTabEntryNeedsNoEventAndRejectsOutOfRangeTabs', 0, () => {
      [0, 1, 2, 3].forEach((tab: number): void => {
        const route: EntryRouteRequest = requireRoute(EntryRoutePolicy.parseUri(
          `campus://notification?page=pages/Index&tabIndex=${tab}&ownerId=7`));
        expect(route.tabIndex).assertEqual(tab);
        expect(route.eventId).assertEqual(0);
      });
      expect(EntryRoutePolicy.parseFields('pages/Index', '', '4')).assertNull();
      expect(EntryRoutePolicy.parseFields('pages/Index', '', '-1')).assertNull();
    });

    it('externalEntryCannotOpenUnknownOrTestDataPages', 0, () => {
      expect(EntryRoutePolicy.parseFields('pages/TestDataPage', '1')).assertNull();
      expect(EntryRoutePolicy.parseFields('pages/AdminUserPage', '1')).assertNull();
      expect(EntryRoutePolicy.parseUri('https://example.com/?page=pages/Index')).assertNull();
      expect(EntryRoutePolicy.parseUri('campus://notification?page=%ZZ')).assertNull();
    });

    it('eventEntryRejectsAmbiguousInvalidOrMissingIds', 0, () => {
      ['', '0', '-1', '1.5', '1e3', 'NaN', ' 1', '9007199254740992'].forEach((id: string): void => {
        expect(EntryRoutePolicy.parseFields('pages/EventDetailPage', id)).assertNull();
      });
      expect(EntryRoutePolicy.parseUri('campus://notification?page=pages/EventDetailPage&eventId=1&eventId=2')).assertNull();
      expect(EntryRoutePolicy.parseFields('pages/Index', '', '', 'NaN')).assertNull();
    });

    it('loggedOutUserDefersOwnedEntryUntilLogin', 0, () => {
      const route: EntryRouteRequest = requireRoute(EntryRoutePolicy.parseFields('pages/MySchedulePage', '', '', '7'));
      expect(EntryRoutePolicy.resolve(route, 0, '').status).assertEqual('defer');
      expect(EntryRoutePolicy.resolve(route, 7, User.ROLE_STUDENT).status).assertEqual('ready');
    });

    it('oldAccountNotificationCannotOpenUnderAnotherAccount', 0, () => {
      const route: EntryRouteRequest = requireRoute(EntryRoutePolicy.parseFields('pages/Index', '', '2', '7'));
      expect(EntryRoutePolicy.resolve(route, 8, User.ROLE_STUDENT).status).assertEqual('reject');
      expect(EntryRoutePolicy.resolve(route, 7, User.ROLE_STUDENT).status).assertEqual('ready');
    });

    it('roleMismatchFallsBackToDetailOrRejectsPrivateSchedule', 0, () => {
      const adminRoute: EntryRouteRequest = requireRoute(EntryRoutePolicy.parseFields('pages/AdminSchedulePage', '12'));
      expect(EntryRoutePolicy.resolve(adminRoute, 7, User.ROLE_STUDENT).route.targetPage).assertEqual('pages/EventDetailPage');
      expect(EntryRoutePolicy.resolve(adminRoute, 8, User.ROLE_TEACHER).route.targetPage).assertEqual('pages/AdminSchedulePage');
      expect(EntryRoutePolicy.resolve(adminRoute, 9, User.ROLE_ADMIN).status).assertEqual('ready');
      const myRoute: EntryRouteRequest = requireRoute(EntryRoutePolicy.parseFields('pages/MySchedulePage'));
      expect(EntryRoutePolicy.resolve(myRoute, 8, User.ROLE_TEACHER).status).assertEqual('reject');
    });

    it('cardNestedObjectAndJsonUseTheSameRouteBoundary', 0, () => {
      const fields: Record<string, Object> = {};
      fields['targetPage'] = 'pages/Index';
      fields['tabIndex'] = 1;
      fields['ownerId'] = 7;
      const objectEnvelope: Record<string, Object> = {};
      objectEnvelope['params'] = fields;
      const jsonEnvelope: Record<string, Object> = {};
      jsonEnvelope['params'] = JSON.stringify(fields);
      expect(requireRoute(EntryRoutePolicy.parseParameters(objectEnvelope)).tabIndex).assertEqual(1);
      expect(requireRoute(EntryRoutePolicy.parseParameters(jsonEnvelope)).ownerId).assertEqual(7);
      const malformed: Record<string, Object> = {};
      malformed['params'] = '{invalid';
      expect(EntryRoutePolicy.parseParameters(malformed)).assertNull();
      const invalidFields: Record<string, Object> = {};
      invalidFields['targetPage'] = 'pages/EventDetailPage';
      invalidFields['eventId'] = true;
      expect(EntryRoutePolicy.parseParameters(invalidFields)).assertNull();
    });

    it('consumedVersionCannotReplayAndNewerDeliveryRemainsEligible', 0, () => {
      expect(EntryRoutePolicy.isNewVersion(7, 7)).assertFalse();
      expect(EntryRoutePolicy.isNewVersion(6, 7)).assertFalse();
      expect(EntryRoutePolicy.isNewVersion(8, 7)).assertTrue();
      expect(EntryRoutePolicy.isNewVersion(Number.NaN, 7)).assertFalse();
    });
  });
}

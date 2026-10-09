import { describe, it, expect } from '@ohos/hypium';
import { DateTimeUtil } from '../main/ets/common/utils/DateTimeUtil';
import { LiveMatchPolicy } from '../main/ets/common/utils/LiveMatchPolicy';

const MATCH_TIME: string = '2026-09-12 14:00';

export default function nativeTimePolicyTest() {
  describe('nativeTimePolicyTest', () => {
    it('parseLocalMinuteText_acceptsLeapDayInDeviceTimezone', 0, () => {
      const expected: number = new Date(2024, 1, 29, 23, 59, 0, 0).getTime();
      expect(DateTimeUtil.parseLocalMinuteText('2024-02-29 23:59')).assertEqual(expected);
    });

    it('parseLocalMinuteText_rejectsCalendarOverflow', 0, () => {
      const invalidDates: Array<string> = [
        '2025-02-29 12:00', '2026-04-31 12:00', '2026-00-10 12:00',
        '2026-13-10 12:00', '2026-09-00 12:00', '1969-12-31 12:00'
      ];
      invalidDates.forEach((value: string): void => {
        expect(DateTimeUtil.parseLocalMinuteText(value) === null).assertTrue();
      });
    });

    it('parseLocalMinuteText_rejectsMalformedTextAndInvalidClockTime', 0, () => {
      const invalidTimes: Array<string> = [
        '', '2026/09/12 14:00', '2026-09-12T14:00', '2026-9-12 14:00',
        '2026-09-12 24:00', '2026-09-12 14:60', '2026-09-12 -1:30',
        '2026-09-12 14:00:00', '2026-09-12 14:00Z', '2026-09-12 14:00 '
      ];
      invalidTimes.forEach((value: string): void => {
        expect(DateTimeUtil.parseLocalMinuteText(value) === null).assertTrue();
      });
    });

    it('canFollow_opensExactlyThirtyMinutesBeforeScheduledStart', 0, () => {
      const opensAt: number = new Date(2026, 8, 12, 13, 30, 0, 0).getTime();
      expect(LiveMatchPolicy.canFollow(MATCH_TIME, 'scheduled', opensAt - 1)).assertFalse();
      expect(LiveMatchPolicy.canFollow(MATCH_TIME, 'scheduled', opensAt)).assertTrue();
      expect(LiveMatchPolicy.canFollow(MATCH_TIME, 'scheduled', opensAt + 1)).assertTrue();
      expect(LiveMatchPolicy.statusText(MATCH_TIME, opensAt)).assertEqual('待开赛');
    });

    it('canFollow_expiresExactlyFourHoursAfterScheduledStart', 0, () => {
      const expiresAt: number = new Date(2026, 8, 12, 18, 0, 0, 0).getTime();
      expect(LiveMatchPolicy.expiresAt(MATCH_TIME)).assertEqual(expiresAt);
      expect(LiveMatchPolicy.canFollow(MATCH_TIME, 'scheduled', expiresAt - 1)).assertTrue();
      expect(LiveMatchPolicy.canFollow(MATCH_TIME, 'scheduled', expiresAt)).assertFalse();
      expect(LiveMatchPolicy.canFollow(MATCH_TIME, 'scheduled', expiresAt + 1)).assertFalse();
    });

    it('finishedAndUnknownMatchesCannotFollowOrImplyLiveProgress', 0, () => {
      const now: number = new Date(2026, 8, 12, 14, 0, 0, 0).getTime();
      expect(LiveMatchPolicy.canFollow(MATCH_TIME, 'finished', now)).assertFalse();
      expect(LiveMatchPolicy.canFollow(MATCH_TIME, 'pending', now)).assertFalse();
      expect(LiveMatchPolicy.statusText(MATCH_TIME, now)).assertEqual('等待成绩');
      const unknownTimes: Array<string> = ['', '待定', '2026-02-30 14:00'];
      unknownTimes.forEach((value: string): void => {
        expect(LiveMatchPolicy.canFollow(value, 'scheduled', now)).assertFalse();
        expect(LiveMatchPolicy.expiresAt(value)).assertEqual(0);
        expect(LiveMatchPolicy.statusText(value, now) === '进行中').assertFalse();
      });
    });
  });
}

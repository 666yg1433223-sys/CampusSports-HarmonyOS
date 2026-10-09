import { SportCoverTheme } from './SportCoverTheme';

/** Bundled demonstration photography; provenance is recorded in assets/photo-sources.md. */
export class EventCoverOption {
  public readonly key: string;
  public readonly label: string;
  public readonly sport: string;
  public readonly image: Resource;
  public readonly aspectRatio: number;
  public readonly alignment: Alignment;

  constructor(key: string, label: string, sport: string, image: Resource,
    aspectRatio: number = 1.5, alignment: Alignment = Alignment.Center) {
    this.key = key;
    this.label = label;
    this.sport = sport;
    this.image = image;
    this.aspectRatio = aspectRatio;
    this.alignment = alignment;
  }
}

export class EventCoverTheme {
  private static readonly PHOTO_OPTIONS: EventCoverOption[] = [
    new EventCoverOption('basketball_court', '校园篮球场', 'basketball',
      $r('app.media.event_photo_basketball_court'), 1280 / 853),
    new EventCoverOption('basketball_team', '篮球场全景', 'basketball',
      $r('app.media.event_photo_basketball_team'), 1280 / 853),
    new EventCoverOption('football_local', '校园绿茵场', 'football',
      $r('app.media.event_photo_football_local'), 1280 / 960),
    new EventCoverOption('football_match', '足球场一角', 'football',
      $r('app.media.event_photo_football_match'), 1280 / 960),
    new EventCoverOption('badminton_match', '公园羽球', 'badminton',
      $r('app.media.event_photo_badminton_match'), 1280 / 945),
    new EventCoverOption('table_tennis_match', '校园乒乓球', 'table_tennis',
      $r('app.media.event_photo_table_tennis_match'), 1280 / 853),
    new EventCoverOption('volleyball_match', '露天排球场', 'volleyball',
      $r('app.media.event_photo_volleyball_match'), 1280 / 960),
    new EventCoverOption('tennis_court', '校园网球场', 'tennis',
      $r('app.media.event_photo_tennis_court'), 1280 / 852),
    new EventCoverOption('running_track', '校园跑道', 'running',
      $r('app.media.event_photo_running_track'), 1280 / 851),
    new EventCoverOption('running_road', '操场慢跑', 'running',
      $r('app.media.event_photo_running_road'), 1280 / 960, Alignment.Bottom)
  ];

  public static options(): EventCoverOption[] {
    return EventCoverTheme.PHOTO_OPTIONS.slice();
  }

  public static source(coverKey: string, sport: string, eventId: number = 0): Resource {
    const option = EventCoverTheme.resolve(coverKey, sport, eventId);
    return option ? option.image : SportCoverTheme.cover(sport);
  }

  public static isPhoto(coverKey: string, sport: string, eventId: number = 0): boolean {
    return EventCoverTheme.resolve(coverKey, sport, eventId) !== undefined;
  }

  /** Keep the sport's playing surface visible when a card crops the venue photograph. */
  public static alignment(coverKey: string, sport: string, eventId: number = 0): Alignment {
    const option = EventCoverTheme.resolve(coverKey, sport, eventId);
    return option ? option.alignment : Alignment.Center;
  }

  public static aspectRatio(coverKey: string, sport: string, eventId: number = 0): number {
    const option = EventCoverTheme.resolve(coverKey, sport, eventId);
    return option ? option.aspectRatio : 1.5;
  }

  private static resolve(coverKey: string, sport: string, eventId: number): EventCoverOption | undefined {
    const selected = EventCoverTheme.PHOTO_OPTIONS.find((option: EventCoverOption) => option.key === coverKey);
    if (selected) {
      return selected;
    }
    const candidates = EventCoverTheme.PHOTO_OPTIONS.filter((option: EventCoverOption) => option.sport === sport);
    if (candidates.length === 0) {
      return undefined;
    }
    // Existing events gain stable, varied covers without altering their saved data or using randomness.
    const stableId = Number.isFinite(eventId) ? Math.abs(Math.trunc(eventId)) : 0;
    return candidates[stableId % candidates.length];
  }
}

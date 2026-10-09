import { EventItem } from '../../model/EventItem';

export class SportFormatTemplate {
  public code: string;
  public name: string;
  public sportKind: string;
  public type: string;
  public sideSize: number;
  public defaultCapacity: number;
  public defaultRosterSize: number;

  constructor(code: string, name: string, sportKind: string, type: string, sideSize: number,
    defaultCapacity: number, defaultRosterSize: number) {
    this.code = code;
    this.name = name;
    this.sportKind = sportKind;
    this.type = type;
    this.sideSize = sideSize;
    this.defaultCapacity = defaultCapacity;
    this.defaultRosterSize = defaultRosterSize;
  }
}

/** 赛制标识决定比赛形式；名单人数只决定报名容量，不能反推几对几。 */
export class SportFormatPolicy {
  public static readonly MAX_TEAM_CAPACITY: number = 128;
  public static readonly MAX_INDIVIDUAL_CAPACITY: number = 512;
  public static readonly MAX_ROSTER_SIZE: number = 30;

  public static templates(): SportFormatTemplate[] {
    return [
      new SportFormatTemplate('basketball_3v3', '篮球 3v3', 'basketball', EventItem.TYPE_TEAM, 3, 8, 3),
      new SportFormatTemplate('basketball_5v5', '篮球 5v5', 'basketball', EventItem.TYPE_TEAM, 5, 8, 5),
      new SportFormatTemplate('football_5v5', '足球 5 人制', 'football', EventItem.TYPE_TEAM, 5, 8, 5),
      new SportFormatTemplate('football_7v7', '足球 7 人制', 'football', EventItem.TYPE_TEAM, 7, 8, 7),
      new SportFormatTemplate('football_11v11', '足球 11 人制', 'football', EventItem.TYPE_TEAM, 11, 8, 11),
      new SportFormatTemplate('volleyball_6v6', '排球 6 人制', 'volleyball', EventItem.TYPE_TEAM, 6, 8, 6),
      new SportFormatTemplate('badminton_singles', '羽毛球单打', 'badminton', EventItem.TYPE_TEAM, 1, 32, 1),
      new SportFormatTemplate('badminton_doubles', '羽毛球双打', 'badminton', EventItem.TYPE_TEAM, 2, 16, 2),
      new SportFormatTemplate('table_tennis_singles', '乒乓球单打', 'table_tennis', EventItem.TYPE_TEAM, 1, 32, 1),
      new SportFormatTemplate('table_tennis_doubles', '乒乓球双打', 'table_tennis', EventItem.TYPE_TEAM, 2, 16, 2),
      new SportFormatTemplate('running_individual', '田径个人项目', 'running', EventItem.TYPE_INDIVIDUAL, 1, 32, 1),
      new SportFormatTemplate('swimming_individual', '游泳个人项目', 'swimming', EventItem.TYPE_INDIVIDUAL, 1, 32, 1)
    ];
  }

  public static get(code: string): SportFormatTemplate | null {
    const template: SportFormatTemplate | undefined = SportFormatPolicy.templates().find(
      (entry: SportFormatTemplate): boolean => entry.code === code);
    return template === undefined ? null : template;
  }

  public static kind(item: EventItem): string {
    const template: SportFormatTemplate | null = SportFormatPolicy.get(item.formatCode);
    if (template !== null) {
      return template.sportKind;
    }
    const name: string = item.name;
    if (/篮球|basketball/i.test(name)) { return 'basketball'; }
    if (/足球|football|soccer/i.test(name)) { return 'football'; }
    if (/羽毛球|羽球|badminton/i.test(name)) { return 'badminton'; }
    if (/乒乓|table[ _-]?tennis|ping[ _-]?pong/i.test(name)) { return 'table_tennis'; }
    if (/排球|volleyball/i.test(name)) { return 'volleyball'; }
    if (/网球|tennis/i.test(name)) { return 'tennis'; }
    if (/田径|短跑|长跑|跑步|马拉松|接力跑|\d+\s*米跑|running|sprint|marathon/i.test(name)) { return 'running'; }
    if (/游泳|自由泳|蛙泳|仰泳|蝶泳|swimming/i.test(name)) { return 'swimming'; }
    if (/跳绳|skipping|jump[ _-]?rope/i.test(name)) { return 'skipping'; }
    return 'general';
  }

  public static label(item: EventItem): string {
    const template: SportFormatTemplate | null = SportFormatPolicy.get(item.formatCode);
    return template === null ? (item.type === EventItem.TYPE_TEAM ? '团体项目' : '个人项目') : template.name;
  }

  public static isSoloDuel(item: EventItem): boolean {
    const template: SportFormatTemplate | null = SportFormatPolicy.get(item.formatCode);
    return template !== null && item.type === EventItem.TYPE_TEAM && template.type === EventItem.TYPE_TEAM &&
      template.sideSize === 1;
  }

  public static rosterLabel(item: EventItem): string {
    if (item.type === EventItem.TYPE_INDIVIDUAL || SportFormatPolicy.isSoloDuel(item)) {
      return `个人报名 · 最多 ${item.maxParticipants} 人`;
    }
    return `每队报名名单最多 ${item.teamSizeLimit} 人 · 最多 ${item.maxParticipants} 队`;
  }

  public static validateFormValues(formatCode: string, type: string, capacityText: string,
    rosterText: string): string {
    if (!/^\d+$/.test(capacityText.trim())) {
      return '报名上限需填写正整数';
    }
    if (type === EventItem.TYPE_TEAM && !/^\d+$/.test(rosterText.trim())) {
      return '每队报名名单人数需填写正整数';
    }
    return SportFormatPolicy.validateConfiguration(formatCode, type, Number(capacityText.trim()),
      type === EventItem.TYPE_TEAM ? Number(rosterText.trim()) : 1);
  }

  public static validateConfiguration(formatCode: string, type: string, capacity: number,
    rosterSize: number): string {
    if (type !== EventItem.TYPE_TEAM && type !== EventItem.TYPE_INDIVIDUAL) {
      return '请选择有效的报名类型';
    }
    const template: SportFormatTemplate | null = SportFormatPolicy.get(formatCode);
    if (formatCode !== '' && template === null) {
      return '比赛形式无效，请重新选择';
    }
    if (template !== null && template.type !== type) {
      return '比赛形式与报名类型不一致，请重新选择';
    }
    const capacityLimit: number = type === EventItem.TYPE_TEAM ?
      SportFormatPolicy.MAX_TEAM_CAPACITY : SportFormatPolicy.MAX_INDIVIDUAL_CAPACITY;
    if (!Number.isSafeInteger(capacity) || capacity <= 0 || capacity > capacityLimit) {
      return `报名上限需为 1 至 ${capacityLimit} 的整数`;
    }
    if (!Number.isSafeInteger(rosterSize) || rosterSize <= 0 || rosterSize > SportFormatPolicy.MAX_ROSTER_SIZE) {
      return `每队报名名单人数需为 1 至 ${SportFormatPolicy.MAX_ROSTER_SIZE} 的整数`;
    }
    if ((type === EventItem.TYPE_INDIVIDUAL ||
      (template !== null && template.sideSize === 1)) && rosterSize !== 1) {
      return '个人参赛项目每份报名只能有 1 人';
    }
    if (template !== null && type === EventItem.TYPE_TEAM && rosterSize < template.sideSize) {
      return `报名名单人数不能少于每方上场的 ${template.sideSize} 人`;
    }
    return '';
  }
}

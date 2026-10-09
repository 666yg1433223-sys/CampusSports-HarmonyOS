import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { EventCoverImage } from '../common/components/EventCoverImage';
import { SchoolBadge } from '../common/components/SchoolBadge';
import { AppSurface } from '../common/theme/AppSurface';
import { SurfaceModifier } from '../common/theme/SurfaceModifier';
import { SoftPressModifier } from '../common/theme/SoftPressModifier';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { EventsPageTheme } from '../common/theme/EventsPageTheme';
import { SportVisualTheme } from '../common/theme/SportVisualTheme';
import { Logger } from '../common/utils/Logger';
import { EventDisplayUtil } from '../common/utils/EventDisplayUtil';
import { EventPresentation } from '../common/utils/EventPresentation';
import { EventDiscovery, EventDiscoveryEntry } from '../common/utils/EventDiscovery';
import { SchoolDiscoveryChannel } from '../common/utils/SchoolDiscoveryPolicy';
import { SchoolCatalog } from '../common/utils/SchoolCatalog';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { EventService } from '../service/EventService';
import { EventEngagementService, EventEngagementStats } from '../service/EventEngagementService';
import { SchoolDiscoveryService, SchoolDiscoveryState } from '../service/SchoolDiscoveryService';

const EVENTS_TAG: string = 'EventsPage';

interface DiscoveryOption {
  label: string;
  value: string;
}

/** 学校、运动与赛事共同构成校园发现入口；浏览选择不修改账号归属。 */
@Component
export struct EventsPage {
  @Prop bottomContentInset: number = 0;
  @Prop isActive: boolean = true;
  @Prop @Watch('onRefreshVersionChange') refreshVersion: number = 0;
  @StorageProp('eventFollowVersion') @Watch('onEngagementVersionChange') eventFollowVersion: number = 0;
  @StorageProp('eventEngagementVersion') @Watch('onEngagementVersionChange') eventEngagementVersion: number = 0;
  @State visibleEntries: Array<EventDiscoveryEntry> = [];
  @State featuredEntries: Array<EventDiscoveryEntry> = [];
  @State featureIndex: number = 0;
  @State carouselVisible: boolean = false;
  @State engagementStats: Array<EventEngagementStats> = [];
  @State engagementRevision: number = 0;
  @State resultCount: number = 0;
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State selectedSchool: string = '';
  @State homeSchool: string = '';
  @State schools: Array<string> = [];
  @State channel: SchoolDiscoveryChannel = 'campus';
  @State selectedSport: string = '';
  @State selectedStatus: string = '';
  @State searchText: string = '';
  @State showDiscoverySheet: boolean = false;
  @State sheetKind: string = 'school';
  @State schoolSearchText: string = '';
  @State isSavingSchool: boolean = false;
  @State schoolError: string = '';
  @State isWide: boolean = false;
  @State private featuredWidth: number = 0;
  private userId: number = 0;
  private entries: Array<EventDiscoveryEntry> = [];
  private loadVersion: number = 0;
  private engagementLoadVersion: number = 0;
  private listScroller: Scroller = new Scroller();
  private nativeSheetOptions: SheetOptions = AppSurface.sheetOptions(SheetSize.LARGE);
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  private schoolControlSurface: SurfaceModifier = new SurfaceModifier('control', true);
  private softPress: SoftPressModifier = new SoftPressModifier();

  private readonly statusOptions: Array<DiscoveryOption> = [
    { label: '全部状态', value: '' },
    { label: '报名中', value: Event.STATUS_REGISTERING },
    { label: '未开始', value: Event.STATUS_NOT_STARTED },
    { label: '已截止', value: Event.STATUS_CLOSED },
    { label: '进行中', value: Event.STATUS_ONGOING },
    { label: '已结束', value: Event.STATUS_FINISHED }
  ];
  private readonly quickSports: Array<DiscoveryOption> = [
    { label: '全部', value: '' }, { label: '篮球', value: 'basketball' },
    { label: '足球', value: 'football' }, { label: '羽毛球', value: 'badminton' },
    { label: '更多', value: 'more' }
  ];
  private readonly wideQuickSports: Array<DiscoveryOption> = [
    { label: '全部', value: '' }, { label: '篮球', value: 'basketball' },
    { label: '足球', value: 'football' }, { label: '羽毛球', value: 'badminton' },
    { label: '乒乓球', value: 'table_tennis' }, { label: '排球', value: 'volleyball' },
    { label: '田径', value: 'running' }, { label: '更多', value: 'more' }
  ];
  private readonly sportOptions: Array<DiscoveryOption> = [
    { label: '全部运动', value: '' }, { label: '篮球', value: 'basketball' },
    { label: '足球', value: 'football' }, { label: '羽毛球', value: 'badminton' },
    { label: '乒乓球', value: 'table_tennis' }, { label: '排球', value: 'volleyball' },
    { label: '网球', value: 'tennis' }, { label: '田径', value: 'running' },
    { label: '游泳', value: 'swimming' }, { label: '跳绳', value: 'skipping' },
    { label: '综合赛事', value: 'general' }
  ];

  aboutToAppear(): void {
    this.loadEvents();
  }

  aboutToDisappear(): void {
    this.loadVersion++;
    this.engagementLoadVersion++;
    this.carouselVisible = false;
  }

  private onRefreshVersionChange(): void {
    this.loadEvents();
  }

  private onEngagementVersionChange(): void {
    this.loadEngagement();
  }

  private async loadEngagement(): Promise<void> {
    const version: number = ++this.engagementLoadVersion;
    const eventIds: Array<number> = this.entries.map((entry: EventDiscoveryEntry): number => entry.event.id);
    if (eventIds.length === 0) {
      this.engagementStats = [];
      return;
    }
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const stats: Array<EventEngagementStats> = await EventEngagementService.getStatsForEvents(context, eventIds);
      if (version === this.engagementLoadVersion) {
        this.engagementStats = stats;
        this.engagementRevision++;
      }
    } catch (err) {
      Logger.warn(EVENTS_TAG, 'Load engagement failed: ' + JSON.stringify(err));
    }
  }

  private engagementLabel(eventId: number): string {
    const stats: EventEngagementStats | undefined = this.engagementStats.find(
      (item: EventEngagementStats): boolean => item.eventId === eventId);
    return stats === undefined ? '浏览与关注待更新' : `${stats.viewCount} 浏览 · ${stats.followerCount} 关注`;
  }

  private engagementFootnote(): string {
    return this.engagementStats.some((stats: EventEngagementStats): boolean => stats.hasDemoBaseline) ?
      '封面为运动场景示意 · 演示赛事热度含模拟数据' : '封面为运动场景示意 · 浏览与关注按访问和关注记录统计';
  }

  private async loadEvents(): Promise<void> {
    const version: number = ++this.loadVersion;
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const discovery: SchoolDiscoveryState = await SchoolDiscoveryService.load(context);
      const events: Array<Event> = EventPresentation.orderForDiscovery(await EventService.getEventList(context));
      const entries: Array<EventDiscoveryEntry> = await Promise.all(events.map(async (event: Event): Promise<EventDiscoveryEntry> => {
        try {
          const items: Array<EventItem> = await EventService.getItemsByEvent(context, event.id);
          return new EventDiscoveryEntry(event, items);
        } catch (err) {
          Logger.warn(EVENTS_TAG, 'Load event ' + event.id + ' sports failed: ' + JSON.stringify(err));
          return new EventDiscoveryEntry(event, []);
        }
      }));
      if (version !== this.loadVersion) {
        return;
      }
      this.userId = discovery.userId;
      this.homeSchool = discovery.homeSchool;
      this.selectedSchool = discovery.selectedSchool;
      this.schools = discovery.schools;
      this.entries = entries;
      this.updateVisibleEntries();
      this.loadEngagement();
    } catch (err) {
      if (version === this.loadVersion) {
        Logger.error(EVENTS_TAG, 'Load events failed: ' + JSON.stringify(err));
        this.loadError = true;
      }
    } finally {
      if (version === this.loadVersion) {
        this.isLoading = false;
      }
    }
  }

  private updateVisibleEntries(): void {
    const matching: Array<EventDiscoveryEntry> = EventDiscovery.filter(this.entries, {
      school: this.selectedSchool, channel: this.channel, sport: this.selectedSport,
      status: this.selectedStatus, text: this.searchText
    });
    this.resultCount = matching.length;
    const useFeature: boolean = this.searchText.trim() === '' && this.selectedSport === '' && this.selectedStatus === '';
    // 轮播与列表共享学校/频道筛选；只推荐可报名或正在进行的真实赛事。
    const candidates: Array<EventDiscoveryEntry> = matching.slice();
    const featured: Array<EventDiscoveryEntry> = [];
    while (useFeature && featured.length < EventsPageTheme.CAROUSEL_LIMIT) {
      const event: Event | null = EventPresentation.selectFeatured(
        candidates.map((entry: EventDiscoveryEntry): Event => entry.event));
      if (event === null) {
        break;
      }
      const index: number = candidates.findIndex((entry: EventDiscoveryEntry): boolean => entry.event.id === event.id);
      featured.push(candidates[index]);
      candidates.splice(index, 1);
    }
    this.featuredEntries = featured;
    this.featureIndex = 0;
    // 推荐是浏览入口；完整赛事仍保留在列表，切换轮播不会让赛事消失。
    this.visibleEntries = matching;
  }

  private selectChannel(value: SchoolDiscoveryChannel): void {
    this.channel = value;
    this.updateVisibleEntries();
    this.listScroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private selectSport(value: string): void {
    if (value === 'more') {
      this.openSheet('sport');
      return;
    }
    this.selectedSport = value;
    this.showDiscoverySheet = false;
    this.updateVisibleEntries();
    this.listScroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private clearFilters(): void {
    this.searchText = '';
    this.selectedSport = '';
    this.selectedStatus = '';
    this.updateVisibleEntries();
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.schoolSearchText = '';
    this.schoolError = '';
    this.showDiscoverySheet = true;
  }

  private async selectSchool(school: string): Promise<void> {
    if (this.isSavingSchool) {
      return;
    }
    this.isSavingSchool = true;
    this.schoolError = '';
    const version: number = this.loadVersion;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await SchoolDiscoveryService.saveSelection(context, school, this.userId);
      if (version !== this.loadVersion) {
        return;
      }
      this.selectedSchool = school;
      this.channel = 'campus';
      this.clearFilters();
      this.showDiscoverySheet = false;
      this.listScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    } catch (err) {
      this.schoolError = '学校切换失败，请重试';
      Logger.warn(EVENTS_TAG, 'Save school failed: ' + JSON.stringify(err));
    } finally {
      this.isSavingSchool = false;
    }
  }

  private filteredSchools(): Array<string> {
    const query: string = this.schoolSearchText.trim().toLocaleLowerCase();
    return this.schools.filter((school: string): boolean => school.toLocaleLowerCase().includes(query));
  }

  private moreSportSelected(): boolean {
    const options: Array<DiscoveryOption> = this.isWide ? this.wideQuickSports : this.quickSports;
    return !options.some((option: DiscoveryOption): boolean => option.value === this.selectedSport);
  }

  private openEventDetail(eventId: number): void {
    this.getUIContext().getRouter().pushUrl({ url: 'pages/EventDetailPage', params: { eventId: eventId } });
  }

  private wideFeaturedHeight(): number {
    return Math.max(EventsPageTheme.WIDE_FEATURE_MIN_HEIGHT,
      Math.min(EventsPageTheme.WIDE_FEATURE_MAX_HEIGHT, this.featuredWidth / EventsPageTheme.WIDE_FEATURE_RATIO));
  }

  private featuredImageRatio(): number {
    const inset: number = EventsPageTheme.WIDE_FEATURE_INSET * 2;
    return this.featuredWidth > inset ? (this.featuredWidth - inset) * EventsPageTheme.WIDE_FEATURE_ART_FRACTION /
      (this.wideFeaturedHeight() - inset) : EventsPageTheme.WIDE_FEATURE_ART_RATIO;
  }

  @Builder
  schoolHeader() {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: EventsPageTheme.LABEL_GAP }) {
          if (this.selectedSchool !== '') {
            SchoolBadge({ school: this.selectedSchool, badgeSize: EventsPageTheme.SCHOOL_HEADER_BADGE })
              .flexShrink(0)
              .accessibilityLevel('no')
          }
          Text(this.selectedSchool || '选择学校')
            .fontSize(EventsPageTheme.SCHOOL_TITLE)
            .minFontSize(FontConstants.FONT_BODY)
            .maxFontSize(EventsPageTheme.SCHOOL_TITLE)
            .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
            .fontWeight(FontWeight.Bold)
            .fontColor(ColorConstants.TEXT_MAIN)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(EventsPageTheme.ICON_SIZE)
            .fontColor([ColorConstants.TEXT_MAIN])
            .rotate({ angle: 90 })
            .accessibilityLevel('no')
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
      }
      .width(this.isWide ? EventsPageTheme.WIDE_SCHOOL_WIDTH : undefined)
      .layoutWeight(this.isWide ? 0 : 1)
      .buttonStyle(ButtonStyleMode.NORMAL)
      .height(AppSurface.BACK_SIZE)
      .padding({ left: SpacingConstants.SPACE_CARD, right: SpacingConstants.SPACE_CARD })
      .attributeModifier(this.schoolControlSurface)
      .borderRadius(SpacingConstants.RADIUS_CAPSULE)
      .onClick(() => { this.openSheet('school'); })
      .accessibilityText('当前浏览学校：' + (this.selectedSchool || '未选择') + '，点击切换学校')
      if (this.isWide) {
        Row() { this.searchBar() }
          .layoutWeight(1)
      } else {
        Text('校园运动')
          .fontSize(EventsPageTheme.META_SIZE)
          .fontColor(ColorConstants.TEXT_SUB)
      }
    }
    .width('100%')
    .height(AppSurface.HEADER_HEIGHT)
    .padding({ left: this.isWide ? EventsPageTheme.WIDE_PAGE_MARGIN : SpacingConstants.SPACE_PAGE,
      right: this.isWide ? EventsPageTheme.WIDE_PAGE_MARGIN : SpacingConstants.SPACE_PAGE })
  }

  @Builder
  searchBar() {
    Search({ value: this.searchText, placeholder: '搜索赛事、运动项目' })
      .height(EventsPageTheme.SEARCH_HEIGHT)
      .textFont({ size: FontConstants.FONT_BODY })
      .fontColor(ColorConstants.TEXT_MAIN)
      .placeholderColor(ColorConstants.TEXT_WEAK)
      .searchIcon({ color: ColorConstants.TEXT_SUB })
      .backgroundColor(ColorConstants.BG_CARD)
      .borderRadius(SpacingConstants.RADIUS_CAPSULE)
      .onChange((value: string): void => {
        this.searchText = value;
        this.updateVisibleEntries();
        this.listScroller.scrollTo({ xOffset: 0, yOffset: 0 });
      })
      .accessibilityText('搜索当前频道的赛事或运动项目')
  }

  @Builder
  sportCategories() {
    Row() {
      ForEach(this.isWide ? this.wideQuickSports : this.quickSports, (option: DiscoveryOption) => {
        Button({ type: ButtonType.Normal }) {
          Column({ space: EventsPageTheme.LABEL_GAP }) {
            Stack() {
              if (option.value === 'more' && !this.moreSportSelected()) {
                Text('···')
                  .fontSize(FontConstants.FONT_PAGE_LARGE)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(ColorConstants.TEXT_MAIN)
              } else {
                Image(SportVisualTheme.icon(option.value === 'more' ? this.selectedSport : option.value))
                  .width(EventsPageTheme.CATEGORY_ICON)
                  .height(EventsPageTheme.CATEGORY_ICON)
                  .objectFit(ImageFit.Contain)
                  .supportSvg2(true)
                  .colorFilter(SportVisualTheme.tint(this.selectedSport === option.value ||
                    (option.value === 'more' && this.moreSportSelected()) ? ColorConstants.PRIMARY : ColorConstants.TEXT_MAIN))
                  .accessibilityLevel('no')
              }
            }
            .width(EventsPageTheme.CATEGORY_TILE)
            .height(EventsPageTheme.CATEGORY_TILE)
            .backgroundColor(ColorConstants.BG_CARD)
            .borderRadius(SpacingConstants.RADIUS_CONTROL)
            Text(option.value === 'more' && this.moreSportSelected() ?
              EventPresentation.sportLabel(this.selectedSport) : option.label)
              .fontSize(EventsPageTheme.META_SIZE)
              .fontWeight(this.selectedSport === option.value || (option.value === 'more' && this.moreSportSelected()) ?
                FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.selectedSport === option.value || (option.value === 'more' && this.moreSportSelected()) ?
                ColorConstants.PRIMARY : ColorConstants.TEXT_MAIN)
          }
        }
        .layoutWeight(1)
        .constraintSize({ minHeight: EventsPageTheme.CATEGORY_TOUCH })
        .padding({ top: this.isWide ? EventsPageTheme.WIDE_CATEGORY_GAP : SpacingConstants.SPACE_ITEM,
          bottom: this.isWide ? EventsPageTheme.WIDE_CATEGORY_GAP : SpacingConstants.SPACE_ITEM })
        .backgroundColor(Color.Transparent)
        .attributeModifier(this.softPress)
        .borderRadius(SpacingConstants.RADIUS_CONTROL)
        .onClick(() => { this.selectSport(option.value); })
        .accessibilityText(option.value === 'more' ? '更多运动分类' : option.label)
      }, (option: DiscoveryOption): string => option.value)
    }
    .width('100%')
    .padding({ top: this.isWide ? EventsPageTheme.WIDE_CATEGORY_GAP : SpacingConstants.SPACE_ITEM })
  }

  @Builder
  channelBar() {
    Row({ space: SpacingConstants.SPACE_CARD }) {
      Button('校内赛事', { type: ButtonType.Normal })
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(this.channel === 'campus' ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.channel === 'campus' ? ColorConstants.TEXT_MAIN : ColorConstants.TEXT_WEAK)
        .backgroundColor(Color.Transparent)
        .attributeModifier(this.softPress)
        .height(EventsPageTheme.FILTER_HEIGHT)
        .padding(0)
        .onClick(() => { this.selectChannel('campus'); })
      Button('校际赛事', { type: ButtonType.Normal })
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(this.channel === 'inter' ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.channel === 'inter' ? ColorConstants.TEXT_MAIN : ColorConstants.TEXT_WEAK)
        .backgroundColor(Color.Transparent)
        .attributeModifier(this.softPress)
        .height(EventsPageTheme.FILTER_HEIGHT)
        .padding(0)
        .onClick(() => { this.selectChannel('inter'); })
      Blank()
      if (this.isWide && !this.isLoading && !this.loadError) {
        Text(this.resultCount + ' 场')
          .fontSize(EventsPageTheme.META_SIZE)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      Button({ type: ButtonType.Normal }) {
        Row({ space: EventsPageTheme.LABEL_GAP }) {
          Text(this.selectedStatus === '' ? '筛选' : EventDisplayUtil.getStatusLabel(this.selectedStatus))
            .fontSize(EventsPageTheme.META_SIZE)
            .fontColor(this.selectedStatus === '' ? ColorConstants.TEXT_SUB : ColorConstants.PRIMARY)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(EventsPageTheme.LABEL_SIZE)
            .fontColor([ColorConstants.TEXT_SUB])
            .rotate({ angle: 90 })
        }
      }
      .height(EventsPageTheme.FILTER_HEIGHT)
      .padding({ left: SpacingConstants.SPACE_ITEM })
      .backgroundColor(Color.Transparent)
      .attributeModifier(this.softPress)
      .onClick(() => { this.openSheet('status'); })
      .accessibilityText('按赛事状态筛选')
    }
    .width('100%')
  }

  @Builder
  schoolCaption(school: string, suffix: string = '', onHero: boolean = false) {
    Row({ space: EventsPageTheme.LABEL_GAP }) {
      SchoolBadge({ school: school, badgeSize: EventsPageTheme.SCHOOL_BADGE_SIZE })
        .flexShrink(0)
        .accessibilityLevel('no')
      Text((school || '主办学校待确认') + suffix)
        .fontSize(EventsPageTheme.META_SIZE)
        .fontColor(onHero ? EventsPageTheme.HERO_SECONDARY : ColorConstants.TEXT_SUB)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
  }

  @Builder
  featuredCard(entry: EventDiscoveryEntry) {
    Row({ space: EventsPageTheme.HERO_GAP }) {
      Column({ space: EventsPageTheme.LABEL_GAP }) {
        Text(entry.sportLabel + (entry.demo ? ' · 演示' : ''))
          .fontSize(EventsPageTheme.META_SIZE)
          .fontColor(EventsPageTheme.HERO_ACCENT)
        Text(entry.title)
          .fontSize(EventsPageTheme.HERO_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(EventsPageTheme.HERO_FOREGROUND)
          .maxLines(2)
          .lineBreakStrategy(LineBreakStrategy.BALANCED)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.channel === 'inter') {
          this.schoolCaption(entry.event.hostSchool, '', true)
        }
        Text(entry.dates)
          .fontSize(EventsPageTheme.META_SIZE)
          .fontColor(EventsPageTheme.HERO_SECONDARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(entry.deadline + '  ›')
          .fontSize(EventsPageTheme.META_SIZE)
          .fontColor(EventsPageTheme.HERO_ACCENT)
          .margin({ top: SpacingConstants.SPACE_ITEM })
        Text(this.engagementLabel(entry.event.id))
          .fontSize(EventsPageTheme.META_SIZE)
          .fontColor(EventsPageTheme.HERO_SECONDARY)
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      EventCoverImage({ coverKey: entry.event.coverKey, sport: entry.sport, eventId: entry.event.id,
        ratio: EventsPageTheme.HERO_ART_WIDTH / EventsPageTheme.HERO_ART_HEIGHT })
        .width(EventsPageTheme.HERO_ART_WIDTH)
        .borderRadius(SpacingConstants.RADIUS_CONTROL)
        .clip(true)
    }
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .width('100%')
    .backgroundColor(EventsPageTheme.HERO_BACKGROUND)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .margin({ bottom: EventsPageTheme.CAROUSEL_INDICATOR_SPACE })
    .onClick(() => { this.openEventDetail(entry.event.id); })
    .accessibilityGroup(true)
    .accessibilityText('推荐赛事，' + entry.title + '，' + entry.dates + '，' + entry.deadline + '，查看详情')
  }

  @Builder
  wideFeaturedCard(entry: EventDiscoveryEntry) {
    Row() {
      EventCoverImage({ coverKey: entry.event.coverKey, sport: entry.sport, eventId: entry.event.id,
        ratio: this.featuredImageRatio() })
        .width(EventsPageTheme.WIDE_FEATURE_ART_WIDTH)
        .borderRadius(EventsPageTheme.WIDE_FEATURE_ART_RADIUS)
        .clip(true)
      Column({ space: EventsPageTheme.WIDE_FEATURE_TEXT_GAP }) {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          Text(entry.sportLabel + (entry.demo ? ' · 演示' : ''))
            .fontSize(EventsPageTheme.META_SIZE)
            .fontColor(EventsPageTheme.HERO_ACCENT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(EventDisplayUtil.getStatusLabel(entry.event.status))
            .fontSize(EventsPageTheme.META_SIZE)
            .fontColor(EventsPageTheme.HERO_ACCENT)
            .maxLines(1)
            .flexShrink(0)
        }
        .width('100%')
        Text(entry.title)
          .fontSize(EventsPageTheme.WIDE_FEATURE_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(EventsPageTheme.HERO_FOREGROUND)
          .maxLines(2)
          .lineBreakStrategy(LineBreakStrategy.BALANCED)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Column({ space: EventsPageTheme.LABEL_GAP }) {
          Text(entry.dates)
            .fontSize(EventsPageTheme.META_SIZE)
            .fontColor(EventsPageTheme.HERO_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          this.schoolCaption(entry.event.hostSchool, '', true)
          Text(this.engagementLabel(entry.event.id))
            .fontSize(EventsPageTheme.LABEL_SIZE)
            .fontColor(EventsPageTheme.HERO_SECONDARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          Text(entry.deadline)
            .fontSize(EventsPageTheme.META_SIZE)
            .fontColor(EventsPageTheme.HERO_ACCENT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(EventsPageTheme.ICON_SIZE)
            .fontColor([EventsPageTheme.HERO_ACCENT])
            .accessibilityLevel('no')
        }
        .width('100%')
      }
      .layoutWeight(1)
      .height('100%')
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.SpaceBetween)
      .padding(EventsPageTheme.WIDE_FEATURE_PADDING)
    }
    .width('100%')
    .height(this.wideFeaturedHeight())
    .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH - EventsPageTheme.WIDE_PAGE_MARGIN * 2 })
    .padding(EventsPageTheme.WIDE_FEATURE_INSET)
    .backgroundColor(EventsPageTheme.HERO_BACKGROUND)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .clip(true)
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      // Measure the card itself: the full-width swipe viewport also contains each page's inset.
      const width: number = Number(newArea.width);
      if (width > 0 && this.featuredWidth !== width) {
        this.featuredWidth = width;
      }
    })
    .onClick(() => { this.openEventDetail(entry.event.id); })
    .accessibilityGroup(true)
    .accessibilityText('推荐赛事，' + entry.title + '，' + entry.dates + '，' + entry.deadline + '，查看详情')
  }

  @Builder
  featuredCarousel() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Row() {
        Text('近期推荐')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
        Blank()
        if (this.isWide && this.featuredEntries.length > 1) {
          Row({ space: EventsPageTheme.LABEL_GAP }) {
            ForEach(this.featuredEntries, (entry: EventDiscoveryEntry, index: number) => {
              Row()
                .width(index === this.featureIndex ? EventsPageTheme.CAROUSEL_SELECTED_DOT : EventsPageTheme.CAROUSEL_DOT_SIZE)
                .height(EventsPageTheme.CAROUSEL_DOT_SIZE)
                .backgroundColor(index === this.featureIndex ? ColorConstants.PRIMARY : ColorConstants.LINE)
                .borderRadius(EventsPageTheme.CAROUSEL_DOT_SIZE)
            }, (entry: EventDiscoveryEntry): string => entry.event.id.toString())
          }
          .margin({ right: SpacingConstants.SPACE_CARD })
          .accessibilityLevel('no')
        }
        Text(`${this.featureIndex + 1} / ${this.featuredEntries.length}`)
          .fontSize(EventsPageTheme.META_SIZE)
          .fontColor(ColorConstants.TEXT_SUB)
          .accessibilityText(`推荐赛事第${this.featureIndex + 1}场，共${this.featuredEntries.length}场`)
      }
      .width('100%')
      .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH })
      .padding({ left: this.isWide ? EventsPageTheme.WIDE_PAGE_MARGIN : SpacingConstants.SPACE_PAGE,
        right: this.isWide ? EventsPageTheme.WIDE_PAGE_MARGIN : SpacingConstants.SPACE_PAGE })
      Swiper() {
        ForEach(this.featuredEntries, (entry: EventDiscoveryEntry) => {
          Column() {
            if (this.isWide) {
              this.wideFeaturedCard(entry)
            } else {
              this.featuredCard(entry)
            }
          }
          .width('100%')
          .padding({ left: this.isWide ? EventsPageTheme.WIDE_PAGE_MARGIN : SpacingConstants.SPACE_PAGE,
            right: this.isWide ? EventsPageTheme.WIDE_PAGE_MARGIN : SpacingConstants.SPACE_PAGE })
        }, (entry: EventDiscoveryEntry): string =>
          entry.event.id + '_' + this.loadVersion + '_' + this.channel + '_' + this.selectedSchool + '_' + this.engagementRevision)
      }
      .width('100%')
      // Insets travel with each full-width page; only the screen edge clips the swipe.
      .displayCount(1)
      .prevMargin(0)
      .nextMargin(0)
      .itemSpace(0)
      .clip(true)
      .index(this.featureIndex)
      .loop(this.featuredEntries.length > 1)
      .autoPlay(this.isActive && this.carouselVisible && !this.showDiscoverySheet && this.featuredEntries.length > 1)
      .interval(EventsPageTheme.CAROUSEL_INTERVAL)
      .duration(EventsPageTheme.CAROUSEL_DURATION)
      .indicator(!this.isWide && this.featuredEntries.length > 1 ? Indicator.dot()
        .itemWidth(EventsPageTheme.CAROUSEL_DOT_SIZE)
        .itemHeight(EventsPageTheme.CAROUSEL_DOT_SIZE)
        .selectedItemWidth(EventsPageTheme.CAROUSEL_SELECTED_DOT)
        .selectedItemHeight(EventsPageTheme.CAROUSEL_DOT_SIZE)
        .color(ColorConstants.LINE)
        .selectedColor(ColorConstants.PRIMARY)
        .bottom(EventsPageTheme.CAROUSEL_INDICATOR_BOTTOM) : false)
      .onChange((index: number): void => { this.featureIndex = index; })
      .onVisibleAreaChange([0, 0.5], (visible: boolean, ratio: number): void => {
        this.carouselVisible = visible && ratio >= 0.5;
      })
    }
    .width('100%')
    .margin({ bottom: this.isWide ? 0 : SpacingConstants.SPACE_ITEM })
  }

  @Builder
  eventCard(entry: EventDiscoveryEntry) {
    Column() {
      Stack({ alignContent: Alignment.BottomStart }) {
        EventCoverImage({ coverKey: entry.event.coverKey, sport: entry.sport, eventId: entry.event.id,
          ratio: this.isWide ? EventsPageTheme.EVENT_COVER_RATIO : EventsPageTheme.PHONE_COVER_RATIO })
        Text(entry.sportLabel + (entry.demo ? ' · 演示' : ''))
          .fontSize(EventsPageTheme.LABEL_SIZE)
          .fontColor(EventsPageTheme.COVER_LABEL_TEXT)
          .backgroundColor(EventsPageTheme.COVER_LABEL_BACKGROUND)
          .padding({ left: SpacingConstants.SPACE_ITEM, right: SpacingConstants.SPACE_ITEM,
            top: EventsPageTheme.LABEL_GAP, bottom: EventsPageTheme.LABEL_GAP })
          .borderRadius(SpacingConstants.RADIUS_CONTROL)
          .margin(SpacingConstants.SPACE_ITEM)
      }
      .width('100%')
      Column({ space: EventsPageTheme.LABEL_GAP }) {
        Text(entry.title)
          .fontSize(this.isWide ? EventsPageTheme.WIDE_EVENT_TITLE : EventsPageTheme.CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(2)
          .lineBreakStrategy(LineBreakStrategy.BALANCED)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minHeight: EventsPageTheme.CARD_TITLE_MIN_HEIGHT })
          .width('100%')
        if (!this.isWide && this.channel === 'inter') {
          this.schoolCaption(entry.event.hostSchool)
        }
        if (this.isWide) {
          this.schoolCaption(entry.event.hostSchool, ' · ' + entry.dates)
        } else {
          Text(entry.dates)
            .fontSize(EventsPageTheme.META_SIZE)
            .fontColor(ColorConstants.TEXT_SUB)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
          Text(EventDisplayUtil.getStatusLabel(entry.event.status))
            .fontSize(EventsPageTheme.META_SIZE)
            .fontWeight(FontWeight.Medium)
            .fontColor(EventDisplayUtil.getStatusColor(entry.event.status))
            .margin({ right: EventsPageTheme.LABEL_GAP })
          Text(this.engagementLabel(entry.event.id))
            .fontSize(EventsPageTheme.LABEL_SIZE)
            .fontColor(ColorConstants.TEXT_WEAK)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '100%' })
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(SpacingConstants.SPACE_CARD)
      .constraintSize({ minHeight: this.isWide ? EventsPageTheme.WIDE_EVENT_INFO_MIN_HEIGHT : undefined })
    }
    .width('100%')
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(this.isWide ? SpacingConstants.RADIUS_CARD : SpacingConstants.RADIUS_BUTTON)
    .clip(true)
    .onClick(() => { this.openEventDetail(entry.event.id); })
    .accessibilityGroup(true)
    .accessibilityText(entry.title + '，' + entry.event.hostSchool + '，' + entry.dates + '，' +
      EventDisplayUtil.getStatusLabel(entry.event.status) + (entry.demo ? '，演示赛事' : ''))
  }

  @Builder
  wideEventList() {
    List({ scroller: this.listScroller, space: EventsPageTheme.WIDE_LIST_GAP }) {
      ListItem() { this.sportCategories() }
        .width('100%')
        .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH })
        .padding({ left: EventsPageTheme.WIDE_PAGE_MARGIN, right: EventsPageTheme.WIDE_PAGE_MARGIN })
      if (!this.isLoading && !this.loadError && this.featuredEntries.length > 0) {
        ListItem() { this.featuredCarousel() }
      }
      ListItem() { this.channelBar() }
        .width('100%')
        .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH })
        .padding({ left: EventsPageTheme.WIDE_PAGE_MARGIN, right: EventsPageTheme.WIDE_PAGE_MARGIN })
      if (this.isLoading) {
        ListItem() { LoadingView({ text: '加载赛事…' }).height(SpacingConstants.HEIGHT_DATE_PICKER) }
          .width('100%')
          .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH })
          .padding({ left: EventsPageTheme.WIDE_PAGE_MARGIN, right: EventsPageTheme.WIDE_PAGE_MARGIN })
      } else if (this.loadError) {
        ListItem() {
          EmptyState({ message: '加载失败', description: '赛事数据读取异常，请重试', actionText: '重试',
            onAction: (): void => { this.loadEvents(); } })
        }
        .width('100%')
        .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH })
        .padding({ left: EventsPageTheme.WIDE_PAGE_MARGIN, right: EventsPageTheme.WIDE_PAGE_MARGIN })
      } else if (this.resultCount === 0) {
        ListItem() {
          EmptyState({ message: '暂时没有符合条件的赛事',
            description: this.searchText !== '' || this.selectedSport !== '' || this.selectedStatus !== '' ?
              '试试其他关键词，或清除筛选条件' : this.channel === 'campus' ? '可以切换学校，或看看校际赛事' : '校际赛事发布后会展示在这里',
            actionText: this.searchText !== '' || this.selectedSport !== '' || this.selectedStatus !== '' ? '清除筛选' : '',
            onAction: (): void => { this.clearFilters(); } })
        }
        .width('100%')
        .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH })
        .padding({ left: EventsPageTheme.WIDE_PAGE_MARGIN, right: EventsPageTheme.WIDE_PAGE_MARGIN })
      } else {
        ListItem() {
          GridRow({ columns: 2, gutter: { x: EventsPageTheme.GRID_GAP, y: EventsPageTheme.GRID_GAP } }) {
            ForEach(this.visibleEntries, (entry: EventDiscoveryEntry) => {
              GridCol({ span: 1 }) { this.eventCard(entry) }
            }, (entry: EventDiscoveryEntry): string =>
              entry.event.id + '_' + this.loadVersion + '_' + this.channel + '_' + this.engagementRevision)
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH })
        .padding({ left: EventsPageTheme.WIDE_PAGE_MARGIN, right: EventsPageTheme.WIDE_PAGE_MARGIN })
        ListItem() {
          Text(this.engagementFootnote())
            .fontSize(EventsPageTheme.LABEL_SIZE)
            .fontColor(ColorConstants.TEXT_WEAK)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
        }
        .width('100%')
        .constraintSize({ maxWidth: EventsPageTheme.WIDE_CONTENT_MAX_WIDTH })
        .padding({ left: EventsPageTheme.WIDE_PAGE_MARGIN, right: EventsPageTheme.WIDE_PAGE_MARGIN })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .alignListItem(ListItemAlign.Center)
    .scrollBar(BarState.Off)
    .contentEndOffset(this.bottomContentInset + SpacingConstants.SPACE_CARD)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  wideDiscovery() {
    Column() {
      this.wideEventList()
    }
    .width('100%')
    .height('100%')
    .padding({ top: SpacingConstants.SPACE_ITEM })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  discoveryList() {
    List({ scroller: this.listScroller }) {
      ListItem() { this.sportCategories() }
        .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
      ListItem() { this.channelBar() }
        .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
      if (this.isLoading) {
        ListItem() { LoadingView({ text: '加载赛事…' }).height(SpacingConstants.HEIGHT_DATE_PICKER) }
          .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
      } else if (this.loadError) {
        ListItem() {
          EmptyState({ message: '加载失败', description: '赛事数据读取异常，请重试', actionText: '重试',
            onAction: (): void => { this.loadEvents(); } })
        }
        .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
      } else if (this.resultCount === 0) {
        ListItem() {
          EmptyState({ message: '暂时没有符合条件的赛事',
            description: this.searchText !== '' || this.selectedSport !== '' || this.selectedStatus !== '' ?
              '试试其他关键词，或清除筛选条件' : this.channel === 'campus' ? '可以切换学校，或看看校际赛事' : '校际赛事发布后会展示在这里',
            actionText: this.searchText !== '' || this.selectedSport !== '' || this.selectedStatus !== '' ? '清除筛选' : '',
            onAction: (): void => { this.clearFilters(); } })
        }
        .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
      } else {
        if (this.featuredEntries.length > 0) {
          ListItem() { this.featuredCarousel() }
        }
        if (this.visibleEntries.length > 0) {
          ListItem() {
            Row() {
              Text('全部赛事')
                .fontSize(EventsPageTheme.META_SIZE)
                .fontColor(ColorConstants.TEXT_SUB)
              Blank()
              Text(this.visibleEntries.length + ' 场')
                .fontSize(EventsPageTheme.META_SIZE)
                .fontColor(ColorConstants.TEXT_WEAK)
            }
            .width('100%')
            .padding({ top: EventsPageTheme.LABEL_GAP, bottom: SpacingConstants.SPACE_CARD })
          }
          .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
          ListItem() {
            GridRow({ columns: 2, gutter: { x: EventsPageTheme.GRID_GAP, y: EventsPageTheme.GRID_GAP } }) {
              ForEach(this.visibleEntries, (entry: EventDiscoveryEntry) => {
                GridCol({ span: 1 }) { this.eventCard(entry) }
              }, (entry: EventDiscoveryEntry): string =>
                entry.event.id + '_' + this.loadVersion + '_' + this.channel + '_' + this.engagementRevision)
            }
          }
          .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
          ListItem() {
            Text(this.engagementFootnote())
              .fontSize(EventsPageTheme.LABEL_SIZE)
              .fontColor(ColorConstants.TEXT_WEAK)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding({ top: SpacingConstants.SPACE_CARD, bottom: SpacingConstants.SPACE_ITEM })
          }
          .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .contentEndOffset(this.bottomContentInset + SpacingConstants.SPACE_CARD)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  schoolSheetContent() {
    Text(this.homeSchool === '' ? '选择想浏览的学校' : '你的所属学校：' + this.homeSchool)
      .fontSize(FontConstants.FONT_AUX)
      .fontColor(ColorConstants.TEXT_SUB)
      .width('100%')
    Text('切换仅改变浏览内容，报名资格按个人资料判断')
      .fontSize(EventsPageTheme.META_SIZE)
      .fontColor(ColorConstants.TEXT_WEAK)
      .width('100%')
    Search({ value: this.schoolSearchText, placeholder: '搜索学校' })
      .height(EventsPageTheme.SEARCH_HEIGHT)
      .textFont({ size: FontConstants.FONT_BODY })
      .fontColor(ColorConstants.TEXT_MAIN)
      .backgroundColor(ColorConstants.BG_SECONDARY)
      .margin({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
      .onChange((value: string): void => { this.schoolSearchText = value; })
    if (this.schoolError !== '') {
      Text(this.schoolError).fontColor(ColorConstants.DANGER).fontSize(FontConstants.FONT_AUX)
    }
    if (this.filteredSchools().length === 0) {
      EmptyState({ message: '未找到学校', description: '试试学校全称或部分名称' }).layoutWeight(1)
    } else {
      List() {
        ForEach(this.filteredSchools(), (school: string) => {
          ListItem() {
            Button({ type: ButtonType.Normal }) {
              Row({ space: SpacingConstants.SPACE_ITEM }) {
                SchoolBadge({ school: school, badgeSize: EventsPageTheme.SCHOOL_PICKER_BADGE })
                  .flexShrink(0)
                  .accessibilityLevel('no')
                Column({ space: EventsPageTheme.WIDE_CATEGORY_GAP }) {
                  Text(school)
                    .fontSize(FontConstants.FONT_BODY)
                    .fontColor(ColorConstants.TEXT_MAIN)
                    .width('100%')
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (SchoolCatalog.city(school) !== '') {
                    Text(SchoolCatalog.city(school))
                      .fontSize(EventsPageTheme.META_SIZE)
                      .fontColor(ColorConstants.TEXT_SUB)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                if (school === this.selectedSchool) {
                  Text('当前')
                    .fontSize(EventsPageTheme.META_SIZE)
                    .fontColor(ColorConstants.PRIMARY)
                } else if (school === this.homeSchool) {
                  Text('我的学校')
                    .fontSize(EventsPageTheme.META_SIZE)
                    .fontColor(ColorConstants.TEXT_SUB)
                }
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({ minHeight: EventsPageTheme.SHEET_ROW_HEIGHT })
            .padding(SpacingConstants.SPACE_CARD)
            .borderRadius(SpacingConstants.RADIUS_CONTROL)
            .backgroundColor(school === this.selectedSchool ? ColorConstants.BG_SECONDARY : Color.Transparent)
            .attributeModifier(this.softPress)
            .enabled(!this.isSavingSchool)
            .onClick(() => { this.selectSchool(school); })
          }
        }, (school: string): string => school)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
  }

  @Builder
  filterSheetContent() {
    List() {
      ForEach(this.sheetKind === 'sport' ? this.sportOptions : this.statusOptions, (option: DiscoveryOption) => {
        ListItem() {
          Button({ type: ButtonType.Normal }) {
            Row({ space: SpacingConstants.SPACE_CARD }) {
              if (this.sheetKind === 'sport') {
                Image(SportVisualTheme.icon(option.value))
                  .width(EventsPageTheme.CATEGORY_ICON)
                  .height(EventsPageTheme.CATEGORY_ICON)
                  .objectFit(ImageFit.Contain)
                  .supportSvg2(true)
                  .colorFilter(SportVisualTheme.tint(ColorConstants.TEXT_MAIN))
              }
              Text(option.label)
                .fontSize(FontConstants.FONT_BODY)
                .fontColor(ColorConstants.TEXT_MAIN)
                .layoutWeight(1)
              if (option.value === (this.sheetKind === 'sport' ? this.selectedSport : this.selectedStatus)) {
                Text('已选').fontSize(EventsPageTheme.META_SIZE).fontColor(ColorConstants.PRIMARY)
              }
            }
            .width('100%')
          }
          .width('100%')
          .height(EventsPageTheme.SHEET_ROW_HEIGHT)
          .padding(SpacingConstants.SPACE_CARD)
          .borderRadius(SpacingConstants.RADIUS_CONTROL)
          .backgroundColor(Color.Transparent)
          .attributeModifier(this.softPress)
          .onClick(() => {
            if (this.sheetKind === 'sport') {
              this.selectSport(option.value);
            } else {
              this.selectedStatus = option.value;
              this.showDiscoverySheet = false;
              this.updateVisibleEntries();
              this.listScroller.scrollTo({ xOffset: 0, yOffset: 0 });
            }
          })
        }
      }, (option: DiscoveryOption): string => this.sheetKind + '_' + option.value)
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
  }

  @Builder
  discoverySheet() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text(this.sheetKind === 'school' ? '选择学校' : this.sheetKind === 'sport' ? '运动分类' : '赛事状态')
        .fontSize(FontConstants.FONT_TITLE_LARGE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')
        .padding({ top: SpacingConstants.SPACE_CARD, bottom: SpacingConstants.SPACE_CARD,
          right: AppSurface.TOUCH_SIZE })
      if (this.sheetKind === 'school') {
        this.schoolSheetContent()
      } else {
        this.filterSheetContent()
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE,
      bottom: SpacingConstants.SPACE_GROUP })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Navigation() {
    Column() {
      if (this.isWide) {
        this.wideDiscovery()
      } else {
        Column() {
          Row() { this.searchBar() }
            .width('100%')
            .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
          this.discoveryList()
        }
        .width('100%')
        .height('100%')
        .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
        .padding({ top: SpacingConstants.SPACE_ITEM })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .backgroundColor(ColorConstants.BG_PAGE)
    }
    .width('100%')
    .height('100%')
    .mode(NavigationMode.Stack)
    .hideBackButton(true)
    .hideToolBar(true)
    .titleMode(NavigationTitleMode.Mini)
    .title({ builder: this.schoolHeader(), height: AppSurface.HEADER_HEIGHT }, this.pageTitleOptions)
    .onAreaChange((_oldArea: Area, area: Area): void => {
      // Returning from a detail page can resume after the fold event; measured page width stays authoritative.
      const width: number = Number(area.width);
      if (width > 0) {
        this.isWide = width >= EventsPageTheme.WIDE_MIN;
      }
    })
    .backgroundColor(ColorConstants.BG_PAGE)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .bindSheet($$this.showDiscoverySheet, this.discoverySheet(), this.nativeSheetOptions)
  }
}

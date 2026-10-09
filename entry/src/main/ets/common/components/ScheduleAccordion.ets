import { ColorConstants } from '../theme/ColorConstants';
import { MotionConstants } from '../theme/MotionConstants';
import { SpacingConstants } from '../theme/SpacingConstants';

export class SectionSize {
  key: number;
  header: number;
  body: number;

  constructor(key: number, header: number = 0, body: number = 0) {
    this.key = key;
    this.header = header;
    this.body = body;
  }
}

/** 赛程卡片与轮次共用一次原生布局动画；只测量自然内容，不追踪动画视口。 */
@Component
export struct ScheduleAccordion {
  @Prop expanded: boolean = true;
  @Prop sections: number[] = [];
  @Prop expandedSections: number[] = [];
  @BuilderParam header: () => void = this.emptyHeader;
  @BuilderParam sectionHeader: (section: number) => void = this.emptySection;
  @BuilderParam sectionBody: (section: number) => void = this.emptySection;
  onContentMeasured: (sizes: SectionSize[]) => void = (_sizes: SectionSize[]): void => {};
  @State private headerHeight: number = 0;
  @State private sectionSizes: SectionSize[] = [];
  private measuredHeader: number = 0;
  private measuredSections: Map<number, SectionSize> = new Map();
  private measurementTask: number = -1;
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
  }

  aboutToDisappear(): void {
    this.mounted = false;
    if (this.measurementTask >= 0) {
      clearTimeout(this.measurementTask);
      this.measurementTask = -1;
    }
  }

  private measureHeader(size: SizeOptions): void {
    const height: number = Number(size.height);
    if (!Number.isFinite(height) || height < 0 ||
      Math.abs(height - this.measuredHeader) < MotionConstants.MEASURE_TOLERANCE) {
      return;
    }
    this.measuredHeader = height;
    this.scheduleMeasurement();
  }

  private measureSection(key: number, size: SizeOptions, header: boolean): void {
    const height: number = Number(size.height);
    if (!Number.isFinite(height) || height < 0) {
      return;
    }
    const previous: SectionSize | undefined = this.measuredSections.get(key);
    const current: SectionSize = previous === undefined ? new SectionSize(key) : previous;
    if (previous !== undefined &&
      Math.abs(height - (header ? current.header : current.body)) < MotionConstants.MEASURE_TOLERANCE) {
      return;
    }
    this.measuredSections.set(key, new SectionSize(key,
      header ? height : current.header, header ? current.body : height));
    this.scheduleMeasurement();
  }

  private scheduleMeasurement(): void {
    if (!this.mounted || this.measurementTask >= 0) {
      return;
    }
    // 同步布局回调仅缓存真实尺寸；初次测量、文字或宽度变化时合并提交一次。
    this.measurementTask = setTimeout((): void => {
      this.measurementTask = -1;
      if (!this.mounted) {
        return;
      }
      this.headerHeight = this.measuredHeader;
      this.sectionSizes = this.sections.map((key: number): SectionSize => {
        const size: SectionSize | undefined = this.measuredSections.get(key);
        return size === undefined ? new SectionSize(key) : new SectionSize(key, size.header, size.body);
      });
      this.onContentMeasured(this.sectionSizes);
    }, 0);
  }

  private bodyHeight(key: number): number {
    if (!this.expandedSections.includes(key)) {
      return 0;
    }
    const size: SectionSize | undefined = this.sectionSizes.find((item: SectionSize): boolean => item.key === key);
    return size === undefined ? 0 : size.body;
  }

  private cardHeight(): number {
    if (!this.expanded || this.sections.length === 0) {
      return this.headerHeight;
    }
    let height: number = this.headerHeight + SpacingConstants.SPACE_CARD_PADDING +
      Math.max(0, this.sections.length - 1) * SpacingConstants.SPACE_CARD;
    this.sections.forEach((key: number): void => {
      const size: SectionSize | undefined = this.sectionSizes.find((item: SectionSize): boolean => item.key === key);
      height += (size === undefined ? 0 : size.header) + this.bodyHeight(key);
    });
    return height;
  }

  @Builder
  emptyHeader() {}

  @Builder
  emptySection(_section: number) {}

  @Builder
  section(key: number) {
    Column() {
      Column() {
        this.sectionHeader(key)
      }
      .width('100%')
      .onSizeChange((_oldSize: SizeOptions, size: SizeOptions): void => {
        this.measureSection(key, size, true);
      })

      Scroll() {
        Column() {
          this.sectionBody(key)
        }
        .width('100%')
        .onSizeChange((_oldSize: SizeOptions, size: SizeOptions): void => {
          this.measureSection(key, size, false);
        })
      }
      .width('100%')
      .height(this.bodyHeight(key))
      .align(Alignment.TopStart)
      .renderFit(RenderFit.TOP_LEFT)
      .scrollable(ScrollDirection.Vertical)
      .enableScrollInteraction(false)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
      .clip(true)
      .hitTestBehavior(this.expandedSections.includes(key) ? HitTestMode.Default : HitTestMode.None)
      .accessibilityLevel(this.expandedSections.includes(key) ? 'auto' : 'no-hide-descendants')
    }
    .width('100%')
  }

  build() {
    Scroll() {
      Column() {
        Column() {
          this.header()
        }
        .width('100%')
        .padding(SpacingConstants.SPACE_CARD_PADDING)
        .onSizeChange((_oldSize: SizeOptions, size: SizeOptions): void => { this.measureHeader(size); })

        Column({ space: SpacingConstants.SPACE_CARD }) {
          ForEach(this.sections, (key: number) => {
            this.section(key)
          }, (key: number) => key.toString())
        }
        .width('100%')
        .padding({ left: SpacingConstants.SPACE_CARD_PADDING, right: SpacingConstants.SPACE_CARD_PADDING,
          bottom: SpacingConstants.SPACE_CARD_PADDING })
        .hitTestBehavior(this.expanded ? HitTestMode.Default : HitTestMode.None)
        .accessibilityLevel(this.expanded ? 'auto' : 'no-hide-descendants')
      }
      .width('100%')
    }
    .width('100%')
    .height(this.cardHeight())
    .align(Alignment.TopStart)
    .renderFit(RenderFit.TOP_LEFT)
    .scrollable(ScrollDirection.Vertical)
    .enableScrollInteraction(false)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .clip(true)
  }
}

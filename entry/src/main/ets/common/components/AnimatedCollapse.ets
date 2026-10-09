import { curves } from '@kit.ArkUI';
import { MotionConstants } from '../theme/MotionConstants';

/** 常驻内容按自然高度展开；纵向 Scroll 解除子内容的高度约束，仅作为裁切视口。 */
@Component
export struct AnimatedCollapse {
  @Prop @Watch('onExpandedChange') expanded: boolean = true;
  @Prop animateResize: boolean = true;
  @BuilderParam content: () => void = this.emptyContent;
  @State private viewportHeight: number = 0;
  private naturalHeight: number = 0;
  private hasMeasured: boolean = false;
  private hasCommittedMeasurement: boolean = false;
  private expansionChanged: boolean = false;
  private heightTask: number = -1;
  private isMounted: boolean = false;

  aboutToAppear(): void {
    this.isMounted = true;
  }

  aboutToDisappear(): void {
    this.isMounted = false;
    if (this.heightTask >= 0) {
      clearTimeout(this.heightTask);
      this.heightTask = -1;
    }
  }

  private onExpandedChange(): void {
    this.expansionChanged = true;
    this.scheduleHeightUpdate();
  }

  private onContentSizeChange(size: SizeOptions): void {
    const height: number = Number(size.height);
    if (!Number.isFinite(height) || height < 0) {
      return;
    }
    if (this.hasMeasured && Math.abs(height - this.naturalHeight) < MotionConstants.MEASURE_TOLERANCE) {
      return;
    }
    this.naturalHeight = height;
    this.hasMeasured = true;
    this.scheduleHeightUpdate();
  }

  private scheduleHeightUpdate(): void {
    if (!this.isMounted || this.heightTask >= 0) {
      return;
    }
    // onSizeChange 属于同步布局；离开该事务后统一使用最新测量值与展开意图。
    this.heightTask = setTimeout((): void => {
      this.heightTask = -1;
      if (!this.isMounted || !this.hasMeasured) {
        return;
      }
      const nextHeight: number = this.expanded ? this.naturalHeight : 0;
      const shouldAnimate: boolean = this.hasCommittedMeasurement &&
        (this.expansionChanged || (this.expanded && this.animateResize));
      this.expansionChanged = false;
      this.hasCommittedMeasurement = true;
      if (Math.abs(nextHeight - this.viewportHeight) < MotionConstants.MEASURE_TOLERANCE) {
        return;
      }
      if (shouldAnimate) {
        this.getUIContext().animateTo({
          curve: curves.springMotion(MotionConstants.EXPAND_RESPONSE, MotionConstants.EXPAND_DAMPING)
        }, (): void => {
          this.viewportHeight = nextHeight;
        });
      } else {
        this.viewportHeight = nextHeight;
      }
    }, 0);
  }

  @Builder
  emptyContent() {}

  build() {
    Scroll() {
      Column() {
        this.content()
      }
      .width('100%')
      .onSizeChange((_oldValue: SizeOptions, newValue: SizeOptions): void => {
        this.onContentSizeChange(newValue);
      })
    }
    .width('100%')
    .height(this.viewportHeight)
    .renderFit(RenderFit.TOP_LEFT)
    .align(Alignment.TopStart)
    .scrollable(ScrollDirection.Vertical)
    .enableScrollInteraction(false)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .clip(true)
    .hitTestBehavior(this.expanded ? HitTestMode.Default : HitTestMode.None)
    .accessibilityLevel(this.expanded ? 'auto' : 'no-hide-descendants')
  }
}

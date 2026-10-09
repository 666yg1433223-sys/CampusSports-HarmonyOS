import { WidgetCardTheme } from '../../common/theme/WidgetCardTheme';

interface WidgetMetricParams {
  value: string;
  label: string;
  tabIndex: number;
  emphasized: boolean;
}

let storage = new LocalStorage();

/** 公共赛事速览（2*2）；颜色随桌面深浅色自动切换。 */
@Entry(storage)
@Component
struct WidgetCard {
  @LocalStorageProp('isEventCard') isEventCard: boolean = false;
  @LocalStorageProp('eventId') eventId: number = 0;
  @LocalStorageProp('eventName') eventName: string = '赛事卡片';
  @LocalStorageProp('eventSchool') eventSchool: string = '';
  @LocalStorageProp('eventStatus') eventStatus: string = '';
  @LocalStorageProp('eventDate') eventDate: string = '';
  @LocalStorageProp('eventHint') eventHint: string = '';
  @LocalStorageProp('ongoingCount') ongoingCount: string = '--';
  @LocalStorageProp('registeringCount') registeringCount: string = '--';
  @LocalStorageProp('scheduleCount') scheduleCount: string = '--';
  @LocalStorageProp('finishedCount') finishedCount: string = '--';
  @LocalStorageProp('updatedAt') updatedAt: string = '待刷新';

  private openTab(tabIndex: number): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: { targetPage: 'pages/Index', tabIndex: tabIndex }
    });
  }

  private openEvent(): void {
    if (this.eventId <= 0) {
      this.openTab(0);
      return;
    }
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: { targetPage: 'pages/EventDetailPage', eventId: this.eventId }
    });
  }

  @Builder
  eventCard() {
    Column({ space: WidgetCardTheme.GAP }) {
      Row({ space: WidgetCardTheme.GAP }) {
        SymbolGlyph($r('sys.symbol.star_trophy'))
          .fontSize(WidgetCardTheme.TITLE_ICON_SIZE)
          .fontColor([WidgetCardTheme.EMPHASIS])
        Text(this.eventSchool === '' ? '校园体育' : this.eventSchool)
          .fontSize(WidgetCardTheme.TITLE_SIZE)
          .fontColor(WidgetCardTheme.SECONDARY)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .height(WidgetCardTheme.TITLE_HEIGHT)
      Text(this.eventName)
        .fontSize(WidgetCardTheme.EVENT_TITLE_SIZE)
        .maxFontSize(WidgetCardTheme.EVENT_TITLE_SIZE)
        .minFontSize(WidgetCardTheme.EVENT_TITLE_MIN_SIZE)
        .fontWeight(FontWeight.Medium)
        .fontColor(WidgetCardTheme.PRIMARY)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .layoutWeight(1)
      if (this.eventStatus !== '') {
        Text(this.eventStatus)
          .fontSize(WidgetCardTheme.EVENT_STATUS_SIZE)
          .fontWeight(FontWeight.Medium)
          .fontColor(WidgetCardTheme.EMPHASIS)
          .width('100%')
          .maxLines(1)
      }
      if (this.eventDate !== '') {
        Text(this.eventDate)
          .fontSize(WidgetCardTheme.EVENT_DATE_SIZE)
          .fontColor(WidgetCardTheme.SECONDARY)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      Text(this.eventHint)
        .fontSize(WidgetCardTheme.TIME_SIZE)
        .fontColor(WidgetCardTheme.SECONDARY)
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height('100%')
    .padding(WidgetCardTheme.PADDING)
    .alignItems(HorizontalAlign.Start)
    .accessibilityGroup(true)
    .accessibilityText(`${this.eventSchool}，${this.eventName}，${this.eventStatus}，${this.eventDate}，${this.eventHint}`)
    .onClick(() => { this.openEvent(); })
  }

  @Builder
  metric(params: WidgetMetricParams) {
    Column({ space: WidgetCardTheme.METRIC_GAP }) {
      Text(params.value)
        .fontSize(params.emphasized ? WidgetCardTheme.EMPHASIS_SIZE : WidgetCardTheme.VALUE_SIZE)
        .maxFontSize(params.emphasized ? WidgetCardTheme.EMPHASIS_SIZE : WidgetCardTheme.VALUE_SIZE)
        .minFontSize(WidgetCardTheme.MIN_VALUE_SIZE)
        .fontWeight(FontWeight.Medium)
        .fontColor(params.emphasized ? WidgetCardTheme.EMPHASIS : WidgetCardTheme.PRIMARY)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(params.label)
        .fontSize(WidgetCardTheme.LABEL_SIZE)
        .fontColor(WidgetCardTheme.SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .accessibilityGroup(true)
    .accessibilityText(`${params.label} ${params.value}`)
    .onClick(() => {
      this.openTab(params.tabIndex);
    })
  }

  @Builder
  overviewCard() {
    Column({ space: WidgetCardTheme.GAP }) {
      Row({ space: WidgetCardTheme.GAP }) {
        SymbolGlyph($r('sys.symbol.star_trophy'))
          .fontSize(WidgetCardTheme.TITLE_ICON_SIZE)
          .fontColor([WidgetCardTheme.EMPHASIS])
        Text('校园体育')
          .fontSize(WidgetCardTheme.TITLE_SIZE)
          .fontWeight(FontWeight.Medium)
          .fontColor(WidgetCardTheme.PRIMARY)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .height(WidgetCardTheme.TITLE_HEIGHT)
      .onClick(() => {
        this.openTab(0);
      })

      Row({ space: WidgetCardTheme.GAP }) {
        this.metric({ value: this.registeringCount, label: '报名中', tabIndex: 0, emphasized: true })
        this.metric({ value: this.ongoingCount, label: '进行中', tabIndex: 0, emphasized: false })
      }
      .width('100%')
      .layoutWeight(1)

      Row({ space: WidgetCardTheme.GAP }) {
        this.metric({ value: this.scheduleCount, label: '已排赛程', tabIndex: 1, emphasized: false })
        this.metric({ value: this.finishedCount, label: '已结束', tabIndex: 0, emphasized: false })
      }
      .width('100%')
      .layoutWeight(1)

      Text(this.updatedAt === '待刷新' ? this.updatedAt : `更新于 ${this.updatedAt}`)
        .fontSize(WidgetCardTheme.TIME_SIZE)
        .fontColor(WidgetCardTheme.SECONDARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .alignSelf(ItemAlign.Start)
    }
    .width('100%')
    .height('100%')
    .padding(WidgetCardTheme.PADDING)
  }

  build() {
    Column() {
      if (this.isEventCard) {
        this.eventCard()
      } else {
        this.overviewCard()
      }
    }
    .width('100%')
    .height('100%')
  }
}

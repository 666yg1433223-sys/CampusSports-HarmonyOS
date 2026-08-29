let storage = new LocalStorage();

/**
 * 桌面服务卡片（2*2）：赛事概览速览。
 */
@Entry(storage)
@Component
struct WidgetCard {
  @LocalStorageProp('ongoingCount') ongoingCount: string = '0';
  @LocalStorageProp('registeringCount') registeringCount: string = '0';
  @LocalStorageProp('scheduleCount') scheduleCount: string = '0';
  @LocalStorageProp('pendingCount') pendingCount: string = '0';
  @LocalStorageProp('updatedAt') updatedAt: string = '--:--';

  build() {
    Column({ space: 6 }) {
      Row() {
        Text('校园体育速览')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#1A1A1A')
        Blank()
        Text(this.updatedAt)
          .fontSize(10)
          .fontColor('#999999')
      }
      .width('100%')

      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(this.ongoingCount)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor('#2E6BE6')
          Text('进行中')
            .fontSize(10)
            .fontColor('#666666')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        Column({ space: 2 }) {
          Text(this.registeringCount)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor('#2E6BE6')
          Text('报名中')
            .fontSize(10)
            .fontColor('#666666')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(this.scheduleCount)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor('#2E6BE6')
          Text('已排赛程')
            .fontSize(10)
            .fontColor('#666666')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        Column({ space: 2 }) {
          Text(this.pendingCount)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor('#2E6BE6')
          Text('待审核')
            .fontSize(10)
            .fontColor('#666666')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor('#FFFFFF')
    .borderRadius(16)
  }
}

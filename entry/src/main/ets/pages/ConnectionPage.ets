import { common } from '@kit.AbilityKit';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { SettingsSurfaceTheme } from '../common/theme/SettingsSurfaceTheme';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { ColorConstants } from '../common/theme/ColorConstants';
import { RemoteGateway } from '../data/RemoteGateway';
import { LiveViewService } from '../service/LiveViewService';

@Entry
@Component
struct ConnectionPage {
  @State online: boolean = false;
  @State address: string = 'http://127.0.0.1:8787';
  @State busy: boolean = false;
  @State message: string = '';

  aboutToAppear(): void { this.load(); }

  private async load(): Promise<void> {
    const context: common.Context = this.getUIContext().getHostContext() as common.Context;
    await RemoteGateway.initialize(context);
    this.online = RemoteGateway.isEnabled();
    this.address = RemoteGateway.getBaseUrl();
  }

  private async testConnection(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.message = '正在连接服务器…';
    try {
      this.message = await RemoteGateway.checkConnection(this.address);
    } catch (err) {
      this.message = err instanceof Error ? err.message : '连接失败，请检查服务器是否启动';
    } finally { this.busy = false; }
  }

  private async save(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.message = '';
    try {
      const context: common.Context = this.getUIContext().getHostContext() as common.Context;
      if (this.online) { await RemoteGateway.checkConnection(this.address); }
      // End the previous account's live activity before switching data sources.
      await LiveViewService.stop(context);
      await RemoteGateway.configure(context, this.address, this.online);
      AppStorage.setOrCreate<number>('eventFollowVersion',
        (AppStorage.get<number>('eventFollowVersion') ?? 0) + 1);
      AppStorage.setOrCreate<number>('eventEngagementVersion',
        (AppStorage.get<number>('eventEngagementVersion') ?? 0) + 1);
      await this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
      this.getUIContext().getRouter().clear();
    } catch (err) {
      this.message = err instanceof Error ? err.message : '连接设置未保存，请重试';
    } finally { this.busy = false; }
  }

  @Builder
  modeOption(title: string, detail: string, value: boolean) {
    Button() {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        Radio({ value: value ? 'online' : 'local', group: 'connection-mode' })
          .checked(this.online === value)
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          Text(title)
            .fontSize(SettingsSurfaceTheme.BODY_SIZE)
            .fontWeight(FontWeight.Medium)
            .fontColor(SettingsSurfaceTheme.TEXT)
          Text(detail)
            .fontSize(SettingsSurfaceTheme.AUX_SIZE)
            .fontColor(SettingsSurfaceTheme.SECONDARY)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
    }
    .type(ButtonType.Normal)
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(SettingsSurfaceTheme.CARD)
    .borderRadius(SettingsSurfaceTheme.CARD_RADIUS)
    .enabled(!this.busy)
    .accessibilityText(`${title}，${detail}，${this.online === value ? '已选择' : '未选择'}`)
    .onClick(() => { this.online = value; this.message = ''; })
  }

  build() {
    Column() {
      AppPageHeader({ title: '数据连接', onBack: (): void => { this.getUIContext().getRouter().back(); } })
      Scroll() {
        Column({ space: SpacingConstants.SPACE_CARD }) {
          this.modeOption('本机演示', '使用此设备原有的数据，断网也能体验。', false)
          this.modeOption('联网共享', '连接服务器，账号、赛事和关注数据统一保存。', true)
          if (this.online) {
            Column({ space: SpacingConstants.SPACE_ITEM }) {
              Text('服务器地址')
                .fontSize(SettingsSurfaceTheme.BODY_SIZE)
                .fontColor(SettingsSurfaceTheme.TEXT)
                .width('100%')
              TextInput({ text: this.address, placeholder: 'http://127.0.0.1:8787' })
                .height(SpacingConstants.HEIGHT_INPUT)
                .fontColor(SettingsSurfaceTheme.TEXT)
                .backgroundColor(SettingsSurfaceTheme.FIELD)
                .borderRadius(SettingsSurfaceTheme.FIELD_RADIUS)
                .enabled(!this.busy)
                .onChange((value: string): void => { this.address = value; this.message = ''; })
              Text('当前本机服务需要电脑开机。连接失败时不会改写本机演示数据。')
                .fontSize(SettingsSurfaceTheme.AUX_SIZE)
                .fontColor(SettingsSurfaceTheme.SECONDARY)
                .width('100%')
              Button('测试连接')
                .buttonStyle(ButtonStyleMode.NORMAL)
                .width('100%')
                .enabled(!this.busy)
                .onClick(() => { this.testConnection(); })
            }
            .padding(SpacingConstants.SPACE_CARD_PADDING)
            .backgroundColor(SettingsSurfaceTheme.CARD)
            .borderRadius(SettingsSurfaceTheme.CARD_RADIUS)
          }
          if (this.message !== '') {
            Text(this.message)
              .fontSize(SettingsSurfaceTheme.AUX_SIZE)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
          }
          Text('切换数据来源后需要重新登录；两边的数据分别保留。')
            .fontSize(SettingsSurfaceTheme.AUX_SIZE)
            .fontColor(SettingsSurfaceTheme.SECONDARY)
            .width('100%')
          Button(this.busy ? '处理中…' : '保存并重新登录')
            .buttonStyle(ButtonStyleMode.EMPHASIZED)
            .width('100%')
            .height(SpacingConstants.HEIGHT_BUTTON)
            .enabled(!this.busy)
            .onClick(() => { this.save(); })
        }
        .width('100%')
        .constraintSize({ maxWidth: SettingsSurfaceTheme.SHEET_MAX_WIDTH })
        .padding(SpacingConstants.SPACE_PAGE)
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(SettingsSurfaceTheme.PAGE)
  }
}

import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { LoadingView } from '../common/components/LoadingView';
import { FontConstants } from '../common/theme/FontConstants';
import { NativeSurface } from '../common/theme/NativeSurface';
import { SettingsSurfaceTheme } from '../common/theme/SettingsSurfaceTheme';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';

/** 随应用分发的素材署名，离线可读；保留作者、来源、许可及处理说明全文。 */
@Entry
@Component
struct AssetCreditsPage {
  @State isLoading: boolean = true;
  @State photoCredits: string = '';
  @State schoolCredits: string = '';
  private readVersion: number = 0;
  private titleOptions: NavigationTitleOptions = NativeSurface.settingsTitleOptions();

  aboutToAppear(): void {
    this.loadCredits();
  }

  aboutToDisappear(): void {
    this.readVersion++;
  }

  private async readCredits(fileName: string): Promise<string> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const data: Uint8Array = await context.resourceManager.getRawFileContent(fileName);
      return new util.TextDecoder('utf-8').decodeToString(data);
    } catch (err) {
      Logger.error('AssetCreditsPage', `Read ${fileName} failed: ${String(err)}`);
      return '来源记录暂时无法读取，请返回后重试。';
    }
  }

  private async loadCredits(): Promise<void> {
    const version: number = ++this.readVersion;
    this.isLoading = true;
    const credits: string[] = await Promise.all([
      this.readCredits('photo-credits.txt'), this.readCredits('school-logo-credits.txt')
    ]);
    if (version !== this.readVersion) {
      return;
    }
    this.photoCredits = credits[0];
    this.schoolCredits = credits[1];
    this.isLoading = false;
  }

  @Builder
  header() {
    AppPageHeader({
      title: '图片来源',
      onBack: (): void => { this.getUIContext().getRouter().back(); }
    })
  }

  @Builder
  creditSection(title: string, content: string) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text(title)
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(SettingsSurfaceTheme.TEXT)
        .width('100%')
      Text(content)
        .fontSize(FontConstants.FONT_AUX)
        .lineHeight(FontConstants.FONT_AUX + SpacingConstants.SPACE_ITEM)
        .fontColor(SettingsSurfaceTheme.SECONDARY)
        .width('100%')
        .wordBreak(WordBreak.BREAK_ALL)
        .copyOption(CopyOptions.LocalDevice)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(SettingsSurfaceTheme.CARD)
    .borderRadius(SettingsSurfaceTheme.CARD_RADIUS)
  }

  build() {
    Navigation() {
      if (this.isLoading) {
        LoadingView({ text: '正在读取来源信息…' })
          .height('100%')
      } else {
        Scroll() {
          Column({ space: SettingsSurfaceTheme.GROUP_GAP }) {
            Text('赛事照片为场景示意，学校名称与校徽用于识别。演示赛事不代表学校实际主办、参与或授权。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(SettingsSurfaceTheme.SECONDARY)
              .width('100%')
            this.creditSection('赛事照片', this.photoCredits)
            this.creditSection('学校标识', this.schoolCredits)
          }
          .width('100%')
          .constraintSize({ maxWidth: 720 })
          .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE,
            top: SpacingConstants.SPACE_CARD, bottom: SpacingConstants.SPACE_GROUP })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .mode(NavigationMode.Stack)
    .hideBackButton(true)
    .hideToolBar(true)
    .titleMode(NavigationTitleMode.Mini)
    .title({ builder: this.header(), height: SettingsSurfaceTheme.HEADER_HEIGHT }, this.titleOptions)
    .backgroundColor(SettingsSurfaceTheme.PAGE)
  }
}

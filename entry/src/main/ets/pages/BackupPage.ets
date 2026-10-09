import { AppSurface } from '../common/theme/AppSurface';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { User } from '../model/User';
import { AuthService } from '../service/AuthService';
import { BackupFileInfo, BackupResult, BackupService } from '../service/BackupService';

const BACKUP_PAGE_TAG: string = 'BackupPage';

/**
 * 数据备份/恢复页（仅管理员）：
 * - 备份：将本地数据库整体导出到应用文档目录，展示文件名与完整路径；
 * - 恢复：二次确认后从备份文件覆盖当前数据，恢复后列表即时刷新。
 */
@Entry
@Component
struct BackupPage {
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State backupList: Array<BackupFileInfo> = [];
  @State isBusy: boolean = false;
  @State resultText: string = '';
  @State hasPermission: boolean = false;
  @State isCheckingPermission: boolean = true;
  @State listVersion: number = 0;
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.checkPermission();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async checkPermission(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.hasPermission = user !== null && user.role === User.ROLE_ADMIN;
      if (this.hasPermission) {
        await this.loadBackups();
      }
    } catch (err) {
      Logger.error(BACKUP_PAGE_TAG, `Check permission failed: ${JSON.stringify(err)}`);
      this.hasPermission = false;
    } finally {
      this.isCheckingPermission = false;
    }
  }

  private async loadBackups(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.backupList = await BackupService.listBackups(context);
      this.listVersion++;
    } catch (err) {
      Logger.error(BACKUP_PAGE_TAG, `Load backups failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '备份列表加载失败' });
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private async handleBackup(): Promise<void> {
    if (this.isBusy) {
      return;
    }
    this.isBusy = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: BackupResult = await BackupService.backup(context);
      this.resultText = result.success ? `已保存：${result.filePath}` : result.message;
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      await this.loadBackups();
    } catch (err) {
      Logger.error(BACKUP_PAGE_TAG, `Backup failed: ${JSON.stringify(err)}`);
      this.resultText = '备份失败，请查看日志';
    } finally {
      this.isBusy = false;
    }
  }

  private confirmRestore(file: BackupFileInfo): void {
    if (this.isBusy) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '恢复数据确认',
      message: `将覆盖现有数据，是否继续？\n恢复文件：${file.fileName}\n恢复后当前数据将被备份文件内容替换，不可撤销。`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认恢复',
        fontColor: ColorConstants.DANGER,
        action: () => {
          this.handleRestore(file.fileName);
        }
      }
    });
  }

  private async handleRestore(fileName: string): Promise<void> {
    if (this.isBusy) {
      return;
    }
    this.isBusy = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: BackupResult = await BackupService.restore(context, fileName);
      this.resultText = result.success ? `已恢复：${fileName}` : result.message;
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      await this.loadBackups();
    } catch (err) {
      Logger.error(BACKUP_PAGE_TAG, `Restore failed: ${JSON.stringify(err)}`);
      this.resultText = '恢复失败，请查看日志';
    } finally {
      this.isBusy = false;
    }
  }

  private formatSize(size: number): string {
    if (size < 1024) {
      return `${size} B`;
    }
    return `${(size / 1024).toFixed(1)} KB`;
  }

  @Builder
  header() {
    AppPageHeader({
      title: '数据备份/恢复',
      onBack: (): void => { this.goBack(); }
    })
  }

  @Builder
  backupCard(file: BackupFileInfo) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Row() {
        Text(file.fileName)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(this.formatSize(file.size))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text(`备份时间：${file.modifyTime}`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button('恢复')
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .height(SpacingConstants.HEIGHT_FILTER)
          .padding({
            left: SpacingConstants.SPACE_CARD,
            right: SpacingConstants.SPACE_CARD
          })
          .backgroundColor(ColorConstants.PRIMARY)
          .borderRadius(SpacingConstants.RADIUS_BUTTON)
          .enabled(!this.isBusy)
          .onClick(() => {
            this.confirmRestore(file);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .shadow({
      radius: SpacingConstants.SHADOW_CARD_RADIUS,
      color: SpacingConstants.SHADOW_CARD_COLOR,
      offsetX: SpacingConstants.SHADOW_CARD_OFFSET_X,
      offsetY: SpacingConstants.SHADOW_CARD_OFFSET_Y
    })
  }

  build() {
    Navigation() {
      Column() {
        if (this.isCheckingPermission) {
          LoadingView({ text: '校验权限中…' })
            .layoutWeight(1)
        } else if (!this.hasPermission) {
          EmptyState({
            message: '无权限访问',
            description: '数据备份/恢复入口仅管理员可用',
            actionText: '返回',
            onAction: (): void => {
              this.goBack();
            }
          })
            .layoutWeight(1)
        } else {
          Scroll() {
            Column({ space: SpacingConstants.SPACE_CARD }) {
              Column({ space: SpacingConstants.SPACE_ITEM }) {
                Text('备份说明')
                  .fontSize(FontConstants.FONT_CARD_TITLE)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ColorConstants.TEXT_MAIN)
                  .width('100%')

                Text('备份会将本地数据库整体导出到应用文档目录（documents/backups），' +
                  '备份前无需清库；恢复会用备份文件覆盖当前数据，执行前必须二次确认。' +
                  '仅支持整库备份/恢复，不支持增量与云备份。')
                  .fontSize(FontConstants.FONT_AUX)
                  .fontColor(ColorConstants.TEXT_SUB)
                  .width('100%')

                Button(this.isBusy ? '处理中…' : '立即备份')
                  .width('100%')
                  .height(SpacingConstants.HEIGHT_BUTTON)
                  .fontSize(FontConstants.FONT_BODY)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ColorConstants.TEXT_ON_PRIMARY)
                  .backgroundColor(this.isBusy ? ColorConstants.TEXT_WEAK : ColorConstants.PRIMARY)
                  .borderRadius(SpacingConstants.RADIUS_CAPSULE)
                  .enabled(!this.isBusy)
                  .margin({ top: SpacingConstants.SPACE_CARD })
                  .onClick(() => {
                    this.handleBackup();
                  })
              }
              .width('100%')
              .padding(SpacingConstants.SPACE_CARD_PADDING)
              .backgroundColor(ColorConstants.BG_CARD)
              .borderRadius(SpacingConstants.RADIUS_CARD)

              if (this.resultText !== '') {
                Text(this.resultText)
                  .fontSize(FontConstants.FONT_AUX)
                  .fontColor(ColorConstants.TEXT_SUB)
                  .width('100%')
                  .padding(SpacingConstants.SPACE_CARD_PADDING)
                  .backgroundColor(ColorConstants.BG_CARD)
                  .borderRadius(SpacingConstants.RADIUS_CARD)
              }

              if (this.backupList.length === 0) {
                EmptyState({
                  message: '暂无备份文件',
                  description: '点击上方“立即备份”导出第一份数据库备份'
                })
                  .width('100%')
                  .padding({ top: SpacingConstants.SPACE_GROUP, bottom: SpacingConstants.SPACE_GROUP })
              } else {
                ForEach(this.backupList, (file: BackupFileInfo) => {
                  this.backupCard(file)
                }, (file: BackupFileInfo) => `${this.listVersion}_${file.fileName}`)
              }
            }
            .width('100%')
            .constraintSize({ maxWidth: this.isWide ? 720 : 10000 })
            .alignSelf(ItemAlign.Center)
            .padding({
              left: SpacingConstants.SPACE_PAGE,
              right: SpacingConstants.SPACE_PAGE,
              top: SpacingConstants.SPACE_CARD,
              bottom: SpacingConstants.SPACE_GROUP
            })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(ColorConstants.BG_PAGE)
    }
    .width('100%')
    .height('100%')
    .mode(NavigationMode.Stack)
    .hideBackButton(true)
    .hideToolBar(true)
    .titleMode(NavigationTitleMode.Mini)
    .title({ builder: this.header(), height: AppSurface.HEADER_HEIGHT }, this.pageTitleOptions)
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}

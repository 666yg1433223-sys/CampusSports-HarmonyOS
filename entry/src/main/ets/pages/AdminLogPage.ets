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
import { OperationLog } from '../model/OperationLog';
import { OperationLogService } from '../service/OperationLogService';

const ADMIN_LOG_TAG: string = 'AdminLogPage';

/**
 * 管理员操作日志页：按时间倒序展示关键操作（审核/删除/比分/账号启停），
 * 不做搜索与分页；无日志时显示空状态。仅管理员可见。
 */
@Entry
@Component
struct AdminLogPage {
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State logList: Array<OperationLog> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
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
        await this.loadLogs();
      }
    } catch (err) {
      Logger.error(ADMIN_LOG_TAG, `Check permission failed: ${JSON.stringify(err)}`);
      this.hasPermission = false;
    } finally {
      this.isCheckingPermission = false;
    }
  }

  private async loadLogs(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.logList = await OperationLogService.getLogs(context);
      this.listVersion++;
    } catch (err) {
      Logger.error(ADMIN_LOG_TAG, `Load logs failed: ${JSON.stringify(err)}`);
      this.loadError = true;
    } finally {
      this.isLoading = false;
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private getActionColor(action: string): ResourceColor {
    if (action === OperationLogService.ACTION_AUDIT_APPROVE ||
        action === OperationLogService.ACTION_USER_ENABLE) {
      return ColorConstants.SUCCESS;
    }
    if (action === OperationLogService.ACTION_AUDIT_REJECT ||
        action === OperationLogService.ACTION_DELETE_EVENT ||
        action === OperationLogService.ACTION_DELETE_ANNOUNCEMENT ||
        action === OperationLogService.ACTION_USER_DISABLE) {
      return ColorConstants.DANGER;
    }
    return ColorConstants.PRIMARY;
  }

  @Builder
  header() {
    AppPageHeader({
      title: '操作日志',
      onBack: (): void => { this.goBack(); }
    })
  }

  @Builder
  logCard(log: OperationLog) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Row() {
        Column({ space: 2 }) {
          Text(log.operatorName === '' ? '未知用户' : log.operatorName)
            .fontSize(FontConstants.FONT_CARD_TITLE)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_MAIN)

          Text(`${OperationLogService.getRoleLabel(log.role)} · ${log.createTime}`)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(OperationLogService.getActionLabel(log.action))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .height(SpacingConstants.HEIGHT_TAG)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_ITEM
          })
          .backgroundColor(this.getActionColor(log.action))
          .borderRadius(SpacingConstants.RADIUS_BUTTON)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('对象')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(log.target === '' ? '未知对象' : log.target)
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (log.detail !== '') {
        Row() {
          Text('内容')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_WEAK)
          Text(log.detail)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: SpacingConstants.SPACE_ITEM })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }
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
            description: '操作日志入口仅管理员可用',
            actionText: '返回',
            onAction: (): void => {
              this.goBack();
            }
          })
            .layoutWeight(1)
        } else if (this.isLoading) {
          LoadingView({ text: '加载中…' })
            .layoutWeight(1)
        } else if (this.loadError) {
          EmptyState({
            message: '加载失败',
            description: '日志数据读取异常，请重试',
            actionText: '重试',
            onAction: (): void => {
              this.loadLogs();
            }
          })
            .layoutWeight(1)
        } else if (this.logList.length === 0) {
          EmptyState({
            message: '暂无操作日志',
            description: '执行报名审核、删除公告、比分录入/修改、账号启用/禁用等操作后会记录在这里'
          })
            .layoutWeight(1)
        } else if (this.isWide) {
          Scroll() {
            GridRow({
              columns: 2,
              gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
            }) {
              ForEach(this.logList, (log: OperationLog) => {
                GridCol({ span: 1 }) {
                  this.logCard(log)
                }
              }, (log: OperationLog) => `${this.listVersion}_${log.id}`)
            }
            .width('100%')
            .padding({
              left: SpacingConstants.SPACE_PAGE,
              right: SpacingConstants.SPACE_PAGE,
              top: SpacingConstants.SPACE_CARD,
              bottom: SpacingConstants.SPACE_CARD
            })
          }
          .layoutWeight(1)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .alignSelf(ItemAlign.Center)
          .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
        } else {
          List({ space: SpacingConstants.SPACE_CARD }) {
            ForEach(this.logList, (log: OperationLog) => {
              ListItem() {
                this.logCard(log)
              }
            }, (log: OperationLog) => `${this.listVersion}_${log.id}`)
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .alignSelf(ItemAlign.Center)
          .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
          .padding({
            left: SpacingConstants.SPACE_PAGE,
            right: SpacingConstants.SPACE_PAGE,
            top: SpacingConstants.SPACE_CARD,
            bottom: SpacingConstants.SPACE_CARD
          })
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

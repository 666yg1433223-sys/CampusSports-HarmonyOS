import { common } from '@kit.AbilityKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { User } from '../model/User';
import { AuthService } from '../service/AuthService';
import { TestDataFactory, TestDataResult } from '../service/TestDataFactory';

const TEST_DATA_TAG: string = 'TestDataPage';

/**
 * 测试数据入口（仅管理员可见，不进学生端）：
 * 提供“重置数据 / 一键造 4·8·12 队全流程 / 一键模拟完赛”三档，走真实业务 service。
 */
@Entry
@Component
struct TestDataPage {
  @State isBusy: boolean = false;
  @State resultText: string = '';
  @State latestEventName: string = '';
  @State demoDataExists: boolean = false;
  @State hasPermission: boolean = false;
  @State isCheckingPermission: boolean = true;

  aboutToAppear(): void {
    this.checkPermission();
  }

  private async loadLatestEvent(): Promise<void> {
    if (!this.hasPermission) {
      return;
    }
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const event = await TestDataFactory.getLatestEvent(context);
      this.latestEventName = event === null ? '无' : event.name;
    } catch (err) {
      Logger.error(TEST_DATA_TAG, `Load latest event failed: ${JSON.stringify(err)}`);
      this.latestEventName = '读取失败';
    }
  }

  private async checkPermission(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.hasPermission = user !== null && user.role === User.ROLE_ADMIN;
      if (this.hasPermission) {
        await this.loadLatestEvent();
        this.demoDataExists = await TestDataFactory.isDemoDataExists(context);
      }
    } catch (err) {
      Logger.error(TEST_DATA_TAG, `Check permission failed: ${JSON.stringify(err)}`);
      this.hasPermission = false;
    } finally {
      this.isCheckingPermission = false;
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private async runOperation(operation: () => Promise<TestDataResult>): Promise<void> {
    if (!this.hasPermission || this.isBusy) {
      return;
    }
    this.isBusy = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: TestDataResult = await operation();
      this.resultText = result.message;
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      await this.loadLatestEvent();
      this.demoDataExists = await TestDataFactory.isDemoDataExists(context);
    } catch (err) {
      Logger.error(TEST_DATA_TAG, `Run operation failed: ${JSON.stringify(err)}`);
      this.resultText = '操作失败，请查看日志';
    } finally {
      this.isBusy = false;
    }
  }

  private confirmReset(): void {
    this.getUIContext().showAlertDialog({
      title: '重置数据',
      message: '将清空全部赛事/报名/赛程/比分/场地，并恢复预置账号、场地与示例赛事，确定继续吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '重置',
        fontColor: ColorConstants.DANGER,
        action: () => {
          this.runOperation(() => TestDataFactory.resetData(
            this.getUIContext().getHostContext() as common.UIAbilityContext));
        }
      }
    });
  }

  private confirmBuild(teamCount: number): void {
    this.getUIContext().showAlertDialog({
      title: `一键造 ${teamCount} 队全流程`,
      message: `将重置现有业务数据，并一键生成 ${teamCount} 队全流程：` +
        '建赛事+团体项目 → 配置时间段 → 多账号建队报名 → 批量审核 → 关闭/开始比赛 → 生成赛程。确定继续吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '开始造数',
        fontColor: ColorConstants.PRIMARY,
        action: () => {
          this.runOperation(() => TestDataFactory.buildFullFlow(
            this.getUIContext().getHostContext() as common.UIAbilityContext, teamCount));
        }
      }
    });
  }

  private confirmComplete(): void {
    this.getUIContext().showAlertDialog({
      title: '一键模拟完赛',
      message: `将对最新赛事“${this.latestEventName}”逐场录入比分（每场 2:1，A 队胜）` +
        '并按真实晋级规则推进，直到赛事“已结束”。确定继续吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '开始模拟',
        fontColor: ColorConstants.PRIMARY,
        action: () => {
          this.runOperation(() => TestDataFactory.simulateComplete(
            this.getUIContext().getHostContext() as common.UIAbilityContext));
        }
      }
    });
  }

  private confirmDemoData(): void {
    this.getUIContext().showAlertDialog({
      title: this.demoDataExists ? '重建演示数据' : '生成答辩演示数据',
      message: this.demoDataExists ?
        '已存在答辩演示数据，重新生成将覆盖现有业务数据并重建完整演示链，确定继续吗？' :
        '将重置现有业务数据，并一键生成完整答辩演示链（赛事→报名→审核→名单→排程→比分→统计→公告），确定继续吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: this.demoDataExists ? '重建' : '生成',
        fontColor: ColorConstants.PRIMARY,
        action: () => {
          this.runOperation(() => TestDataFactory.buildDemoData(
            this.getUIContext().getHostContext() as common.UIAbilityContext));
        }
      }
    });
  }

  @Builder
  header() {
    Row() {
      Text('返回')
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .padding({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_ITEM
        })
        .onClick(() => {
          this.goBack();
        })

      Text('测试数据')
        .fontSize(FontConstants.FONT_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)

      Blank()
    }
    .width('100%')
    .padding({
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_CARD
    })
    .backgroundColor(ColorConstants.BG_CARD)
  }

  @Builder
  mainButton(label: string, backgroundColor: ResourceColor, fontColor: ResourceColor, action: () => void) {
    Button(this.isBusy ? '处理中…' : label)
      .width('100%')
      .height(SpacingConstants.HEIGHT_BUTTON)
      .fontSize(FontConstants.FONT_BODY)
      .fontWeight(FontWeight.Medium)
      .fontColor(fontColor)
      .backgroundColor(this.isBusy ? ColorConstants.TEXT_WEAK : backgroundColor)
      .borderRadius(SpacingConstants.RADIUS_CAPSULE)
      .enabled(!this.isBusy)
      .onClick(() => {
        action();
      })
      .margin({ top: SpacingConstants.SPACE_CARD })
  }

  build() {
    Column() {
      this.header()

      if (this.isCheckingPermission) {
        LoadingView({ text: '校验权限中…' })
          .layoutWeight(1)
      } else if (!this.hasPermission) {
        EmptyState({
          message: '无权限访问',
          description: '测试数据入口仅管理员可用',
          actionText: '返回',
          onAction: (): void => {
            this.goBack();
          }
        })
          .layoutWeight(1)
      } else {
        Scroll() {
        Column({ space: SpacingConstants.SPACE_CARD }) {
          Column() {
            Text('测试说明')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')

            Text('仅用于本地测试与答辩演示，管理员可见，不进学生端。' +
              '造数全部走真实业务 service（报名校验/批量审核/排程/比分推进均未被绕过）。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
              .margin({ top: SpacingConstants.SPACE_ITEM })

            Text(`最新赛事：${this.latestEventName}`)
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_WEAK)
              .width('100%')
              .margin({ top: SpacingConstants.SPACE_ITEM })
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Row() {
              Text('答辩演示数据')
                .fontSize(FontConstants.FONT_CARD_TITLE)
                .fontWeight(FontWeight.Medium)
                .fontColor(ColorConstants.DANGER)
                .layoutWeight(1)

              Text(this.demoDataExists ? '已生成' : '未生成')
                .fontSize(FontConstants.FONT_SMALL)
                .fontColor(this.demoDataExists ? ColorConstants.SUCCESS : ColorConstants.TEXT_WEAK)
            }
            .width('100%')

            Text('以下数据用于现场答辩演示，请勿与正式数据混淆；' +
              '一键生成会预置完整演示链（赛事已发布并开始、报名全部审核通过、赛程已生成、' +
              '第 1 轮比分已录入、公告已发布），可直接按 赛事→报名→审核→名单→排程→比分→统计→公告 顺序演示。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')

            this.mainButton(this.demoDataExists ? '一键重建答辩演示数据' : '一键生成答辩演示数据',
              ColorConstants.WARNING, ColorConstants.TEXT_ON_PRIMARY, () => {
                this.confirmDemoData();
              })
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column() {
            Text('一键造全流程')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')

            this.mainButton('一键造 4 队全流程', ColorConstants.PRIMARY, ColorConstants.BG_CARD, () => {
              this.confirmBuild(4);
            })
            this.mainButton('一键造 8 队全流程', ColorConstants.PRIMARY, ColorConstants.BG_CARD, () => {
              this.confirmBuild(8);
            })
            this.mainButton('一键造 12 队全流程', ColorConstants.PRIMARY, ColorConstants.BG_CARD, () => {
              this.confirmBuild(12);
            })
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column() {
            this.mainButton('一键模拟完赛（最新赛事）', ColorConstants.SUCCESS, ColorConstants.BG_CARD, () => {
              this.confirmComplete();
            })
            this.mainButton('重置数据', ColorConstants.BG_CARD, ColorConstants.DANGER, () => {
              this.confirmReset();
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
        }
        .width('100%')
        .padding({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_PAGE,
          top: SpacingConstants.SPACE_CARD,
          bottom: SpacingConstants.SPACE_GROUP
        })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}

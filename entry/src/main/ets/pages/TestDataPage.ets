import { common } from '@kit.AbilityKit';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { AppSurface } from '../common/theme/AppSurface';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { User } from '../model/User';
import { AuthService } from '../service/AuthService';
import { TestDataFactory, TestDataResult } from '../service/TestDataFactory';
import { NativeDemoService } from '../service/NativeDemoService';
import { NativeSurface } from '../common/theme/NativeSurface';
import { UiDemoDataResult, UiDemoDataService } from '../service/UiDemoDataService';
import { DiscoveryDemoResult, DiscoveryDemoService } from '../service/DiscoveryDemoService';
import { InterSchoolDemoResult, InterSchoolDemoService } from '../service/InterSchoolDemoService';
import { EventEngagementDemoResult, EventEngagementService } from '../service/EventEngagementService';

const TEST_DATA_TAG: string = 'TestDataPage';

/**
 * 测试数据入口（仅管理员可见，不进学生端）：
 * 提供“重置数据 / 一键造 4·8·12 队全流程 / 一键模拟完赛”三档，走真实业务 service。
 */
@Entry
@Component
struct TestDataPage {
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State isBusy: boolean = false;
  @State resultText: string = '';
  @State latestEventName: string = '';
  @State demoDataExists: boolean = false;
  @State hasPermission: boolean = false;
  @State isCheckingPermission: boolean = true;
  @State nativeDemoText: string = '';
  @State nativeEnvironment: string = '';
  @State listDemoText: string = '';
  @State discoveryDemoText: string = '';
  @State interSchoolDemoText: string = '';
  @State engagementDemoText: string = '';
  private pageVisible: boolean = false;
  private operatorId: number = 0;

  aboutToAppear(): void {
    this.pageVisible = true;
    this.nativeEnvironment = NativeSurface.describeSupport();
    this.checkPermission();
  }

  aboutToDisappear(): void {
    this.pageVisible = false;
  }

  private async appendEngagementDemos(): Promise<void> {
    if (!this.hasPermission || this.isBusy) {
      return;
    }
    this.isBusy = true;
    this.engagementDemoText = '';
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: EventEngagementDemoResult = await EventEngagementService.seedDemoStats(context, this.operatorId);
      if (this.pageVisible) {
        this.engagementDemoText = result.message;
        this.getUIContext().getPromptAction().showToast({ message: result.success ? '演示热度已补充' : result.message });
      }
    } catch (err) {
      Logger.error(TEST_DATA_TAG, `Append engagement demos failed: ${String(err)}`);
      if (this.pageVisible) {
        this.engagementDemoText = '演示热度补充未完成，请重试';
      }
    } finally {
      this.isBusy = false;
    }
  }

  private async appendInterSchoolDemos(): Promise<void> {
    if (!this.hasPermission || this.isBusy) {
      return;
    }
    this.isBusy = true;
    this.interSchoolDemoText = '';
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: InterSchoolDemoResult = await InterSchoolDemoService.append(context, this.operatorId);
      this.interSchoolDemoText = result.message;
      if (result.success) {
        this.latestEventName = result.latestEventName;
      }
      this.getUIContext().getPromptAction().showToast({ message: result.success ? '校际演示赛程已就绪' : result.message });
    } catch (err) {
      Logger.error(TEST_DATA_TAG, `Append interschool demos failed: ${String(err)}`);
      this.interSchoolDemoText = '校际演示准备未完成，请重试；已有赛事保留';
    } finally {
      this.isBusy = false;
    }
  }

  private async appendDiscoveryDemos(): Promise<void> {
    if (!this.hasPermission || this.isBusy) {
      return;
    }
    this.isBusy = true;
    this.discoveryDemoText = '';
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: DiscoveryDemoResult = await DiscoveryDemoService.append(context, this.operatorId);
      this.discoveryDemoText = result.message;
      if (result.success) {
        this.latestEventName = result.latestEventName;
      }
      this.getUIContext().getPromptAction().showToast({ message: result.success ? '多校演示数据已就绪' : result.message });
    } catch (err) {
      Logger.error(TEST_DATA_TAG, `Append discovery demos failed: ${String(err)}`);
      this.discoveryDemoText = '演示数据准备未完成，请重试；已有赛事保留';
    } finally {
      this.isBusy = false;
    }
  }

  private async appendListDemos(): Promise<void> {
    if (!this.hasPermission || this.isBusy) {
      return;
    }
    this.isBusy = true;
    this.listDemoText = '';
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: UiDemoDataResult = await UiDemoDataService.append(context, this.operatorId);
      this.listDemoText = result.message;
      if (result.success) {
        this.latestEventName = result.latestEventName;
      }
      this.getUIContext().getPromptAction().showToast({ message: result.message });
    } catch (err) {
      Logger.error(TEST_DATA_TAG, `Append list demos failed: ${String(err)}`);
      this.listDemoText = '暂时无法补充列表演示赛事，请稍后重试';
    } finally {
      this.isBusy = false;
    }
  }

  private async runNativeDemo(clear: boolean): Promise<void> {
    if (!this.hasPermission || this.isBusy) {
      return;
    }
    this.isBusy = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = clear ? await NativeDemoService.clear(context) :
        await NativeDemoService.prepare(context, (): boolean => this.pageVisible);
      this.nativeDemoText = result.message;
      await this.loadLatestEvent();
    } catch (err) {
      Logger.error(TEST_DATA_TAG, `Native demo failed: ${String(err)}`);
      this.nativeDemoText = '演示未完成，请查看日志；原有赛事没有被重置。';
    } finally {
      this.isBusy = false;
    }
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
      this.hasPermission = user !== null && user.enabled && user.role === User.ROLE_ADMIN;
      this.operatorId = this.hasPermission && user !== null ? user.id : 0;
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
    AppPageHeader({
      title: '测试数据',
      onBack: (): void => { this.goBack(); }
    })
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
    Navigation() {
      Column() {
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
          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text('赛事浏览与关注')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')
            Text('为带 [演示] 标记的赛事补充不同的浏览量和关注人数，校际赛事和正在进行的比赛有更高热度。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            Text('数据固定保存，重复点击只补充尚未生成的赛事；实际浏览、关注和取消关注继续正常计数。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            this.mainButton('补充浏览量与关注人数', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, () => {
              this.appendEngagementDemos();
            })
            if (this.engagementDemoText !== '') {
              Text(this.engagementDemoText)
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_MAIN)
                .width('100%')
            }
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text('真实高校 · 校际演示赛程')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')
            Text('覆盖南宁学院、广西大学、广西民族大学、南宁师范大学、广西医科大学、' +
              '桂林电子科技大学和深圳大学。补充 5 场校际赛事、15 场对阵，含完整名单、半决赛、决赛和比分。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            Text('学校名称与标识仅作展示，比赛、队伍、场地和比分均为本地模拟。' +
              '保留已有数据，重复点击只补齐未完成样例，不更改已生成的赛程或比分。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            this.mainButton('补充真实高校校际赛程', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, () => {
              this.appendInterSchoolDemos();
            })
            if (this.interSchoolDemoText !== '') {
              Text(this.interSchoolDemoText)
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_MAIN)
                .width('100%')
            }
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text('多学校与赛程演示')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')
            Text('为三所学校补齐未开始、报名中、已截止、进行中和已结束的演示赛事。' +
              '同时准备队伍、对阵和完赛比分，保留已有数据。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            Text('完成后可在赛事页切换学校和状态，在比赛详情关注赛事；临近开赛时自动显示实况窗。' +
              '重复操作会补齐缺少的数据，并更新已过期的未完赛演示对阵。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            this.mainButton('补充多校多状态演示', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, () => {
              this.appendDiscoveryDemos();
            })
            if (this.discoveryDemoText !== '') {
              Text(this.discoveryDemoText)
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_MAIN)
                .width('100%')
            }
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text('列表演示赛事')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')
            Text('补充 9 个带 [演示] 标记的体育赛事，含未来日期和比赛项目。' +
              '保留已有数据，重复点击只补齐缺少的演示赛事。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            this.mainButton('补充列表演示赛事', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, () => {
              this.appendListDemos();
            })
            if (this.listDemoText !== '') {
              Text(this.listDemoText)
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_MAIN)
                .width('100%')
            }
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text('原生能力演示')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')
            Text(this.nativeEnvironment)
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            Text('自动准备两队报名、审核和一场临近开赛的比赛，然后请求系统实况窗。' +
              '复用预置测试账号，无需切换登录；只新增独立演示赛，可单独清理。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
            this.mainButton('一键准备并启动实况窗', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, () => {
              this.runNativeDemo(false);
            })
            this.mainButton('清理这场实况窗演示赛', ColorConstants.BG_SECONDARY, ColorConstants.TEXT_SUB, () => {
              this.runNativeDemo(true);
            })
            if (this.nativeDemoText !== '') {
              Text(this.nativeDemoText)
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_MAIN)
                .width('100%')
            }
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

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

            this.mainButton('一键造 4 队全流程', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, () => {
              this.confirmBuild(4);
            })
            this.mainButton('一键造 8 队全流程', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, () => {
              this.confirmBuild(8);
            })
            this.mainButton('一键造 12 队全流程', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, () => {
              this.confirmBuild(12);
            })
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column() {
            this.mainButton('一键模拟完赛（最新赛事）', ColorConstants.SUCCESS, ColorConstants.TEXT_ON_PRIMARY, () => {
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
        .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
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

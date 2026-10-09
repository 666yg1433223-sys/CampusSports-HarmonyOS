import { AppSurface } from '../common/theme/AppSurface';
import { common } from '@kit.AbilityKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { HomePageTheme } from '../common/theme/HomePageTheme';
import { AppConstants } from '../common/theme/AppConstants';
import { MotionConstants } from '../common/theme/MotionConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { AuthService, LoginResult } from '../service/AuthService';
import { DevQuickLoginService } from '../service/DevQuickLoginService';
import { LiveViewService } from '../service/LiveViewService';
import { User } from '../model/User';

const LOGIN_TAG: string = 'LoginPage';

/**
 * 登录页：居中 Logo + 账号密码输入 + 主按钮 + 错误提示。
 * 参考《毕设 UI 风格规范》登录页模式，颜色/字号/间距全部取自 common/theme。
 */
@Entry
@Component
struct LoginPage {
  private nativeMediumSheetOptions: SheetOptions = AppSurface.sheetOptions(SheetSize.MEDIUM);
  @State account: string = '';
  @State password: string = '';
  @State errorMessage: string = '';
  @State isLoading: boolean = false;
  @State versionTapCount: number = 0;
  @State showDevPanel: boolean = false;
  @State isDevLoggingIn: boolean = false;
  @State isWide: boolean = false;
  @State accountFocused: boolean = false;
  @State passwordFocused: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  /** 底部版本号连点 5 次打开开发快捷登录面板（仅开发阶段用，正式界面不可见）。 */
  private handleVersionTap(): void {
    this.versionTapCount++;
    if (this.versionTapCount >= AppConstants.TEST_ENTRY_TAP_COUNT) {
      this.versionTapCount = 0;
      this.showDevPanel = true;
    }
  }

  /** 开发快捷登录：调用真实登录流程，成功后进入对应角色首页。 */
  private async handleDevQuickLogin(role: string): Promise<void> {
    if (this.isDevLoggingIn) {
      return;
    }
    this.isDevLoggingIn = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: LoginResult = await DevQuickLoginService.quickLogin(context, role);
      if (result.success) {
        LiveViewService.activateSession(result.user === null ? 0 : result.user.id);
        this.showDevPanel = false;
        Logger.info(LOGIN_TAG, `Dev quick login succeeded, role=${role}`);
        this.getUIContext().getRouter().replaceUrl({ url: 'pages/Index' });
        return;
      }
      this.getUIContext().getPromptAction().showToast({ message: result.message });
    } catch (err) {
      Logger.error(LOGIN_TAG, `Dev quick login failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '快捷登录失败，请稍后重试' });
    } finally {
      this.isDevLoggingIn = false;
    }
  }

  private handleLogin(): void {
    this.errorMessage = '';
    if (this.account.trim() === '') {
      this.errorMessage = '请输入账号';
      return;
    }
    if (this.password === '') {
      this.errorMessage = '请输入密码';
      return;
    }
    this.isLoading = true;
    this.doLogin();
  }

  private async doLogin(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: LoginResult = await AuthService.login(context, this.account, this.password);
      if (result.success) {
        LiveViewService.activateSession(result.user === null ? 0 : result.user.id);
        Logger.info(LOGIN_TAG, 'Login succeeded, enter main interface.');
        this.getUIContext().getRouter().replaceUrl({ url: 'pages/Index' });
        return;
      }
      this.errorMessage = result.message;
    } catch (err) {
      Logger.error(LOGIN_TAG, `Login failed: ${JSON.stringify(err)}`);
      this.errorMessage = '登录失败，请稍后重试';
    } finally {
      this.isLoading = false;
    }
  }

  @Builder
  logoArea() {
    Column() {
      Column() {
        SymbolGlyph($r('sys.symbol.star_trophy'))
          .fontSize(FontConstants.FONT_TITLE_LARGE)
          .fontWeight(FontWeight.Bold)
          .fontColor([ColorConstants.TEXT_ON_PRIMARY])
          .accessibilityLevel('no')
      }
      .width(SpacingConstants.LOGO_SIZE)
      .height(SpacingConstants.LOGO_SIZE)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(ColorConstants.PRIMARY)
      .borderRadius(SpacingConstants.RADIUS_LOGO)

      Text('校园体育')
        .fontSize(FontConstants.FONT_TITLE_LARGE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)
        .margin({ top: SpacingConstants.SPACE_CARD })

      Text('报名比赛，关注校园赛场')
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .margin({ top: SpacingConstants.SPACE_ITEM })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .margin({ bottom: SpacingConstants.SPACE_GROUP })
  }

  @Builder
  devQuickLoginPanel() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('开发快捷登录')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      Text('仅供开发阶段使用，点击后直接进入对应角色首页')
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')

      Button(this.isDevLoggingIn ? '登录中…' : '管理员账号')
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_ON_PRIMARY)
        .backgroundColor(this.isDevLoggingIn ? ColorConstants.PRIMARY_DARK : ColorConstants.PRIMARY)
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .enabled(!this.isDevLoggingIn)
        .onClick(() => {
          this.handleDevQuickLogin(User.ROLE_ADMIN);
        })

      Button(this.isDevLoggingIn ? '登录中…' : '教师')
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_ON_PRIMARY)
        .backgroundColor(this.isDevLoggingIn ? ColorConstants.PRIMARY_DARK : ColorConstants.SUCCESS)
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .enabled(!this.isDevLoggingIn)
        .onClick(() => {
          this.handleDevQuickLogin(User.ROLE_TEACHER);
        })

      Button(this.isDevLoggingIn ? '登录中…' : '学生')
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_ON_PRIMARY)
        .backgroundColor(this.isDevLoggingIn ? ColorConstants.PRIMARY_DARK : ColorConstants.WARNING)
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .enabled(!this.isDevLoggingIn)
        .onClick(() => {
          this.handleDevQuickLogin(User.ROLE_STUDENT);
        })

      Button('关闭')
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .backgroundColor(ColorConstants.BG_CARD)
        .border({
          width: SpacingConstants.LINE_WIDTH,
          color: ColorConstants.LINE
        })
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .enabled(!this.isDevLoggingIn)
        .onClick(() => {
          this.showDevPanel = false;
        })
    }
    .width('100%')
    .constraintSize({ maxWidth: this.isWide ? 480 : 10000 })
    .alignSelf(ItemAlign.Center)
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_GROUP,
      bottom: SpacingConstants.SPACE_GROUP
    })
  }

  build() {
    Scroll() {
    Column() {
      this.logoArea()

      Column() {
        Column({ space: SpacingConstants.SPACE_ITEM }) {
        Text('账号')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
        TextInput({ placeholder: '请输入账号（学号/手机号）', text: this.account })
          .accessibilityText('账号')
          .type(InputType.Normal)
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_MAIN)
          .placeholderColor(ColorConstants.TEXT_WEAK)
          .caretColor(ColorConstants.PRIMARY)
          .height(SpacingConstants.HEIGHT_INPUT)
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(SpacingConstants.RADIUS_INPUT)
          .border({
            width: this.accountFocused ? 1 : 0,
            color: ColorConstants.PRIMARY
          })
          .padding({
            left: SpacingConstants.SPACE_CARD_PADDING,
            right: SpacingConstants.SPACE_CARD_PADDING
          })
          .onChange((value: string) => {
            this.account = value;
          })
          .onFocus(() => {
            this.accountFocused = true;
          })
          .onBlur(() => {
            this.accountFocused = false;
          })

        Text('密码')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
          .margin({ top: SpacingConstants.SPACE_CARD })
        TextInput({ placeholder: '请输入密码', text: this.password })
          .accessibilityText('密码')
          .type(InputType.Password)
          .enterKeyType(EnterKeyType.Go)
          .onSubmit(() => { if (!this.isLoading) { this.handleLogin(); } })
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_MAIN)
          .placeholderColor(ColorConstants.TEXT_WEAK)
          .caretColor(ColorConstants.PRIMARY)
          .height(SpacingConstants.HEIGHT_INPUT)
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(SpacingConstants.RADIUS_INPUT)
          .border({
            width: this.passwordFocused ? 1 : 0,
            color: ColorConstants.PRIMARY
          })
          .padding({
            left: SpacingConstants.SPACE_CARD_PADDING,
            right: SpacingConstants.SPACE_CARD_PADDING
          })
          .onChange((value: string) => {
            this.password = value;
          })
          .onFocus(() => {
            this.passwordFocused = true;
          })
          .onBlur(() => {
            this.passwordFocused = false;
          })
        }
        .width('100%')

        if (this.errorMessage !== '') {
          Text(this.errorMessage)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.DANGER)
            .width('100%')
            .margin({ top: SpacingConstants.SPACE_ITEM })
        }

        Button(this.isLoading ? '登录中…' : '登录')
          .buttonStyle(ButtonStyleMode.EMPHASIZED)
          .width('100%')
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .backgroundColor(this.isLoading ? ColorConstants.PRIMARY_DARK : ColorConstants.PRIMARY)
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .margin({ top: SpacingConstants.SPACE_GROUP })
          .enabled(!this.isLoading)
          .stateEffect(true)
          .animation({ duration: MotionConstants.STANDARD, curve: Curve.EaseOut })
          .onClick(() => {
            this.handleLogin();
          })
      }
      .width('100%')
      .padding({
        left: SpacingConstants.SPACE_PAGE,
        right: SpacingConstants.SPACE_PAGE
      })
      .constraintSize({ maxWidth: HomePageTheme.FORM_MAX_WIDTH })
      .alignSelf(ItemAlign.Center)

      Button('数据连接', { type: ButtonType.Normal })
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.PRIMARY)
        .backgroundColor(Color.Transparent)
        .height(SpacingConstants.HEIGHT_BUTTON)
        .margin({ top: SpacingConstants.SPACE_ITEM })
        .enabled(!this.isLoading && !this.isDevLoggingIn)
        .onClick(() => {
          this.getUIContext().getRouter().pushUrl({ url: 'pages/ConnectionPage' });
        })

      Text(AppConstants.VERSION)
        .fontSize(FontConstants.FONT_SMALL)
        .fontColor(ColorConstants.TEXT_WEAK)
        .margin({ top: SpacingConstants.SPACE_GROUP, bottom: SpacingConstants.SPACE_GROUP })
        .onClick(() => {
          this.handleVersionTap();
        })
    }
    .width('100%')
    .padding({ top: SpacingConstants.SPACE_TITLE, bottom: SpacingConstants.SPACE_GROUP })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .bindSheet($$this.showDevPanel, this.devQuickLoginPanel(), this.nativeMediumSheetOptions)
  }
}

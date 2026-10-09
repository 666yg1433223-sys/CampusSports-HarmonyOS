import { common } from '@kit.AbilityKit';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { ColorConstants } from '../common/theme/ColorConstants';
import { uiMaterial } from '@kit.ArkUI';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { NativeSurface } from '../common/theme/NativeSurface';
import { SettingsSurfaceTheme } from '../common/theme/SettingsSurfaceTheme';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { ThemeService } from '../service/ThemeService';
import { UserService } from '../service/UserService';
import { AuthService } from '../service/AuthService';
import { EntryRouteService } from '../service/EntryRouteService';
import { LiveViewService } from '../service/LiveViewService';
import { NotificationService, NotificationSettingsState, NotificationSettingResult } from '../service/NotificationService';

const SETTINGS_TAG: string = 'SettingsPage';

/**
 * 设置页：深浅色三选一（跟随系统/浅色/深色），选择后即时生效并持久化。
 */
@Entry
@Component
struct SettingsPage {
  @State selectedMode: string = ThemeService.MODE_SYSTEM;
  @State isApplying: boolean = false;
  @State showPasswordSheet: boolean = false;
  @State oldPassword: string = '';
  @State newPassword: string = '';
  @State confirmPassword: string = '';
  @State passwordError: string = '';
  @State isChangingPassword: boolean = false;
  @State isWide: boolean = false;
  @State isLoggingOut: boolean = false;
  @StorageLink('liveViewActiveCount') liveViewActiveCount: number = 0;
  @StorageLink('liveFollowStopPending') liveStopPending: boolean = false;
  @StorageLink('liveViewStatusMessage') liveStatusMessage: string = '';
  @State appNotificationsEnabled: boolean = true;
  @State systemNotificationsEnabled: boolean = false;
  @State notificationStatusText: string = '正在读取通知状态…';
  @State notificationStatus: string = 'loading';
  @State isReadingNotifications: boolean = false;
  @State isChangingNotifications: boolean = false;
  private notificationReadVersion: number = 0;
  private passwordSheetOptions: SheetOptions = NativeSurface.passwordSheetOptions();
  private titleOptions: NavigationTitleOptions = NativeSurface.settingsTitleOptions();
  private toggleMaterial: uiMaterial.ImmersiveMaterial | undefined = NativeSurface.settingsControlMaterial();
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.loadSavedMode();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.notificationReadVersion++;
    this.breakpointSystem.unregister();
  }

  onPageShow(): void {
    if (!this.isChangingNotifications) {
      this.loadNotificationState();
    }
  }

  private async loadNotificationState(): Promise<void> {
    const version: number = ++this.notificationReadVersion;
    this.isReadingNotifications = true;
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const state: NotificationSettingsState = await NotificationService.getSettings(context);
    if (version !== this.notificationReadVersion) {
      return;
    }
    this.appNotificationsEnabled = state.appEnabled;
    this.systemNotificationsEnabled = state.systemEnabled;
    this.notificationStatus = state.status;
    this.notificationStatusText = state.message;
    this.isReadingNotifications = false;
  }

  private getNotificationLabel(): string {
    if (this.isReadingNotifications) {
      return '正在读取';
    }
    if (this.notificationStatus === 'ready') {
      return '已就绪';
    }
    if (this.notificationStatus === 'off') {
      return '已暂停';
    }
    if (this.notificationStatus === 'blocked') {
      return '待授权';
    }
    return this.notificationStatus === 'unsupported' ? '暂不支持' : '读取失败';
  }

  private async changeNotificationSetting(action: string, enabled: boolean = this.appNotificationsEnabled): Promise<void> {
    if (this.isChangingNotifications || (action === 'toggle' && enabled === this.appNotificationsEnabled)) {
      return;
    }
    this.isChangingNotifications = true;
    this.notificationReadVersion++;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      let message: string = '';
      if (action === 'toggle') {
        this.appNotificationsEnabled = enabled;
        const saved: NotificationSettingResult = await NotificationService.setEnabled(context, enabled);
        message = saved.message;
        if (enabled && saved.success) {
          message = await NotificationService.requestPermission(context);
        }
      } else if (action === 'permission') {
        message = await NotificationService.requestPermission(context);
      } else {
        message = await NotificationService.openSettings(context);
      }
      await this.loadNotificationState();
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (err) {
      Logger.error(SETTINGS_TAG, `Change notification setting failed: ${JSON.stringify(err)}`);
      this.notificationStatusText = '通知设置暂不可用，请稍后刷新';
      this.notificationStatus = 'unavailable';
    } finally {
      this.isChangingNotifications = false;
    }
  }

  private async loadSavedMode(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.selectedMode = await ThemeService.getSavedColorMode(context);
    } catch (err) {
      Logger.error(SETTINGS_TAG, `Load saved mode failed: ${JSON.stringify(err)}`);
    }
  }

  private selectMode(mode: string): void {
    if (this.isApplying || this.selectedMode === mode) {
      return;
    }
    this.isApplying = true;
    this.applyMode(mode);
  }

  private async applyMode(mode: string): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await ThemeService.saveAndApplyColorMode(context, mode);
      this.selectedMode = mode;
      const label: string = this.getModeLabel(mode);
      this.getUIContext().getPromptAction().showToast({ message: `已切换为${label}` });
    } catch (err) {
      Logger.error(SETTINGS_TAG, `Apply color mode failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '切换失败，请稍后重试' });
    } finally {
      this.isApplying = false;
    }
  }

  private getModeLabel(mode: string): string {
    if (mode === ThemeService.MODE_LIGHT) {
      return '浅色';
    }
    if (mode === ThemeService.MODE_DARK) {
      return '深色';
    }
    return '跟随系统';
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private openPasswordSheet(): void {
    this.oldPassword = '';
    this.newPassword = '';
    this.confirmPassword = '';
    this.passwordError = '';
    this.showPasswordSheet = true;
  }

  private async submitChangePassword(): Promise<void> {
    if (this.isChangingPassword) {
      return;
    }
    if (this.oldPassword === '') {
      this.passwordError = '请输入旧密码';
      return;
    }
    if (this.newPassword === '') {
      this.passwordError = '请输入新密码';
      return;
    }
    if (this.newPassword.length < 6) {
      this.passwordError = '新密码不能少于6位';
      return;
    }
    if (this.confirmPassword !== this.newPassword) {
      this.passwordError = '两次输入的新密码不一致';
      return;
    }
    this.passwordError = '';
    this.isChangingPassword = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await UserService.changePassword(context, this.oldPassword, this.newPassword);
      if (result.success) {
        this.showPasswordSheet = false;
        this.getUIContext().getPromptAction().showToast({ message: result.message });
      } else {
        this.passwordError = result.message;
      }
    } catch (err) {
      Logger.error(SETTINGS_TAG, `Change password failed: ${JSON.stringify(err)}`);
      this.passwordError = '修改密码失败，请稍后重试';
    } finally {
      this.isChangingPassword = false;
    }
  }

  private confirmLogout(): void {
    if (this.isLoggingOut) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '退出当前账号？',
      message: '退出后会结束当前账号的实况窗，已关注的比赛会保留。',
      autoCancel: true,
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: {
        value: '退出登录',
        fontColor: ColorConstants.DANGER,
        action: (): void => { this.logout(); }
      }
    });
  }

  private async logout(): Promise<void> {
    if (this.isLoggingOut) {
      return;
    }
    this.isLoggingOut = true;
    this.notificationReadVersion++;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      NotificationService.invalidateSession();
      EntryRouteService.clearForLogout();
      const endingLiveView: Promise<string> = LiveViewService.stop(context);
      await AuthService.logout(context);
      await endingLiveView;
      await NotificationService.clearForLogout();
      this.getUIContext().getRouter().clear();
      await this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
    } catch (err) {
      Logger.error(SETTINGS_TAG, `Logout failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '退出未完成，请重试' });
    } finally {
      this.isLoggingOut = false;
    }
  }

  @Builder
  passwordField(label: string, placeholder: string, value: string, onChange: (value: string) => void) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text(label)
        .fontSize(SettingsSurfaceTheme.AUX_SIZE)
        .fontColor(SettingsSurfaceTheme.SECONDARY)
        .width('100%')
      TextInput({ placeholder: placeholder, text: value })
        .type(InputType.Password)
        .fontSize(SettingsSurfaceTheme.BODY_SIZE)
        .fontColor(SettingsSurfaceTheme.TEXT)
        .placeholderColor(SettingsSurfaceTheme.SECONDARY)
        .caretColor(SettingsSurfaceTheme.ACCENT)
        .height(SpacingConstants.HEIGHT_INPUT)
        .backgroundColor(SettingsSurfaceTheme.FIELD)
        .borderRadius(SettingsSurfaceTheme.FIELD_RADIUS)
        .padding({ left: SpacingConstants.SPACE_CARD_PADDING, right: SpacingConstants.SPACE_CARD_PADDING })
        .accessibilityText(label)
        .enabled(!this.isChangingPassword)
        .onChange((text: string) => { onChange(text); })
    }
    .width('100%')
  }

  @Builder
  passwordSheet() {
    Column({ space: SpacingConstants.SPACE_CARD_PADDING }) {
      this.passwordField('当前密码', '请输入当前密码', this.oldPassword, (value: string): void => {
        this.oldPassword = value;
      })
      this.passwordField('新密码', '至少 6 位', this.newPassword, (value: string): void => {
        this.newPassword = value;
      })
      this.passwordField('确认新密码', '再次输入新密码', this.confirmPassword, (value: string): void => {
        this.confirmPassword = value;
      })
      if (this.passwordError !== '') {
        Text(this.passwordError)
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .fontColor(ColorConstants.DANGER)
          .width('100%')
          .accessibilityText(this.passwordError)
      }
      Row({ space: SpacingConstants.SPACE_CARD }) {
        Button('取消')
          .buttonStyle(ButtonStyleMode.NORMAL)
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(SettingsSurfaceTheme.BODY_SIZE)
          .enabled(!this.isChangingPassword)
          .onClick(() => { this.showPasswordSheet = false; })
        Button(this.isChangingPassword ? '提交中…' : '确认修改')
          .buttonStyle(ButtonStyleMode.EMPHASIZED)
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(SettingsSurfaceTheme.BODY_SIZE)
          .enabled(!this.isChangingPassword)
          .onClick(() => { this.submitChangePassword(); })
      }
      .width('100%')
    }
    .width('100%')
    .constraintSize({ maxWidth: SettingsSurfaceTheme.SHEET_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
    .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_GROUP })
  }

  @Builder
  header() {
    AppPageHeader({ title: '设置', onBack: (): void => { this.goBack(); } })
  }

  @Styles
  settingSurface() {
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(SettingsSurfaceTheme.CARD)
    .borderRadius(SettingsSurfaceTheme.CARD_RADIUS)
  }

  @Builder
  sectionTitle(label: string, symbol: Resource) {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      SymbolGlyph(symbol)
        .fontSize(SettingsSurfaceTheme.ICON_SIZE)
        .fontColor([SettingsSurfaceTheme.ACCENT])
        .accessibilityLevel('no')
      Text(label)
        .fontSize(SettingsSurfaceTheme.BODY_SIZE)
        .fontWeight(FontWeight.Medium)
        .fontColor(SettingsSurfaceTheme.TEXT)
        .layoutWeight(1)
    }
    .width('100%')
  }

  @Builder
  modeOption(label: string, mode: string) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Radio({ value: mode, group: 'settings-appearance', indicatorType: RadioIndicatorType.TICK })
        .checked(this.selectedMode === mode)
        .width(24)
        .height(24)
        .padding(0)
        .enabled(!this.isApplying)
        .accessibilityText(label)
        .onChange((checked: boolean): void => {
          if (checked) { this.selectMode(mode); }
        })
      Text(label)
        .fontSize(SettingsSurfaceTheme.AUX_SIZE)
        .fontColor(this.selectedMode === mode ? SettingsSurfaceTheme.ACCENT : SettingsSurfaceTheme.TEXT)
        .fontWeight(this.selectedMode === mode ? FontWeight.Medium : FontWeight.Normal)
    }
    .layoutWeight(1)
    .padding({ top: SpacingConstants.SPACE_CARD, bottom: SpacingConstants.SPACE_ITEM })
    .constraintSize({ minHeight: SettingsSurfaceTheme.ROW_HEIGHT })
    .enabled(!this.isApplying)
    .onClick(() => { this.selectMode(mode); })
  }

  @Builder
  appearanceSettings() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.sectionTitle('外观', $r('sys.symbol.paintpalette'))
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        this.modeOption('跟随系统', ThemeService.MODE_SYSTEM)
        this.modeOption('浅色', ThemeService.MODE_LIGHT)
        this.modeOption('深色', ThemeService.MODE_DARK)
      }
      .width('100%')
    }
    .settingSurface()
  }

  @Builder
  notificationToggle() {
    if (this.toggleMaterial !== undefined) {
      Toggle({ type: ToggleType.Switch, isOn: this.appNotificationsEnabled })
        .systemMaterial(this.toggleMaterial)
        .enabled(!this.isChangingNotifications && !this.isReadingNotifications &&
          this.notificationStatus !== 'unavailable' && this.notificationStatus !== 'unsupported')
        .accessibilityText('赛事通知开关')
        .onChange((enabled: boolean): void => { this.changeNotificationSetting('toggle', enabled); })
    } else {
      Toggle({ type: ToggleType.Switch, isOn: this.appNotificationsEnabled })
        .enabled(!this.isChangingNotifications && !this.isReadingNotifications &&
          this.notificationStatus !== 'unavailable' && this.notificationStatus !== 'unsupported')
        .accessibilityText('赛事通知开关')
        .onChange((enabled: boolean): void => { this.changeNotificationSetting('toggle', enabled); })
    }
  }

  @Builder
  notificationSettings() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        SymbolGlyph($r('sys.symbol.bell'))
          .fontSize(SettingsSurfaceTheme.ICON_SIZE)
          .fontColor([SettingsSurfaceTheme.ACCENT])
          .accessibilityLevel('no')
        Text('赛事通知')
          .fontSize(SettingsSurfaceTheme.BODY_SIZE)
          .fontWeight(FontWeight.Medium)
          .fontColor(SettingsSurfaceTheme.TEXT)
          .layoutWeight(1)
        this.notificationToggle()
      }
      .width('100%')
      Text('接收报名审核、赛程和成绩更新。')
        .fontSize(SettingsSurfaceTheme.AUX_SIZE)
        .fontColor(SettingsSurfaceTheme.SECONDARY)
        .width('100%')
      Divider().color(SettingsSurfaceTheme.DIVIDER)
      Column({ space: SpacingConstants.SPACE_ITEM }) {
        Text(this.getNotificationLabel())
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .fontWeight(FontWeight.Medium)
          .fontColor(SettingsSurfaceTheme.TEXT)
          .width('100%')
        Text(this.notificationStatusText)
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .fontColor(SettingsSurfaceTheme.SECONDARY)
          .width('100%')
      }
      .width('100%')
      if (this.notificationStatus === 'blocked') {
        Button(this.isChangingNotifications ? '正在处理…' : '开启系统通知')
          .buttonStyle(ButtonStyleMode.EMPHASIZED)
          .width('100%')
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .enabled(!this.isChangingNotifications)
          .onClick(() => { this.changeNotificationSetting('permission'); })
      }
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        Button('系统设置')
          .buttonStyle(ButtonStyleMode.NORMAL)
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .enabled(!this.isChangingNotifications)
          .onClick(() => { this.changeNotificationSetting('system'); })
        Button(this.isReadingNotifications ? '读取中…' : '刷新状态')
          .buttonStyle(ButtonStyleMode.NORMAL)
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .enabled(!this.isChangingNotifications && !this.isReadingNotifications)
          .onClick(() => { this.loadNotificationState(); })
      }
      .width('100%')
    }
    .settingSurface()
  }

  @Builder
  liveViewSettings() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      this.sectionTitle('比赛实况窗', $r('sys.symbol.flag'))
      Text(this.liveStopPending ? '正在等待系统结束上一场实况窗' :
        (this.liveViewActiveCount > 0 ? `正在显示 ${this.liveViewActiveCount} 场比赛` : '当前没有正在显示的比赛'))
        .fontSize(SettingsSurfaceTheme.AUX_SIZE)
        .fontWeight(FontWeight.Medium)
        .fontColor(SettingsSurfaceTheme.TEXT)
        .width('100%')
      Text('开赛前 30 分钟显示倒计时，开赛后显示对阵、比分和轮次，完赛或取消关注后结束。')
        .fontSize(SettingsSurfaceTheme.AUX_SIZE)
        .fontColor(SettingsSurfaceTheme.SECONDARY)
        .width('100%')
      if (this.liveStatusMessage !== '') {
        Text(this.liveStatusMessage)
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .fontColor(SettingsSurfaceTheme.SECONDARY)
          .width('100%')
      }
      Button('系统实况窗设置')
        .buttonStyle(ButtonStyleMode.NORMAL)
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(SettingsSurfaceTheme.AUX_SIZE)
        .enabled(!this.isChangingNotifications)
        .onClick(() => { this.changeNotificationSetting('system'); })
    }
    .settingSurface()
  }

  @Builder
  securitySettings() {
    Button() {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        SymbolGlyph($r('sys.symbol.lock'))
          .fontSize(SettingsSurfaceTheme.ICON_SIZE)
          .fontColor([SettingsSurfaceTheme.ACCENT])
          .accessibilityLevel('no')
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          Text('账号安全')
            .fontSize(SettingsSurfaceTheme.AUX_SIZE)
            .fontColor(SettingsSurfaceTheme.SECONDARY)
          Text('修改密码')
            .fontSize(SettingsSurfaceTheme.BODY_SIZE)
            .fontColor(SettingsSurfaceTheme.TEXT)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .fontColor([SettingsSurfaceTheme.SECONDARY])
          .accessibilityLevel('no')
      }
      .width('100%')
    }
    .settingSurface()
    .accessibilityText('账号安全，修改密码')
    .onClick(() => { this.openPasswordSheet(); })
  }

  @Builder
  assetCreditsSettings() {
    Button() {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        SymbolGlyph($r('sys.symbol.doc_text'))
          .fontSize(SettingsSurfaceTheme.ICON_SIZE)
          .fontColor([SettingsSurfaceTheme.SECONDARY])
          .accessibilityLevel('no')
        Text('图片来源')
          .fontSize(SettingsSurfaceTheme.BODY_SIZE)
          .fontColor(SettingsSurfaceTheme.TEXT)
          .layoutWeight(1)
          .textAlign(TextAlign.Start)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .fontColor([SettingsSurfaceTheme.SECONDARY])
          .accessibilityLevel('no')
      }
      .width('100%')
    }
    .settingSurface()
    .accessibilityText('图片来源，查看照片署名与学校标识来源')
    .onClick(() => {
      this.getUIContext().getRouter().pushUrl({ url: 'pages/AssetCreditsPage' }).catch(() => {
        this.getUIContext().getPromptAction().showToast({ message: '图片来源暂时无法打开，请重试' });
      });
    })
  }

  @Builder
  logoutSettings() {
    Button(this.isLoggingOut ? '正在退出…' : '退出登录')
      .width('100%')
      .height(SpacingConstants.HEIGHT_BUTTON)
      .fontSize(SettingsSurfaceTheme.BODY_SIZE)
      .fontColor(ColorConstants.DANGER)
      .backgroundColor(SettingsSurfaceTheme.CARD)
      .borderRadius(SettingsSurfaceTheme.CARD_RADIUS)
      .enabled(!this.isLoggingOut && !this.isChangingPassword && !this.isChangingNotifications)
      .accessibilityText('退出当前账号，需要确认')
      .onClick(() => { this.confirmLogout(); })
  }

  @Builder
  connectionSettings() {
    Button() {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        Text('数据连接')
          .fontSize(SettingsSurfaceTheme.BODY_SIZE)
          .fontColor(SettingsSurfaceTheme.TEXT)
          .layoutWeight(1)
          .textAlign(TextAlign.Start)
        Text('本机演示 / 联网共享')
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .fontColor(SettingsSurfaceTheme.SECONDARY)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(SettingsSurfaceTheme.AUX_SIZE)
          .fontColor([SettingsSurfaceTheme.SECONDARY])
      }
      .width('100%')
    }
    .settingSurface()
    .onClick(() => {
      this.getUIContext().getRouter().pushUrl({ url: 'pages/ConnectionPage' });
    })
  }

  build() {
    Navigation() {
      Scroll() {
        Column({ space: SettingsSurfaceTheme.GROUP_GAP }) {
          GridRow({ columns: this.isWide ? 2 : 1, gutter: SettingsSurfaceTheme.GROUP_GAP }) {
            GridCol() {
              Column({ space: SettingsSurfaceTheme.GROUP_GAP }) {
                this.appearanceSettings()
                this.notificationSettings()
              }
              .width('100%')
            }
            GridCol() {
              Column({ space: SettingsSurfaceTheme.GROUP_GAP }) {
                this.liveViewSettings()
                this.securitySettings()
              }
              .width('100%')
            }
          }
          .width('100%')
          this.assetCreditsSettings()
          this.connectionSettings()
          this.logoutSettings()
        }
        .width('100%')
        .constraintSize({ maxWidth: SettingsSurfaceTheme.CONTENT_MAX_WIDTH })
        .padding({ left: this.isWide ? SpacingConstants.SPACE_GROUP : SpacingConstants.SPACE_PAGE,
          right: this.isWide ? SpacingConstants.SPACE_GROUP : SpacingConstants.SPACE_PAGE,
          top: SpacingConstants.SPACE_CARD, bottom: SpacingConstants.SPACE_GROUP })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .mode(NavigationMode.Stack)
    .hideBackButton(true)
    .hideToolBar(true)
    .titleMode(NavigationTitleMode.Mini)
    .title({ builder: this.header(), height: SettingsSurfaceTheme.HEADER_HEIGHT }, this.titleOptions)
    .backgroundColor(SettingsSurfaceTheme.PAGE)
    .bindSheet($$this.showPasswordSheet, this.passwordSheet(), this.passwordSheetOptions)
  }

}

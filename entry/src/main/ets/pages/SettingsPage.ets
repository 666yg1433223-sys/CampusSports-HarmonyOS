import { common } from '@kit.AbilityKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { ThemeService } from '../service/ThemeService';
import { UserService } from '../service/UserService';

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
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.loadSavedMode();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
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

  @Builder
  passwordField(label: string, placeholder: string, value: string, onChange: (value: string) => void) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text(label)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')
      TextInput({ placeholder: placeholder, text: value })
        .type(InputType.Password)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_MAIN)
        .placeholderColor(ColorConstants.TEXT_WEAK)
        .caretColor(ColorConstants.PRIMARY)
        .height(SpacingConstants.HEIGHT_INPUT)
        .backgroundColor(ColorConstants.BG_CARD)
        .border({
          width: SpacingConstants.LINE_WIDTH,
          color: ColorConstants.LINE
        })
        .borderRadius(SpacingConstants.RADIUS_INPUT)
        .padding({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING
        })
        .onChange((text: string) => {
          onChange(text);
        })
    }
    .width('100%')
  }

  @Builder
  passwordSheet() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('修改密码')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      this.passwordField('旧密码', '请输入当前密码', this.oldPassword, (value: string): void => {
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
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.DANGER)
          .width('100%')
      }

      Row({ space: SpacingConstants.SPACE_CARD }) {
        Button('取消')
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_SUB)
          .backgroundColor(ColorConstants.BG_CARD)
          .border({
            width: SpacingConstants.LINE_WIDTH,
            color: ColorConstants.LINE
          })
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .enabled(!this.isChangingPassword)
          .onClick(() => {
            this.showPasswordSheet = false;
          })

        Button(this.isChangingPassword ? '提交中…' : '确认修改')
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .backgroundColor(this.isChangingPassword ? ColorConstants.PRIMARY_DARK : ColorConstants.PRIMARY)
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .enabled(!this.isChangingPassword)
          .onClick(() => {
            this.submitChangePassword();
          })
      }
      .width('100%')
    }
    .width('100%')
    .constraintSize({ maxWidth: this.isWide ? 560 : 10000 })
    .alignSelf(ItemAlign.Center)
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_GROUP,
      bottom: SpacingConstants.SPACE_GROUP
    })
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

      Text('设置')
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
  modeRow(label: string, description: string, mode: string) {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      Column({ space: 2 }) {
        Text(label)
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(this.selectedMode === mode ? ColorConstants.PRIMARY : ColorConstants.TEXT_MAIN)
          .fontWeight(this.selectedMode === mode ? FontWeight.Medium : FontWeight.Normal)

        Text(description)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(this.selectedMode === mode ? '✓' : '')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontColor(ColorConstants.PRIMARY)
        .fontWeight(FontWeight.Bold)
    }
    .width('100%')
    .height(SpacingConstants.HEIGHT_INPUT)
    .padding({
      left: SpacingConstants.SPACE_CARD_PADDING,
      right: SpacingConstants.SPACE_CARD_PADDING
    })
    .onClick(() => {
      this.selectMode(mode);
    })
  }

  build() {
    Column() {
      this.header()

      Scroll() {
        Column({ space: SpacingConstants.SPACE_CARD }) {
          Column() {
            Text('外观')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')

            Text('选择深浅色主题，切换后立即生效，无需重启应用。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
              .margin({ top: SpacingConstants.SPACE_ITEM })

            Divider()
              .color(ColorConstants.LINE)
              .margin({
                top: SpacingConstants.SPACE_CARD,
                bottom: SpacingConstants.SPACE_ITEM
              })

            this.modeRow('跟随系统', '随系统深浅色设置自动切换', ThemeService.MODE_SYSTEM)
            this.modeRow('浅色', '始终使用浅色主题', ThemeService.MODE_LIGHT)
            this.modeRow('深色', '始终使用深色主题', ThemeService.MODE_DARK)
          }
          .width('100%')
          .padding({
            top: SpacingConstants.SPACE_CARD_PADDING,
            bottom: SpacingConstants.SPACE_CARD_PADDING
          })
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column() {
            Text('账号安全')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')

            Row() {
              Text('修改密码')
                .fontSize(FontConstants.FONT_BODY)
                .fontColor(ColorConstants.TEXT_MAIN)
                .layoutWeight(1)

              Text('›')
                .fontSize(FontConstants.FONT_CARD_TITLE)
                .fontColor(ColorConstants.TEXT_WEAK)
            }
            .width('100%')
            .height(SpacingConstants.HEIGHT_INPUT)
            .margin({ top: SpacingConstants.SPACE_ITEM })
            .onClick(() => {
              this.openPasswordSheet();
            })
          }
          .width('100%')
          .padding({
            top: SpacingConstants.SPACE_CARD_PADDING,
            bottom: SpacingConstants.SPACE_CARD_PADDING
          })
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)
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
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
    .bindSheet($$this.showPasswordSheet, this.passwordSheet(), {
      height: SheetSize.MEDIUM,
      dragBar: false,
      showClose: true,
      backgroundColor: ColorConstants.BG_CARD
    })
  }
}

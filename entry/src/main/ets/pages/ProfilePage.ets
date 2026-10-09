import { AppSurface } from '../common/theme/AppSurface';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { common } from '@kit.AbilityKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { User } from '../model/User';
import { UserService, ProfileResult } from '../service/UserService';

const PROFILE_TAG: string = 'ProfilePage';
const PROFILE_REFRESH_KEY: string = 'profileRefreshVersion';

@Component
struct ProfileInfoRow {
  @Prop label: string = '';
  @Prop value: string = '';

  build() {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      Text(this.label)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .width(SpacingConstants.LABEL_WIDTH)

      Text(this.value)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_MAIN)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .constraintSize({ minHeight: SpacingConstants.HEIGHT_INPUT })
  }
}

@Component
struct ProfileInputRow {
  @Prop label: string = '';
  @Prop placeholder: string = '';
  @Link value: string;

  build() {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      Text(this.label)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .width(SpacingConstants.LABEL_WIDTH)

      TextInput({ placeholder: this.placeholder, text: this.value })
        .type(InputType.Normal)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_MAIN)
        .placeholderColor(ColorConstants.TEXT_WEAK)
        .caretColor(ColorConstants.PRIMARY)
        .height(SpacingConstants.HEIGHT_INPUT)
        .backgroundColor(ColorConstants.BG_SECONDARY)
        .borderRadius(SpacingConstants.RADIUS_INPUT)
        .padding({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING
        })
        .layoutWeight(1)
        .accessibilityText(this.label)
        .onChange((inputValue: string) => {
          this.value = inputValue;
        })
    }
    .width('100%')
  }
}

/**
 * 个人资料页：查看与修改姓名/学院/班级，账号与角色只读；保存后即时刷新并持久化。
 */
@Entry
@Component
struct ProfilePage {
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State account: string = '';
  @State name: string = '';
  @State school: string = '';
  @State college: string = '';
  @State className: string = '';
  @State roleLabel: string = '';
  @State isLoading: boolean = true;
  @State isSaving: boolean = false;
  @State errorMessage: string = '';
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.loadProfile();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async loadProfile(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user: User | null = await UserService.getCurrentProfile(context);
      if (user === null) {
        this.errorMessage = '登录状态已失效，请重新登录';
        this.isLoading = false;
        return;
      }
      this.account = user.account;
      this.name = user.name;
      this.school = user.school;
      this.college = user.college;
      this.className = user.className;
      this.roleLabel = this.getRoleLabel(user.role);
    } catch (err) {
      Logger.error(PROFILE_TAG, `Load profile failed: ${JSON.stringify(err)}`);
      this.errorMessage = '资料加载失败，请稍后重试';
    } finally {
      this.isLoading = false;
    }
  }

  private getRoleLabel(role: string): string {
    if (role === User.ROLE_ADMIN) {
      return '管理员';
    }
    if (role === User.ROLE_TEACHER) {
      return '教师';
    }
    return '学生';
  }

  private handleSave(): void {
    this.errorMessage = '';
    if (this.isSaving) {
      return;
    }
    this.isSaving = true;
    this.saveProfile();
  }

  private async saveProfile(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: ProfileResult = await UserService.updateCurrentProfile(
        context, this.name, this.college, this.className);
      if (!result.success) {
        this.errorMessage = result.message;
        return;
      }
      const currentVersion: number = AppStorage.get<number>(PROFILE_REFRESH_KEY) ?? 0;
      AppStorage.setOrCreate(PROFILE_REFRESH_KEY, currentVersion + 1);
      this.getUIContext().getPromptAction().showToast({ message: '资料已保存' });
    } catch (err) {
      Logger.error(PROFILE_TAG, `Save profile failed: ${JSON.stringify(err)}`);
      this.errorMessage = '保存失败，请稍后重试';
    } finally {
      this.isSaving = false;
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  @Builder
  header() {
    AppPageHeader({
      title: '个人资料',
      onBack: (): void => { this.goBack(); }
    })
  }

  build() {
    Navigation() {
      Column() {
        Scroll() {
          Column({ space: SpacingConstants.SPACE_CARD }) {
            Column() {
              Text('基本信息')
                .fontSize(FontConstants.FONT_CARD_TITLE)
                .fontWeight(FontWeight.Medium)
                .fontColor(ColorConstants.TEXT_MAIN)
                .width('100%')
                .margin({ bottom: SpacingConstants.SPACE_ITEM })

              ProfileInfoRow({ label: '账号', value: this.account })
              ProfileInfoRow({ label: '角色', value: this.roleLabel })
              ProfileInfoRow({ label: '学校', value: this.school })

              Divider()
                .color(ColorConstants.LINE)
                .margin({
                  top: SpacingConstants.SPACE_ITEM,
                  bottom: SpacingConstants.SPACE_ITEM
                })

              ProfileInputRow({ label: '姓名', value: $name, placeholder: '请输入姓名' })
              ProfileInputRow({ label: '学院', value: $college, placeholder: '请输入学院' })
              ProfileInputRow({ label: '班级', value: $className, placeholder: '请输入班级' })

              if (this.errorMessage !== '') {
                Text(this.errorMessage)
                  .fontSize(FontConstants.FONT_AUX)
                  .fontColor(ColorConstants.DANGER)
                  .width('100%')
                  .margin({ top: SpacingConstants.SPACE_ITEM })
              }

              Text('账号、角色与学校由系统管理，不可自行修改。')
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_WEAK)
                .width('100%')
                .margin({ top: SpacingConstants.SPACE_ITEM })
            }
            .width('100%')
            .padding(SpacingConstants.SPACE_CARD_PADDING)
            .backgroundColor(ColorConstants.BG_CARD)
            .borderRadius(SpacingConstants.RADIUS_CARD)

            Button(this.isSaving ? '保存中...' : '保存资料')
              .width('100%')
              .height(SpacingConstants.HEIGHT_BUTTON)
              .fontSize(FontConstants.FONT_BODY)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_ON_PRIMARY)
              .backgroundColor(this.isSaving ? ColorConstants.PRIMARY_DARK : ColorConstants.PRIMARY)
              .borderRadius(SpacingConstants.RADIUS_CAPSULE)
              .enabled(!this.isLoading && !this.isSaving)
              .onClick(() => {
                this.handleSave();
              })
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

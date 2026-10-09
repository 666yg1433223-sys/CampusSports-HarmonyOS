import { AppSurface } from '../common/theme/AppSurface';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { common } from '@kit.AbilityKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { User } from '../model/User';
import { AuthService } from '../service/AuthService';
import { BatchImportResult, ProfileResult, UserService } from '../service/UserService';

const ADMIN_USER_TAG: string = 'AdminUserPage';
const IMPORT_EXAMPLE: string =
  '20230009, 赵一鸣, 123456, student, 南宁学院, 体育学院, 体教2302班\n' +
  '20230010 钱二宁 123456 student 南宁学院 体育学院 体教2302班\n' +
  '20230011 孙三思 123456 student 广西大学\n' +
  'T20230002 李老师 123456 teacher 南宁学院 体育学院';

/**
 * 管理员账号管理页：手动新增、批量导入、查重校验、启用/禁用。
 */
@Entry
@Component
struct AdminUserPage {
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State users: Array<User> = [];
  @State currentUserId: number = 0;
  @State isLoading: boolean = false;
  @State formAccount: string = '';
  @State formName: string = '';
  @State formPassword: string = '';
  @State formRole: string = User.ROLE_STUDENT;
  @State formSchool: string = '南宁学院';
  @State formCollege: string = '';
  @State formClassName: string = '';
  @State formMessage: string = '';
  @State formVersion: number = 0;
  @State importText: string = '';
  @State importResult: string = '';
  @State isWide: boolean = false;
  @State currentBreakpoint: string = 'xs';
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.loadUsers();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.currentBreakpoint = breakpoint;
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async loadUsers(): Promise<void> {
    if (this.isLoading) {
      return;
    }
    this.isLoading = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.users = await UserService.findAllUsers(context);
      const current: User | null = await AuthService.getCurrentUser(context);
      this.currentUserId = current === null ? 0 : current.id;
    } catch (err) {
      Logger.error(ADMIN_USER_TAG, `Load users failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '账号列表加载失败' });
    } finally {
      this.isLoading = false;
    }
  }

  private async handleCreate(): Promise<void> {
    this.formMessage = '';
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const result: ProfileResult = await UserService.createUser(
      context, this.formAccount, this.formName, this.formPassword,
      this.formRole, this.formSchool, this.formCollege, this.formClassName);
    if (!result.success) {
      this.formMessage = result.message;
      return;
    }
    this.formAccount = '';
    this.formName = '';
    this.formPassword = '';
    this.formSchool = '南宁学院';
    this.formCollege = '';
    this.formClassName = '';
    this.formVersion++;
    this.getUIContext().getPromptAction().showToast({ message: result.message });
    await this.loadUsers();
  }

  private async handleImport(): Promise<void> {
    this.importResult = '';
    if (this.importText.trim() === '') {
      this.importResult = '请先粘贴要导入的账号内容';
      return;
    }
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const result: BatchImportResult = await UserService.batchCreateUsers(context, this.importText);
    this.importResult = result.message;
    if (result.errors.length > 0) {
      this.importResult += '\n' + result.errors.join('\n');
    }
    this.getUIContext().getPromptAction().showToast({ message: result.message });
    await this.loadUsers();
  }

  private confirmToggle(user: User): void {
    if (user.enabled) {
      this.getUIContext().showAlertDialog({
        title: '禁用账号',
        message: `确定禁用账号“${user.account}（${user.name}）”吗？禁用后该账号将无法登录。`,
        autoCancel: true,
        primaryButton: {
          value: '取消',
          action: () => {
          }
        },
        secondaryButton: {
          value: '禁用',
          fontColor: ColorConstants.DANGER,
          action: () => {
            this.toggleEnabled(user, false);
          }
        }
      });
      return;
    }
    this.toggleEnabled(user, true);
  }

  private async toggleEnabled(user: User, enabled: boolean): Promise<void> {
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const result: ProfileResult = await UserService.setUserEnabled(context, user.id, enabled);
    this.getUIContext().getPromptAction().showToast({ message: result.message });
    await this.loadUsers();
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

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  @Builder
  header() {
    AppPageHeader({
      title: '账号管理',
      onBack: (): void => { this.goBack(); }
    })
  }

  @Builder
  sectionTitle(title: string, subtitle: string) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text(title)
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      Text(subtitle)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  formInput(label: string, value: string, onChange: (value: string) => void,
    placeholder: string, isPassword: boolean) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text(label)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')

      TextInput({ placeholder: placeholder, text: value })
        .type(isPassword ? InputType.Password : InputType.Normal)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_MAIN)
        .placeholderColor(ColorConstants.TEXT_WEAK)
        .caretColor(ColorConstants.PRIMARY)
        .height(SpacingConstants.HEIGHT_INPUT)
        .backgroundColor(ColorConstants.BG_PAGE)
        .border({ width: SpacingConstants.LINE_WIDTH, color: ColorConstants.LINE })
        .borderRadius(SpacingConstants.RADIUS_INPUT)
        .padding({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING
        })
        .width('100%')
        .onChange((inputValue: string) => {
          onChange(inputValue);
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  roleChip(label: string, role: string) {
    Text(label)
      .fontSize(FontConstants.FONT_AUX)
      .fontColor(this.formRole === role ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_SUB)
      .backgroundColor(this.formRole === role ? ColorConstants.PRIMARY : ColorConstants.BG_PAGE)
      .borderRadius(SpacingConstants.RADIUS_CAPSULE)
      .padding({
        left: SpacingConstants.SPACE_CARD,
        right: SpacingConstants.SPACE_CARD,
        top: SpacingConstants.SPACE_ITEM,
        bottom: SpacingConstants.SPACE_ITEM
      })
      .onClick(() => {
        this.formRole = role;
      })
  }

  @Builder
  userRow(user: User) {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      Column({ space: 2 }) {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          Text(user.account)
            .fontSize(FontConstants.FONT_BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_MAIN)

          Text(this.getRoleLabel(user.role))
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_ON_PRIMARY)
            .backgroundColor(user.role === User.ROLE_ADMIN ? ColorConstants.PRIMARY :
              (user.role === User.ROLE_TEACHER ? ColorConstants.SUCCESS : ColorConstants.TEXT_WEAK))
            .borderRadius(SpacingConstants.RADIUS_CAPSULE)
            .padding({
              left: SpacingConstants.SPACE_ITEM,
              right: SpacingConstants.SPACE_ITEM,
              top: 2,
              bottom: 2
            })
        }

        Text(`${user.name} · ${user.school}` +
          `${user.college === '' ? '' : ` · ${user.college}`}` +
          `${user.className === '' ? '' : ` · ${user.className}`}`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column({ space: 2 }) {
        Text(user.enabled ? '已启用' : '已禁用')
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(user.enabled ? ColorConstants.SUCCESS : ColorConstants.DANGER)

        if (user.id === this.currentUserId) {
          Text('当前账号')
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_WEAK)
        } else {
          Text(user.enabled ? '禁用' : '启用')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(user.enabled ? ColorConstants.DANGER : ColorConstants.SUCCESS)
            .borderRadius(SpacingConstants.RADIUS_CAPSULE)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: user.enabled ? ColorConstants.DANGER : ColorConstants.SUCCESS
            })
            .padding({
              left: SpacingConstants.SPACE_CARD,
              right: SpacingConstants.SPACE_CARD,
              top: 2,
              bottom: 2
            })
            .onClick(() => {
              this.confirmToggle(user);
            })
        }
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding({
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_CARD
    })
  }

  @Builder
  userCard(user: User) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        Text(user.account)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(this.getRoleLabel(user.role))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .backgroundColor(user.role === User.ROLE_ADMIN ? ColorConstants.PRIMARY :
            (user.role === User.ROLE_TEACHER ? ColorConstants.SUCCESS : ColorConstants.TEXT_WEAK))
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_ITEM,
            top: 2,
            bottom: 2
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(`${user.name} · ${user.school}` +
        `${user.college === '' ? '' : ` · ${user.college}`}` +
        `${user.className === '' ? '' : ` · ${user.className}`}`)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row() {
        Text(user.enabled ? '已启用' : '已禁用')
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(user.enabled ? ColorConstants.SUCCESS : ColorConstants.DANGER)

        Blank()

        if (user.id === this.currentUserId) {
          Text('当前账号')
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_WEAK)
        } else {
          Text(user.enabled ? '禁用' : '启用')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(user.enabled ? ColorConstants.DANGER : ColorConstants.SUCCESS)
            .borderRadius(SpacingConstants.RADIUS_CAPSULE)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: user.enabled ? ColorConstants.DANGER : ColorConstants.SUCCESS
            })
            .padding({
              left: SpacingConstants.SPACE_CARD,
              right: SpacingConstants.SPACE_CARD,
              top: 2,
              bottom: 2
            })
            .onClick(() => {
              this.confirmToggle(user);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_PAGE)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  build() {
    Navigation() {
      Column() {
        Scroll() {
          Column({ space: SpacingConstants.SPACE_CARD }) {
            Column() {
              this.sectionTitle('手动新增账号', '账号唯一且不可修改，角色可选学生/教师/管理员')

              ForEach([this.formVersion], () => {
                Column() {
                  this.formInput('账号', this.formAccount, (value: string): void => {
                    this.formAccount = value;
                  }, '请输入账号（学号/工号）', false)
                  this.formInput('姓名', this.formName, (value: string): void => {
                    this.formName = value;
                  }, '请输入姓名', false)
                  this.formInput('密码', this.formPassword, (value: string): void => {
                    this.formPassword = value;
                  }, '请输入登录密码', true)
                  this.formInput('学校', this.formSchool, (value: string): void => {
                    this.formSchool = value;
                  }, '请输入学校（缺省南宁学院）', false)

                  Text('角色')
                    .fontSize(FontConstants.FONT_AUX)
                    .fontColor(ColorConstants.TEXT_SUB)
                    .width('100%')

                  Row({ space: SpacingConstants.SPACE_ITEM }) {
                    this.roleChip('学生', User.ROLE_STUDENT)
                    this.roleChip('教师', User.ROLE_TEACHER)
                    this.roleChip('管理员', User.ROLE_ADMIN)
                  }
                  .width('100%')

                  this.formInput('学院', this.formCollege, (value: string): void => {
                    this.formCollege = value;
                  }, '请输入学院（可空）', false)
                  this.formInput('班级', this.formClassName, (value: string): void => {
                    this.formClassName = value;
                  }, '请输入班级（可空）', false)
                }
                .width('100%')
              }, (version: number) => version.toString())

              if (this.formMessage !== '') {
                Text(this.formMessage)
                  .fontSize(FontConstants.FONT_AUX)
                  .fontColor(ColorConstants.DANGER)
                  .width('100%')
              }

              Button('新增账号')
                .width('100%')
                .height(SpacingConstants.HEIGHT_BUTTON)
                .fontSize(FontConstants.FONT_BODY)
                .fontWeight(FontWeight.Medium)
                .fontColor(ColorConstants.TEXT_ON_PRIMARY)
                .backgroundColor(ColorConstants.PRIMARY)
                .borderRadius(SpacingConstants.RADIUS_CAPSULE)
                .margin({ top: SpacingConstants.SPACE_CARD })
                .onClick(() => {
                  this.handleCreate();
                })
            }
            .width('100%')
            .padding(SpacingConstants.SPACE_CARD_PADDING)
            .backgroundColor(ColorConstants.BG_CARD)
            .borderRadius(SpacingConstants.RADIUS_CARD)

            Column() {
              this.sectionTitle('批量导入', '每行一个账号，字段用逗号或空格分隔')

              TextArea({ placeholder: IMPORT_EXAMPLE, text: this.importText })
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_MAIN)
                .placeholderColor(ColorConstants.TEXT_WEAK)
                .caretColor(ColorConstants.PRIMARY)
                .height(SpacingConstants.HEIGHT_TEXTAREA * 2)
                .backgroundColor(ColorConstants.BG_PAGE)
                .border({ width: SpacingConstants.LINE_WIDTH, color: ColorConstants.LINE })
                .borderRadius(SpacingConstants.RADIUS_INPUT)
                .padding(SpacingConstants.SPACE_CARD_PADDING)
                .width('100%')
                .margin({ top: SpacingConstants.SPACE_CARD })
                .onChange((value: string) => {
                  this.importText = value;
                })

              Text('格式：账号 姓名 密码 角色 学校 学院 班级（学校缺省南宁学院，学院/班级可空）')
                .fontSize(FontConstants.FONT_SMALL)
                .fontColor(ColorConstants.TEXT_WEAK)
                .width('100%')
                .margin({ top: SpacingConstants.SPACE_ITEM })

              if (this.importResult !== '') {
                Text(this.importResult)
                  .fontSize(FontConstants.FONT_AUX)
                  .fontColor(this.importResult.indexOf('失败 0 条') >= 0 ?
                    ColorConstants.SUCCESS : ColorConstants.DANGER)
                  .width('100%')
                  .margin({ top: SpacingConstants.SPACE_ITEM })
              }

              Button('开始导入')
                .width('100%')
                .height(SpacingConstants.HEIGHT_BUTTON)
                .fontSize(FontConstants.FONT_BODY)
                .fontWeight(FontWeight.Medium)
                .fontColor(ColorConstants.TEXT_ON_PRIMARY)
                .backgroundColor(ColorConstants.PRIMARY)
                .borderRadius(SpacingConstants.RADIUS_CAPSULE)
                .margin({ top: SpacingConstants.SPACE_CARD })
                .onClick(() => {
                  this.handleImport();
                })
            }
            .width('100%')
            .padding(SpacingConstants.SPACE_CARD_PADDING)
            .backgroundColor(ColorConstants.BG_CARD)
            .borderRadius(SpacingConstants.RADIUS_CARD)

            Column() {
              this.sectionTitle('账号列表', '共 ' + this.users.length.toString() + ' 个账号，可启用/禁用')

              if (this.isWide) {
                GridRow({
                  columns: 2,
                  gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
                }) {
                  ForEach(this.users, (user: User) => {
                    GridCol({ span: 1 }) {
                      this.userCard(user)
                    }
                  }, (user: User) => `${user.id}-${user.enabled}`)
                }
                .width('100%')
                .margin({ top: SpacingConstants.SPACE_CARD })
              } else {
                ForEach(this.users, (user: User, index: number) => {
                  Column() {
                    this.userRow(user)

                    if (index < this.users.length - 1) {
                      Divider()
                        .color(ColorConstants.LINE)
                    }
                  }
                  .width('100%')
                }, (user: User) => `${user.id}-${user.enabled}`)
              }
            }
            .width('100%')
            .padding(SpacingConstants.SPACE_CARD_PADDING)
            .backgroundColor(ColorConstants.BG_CARD)
            .borderRadius(SpacingConstants.RADIUS_CARD)
          }
          .width('100%')
          .constraintSize({ maxWidth: this.isWide ? 840 : 10000 })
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

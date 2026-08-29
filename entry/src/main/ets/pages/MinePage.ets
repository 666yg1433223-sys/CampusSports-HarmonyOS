import { common } from '@kit.AbilityKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { AppConstants } from '../common/theme/AppConstants';
import { Logger } from '../common/utils/Logger';
import { AuthService } from '../service/AuthService';
import { User } from '../model/User';

const MINE_TAG: string = 'MinePage';
const PROFILE_REFRESH_KEY: string = 'profileRefreshVersion';

/**
 * 我的 Tab 页面：显示当前用户信息，提供退出登录。
 */
@Component
export struct MinePage {
  @State userName: string = '';
  @State userRole: string = '';
  @State versionTapCount: number = 0;
  @State showTestEntry: boolean = false;
  @StorageProp(PROFILE_REFRESH_KEY) @Watch('onProfileRefresh') profileRefreshVersion: number = 0;

  aboutToAppear(): void {
    this.loadCurrentUser();
  }

  private onProfileRefresh(): void {
    this.loadCurrentUser();
  }

  private async loadCurrentUser(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      if (user !== null) {
        this.userName = user.name;
        this.userRole = user.role;
      }
    } catch (err) {
      Logger.error(MINE_TAG, `Load current user failed: ${JSON.stringify(err)}`);
    }
  }

  private async handleLogout(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await AuthService.logout(context);
      this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
      Logger.info(MINE_TAG, 'Logged out, back to login page.');
    } catch (err) {
      Logger.error(MINE_TAG, `Logout failed: ${JSON.stringify(err)}`);
    }
  }

  /** 底部版本号连击：管理员累计 5 次后显示测试数据入口，学生端不生效。 */
  private handleVersionTap(): void {
    if (this.userRole !== User.ROLE_ADMIN) {
      return;
    }
    this.versionTapCount++;
    if (this.versionTapCount >= AppConstants.TEST_ENTRY_TAP_COUNT) {
      this.showTestEntry = true;
    }
  }

  private openTestData(): void {
    this.getUIContext().getRouter().pushUrl({ url: 'pages/TestDataPage' });
  }

  private getRoleLabel(role: string): string {
    if (role === User.ROLE_ADMIN) {
      return '管理员';
    }
    if (role === User.ROLE_TEACHER) {
      return '教师（可录比分）';
    }
    return '学生';
  }

  @Builder
  menuRow(title: string, action: () => void) {
    Row() {
      Text(title)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_MAIN)
        .layoutWeight(1)

      Text('›')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontColor(ColorConstants.TEXT_WEAK)
    }
    .width('100%')
    .height(SpacingConstants.HEIGHT_INPUT)
    .onClick(() => {
      action();
    })
  }

  build() {
    Column() {
      Scroll() {
        Column() {
          Row() {
            Text('我的')
              .fontSize(FontConstants.FONT_TITLE_LARGE)
              .fontWeight(FontWeight.Bold)
              .fontColor(ColorConstants.TEXT_MAIN)
          }
          .width('100%')
          .padding({
            left: SpacingConstants.SPACE_PAGE,
            right: SpacingConstants.SPACE_PAGE,
            top: SpacingConstants.SPACE_GROUP,
            bottom: SpacingConstants.SPACE_CARD
          })

          Row({ space: SpacingConstants.SPACE_CARD }) {
            Text(this.userName === '' ? '?' : this.userName.substring(0, 1))
              .width(SpacingConstants.LOGO_SIZE)
              .height(SpacingConstants.LOGO_SIZE)
              .textAlign(TextAlign.Center)
              .fontSize(FontConstants.FONT_TITLE)
              .fontWeight(FontWeight.Bold)
              .fontColor(ColorConstants.TEXT_ON_PRIMARY)
              .backgroundColor(ColorConstants.PRIMARY)
              .borderRadius(SpacingConstants.RADIUS_LOGO)

            Column({ space: SpacingConstants.SPACE_ITEM }) {
              Text(this.userName === '' ? '未登录' : this.userName)
                .fontSize(FontConstants.FONT_CARD_TITLE)
                .fontWeight(FontWeight.Medium)
                .fontColor(ColorConstants.TEXT_MAIN)

              Text(this.getRoleLabel(this.userRole))
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_SUB)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)
          .margin({
            left: SpacingConstants.SPACE_PAGE,
            right: SpacingConstants.SPACE_PAGE
          })

          Column() {
            Row() {
              Text('个人资料')
                .fontSize(FontConstants.FONT_BODY)
                .fontColor(ColorConstants.TEXT_MAIN)
                .layoutWeight(1)

              Text('›')
                .fontSize(FontConstants.FONT_CARD_TITLE)
                .fontColor(ColorConstants.TEXT_WEAK)
            }
            .width('100%')
            .height(SpacingConstants.HEIGHT_INPUT)
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/ProfilePage' });
            })

            Divider()
              .color(ColorConstants.LINE)
              .margin({
                left: SpacingConstants.SPACE_CARD_PADDING,
                right: SpacingConstants.SPACE_CARD_PADDING
              })

            Row() {
              Text('设置')
                .fontSize(FontConstants.FONT_BODY)
                .fontColor(ColorConstants.TEXT_MAIN)
                .layoutWeight(1)

              Text('›')
                .fontSize(FontConstants.FONT_CARD_TITLE)
                .fontColor(ColorConstants.TEXT_WEAK)
            }
            .width('100%')
            .height(SpacingConstants.HEIGHT_INPUT)
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/SettingsPage' });
            })
          }
          .width('100%')
          .padding({
            left: SpacingConstants.SPACE_CARD_PADDING,
            right: SpacingConstants.SPACE_CARD_PADDING
          })
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)
          .margin({
            left: SpacingConstants.SPACE_PAGE,
            right: SpacingConstants.SPACE_PAGE,
            top: SpacingConstants.SPACE_CARD
          })

      if (this.userRole === User.ROLE_STUDENT) {
        Column() {
          this.menuRow('我的赛程', (): void => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/MySchedulePage' });
          })
        }
        .width('100%')
        .padding({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING
        })
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_CARD)
        .margin({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_PAGE,
          top: SpacingConstants.SPACE_CARD
        })
      }

      if (this.userRole === User.ROLE_ADMIN) {
        Column() {
          Row() {
            Text('赛事管理')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminEventPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          Row() {
            Text('场地管理')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminVenuePage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          Row() {
            Text('报名审核')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminAuditPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          Row() {
            Text('参赛名单')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminRosterPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          Row() {
            Text('数据统计')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/StatsPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          Row() {
            Text('操作日志')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminLogPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          Row() {
            Text('数据备份/恢复')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/BackupPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          Row() {
            Text('成绩导出')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/ExportPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          Row() {
            Text('账号管理')
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)

            Text('›')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_INPUT)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminUserPage' });
          })

        }
        .width('100%')
        .padding({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING
        })
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_CARD)
          .margin({
            left: SpacingConstants.SPACE_PAGE,
            right: SpacingConstants.SPACE_PAGE,
            top: SpacingConstants.SPACE_CARD
          })
      }

      if (this.userRole === User.ROLE_TEACHER) {
        Column() {
          this.menuRow('赛事管理（只读）', (): void => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminEventPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          this.menuRow('报名审核（只读）', (): void => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminAuditPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          this.menuRow('参赛名单', (): void => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminRosterPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          this.menuRow('数据统计', (): void => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/StatsPage' });
          })

          Divider()
            .color(ColorConstants.LINE)
            .margin({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })

          this.menuRow('比赛结果', (): void => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/ResultPage' });
          })
        }
        .width('100%')
        .padding({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING
        })
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_CARD)
        .margin({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_PAGE,
          top: SpacingConstants.SPACE_CARD
        })
      }

      Button('退出登录')
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_ON_PRIMARY)
        .backgroundColor(ColorConstants.DANGER)
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .margin({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_PAGE,
          top: SpacingConstants.SPACE_GROUP
        })
        .onClick(() => {
          this.handleLogout();
        })

          if (this.showTestEntry) {
            Row() {
              Text('测试数据')
                .fontSize(FontConstants.FONT_BODY)
                .fontColor(ColorConstants.TEXT_MAIN)
                .layoutWeight(1)

              Text('›')
                .fontSize(FontConstants.FONT_CARD_TITLE)
                .fontColor(ColorConstants.TEXT_WEAK)
            }
            .width('100%')
            .height(SpacingConstants.HEIGHT_INPUT)
            .padding({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING
            })
            .backgroundColor(ColorConstants.BG_CARD)
            .borderRadius(SpacingConstants.RADIUS_CARD)
            .margin({
              left: SpacingConstants.SPACE_PAGE,
              right: SpacingConstants.SPACE_PAGE,
              bottom: SpacingConstants.SPACE_CARD
            })
            .onClick(() => {
              this.openTestData();
            })
          }

          Text(AppConstants.VERSION)
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_WEAK)
            .margin({ bottom: SpacingConstants.SPACE_CARD })
            .onClick(() => {
              this.handleVersionTap();
            })
        }
        .width('100%')
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}

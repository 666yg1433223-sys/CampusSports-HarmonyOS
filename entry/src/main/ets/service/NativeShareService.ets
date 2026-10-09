import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { EventDisplayUtil } from '../common/utils/EventDisplayUtil';
import { Logger } from '../common/utils/Logger';
import { Event } from '../model/Event';
import { User } from '../model/User';
import { AuthService } from './AuthService';
import { EventService } from './EventService';

const SHARE_TAG: string = 'NativeShareService';
const EXPORT_DIR_REL: string = 'documents/exports';

/** 系统分享：用户在系统面板中选择目标，面板关闭不代表已发送。 */
export class NativeShareService {
  public static async shareEvent(context: common.UIAbilityContext, eventId: number): Promise<string> {
    try {
      const user: User | null = await AuthService.getCurrentUser(context);
      if (user === null || !user.enabled) {
        return '请先登录后分享赛事';
      }
      const event: Event | null = await EventService.getEventDetail(context, eventId);
      if (event === null) {
        return '赛事不存在或已被删除';
      }
      const data: systemShare.SharedData = new systemShare.SharedData({
        utd: utd.UniformDataType.PLAIN_TEXT,
        title: event.name,
        content: NativeShareService.buildEventText(event)
      });
      await NativeShareService.showPanel(context, data);
      return '';
    } catch (err) {
      return NativeShareService.getErrorMessage(err as BusinessError);
    }
  }

  public static async shareResultsFile(context: common.UIAbilityContext, filePath: string): Promise<string> {
    try {
      const user: User | null = await AuthService.getCurrentUser(context);
      if (!AuthService.isAdmin(user) || user === null || !user.enabled) {
        return '仅管理员可以分享成绩文件';
      }
      if (!(await NativeShareService.isExportFile(context, filePath))) {
        return '成绩文件不可用，请重新导出';
      }
      const data: systemShare.SharedData = new systemShare.SharedData({
        utd: utd.UniformDataType.COMMA_SEPARATED_VALUES_TEXT,
        uri: fileUri.getUriFromPath(filePath)
      });
      await NativeShareService.showPanel(context, data);
      return '';
    } catch (err) {
      return NativeShareService.getErrorMessage(err as BusinessError);
    }
  }

  private static buildEventText(event: Event): string {
    const lines: Array<string> = [
      event.name,
      `赛事状态：${EventDisplayUtil.getStatusLabel(event.status)}`,
      `开始时间：${event.startTime === '' ? '未设置' : event.startTime}`,
      `结束时间：${event.endTime === '' ? '未设置' : event.endTime}`,
      `报名截止：${event.registerDeadline === '' ? '未设置' : event.registerDeadline}`
    ];
    if (event.genderGroup !== '') {
      lines.push(`性别组：${event.genderGroup}`);
    }
    if (event.description !== '') {
      lines.push(`赛事说明：${event.description}`);
    }
    if (event.rule !== '') {
      lines.push(`比赛规则：${event.rule}`);
    }
    return lines.join('\n');
  }

  private static async isExportFile(context: common.UIAbilityContext, filePath: string): Promise<boolean> {
    const exportDir: string = `${context.filesDir}/${EXPORT_DIR_REL}`;
    const prefix: string = `${exportDir}/`;
    if (!filePath.startsWith(prefix)) {
      return false;
    }
    const fileName: string = filePath.substring(prefix.length);
    if (fileName === '' || fileName.includes('/') || fileName.includes('\\') ||
      fileName.includes('\u0000') || !fileName.toLowerCase().endsWith('.csv')) {
      return false;
    }
    if (!(await fs.access(filePath))) {
      return false;
    }
    const documentsStat: fs.Stat = await fs.lstat(`${context.filesDir}/documents`);
    const directoryStat: fs.Stat = await fs.lstat(exportDir);
    const fileStat: fs.Stat = await fs.lstat(filePath);
    return documentsStat.isDirectory() && !documentsStat.isSymbolicLink() &&
      directoryStat.isDirectory() && !directoryStat.isSymbolicLink() &&
      fileStat.isFile() && !fileStat.isSymbolicLink();
  }

  private static async showPanel(context: common.UIAbilityContext, data: systemShare.SharedData): Promise<void> {
    const controller: systemShare.ShareController = new systemShare.ShareController(data);
    // show() 完成只说明面板已拉起；保持按钮忙状态，直到用户关闭面板。
    await new Promise<void>((resolve, reject) => {
      const onDismiss = (): void => {
        NativeShareService.removeDismissListener(controller, onDismiss);
        resolve();
      };
      controller.on('dismiss', onDismiss);
      controller.show(context, {
        selectionMode: systemShare.SelectionMode.SINGLE,
        previewMode: systemShare.SharePreviewMode.DETAIL
      }).catch((error: BusinessError): void => {
        NativeShareService.removeDismissListener(controller, onDismiss);
        reject(error);
      });
    });
  }

  private static removeDismissListener(controller: systemShare.ShareController, callback: () => void): void {
    try {
      controller.off('dismiss', callback);
    } catch (err) {
      Logger.warn(SHARE_TAG, `Remove share listener failed: ${JSON.stringify(err)}`);
    }
  }

  private static getErrorMessage(error: BusinessError): string {
    Logger.error(SHARE_TAG, `Open share panel failed: ${error.code}, ${error.message}`);
    if (error.code === 1003702002) {
      return '分享内容过长，请精简赛事说明后重试';
    }
    if (error.code === 801 || error.code === 1003702001) {
      return '当前设备暂不支持分享此内容';
    }
    return '无法打开系统分享，请稍后重试';
  }
}

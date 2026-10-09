import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Logger } from '../common/utils/Logger';
import { DBHelper } from '../data/DBHelper';
import { RemoteGateway } from '../data/RemoteGateway';
import { EntryRouteService } from './EntryRouteService';
import { NotificationService } from './NotificationService';
import { LiveViewService } from './LiveViewService';

const BACKUP_TAG: string = 'BackupService';
const BACKUP_DIR_REL: string = 'documents/backups';

/** 备份文件信息（页面列表展示用）。 */
export class BackupFileInfo {
  public fileName: string = '';
  public filePath: string = '';
  public size: number = 0;
  public modifyTime: string = '';
}

/** 备份/恢复结果：success 是否成功、message 提示、fileName/filePath 供页面展示。 */
export class BackupResult {
  public success: boolean = false;
  public message: string = '';
  public fileName: string = '';
  public filePath: string = '';
}

/**
 * 数据备份/恢复服务（整库文件方案，仅管理员入口）：
 * - 备份：先关闭数据库连接，再把 CampusSports.db 完整复制到应用文档目录 documents/backups；
 * - 恢复：关闭连接后删除当前库与 -wal/-shm，从备份文件复制回来再重新打开；
 * - 不做增量备份、不做云备份。
 */
export class BackupService {
  public static async backup(context: common.Context): Promise<BackupResult> {
    const result: BackupResult = new BackupResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '此功能备份本机演示数据，请先切换到“本机演示”';
      return result;
    }
    try {
      await DBHelper.getInstance().init(context);
      const backupDir: string = BackupService.getBackupDir(context);
      await BackupService.ensureDir(backupDir);
      const fileName: string = `CampusSports_${BackupService.buildTimestamp()}.db`;
      const filePath: string = `${backupDir}/${fileName}`;
      await DBHelper.getInstance().closeStore();
      try {
        await fs.copyFile(DBHelper.getInstance().getDatabaseFilePath(context), filePath);
      } finally {
        await DBHelper.getInstance().init(context);
      }
      result.success = true;
      result.fileName = fileName;
      result.filePath = filePath;
      result.message = `备份成功：${fileName}`;
      Logger.info(BACKUP_TAG, `Backup saved: ${filePath}`);
    } catch (err) {
      Logger.error(BACKUP_TAG, `Backup failed: ${JSON.stringify(err)}`);
      result.message = '备份失败，请稍后重试';
    }
    return result;
  }

  /**
   * 列出全部备份文件（按文件名倒序），供备份页展示与恢复选择。
   */
  public static async listBackups(context: common.Context): Promise<Array<BackupFileInfo>> {
    const result: Array<BackupFileInfo> = [];
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return result;
    }
    try {
      const backupDir: string = BackupService.getBackupDir(context);
      await BackupService.ensureDir(backupDir);
      const names: Array<string> = await fs.listFile(backupDir);
      for (const name of names) {
        if (!name.endsWith('.db')) {
          continue;
        }
        const filePath: string = `${backupDir}/${name}`;
        const stat = await fs.stat(filePath);
        const info: BackupFileInfo = new BackupFileInfo();
        info.fileName = name;
        info.filePath = filePath;
        info.size = stat.size;
        info.modifyTime = BackupService.formatTime(stat.mtime);
        result.push(info);
      }
      result.sort((a: BackupFileInfo, b: BackupFileInfo): number => {
        return a.fileName < b.fileName ? 1 : (a.fileName > b.fileName ? -1 : 0);
      });
    } catch (err) {
      Logger.error(BACKUP_TAG, `List backups failed: ${JSON.stringify(err)}`);
    }
    return result;
  }

  /**
   * 从指定备份文件恢复：覆盖当前数据库（调用方页面必须已二次确认）。
   */
  public static async restore(context: common.Context, fileName: string): Promise<BackupResult> {
    const result: BackupResult = new BackupResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '此功能恢复本机演示数据，请先切换到“本机演示”';
      return result;
    }
    let notificationEpoch: number = -1;
    try {
      const backupPath: string = `${BackupService.getBackupDir(context)}/${fileName}`;
      if (!(await fs.access(backupPath))) {
        result.message = '备份文件不存在';
        return result;
      }
      await DBHelper.getInstance().init(context);
      const dbPath: string = DBHelper.getInstance().getDatabaseFilePath(context);
      const clearingNotifications: Promise<boolean> = NotificationService.beginDataRestore();
      notificationEpoch = NotificationService.getSessionEpoch();
      if (!await clearingNotifications) {
        result.message = '未能清理旧通知，尚未恢复数据，请稍后重试';
        return result;
      }
      EntryRouteService.clearForLogout();
      await LiveViewService.stop(context);
      await DBHelper.getInstance().closeStore();
      try {
        await BackupService.removeIfExists(`${dbPath}-wal`);
        await BackupService.removeIfExists(`${dbPath}-shm`);
        await BackupService.removeIfExists(dbPath);
        await fs.copyFile(backupPath, dbPath);
      } finally {
        await DBHelper.getInstance().init(context);
      }
      result.success = true;
      result.fileName = fileName;
      result.filePath = backupPath;
      result.message = `恢复成功：${fileName}`;
      Logger.info(BACKUP_TAG, `Restored from ${backupPath}`);
    } catch (err) {
      Logger.error(BACKUP_TAG, `Restore failed: ${JSON.stringify(err)}`);
      result.message = '恢复失败，请稍后重试';
    } finally {
      if (notificationEpoch >= 0) {
        EntryRouteService.clearForLogout();
        await NotificationService.endDataRestore(context, notificationEpoch);
      }
    }
    return result;
  }

  private static getBackupDir(context: common.Context): string {
    return `${context.filesDir}/${BACKUP_DIR_REL}`;
  }

  private static async ensureDir(dirPath: string): Promise<void> {
    if (!(await fs.access(dirPath))) {
      await fs.mkdir(dirPath, true);
    }
  }

  private static async removeIfExists(path: string): Promise<void> {
    if (await fs.access(path)) {
      await fs.unlink(path);
    }
  }

  private static buildTimestamp(): string {
    const now: Date = new Date();
    const pad = (value: number): string => (value < 10 ? `0${value}` : `${value}`);
    return `${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}_` +
      `${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`;
  }

  private static formatTime(timestamp: number): string {
    // fs.stat 的 mtime 为秒级时间戳（10 位）；毫秒级为 13 位，统一转毫秒。
    const normalized: number = timestamp < 100000000000 ? timestamp * 1000 : timestamp;
    const date: Date = new Date(normalized);
    const pad = (value: number): string => (value < 10 ? `0${value}` : `${value}`);
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ` +
      `${pad(date.getHours())}:${pad(date.getMinutes())}`;
  }
}

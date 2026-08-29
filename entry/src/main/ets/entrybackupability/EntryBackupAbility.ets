import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit';
import { Logger } from '../common/utils/Logger';

const BACKUP_TAG: string = 'EntryBackupAbility';

/**
 * 应用备份恢复扩展。
 */
export default class EntryBackupAbility extends BackupExtensionAbility {
  async onBackup() {
    Logger.info(BACKUP_TAG, 'onBackup ok');
    await Promise.resolve();
  }

  async onRestore(bundleVersion: BundleVersion) {
    Logger.info(BACKUP_TAG, `onRestore ok ${JSON.stringify(bundleVersion)}`);
    await Promise.resolve();
  }
}

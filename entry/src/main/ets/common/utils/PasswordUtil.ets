import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

const HASH_ALGORITHM: string = 'SHA256';
const PASSWORD_SALT: string = 'CampusSports@2026';

/**
 * 密码工具：对明文密码做 SHA-256 加盐哈希，数据库中不保存明文。
 */
export class PasswordUtil {
  /**
   * 计算加盐哈希，返回小写十六进制字符串。
   */
  public static async hashPassword(password: string): Promise<string> {
    const md: cryptoFramework.Md = cryptoFramework.createMd(HASH_ALGORITHM);
    const encoder: util.TextEncoder = new util.TextEncoder();
    const input: cryptoFramework.DataBlob = {
      data: encoder.encodeInto(`${PASSWORD_SALT}${password}`)
    };
    await md.update(input);
    const digest: cryptoFramework.DataBlob = await md.digest();
    return Array.from(digest.data, (byte: number) => byte.toString(16).padStart(2, '0')).join('');
  }
}

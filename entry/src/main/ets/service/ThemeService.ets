import { common } from '@kit.AbilityKit';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Logger } from '../common/utils/Logger';

const THEME_TAG: string = 'ThemeService';
const PREFERENCES_NAME: string = 'campus_sports_preferences';
const KEY_COLOR_MODE: string = 'color_mode';

/**
 * 主题偏好服务：设置页选择结果持久化到 preferences，并在启动/切换时调用
 * setColorMode 即时生效。默认跟随系统。
 */
export class ThemeService {
  /** 跟随系统 */
  static readonly MODE_SYSTEM: string = 'system';
  /** 浅色 */
  static readonly MODE_LIGHT: string = 'light';
  /** 深色 */
  static readonly MODE_DARK: string = 'dark';

  /**
   * 读取已保存的主题模式；未保存或读取失败时返回跟随系统。
   */
  public static async getSavedColorMode(context: common.Context): Promise<string> {
    try {
      const themePreferences: preferences.Preferences =
        await preferences.getPreferences(context, PREFERENCES_NAME);
      const value: preferences.ValueType = await themePreferences.get(KEY_COLOR_MODE, ThemeService.MODE_SYSTEM);
      if (typeof value !== 'string') {
        return ThemeService.MODE_SYSTEM;
      }
      if (value !== ThemeService.MODE_LIGHT && value !== ThemeService.MODE_DARK) {
        return ThemeService.MODE_SYSTEM;
      }
      return value;
    } catch (err) {
      Logger.error(THEME_TAG, `Get saved color mode failed: ${JSON.stringify(err)}`);
      return ThemeService.MODE_SYSTEM;
    }
  }

  /**
   * 保存主题模式，并立即应用（切换即时生效）。
   */
  public static async saveAndApplyColorMode(context: common.Context, mode: string): Promise<void> {
    try {
      const themePreferences: preferences.Preferences =
        await preferences.getPreferences(context, PREFERENCES_NAME);
      await themePreferences.put(KEY_COLOR_MODE, mode);
      await themePreferences.flush();
      ThemeService.applyColorMode(context, mode);
      Logger.info(THEME_TAG, `Color mode saved and applied: ${mode}`);
    } catch (err) {
      Logger.error(THEME_TAG, `Save color mode failed: ${JSON.stringify(err)}`);
      throw new Error(`Save color mode failed: ${JSON.stringify(err)}`);
    }
  }

  /**
   * 应用启动时读取并应用已保存的主题模式。
   */
  public static async applySavedColorMode(context: common.Context): Promise<void> {
    const mode: string = await ThemeService.getSavedColorMode(context);
    ThemeService.applyColorMode(context, mode);
  }

  /**
   * 将业务模式映射为 ConfigurationConstant.ColorMode 并应用。
   */
  public static applyColorMode(context: common.Context, mode: string): void {
    let colorMode: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    if (mode === ThemeService.MODE_LIGHT) {
      colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    } else if (mode === ThemeService.MODE_DARK) {
      colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    context.getApplicationContext().setColorMode(colorMode);
  }
}

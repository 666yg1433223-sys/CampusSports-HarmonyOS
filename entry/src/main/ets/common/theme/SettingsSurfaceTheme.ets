import { AppSurface } from './AppSurface';
import { ColorConstants } from './ColorConstants';
import { FontConstants } from './FontConstants';

/** 设置页延续全局表面、语义色与标题尺寸，只保留专属分组布局。 */
export class SettingsSurfaceTheme {
  static readonly PAGE: Resource = ColorConstants.BG_PAGE;
  static readonly CARD: Resource = ColorConstants.BG_CARD;
  static readonly TEXT: Resource = ColorConstants.TEXT_MAIN;
  static readonly SECONDARY: Resource = ColorConstants.TEXT_SUB;
  static readonly ACCENT: Resource = ColorConstants.PRIMARY;
  static readonly FIELD: Resource = ColorConstants.BG_SECONDARY;
  static readonly DIVIDER: Resource = ColorConstants.LINE;
  static readonly HEADER_HEIGHT: number = AppSurface.HEADER_HEIGHT;
  static readonly BACK_SIZE: number = AppSurface.BACK_SIZE;
  static readonly BACK_TOUCH_SIZE: number = AppSurface.TOUCH_SIZE;
  static readonly TITLE_SIZE: number = AppSurface.TITLE_SIZE;
  static readonly BODY_SIZE: number = FontConstants.FONT_BODY;
  static readonly AUX_SIZE: number = FontConstants.FONT_AUX;
  static readonly ICON_SIZE: number = AppSurface.ICON_SIZE;
  static readonly GROUP_GAP: number = 16;
  static readonly ROW_HEIGHT: number = 52;
  static readonly CARD_RADIUS: number = 20;
  static readonly FIELD_RADIUS: number = 16;
  static readonly SHEET_MAX_WIDTH: number = 480;
  static readonly CONTENT_MAX_WIDTH: number = 960;
}

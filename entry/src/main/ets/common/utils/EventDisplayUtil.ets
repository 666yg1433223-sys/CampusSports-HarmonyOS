import { ColorConstants } from '../theme/ColorConstants';
import { Event } from '../../model/Event';
import { EventItem } from '../../model/EventItem';
import { SportFormatPolicy } from './SportFormatPolicy';

/**
 * 赛事展示工具：把数据库枚举值转换为界面文案/颜色。
 * 文案统一在此维护，避免多个页面各写一套。
 */
export class EventDisplayUtil {
  public static getStatusLabel(status: string): string {
    if (status === Event.STATUS_REGISTERING) {
      return '报名中';
    }
    if (status === Event.STATUS_NOT_STARTED) {
      return '未开始';
    }
    if (status === Event.STATUS_CLOSED) {
      return '已截止';
    }
    if (status === Event.STATUS_ONGOING) {
      return '进行中';
    }
    if (status === Event.STATUS_FINISHED) {
      return '已结束';
    }
    return '未知状态';
  }

  public static getStatusColor(status: string): ResourceColor {
    if (status === Event.STATUS_REGISTERING) {
      return ColorConstants.PRIMARY;
    }
    if (status === Event.STATUS_NOT_STARTED || status === Event.STATUS_FINISHED) {
      return ColorConstants.TEXT_WEAK;
    }
    if (status === Event.STATUS_CLOSED) {
      return ColorConstants.WARNING;
    }
    if (status === Event.STATUS_ONGOING) {
      return ColorConstants.SUCCESS;
    }
    return ColorConstants.TEXT_WEAK;
  }

  public static getItemTypeLabel(type: string): string {
    if (type === EventItem.TYPE_TEAM) {
      return '团体项目';
    }
    return '个人项目';
  }

  public static getItemLimitText(item: EventItem): string {
    if (item.formatCode !== '') {
      return SportFormatPolicy.rosterLabel(item);
    }
    if (item.type === EventItem.TYPE_TEAM) {
      return `上限 ${item.maxParticipants} 队，每队 ${item.teamSizeLimit} 人`;
    }
    return `上限 ${item.maxParticipants} 人`;
  }
}

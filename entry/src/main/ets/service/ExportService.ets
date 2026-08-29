import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { Logger } from '../common/utils/Logger';
import { Event } from '../model/Event';
import { Schedule } from '../model/Schedule';
import { EventService } from './EventService';
import { EventRanking, RankingMatchView, ResultService } from './ResultService';
import { RegistrationService, RosterItem } from './RegistrationService';

const EXPORT_TAG: string = 'ExportService';
const EXPORT_DIR_REL: string = 'documents/exports';

/** 成绩导出结果：success 是否成功、message 提示、fileName/filePath 供页面展示。 */
export class ExportResult {
  public success: boolean = false;
  public message: string = '';
  public fileName: string = '';
  public filePath: string = '';
}

/**
 * 成绩导出服务（仅管理员入口，只读）：
 * 复用 ResultService 的排名/赛果查询，把指定赛事的项目、参赛队伍/姓名、名次、比分/结果
 * 导出为 UTF-8(BOM) CSV 文件，保存到应用文档目录 documents/exports。
 */
export class ExportService {
  public static async exportEventResults(context: common.Context, eventId: number): Promise<ExportResult> {
    const result: ExportResult = new ExportResult();
    try {
      const event: Event | null = await EventService.getEventDetail(context, eventId);
      if (event === null) {
        result.message = '赛事不存在';
        return result;
      }
      const allRankings: Array<EventRanking> = await ResultService.getFinishedEventItemRankings(context);
      const rankings: Array<EventRanking> = allRankings.filter((item: EventRanking): boolean =>
        item.eventId === eventId && item.matches.length > 0);
      if (rankings.length === 0) {
        result.message = '暂无成绩可导出';
        return result;
      }

      const roster: Array<RosterItem> = await RegistrationService.getRosterItems(context, eventId, 0, '');
      const csvText: string = ExportService.buildCsv(event, rankings, roster);
      const exportDir: string = `${context.filesDir}/${EXPORT_DIR_REL}`;
      await ExportService.ensureDir(exportDir);
      const fileName: string = `成绩导出_${eventId}_${ExportService.buildTimestamp()}.csv`;
      const filePath: string = `${exportDir}/${fileName}`;
      await ExportService.writeFile(filePath, csvText);

      result.success = true;
      result.fileName = fileName;
      result.filePath = filePath;
      result.message = `导出成功：${fileName}`;
      Logger.info(EXPORT_TAG, `Exported event ${eventId} results to ${filePath}`);
    } catch (err) {
      Logger.error(EXPORT_TAG, `Export failed: ${JSON.stringify(err)}`);
      result.message = '导出失败，请稍后重试';
    }
    return result;
  }

  private static buildCsv(event: Event, rankings: Array<EventRanking>, roster: Array<RosterItem>): string {
    const lines: Array<string> = [];
    lines.push(`赛事名称,${ExportService.escapeCsv(event.name)}`);
    lines.push('赛事状态,已结束');
    lines.push(`导出时间,${ExportService.buildTimestampText()}`);
    for (const ranking of rankings) {
      const itemRoster: Array<RosterItem> = roster.filter((item: RosterItem): boolean =>
        item.eventItemId === ranking.eventItemId);
      lines.push('');
      lines.push(`项目名称,${ExportService.escapeCsv(ranking.eventItemName)}`);
      lines.push('排名表');
      lines.push('名次,项目,参赛队伍/姓名,比分/结果');
      if (ranking.champion !== null) {
        lines.push(ExportService.buildRankRow('冠军', itemRoster, ranking.champion.teamId, ranking.champion.teamName));
      }
      if (ranking.runnerUp !== null) {
        lines.push(ExportService.buildRankRow('亚军', itemRoster, ranking.runnerUp.teamId, ranking.runnerUp.teamName));
      }
      for (const third of ranking.thirdPlaceTeams) {
        lines.push(ExportService.buildRankRow('并列季军', itemRoster, third.teamId, third.teamName));
      }
      lines.push('');
      lines.push('全部比赛结果');
      lines.push('轮次,项目,队伍A,队伍B,比分,结果');
      for (const match of ranking.matches) {
        lines.push(ExportService.buildMatchRow(itemRoster, match));
      }
    }

    const csv: string = lines.join('\r\n') + '\r\n';
    // 加 BOM，保证 Excel/表格工具打开中文不乱码。
    return `\uFEFF${csv}`;
  }

  private static buildRankRow(rank: string, roster: Array<RosterItem>,
    teamId: number, teamName: string): string {
    const itemName: string = ExportService.findItemName(roster, teamId);
    return `${rank},${ExportService.escapeCsv(itemName)},${ExportService.escapeCsv(teamName)},-`;
  }

  private static buildMatchRow(roster: Array<RosterItem>, match: RankingMatchView): string {
    const itemNameA: string = ExportService.findItemNameByTeamName(roster, match.teamAName);
    const itemNameB: string = ExportService.findItemNameByTeamName(roster, match.teamBName);
    const itemName: string = itemNameA !== '' ? itemNameA : itemNameB;
    const scoreText: string = match.scoreA === null || match.scoreB === null ?
      '未录入' : `${match.scoreA}:${match.scoreB}`;
    const resultText: string = match.scoreA === null || match.scoreB === null ?
      (match.status === Schedule.STATUS_FINISHED ? '已完赛' : '待赛') :
      (match.scoreA > match.scoreB ? `${match.teamAName}胜` :
        (match.scoreA < match.scoreB ? `${match.teamBName}胜` : '平局'));
    return `${match.round},${ExportService.escapeCsv(itemName)},${ExportService.escapeCsv(match.teamAName)},` +
      `${ExportService.escapeCsv(match.teamBName)},${scoreText},${ExportService.escapeCsv(resultText)}`;
  }

  private static findItemName(roster: Array<RosterItem>, teamId: number): string {
    for (const item of roster) {
      if (item.teamId === teamId && item.itemName !== '') {
        return item.itemName;
      }
    }
    return '';
  }

  private static findItemNameByTeamName(roster: Array<RosterItem>, teamName: string): string {
    for (const item of roster) {
      if (item.teamName === teamName && item.itemName !== '') {
        return item.itemName;
      }
    }
    return '';
  }

  private static escapeCsv(value: string): string {
    if (value.indexOf(',') >= 0 || value.indexOf('"') >= 0 || value.indexOf('\n') >= 0) {
      return `"${value.replace(/"/g, '""')}"`;
    }
    return value;
  }

  private static async ensureDir(dirPath: string): Promise<void> {
    if (!(await fs.access(dirPath))) {
      await fs.mkdir(dirPath, true);
    }
  }

  private static async writeFile(filePath: string, content: string): Promise<void> {
    const file = await fs.open(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    try {
      await fs.write(file.fd, content);
    } finally {
      await fs.close(file.fd);
    }
  }

  private static buildTimestamp(): string {
    const now: Date = new Date();
    const pad = (value: number): string => (value < 10 ? `0${value}` : `${value}`);
    return `${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}_` +
      `${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`;
  }

  private static buildTimestampText(): string {
    const now: Date = new Date();
    const pad = (value: number): string => (value < 10 ? `0${value}` : `${value}`);
    return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())} ` +
      `${pad(now.getHours())}:${pad(now.getMinutes())}`;
  }
}

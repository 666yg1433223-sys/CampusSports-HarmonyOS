import { FormExtensionAbility, formBindingData, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { Event } from '../model/Event';
import { Registration } from '../model/Registration';
import { DBHelper } from '../data/DBHelper';
import { EventDao } from '../data/EventDao';
import { RegistrationDao } from '../data/RegistrationDao';
import { ScheduleDao } from '../data/ScheduleDao';

const FORM_TAG: string = 'EntryFormAbility';
const FORM_IDENTITY_KEY: string = 'ohos.extra.param.key.form_identity';

/** 卡片展示数据：进行中赛事/报名中赛事/已排赛程/待审核报名/更新时间。 */
class FormOverviewData {
  public ongoingCount: string = '0';
  public registeringCount: string = '0';
  public scheduleCount: string = '0';
  public pendingCount: string = '0';
  public updatedAt: string = '--:--';
}

/**
 * 桌面服务卡片：展示赛事概览（进行中/报名中赛事、已排赛程、待审核报名）。
 * 数据全部复用现有 DAO 查询，不绕过业务数据层。
 */
export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const formId: string = EntryFormAbility.readFormId(want);
    this.loadDataAndUpdate(formId);
    return formBindingData.createFormBindingData(EntryFormAbility.buildDefaultData());
  }

  onUpdateForm(formId: string): void {
    this.loadDataAndUpdate(formId);
  }

  private async loadDataAndUpdate(formId: string): Promise<void> {
    try {
      await DBHelper.getInstance().init(this.context);
      const eventDao: EventDao = new EventDao();
      const ongoingEvents = await eventDao.findByStatus(Event.STATUS_ONGOING);
      const registeringEvents = await eventDao.findByStatus(Event.STATUS_REGISTERING);
      const scheduleCount: number = await new ScheduleDao().countScheduled();
      const pendingCount: number = await new RegistrationDao().countByStatus(Registration.STATUS_PENDING);
      const data: FormOverviewData = new FormOverviewData();
      data.ongoingCount = `${ongoingEvents.length}`;
      data.registeringCount = `${registeringEvents.length}`;
      data.scheduleCount = `${scheduleCount}`;
      data.pendingCount = `${pendingCount}`;
      data.updatedAt = DateTimeUtil.currentMinuteText().substring(11);
      await formProvider.updateForm(formId, formBindingData.createFormBindingData(data));
      Logger.info(FORM_TAG, `Form data updated, formId=${formId}, ongoing=${data.ongoingCount}, ` +
        `registering=${data.registeringCount}, schedule=${data.scheduleCount}, pending=${data.pendingCount}`);
    } catch (err) {
      Logger.error(FORM_TAG, `Load form data failed: ${JSON.stringify(err)}`);
    }
  }

  private static readFormId(want: Want): string {
    const parameters: Record<string, Object> | undefined = want.parameters;
    if (parameters === undefined) {
      return '';
    }
    const formIdValue: Object | undefined = parameters[FORM_IDENTITY_KEY];
    return typeof formIdValue === 'string' ? formIdValue : '';
  }

  private static buildDefaultData(): FormOverviewData {
    const data: FormOverviewData = new FormOverviewData();
    data.updatedAt = '--:--';
    return data;
  }
}

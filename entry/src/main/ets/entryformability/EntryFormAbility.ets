import { FormExtensionAbility, formBindingData } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { WidgetService } from '../service/WidgetService';

/** 系统卡片生命周期转发给服务层，扩展不直接读取数据库。 */
export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    return WidgetService.addForm(this.context, want);
  }

  onUpdateForm(formId: string): void {
    WidgetService.refreshOne(this.context, formId);
  }

  onRemoveForm(formId: string): void {
    WidgetService.removeForm(this.context, formId);
  }
}

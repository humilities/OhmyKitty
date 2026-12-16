import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { HostStore } from '../model/HostStore';
import { ProjectStore } from '../model/ProjectStore';

interface WidgetPayload {
  hostCount: number;
  projectCount: number;
  recentHostName: string;
  recentHostAddr: string;
  recentProjectName: string;
  recentProjectDir: string;
}

/**
 * UX-5: HarmonyOS Desktop Service Card (FormExtensionAbility).
 * Surfaces recent project/host summary directly on the home screen for 1-tap resume.
 */
export default class EntryFormAbility extends FormExtensionAbility {
  private buildPayload(): WidgetPayload {
    let hostCount = 0;
    let projectCount = 0;
    let recentHostName = '点击快速连主机';
    let recentHostAddr = 'SSH / Mosh · PQ-SSH';
    let recentProjectName = 'OhmyKitty 工作台';
    let recentProjectDir = '长按添加 2×4 卡片';

    try {
      const hostStore = new HostStore(this.context);
      const hosts = hostStore.list();
      hostCount = hosts.length;
      if (hosts.length > 0) {
        const pinned = hosts.find((h) => h.pinned === true) ?? hosts[0];
        recentHostName = pinned.name;
        recentHostAddr = `${pinned.username}@${pinned.host}:${pinned.port}`;
      }
      const projStore = new ProjectStore(this.context);
      const projs = projStore.listProjects();
      projectCount = projs.length;
      if (projs.length > 0) {
        recentProjectName = projs[0].name;
        recentProjectDir = projs[0].workDir || '~';
      }
    } catch (_) {
      // Fallback safely to static card defaults
    }

    return {
      hostCount: hostCount,
      projectCount: projectCount,
      recentHostName: recentHostName,
      recentHostAddr: recentHostAddr,
      recentProjectName: recentProjectName,
      recentProjectDir: recentProjectDir
    };
  }

  onAddForm(want: Want): formBindingData.FormBindingData {
    return formBindingData.createFormBindingData(this.buildPayload());
  }

  onCastToNormalForm(formId: string): void {
    // no-op
  }

  onUpdateForm(formId: string): void {
    // Updated via host app or manual refresh
  }

  onFormEvent(formId: string, message: string): void {
    // Handled via router postCardAction
  }

  onRemoveForm(formId: string): void {
    // no-op
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }
}

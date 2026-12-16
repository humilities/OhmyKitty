import { display } from '@kit.ArkUI';

export type DeviceFormFactor = 'phone_portrait' | 'phone_landscape' | 'foldable_unfolded' | 'fold_hover' | 'tablet_desktop';

export interface SafePaddingConfig {
  topPx: number;
  sidePx: number;
}

export interface ResponsiveLayoutMetrics {
  formFactor: DeviceFormFactor;
  label: string;
  isWideMultiPane: boolean;
  isFoldHover: boolean;
  drawerWidthPercent: string;
  drawerMaxWidthVp: number;
  dockWidthPercent: string;
  dockMaxWidthVp: number;
  modalMaxWidthVp: number;
}

/**
 * Sprint 4E + UX-5: Multi-Form-Factor & Foldable 3-State Responsive Layout Engine for HarmonyOS NEXT.
 * Adapts smoothly across Bar Phones (portrait/landscape), Foldables (folded / half-folded hover / unfolded),
 * and Tablets / MatePad / Free-Multi-Window desktop mode without hardcoding device models.
 */
export class DeviceLayout {
  public static isDeviceHalfFolded(): boolean {
    try {
      if (!display.isFoldable()) {
        return false;
      }
      return display.getFoldStatus() === display.FoldStatus.FOLD_STATUS_HALF_FOLDED;
    } catch (_) {
      return false;
    }
  }

  static classify(widthVp: number, heightVp: number, forceHover: boolean = false): DeviceFormFactor {
    if (forceHover || DeviceLayout.isDeviceHalfFolded()) {
      return 'fold_hover';
    }
    if (widthVp >= 840 && heightVp >= 520) {
      return 'tablet_desktop';
    }
    if (widthVp >= 600 && heightVp >= 540) {
      return 'foldable_unfolded';
    }
    if (widthVp > heightVp) {
      return 'phone_landscape';
    }
    return 'phone_portrait';
  }

  static metricsFor(widthVp: number, heightVp: number, forceHover: boolean = false): ResponsiveLayoutMetrics {
    const ff = DeviceLayout.classify(widthVp, heightVp, forceHover);
    switch (ff) {
      case 'fold_hover':
        return {
          formFactor: ff,
          label: '折叠悬停触控模式',
          isWideMultiPane: true,
          isFoldHover: true,
          drawerWidthPercent: '82%',
          drawerMaxWidthVp: 580,
          dockWidthPercent: '92%',
          dockMaxWidthVp: 740,
          modalMaxWidthVp: 540,
        };
      case 'tablet_desktop':
        return {
          formFactor: ff,
          label: 'MatePad / 大屏多窗',
          isWideMultiPane: true,
          isFoldHover: false,
          drawerWidthPercent: '62%',
          drawerMaxWidthVp: 660,
          dockWidthPercent: '76%',
          dockMaxWidthVp: 860,
          modalMaxWidthVp: 620,
        };
      case 'foldable_unfolded':
        return {
          formFactor: ff,
          label: '折叠屏展开',
          isWideMultiPane: true,
          isFoldHover: false,
          drawerWidthPercent: '78%',
          drawerMaxWidthVp: 580,
          dockWidthPercent: '86%',
          dockMaxWidthVp: 740,
          modalMaxWidthVp: 560,
        };
      case 'phone_landscape':
        return {
          formFactor: ff,
          label: '手机横屏',
          isWideMultiPane: false,
          isFoldHover: false,
          drawerWidthPercent: '74%',
          drawerMaxWidthVp: 540,
          dockWidthPercent: '90%',
          dockMaxWidthVp: 680,
          modalMaxWidthVp: 520,
        };
      default:
        return {
          formFactor: ff,
          label: '手机竖屏',
          isWideMultiPane: false,
          isFoldHover: false,
          drawerWidthPercent: '92%',
          drawerMaxWidthVp: 500,
          dockWidthPercent: '90%',
          dockMaxWidthVp: 640,
          modalMaxWidthVp: 460,
        };
    }
  }
}

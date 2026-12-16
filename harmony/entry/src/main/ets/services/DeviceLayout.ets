export type DeviceFormFactor = 'phone_portrait' | 'phone_landscape' | 'foldable_unfolded' | 'tablet_desktop';

export interface SafePaddingConfig {
  topPx: number;
  sidePx: number;
}

export interface ResponsiveLayoutMetrics {
  formFactor: DeviceFormFactor;
  label: string;
  isWideMultiPane: boolean;
  drawerWidthPercent: string;
  drawerMaxWidthVp: number;
  dockWidthPercent: string;
  dockMaxWidthVp: number;
  modalMaxWidthVp: number;
}

/**
 * Sprint 4E: Multi-Form-Factor Responsive Layout Engine for HarmonyOS NEXT.
 * Adapts smoothly across Bar Phones (portrait/landscape), Foldables (unfolded Mate X),
 * and Tablets / MatePad / Free-Multi-Window desktop mode without hardcoding device models.
 */
export class DeviceLayout {
  static classify(widthVp: number, heightVp: number): DeviceFormFactor {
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

  static metricsFor(widthVp: number, heightVp: number): ResponsiveLayoutMetrics {
    const ff = DeviceLayout.classify(widthVp, heightVp);
    switch (ff) {
      case 'tablet_desktop':
        return {
          formFactor: ff,
          label: 'MatePad / 大屏多窗',
          isWideMultiPane: true,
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
          drawerWidthPercent: '92%',
          drawerMaxWidthVp: 500,
          dockWidthPercent: '90%',
          dockMaxWidthVp: 640,
          modalMaxWidthVp: 460,
        };
    }
  }
}

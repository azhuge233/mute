/**
 * 宽形态门（需求 F18 / 设计 §2.7.10，批 #74 / #75）：当前形态是否「折叠屏展开态或平板」。
 *
 * 单例 @ObservedV2：各页 build 里读 `wide`，V2 依赖跟踪在形态变化时自动重画，
 * 不需要逐页接线回调。Index 在 zoom 同一条回调（foldStatusChange / display change / onPageShow 回前台）里写它，
 * 同源同时机——宽形态门与整页缩放看的是同一个形态读数。
 *
 * 直板机（不可折叠、非平板）恒为 false：「不影响直板屏设备」的前提由这道门保证，
 * 不由宽度阈值保证——手机横屏宽度也会过宽阈值，那会越过前提（用户 2026-12-23 裁定）。
 */
@ObservedV2
export class ViewportGate {
  /** 折叠屏展开态或平板 = true；折叠态、展开以外的形态、直板机 = false。 */
  @Trace wide: boolean = false;
}

/** 唯一门实例：页面只读它，Index 只写它。 */
export const viewportGate: ViewportGate = new ViewportGate();

/**
 * 宽形态内容限宽（需求 F18 / 设计 §2.7.10，批 #74）：表单类页与横幅的内容块限到与 B 的
 * 网页居中列同宽（700），宽屏下与网页列同视觉中线；窄态不限。
 */
export const WIDE_CONTENT_MAX: number = 700;
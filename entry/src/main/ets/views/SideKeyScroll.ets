/**
 * 侧键滑动（设计 §2.7.8 / 需求 F13）：订阅智控键（电源键）的上下滑，驱动当前 Web 滚动。
 *
 * 能力来源：`KEYCODE_FINGERPRINT_SLIDE_UP`(3233) / `KEYCODE_FINGERPRINT_SLIDE_DOWN`(3234)，
 * API 26.0.0 起由 `inputConsumer.on('keyPressed', …)` 订阅（SDK `@ohos.multimodalInput.inputConsumer.d.ts`）。
 *
 * 三条硬约束（与设计同一口径）：
 *  1. 订阅成功即拦截系统对该键的默认响应，`off` 才恢复——所以只在「前台 + 用户开关」
 *     两条同时成立时订阅，任一不成立立刻退订（过滤总开关只管卡片藏不藏，与滑动无关）；
 *  2. 两个方向必须用两个不同回调，共用同一个回调时订阅不生效（d.ts 原文要求）；
 *  3. 键值非设备通用：不上报的设备上订阅照样成功，但永远收不到事件——所以能力态取自
 *     `supportKeysSync` 的查询结果，不取自订阅结果（设计 §2.7.8「判据与订阅的边界」）。
 *
 * 做三件事：查设备是否上报这两个键、订阅 / 退订、把一次滑动换算成 `scrollBy`。
 * 什么时候订阅由宿主按「前台 + 开关」决定；查出来的能力态放在 `state` 里给页面读。
 */
import { inputConsumer, inputDevice, KeyCode, KeyEvent } from '@kit.InputKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { webview } from '@kit.ArkWeb';
import { Haptics } from './Haptics';

const DOMAIN: number = 0x0001;
const TAG: string = 'WeiboHN';

/** 一次滑动的距离 = Web 可视高度 × 这个比例（F13：只滚一段，不做逐条翻卡）。 */
export const SIDE_KEY_STEP_RATIO: number = 0.6;
/** 滚动动画时长（ms）。 */
export const SIDE_KEY_SCROLL_MS: number = 200;
/** `KeyPressedConfig.action`：1 = 只订阅按下（SDK 定义；2 = 按下与抬起，API 21 起）。 */
const KEY_ACTION_DOWN: number = 1;
/** `scrollBy` 的「控制器未关联 Web」错误码（SDK 文档）。 */
const ERROR_CONTROLLER_NOT_ATTACHED: number = 17100001;
/** 订阅侧键所需的系统能力名（SDK 文档：SystemCapability.MultimodalInput.Input.InputConsumer）。 */
const INPUT_CONSUMER_SYSCAP: string = 'SystemCapability.MultimodalInput.Input.InputConsumer';
/** 查询侧键是否上报所需的系统能力名（SDK：SystemCapability.MultimodalInput.Input.InputDevice）。 */
const INPUT_DEVICE_SYSCAP: string = 'SystemCapability.MultimodalInput.Input.InputDevice';

/** 侧键能力三态：还没查完 / 支持 / 不支持。 */
export type SideKeySupport = 'unknown' | 'supported' | 'unsupported';

/**
 * 能力态的可观察载体（设计 §2.7.8）：查询是异步的，而 `HdsNavDestination` 的 builder 只执行一次——
 * 已推入的外观页不会因为宿主重算就重新构造，所以状态放在 `@ObservedV2` 对象上，页面读 `support`
 * 时自动跟着刷新（与 `CacheView` 同一个解法）。
 */
@ObservedV2
export class SideKeyState {
  @Trace support: SideKeySupport = 'unknown';
}

export class SideKeyScroll {
  /** 取当前控制器：Web 重建后控制器换新，所以这里存提供者、不存值。 */
  private controllerOf: () => webview.WebviewController;
  /** Web 可视高度（vp）：宿主从 `Web.onAreaChange` 记进来。 */
  private heightOf: () => number;
  /** 能力态：既是给页面看的观察对象，也是本类自己的判定依据（单一来源，不另存一份）。 */
  readonly state: SideKeyState = new SideKeyState();
  private subscribed: boolean = false;

  // 两个方向各一个回调：d.ts 要求不同按键使用不同 callback，共用一个时订阅不生效
  private onUp = (event: KeyEvent): void => {
    this.scroll(-1);
  };
  private onDown = (event: KeyEvent): void => {
    this.scroll(1);
  };

  constructor(controllerOf: () => webview.WebviewController, heightOf: () => number) {
    this.controllerOf = controllerOf;
    this.heightOf = heightOf;
  }

  /**
   * 订阅两个方向。已经在订阅中、或已判定不支持时直接返回。
   *
   * 为什么要那么在乎退订：订阅成功即拦截系统对该键的默认响应，`off` 才恢复——不退订就是替别的
   * 应用与系统吃掉一次滑动（设计 §2.7.8）。失败只记一行日志：页面按 `state.support` 决定开关是否可用。
   */
  subscribe(): void {
    if (this.subscribed || this.state.support !== 'supported') {
      // 查询没判出「支持」之前不订阅：订阅成功本身不证明设备会上报（设计 §2.7.8）
      return;
    }
    try {
      inputConsumer.on('keyPressed', {
        key: KeyCode.KEYCODE_FINGERPRINT_SLIDE_UP, action: KEY_ACTION_DOWN, isRepeat: false
      }, this.onUp);
    } catch (error) {
      this.fail(error);
      return;
    }
    try {
      inputConsumer.on('keyPressed', {
        key: KeyCode.KEYCODE_FINGERPRINT_SLIDE_DOWN, action: KEY_ACTION_DOWN, isRepeat: false
      }, this.onDown);
    } catch (error) {
      // 第二发失败：第一发已经挂上，必须就地退掉——不退的话 `unsubscribe` 会被 `subscribed` 拦下，
      // 这份按键接管在本进程里再也释放不了（设计 §2.7.8：不退订就是替别的应用与系统吃掉一次滑动）
      try {
        inputConsumer.off('keyPressed', this.onUp);
      } catch (offError) {
        const off = offError as BusinessError;
        hilog.error(DOMAIN, TAG, 'side key: rollback failed code=%{public}d', off.code);
      }
      this.fail(error);
      return;
    }
    this.subscribed = true;
    hilog.info(DOMAIN, TAG, 'side key: subscribed');
  }

  /** 订阅失败的统一记法：能力降为不支持（`801` 是能力面兑底），只留一行日志。 */
  private fail(error: Object): void {
    const err = error as BusinessError;
    this.setSupport('unsupported');
    hilog.info(DOMAIN, TAG, 'side key: subscribe failed code=%{public}d', err.code);
  }

  /** 写能力态：改观察对象，页面跟着刷新。 */
  private setSupport(next: SideKeySupport): void {
    this.state.support = next;
  }

  /**
   * 探一次能力再决定订阅（设计 §2.7.8）：开关关着也要知道设备支不支持，否则设置页那一行没有依据。
   * `keepOf` 是「现在该不该订阅」的实时判断——查询是异步的，入参那一刻的答案到返回时可能已经过期
   * （页面已隐藏、或用户把开关关了），所以这里读的是调用方的最新状态，不是快照。
   */
  async probe(keepOf: () => boolean): Promise<void> {
    await this.resolve();
    if (keepOf() && this.state.support === 'supported') {
      this.subscribe();
    } else {
      this.unsubscribe();
    }
  }

  /**
   * 查设备到底报不报这两个键（设计 §2.7.8 的能力判断）：两层 syscap → `getDeviceList` 取设备 →
   * 逐个 `supportKeysSync`，任一设备两个键都支持才算支持。只认一次；查询失败按不支持处理并记原因码。
   */
  async resolve(): Promise<void> {
    if (this.state.support !== 'unknown') {
      return;
    }
    if (!canIUse(INPUT_DEVICE_SYSCAP) || !canIUse(INPUT_CONSUMER_SYSCAP)) {
      this.setSupport('unsupported');
      hilog.info(DOMAIN, TAG, 'side key: capability=unsupported code=syscap');
      return;
    }
    try {
      const ids: Array<number> = await inputDevice.getDeviceList();
      let supported: boolean = false;
      for (const id of ids) {
        const res: Array<boolean> = inputDevice.supportKeysSync(id, [
          KeyCode.KEYCODE_FINGERPRINT_SLIDE_UP, KeyCode.KEYCODE_FINGERPRINT_SLIDE_DOWN
        ]);
        if (res[0] && res[1]) {
          supported = true;
          break;
        }
      }
      this.setSupport(supported ? 'supported' : 'unsupported');
      hilog.info(DOMAIN, TAG, 'side key: capability=%{public}s', supported ? 'supported' : 'unsupported');
    } catch (error) {
      const err = error as BusinessError;
      this.setSupport('unsupported');
      hilog.info(DOMAIN, TAG, 'side key: capability failed code=%{public}d', err.code);
    }
  }

  /** 退订并恢复系统默认响应。没订阅时是空操作。 */
  unsubscribe(): void {
    if (!this.subscribed) {
      return;
    }
    this.subscribed = false;
    // 两个方向各自退：第一个 off 抛错不能让第二个留在挂着
    try {
      inputConsumer.off('keyPressed', this.onUp);
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'side key: unsubscribe failed code=%{public}d', err.code);
    }
    try {
      inputConsumer.off('keyPressed', this.onDown);
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'side key: unsubscribe failed code=%{public}d', err.code);
    }
  }

  /** 一次滑动：`direction` 为 1 表示页面往下走，-1 表示往上走。 */
  private scroll(direction: number): void {
    const height: number = this.heightOf();
    if (height <= 0) {
      // 高度还没量到（Web 首帧前）：这次滑动丢掉，不猜一个默认高度
      return;
    }
    const delta: number = Math.round(height * SIDE_KEY_STEP_RATIO) * direction;
    try {
      this.controllerOf().scrollBy(0, delta, SIDE_KEY_SCROLL_MS);
      // 触感反馈（需求 F15）：智控键在机身侧面，屏幕滚了但手指看不到「是我按的」——
      // 这一记轻震就是这个信号。height<=0 的丢弃分支上面已经返回，那种情况不震：
      // 页面根本没动，震一下等于告诉用户「成功了」，比不震更糟。抛错的那一支也不震（同理）
      Haptics.sideKey();
    } catch (error) {
      const err = error as BusinessError;
      if (err.code !== ERROR_CONTROLLER_NOT_ATTACHED) {
        hilog.error(DOMAIN, TAG, 'side key: scroll failed code=%{public}d', err.code);
      }
    }
  }
}

import { vibrator } from '@kit.SensorServiceKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'WeiboHN';

/**
 * 四档预置效果（设计 §8「触感反馈」/ 需求 F15）。用系统预置效果而不是固定时长：
 * `VibratePreset` 与系统整体振感风格一致，且不用维护一张各机型强度表。
 *
 * 四档在手指上要分得开——这是用户能「听懂」震动的前提。全用一档只会让人觉得手机在抖，
 * 分不出发生了什么：
 *  - `soft`    轻点，用于「收到了」（长按识别成功、左滑到位）
 *  - `success` 有节奏的确认，用于规则真的落表
 *  - `failure` 与 success 明显不同的「不对」，只给写盘失败
 *  - `hard`    一记沉的，给不可逆的删除确认与智控键滑动
 *
 * `EFFECT_NOTICE_*` 三档是 API 18 才补的语义化效果（soft/hard/sharp 是 API 12 的强弱档）。
 * 本项目 `compatibleSdkVersion` 是 `6.1.0(23)`，三档都在范围内。
 */
const EFFECT_SOFT: string = 'haptic.effect.soft';
const EFFECT_HARD: string = 'haptic.effect.hard';
const EFFECT_SUCCESS: string = 'haptic.notice.success';
/** 注意是 `fail` 不是 `failure`——SDK 原文如此。 */
const EFFECT_FAILURE: string = 'haptic.notice.fail';

/**
 * 智控键连滑的最小间隔（ms）：侧键是物理键，想翻三段就滑三下，每次一记会变成一路嗡嗡。
 * 窗口内只给第一下「我收到你按了」的信号。
 */
const SIDE_KEY_INTERVAL_MS: number = 100;

/**
 * 触感反馈（需求 F15 / 设计 §8）：全应用唯一的振动出口。
 *
 * 为什么要这一层：`vibrator` 的调用要管三件事——读开关、查设备支持、吞掉所有异常。
 * 五处调用点各写一遍就是五份 try/catch 与五份检测逻辑，迟早走样。
 *
 * **设备不支持不是用户的错**：`isSupportEffectSync` 返回假、或 `startVibration` 抛错，
 * 一律静默——不弹提示、不降级成其它档、不写用户可见文案。唯一留下的是 hilog 一行错误码。
 *
 * **跟随系统设置**：`usage` 按真实场景填（触屏操作 `touch`、物理按键 `physicalFeedback`），
 * 系统「触感反馈」总开关关掉时应用自动安静。不取 `alarm` 那类绕过用户设置的值。
 */
export class Haptics {
  /**
   * 总开关的读取函数：由宿主在启动时绑定到 `store.settings.hapticFeedback`。
   * 默认返回真——绑定之前调用（不该发生）只是一次振动，不会崩。
   */
  private static enabledOf: () => boolean = () => true;
  /** 支持性缓存：一次查询一次结果，系统能力不会在运行中变。 */
  private static supportCache: Map<string, boolean> = new Map<string, boolean>();
  /** 上一次智控键震动的时刻（ms）：节流用。0 = 从未震过。 */
  private static lastSideKeyAt: number = 0;

  /** 宿主绑定总开关。`enabledOf` 每次触发时现读，配置改了不必重新绑定。 */
  static bind(enabledOf: () => boolean): void {
    Haptics.enabledOf = enabledOf;
  }

  /**
   * 一次振动的统一出口：读开关 → 查支持 → 下发 → 吞异常。
   * `effectId` 与 `usage` 由各档自己给，这里不猜。
   */
  private static fire(effectId: string, usage: vibrator.Usage): void {
    if (!Haptics.enabledOf()) {
      return;
    }
    if (!Haptics.supported(effectId)) {
      return;
    }
    try {
      vibrator.startVibration({ type: 'preset', effectId: effectId }, { usage: usage })
        .catch((error: BusinessError) => {
          // 只留错误码：振不了是设备能力问题，不该进用户可见提示（需求 F10 也不让原文进日志）
          hilog.info(DOMAIN, TAG, 'haptic skipped code=%{public}d', error.code);
        });
    } catch (error) {
      const err = error as BusinessError;
      hilog.info(DOMAIN, TAG, 'haptic failed code=%{public}d', err.code);
    }
  }

  /** 设备是否支持这个效果：查一次记一次。查询本身抛错按不支持处理。 */
  private static supported(effectId: string): boolean {
    const cached: boolean | undefined = Haptics.supportCache.get(effectId);
    if (cached !== undefined) {
      return cached;
    }
    let ok: boolean = false;
    try {
      ok = vibrator.isSupportEffectSync(effectId);
    } catch (error) {
      const err = error as BusinessError;
      hilog.info(DOMAIN, TAG, 'haptic probe failed code=%{public}d', err.code);
      ok = false;
    }
    Haptics.supportCache.set(effectId, ok);
    return ok;
  }

  /** 轻点：长按识别成功、左滑露出到位。 */
  static tap(): void {
    Haptics.fire(EFFECT_SOFT, 'touch');
  }

  /** 落锤：删除确认的确认键，不可逆动作用最重的一档。 */
  static heavy(): void {
    Haptics.fire(EFFECT_HARD, 'touch');
  }

  /** 成功：规则真的落表了。 */
  static success(): void {
    Haptics.fire(EFFECT_SUCCESS, 'touch');
  }

  /** 失败：只给写盘失败（系统级），不给空词 / 重复这类输入问题。 */
  static failure(): void {
    Haptics.fire(EFFECT_FAILURE, 'touch');
  }

  /**
   * 智控键滑动：`hard` + `physicalFeedback`（侧键是物理按键，不是触屏操作），带 100ms 节流。
   *
   * **为什么不是 `soft`**：初版按「手指贴着侧键、感知阈值远低于隔口袋」推了 soft，
   * 2026-12-10 在 Pura X View 实机上一记都感觉不到——那台设备上 soft 传不到指尖。
   * `hard` 是「较沉重、频率居中」的那一档，隔着机身仍有分量。
   *
   * 与删除确认同档不矛盾：两者都是「你按了、我收到了」的实打实一记；
   * 删除确认靠上下文（红底按钮 + 确认框）分辨，不靠震动强弱分辨。
   */
  static sideKey(): void {
    const now: number = Date.now();
    if (now - Haptics.lastSideKeyAt < SIDE_KEY_INTERVAL_MS) {
      return;
    }
    // 时间戳只在真发出振动之后推进（评审第 4 条）：写在 `fire()` 之前的话，
    // 开关关闭或设备不支持时它照样走，节流状态被一次没发生的振动消耗掉，
    // 与字段注释「上一次智控键震动的时刻」不符
    if (!Haptics.enabledOf() || !Haptics.supported(EFFECT_HARD)) {
      return;
    }
    Haptics.lastSideKeyAt = now;
    Haptics.fire(EFFECT_HARD, 'physicalFeedback');
  }
}

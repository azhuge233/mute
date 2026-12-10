import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Haptics } from './Haptics';

const DOMAIN: number = 0x0001;
const TAG: string = 'WeiboHN';

/**
 * 一条 toast。宿主与设置页两个文件都用它：`promptAction` 的取值、失败分支与日志点只写一份，
 * 免得三处各写一遍出错码。失败只留错误码，不把提示文案写进日志。
 */
export function showToast(ui: UIContext, message: Resource): void {
  try {
    ui.getPromptAction().showToast({ message: message });
  } catch (error) {
    const err = error as BusinessError;
    hilog.error(DOMAIN, TAG, 'toast failed: %{public}d %{public}s', err.code, err.message);
  }
}

/**
 * 「保存失败」：toast + 失败震动（需求 F15 / 设计 §8）。
 *
 * 为什么单独成形：写盘失败是唯一「用户以为成功了、实际没成」的路径，而那一瞬间界面上的 toast
 * 可能正被卡片或浮层遮住——多给一记可分辨的振动，是这一种失败唯一不能被漏掉的通道。
 *
 * 空词 / 重复 / 超长不走这里：那是用户自己输入的问题，震一下像在责备他的操作；toast 说清就够了。
 */
export function showSaveFailedToast(ui: UIContext): void {
  Haptics.failure();
  showToast(ui, $r('app.string.toast_save_failed'));
}

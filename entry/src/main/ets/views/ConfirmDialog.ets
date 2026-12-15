import { promptAction, UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Haptics } from './Haptics';

const DOMAIN: number = 0x0001;
const TAG: string = 'WeiboHN';

/** 删除类二次确认的入参（设计 §8「删除确认」/ A37）：由调用方给出标题、正文、确认文案与回调。 */
export interface ConfirmDialogOptions {
  /** 标题：点明对象（「删除账号？」这一类）。 */
  title: ResourceStr;
  /** 正文：写影响范围或具体条目（关键词原文 / 作者昵称或 uid）。 */
  message: ResourceStr;
  /** 确认钮文案：不给则落「删除」；「清空全部规则」那处传「确定」。 */
  confirmText?: ResourceStr;
  /** 点确认之后要做的事（调用方负责真正的删除）。 */
  onConfirm: () => void;
}

/**
 * 删除类二次确认（设计 §8「删除确认」/ A37 / D48）：走鸿蒙系统默认弹窗（`getPromptAction().showDialog`）。
 *
 * 用户 2026-12-15 裁定：所有弹窗都要是系统默认样式，并保留原有配色。系统弹窗的按钮只有文字、
 * 文字色与 `primary` 三字段（没有底色字段），所以确认钮保留警告色（`app.color.action_delete_bg` 红字），
 * 取消钮用系统默认色（`sys.color.ohos_id_color_text_primary_activated`，SDK 声明的默认文字色）。
 * 两钮都不设 `primary`：多钮未设 `primary` 时 Enter 不触发任何一枚（SDK 原文），避免键盘误触不可逆动作。
 *
 * 确认（`result.index === 1`）时先给最重一档振动（需求 F15）：六处确认（关键词 / 作者 / 组合屏蔽 /
 * 组合关键字 / 账号删除与清空全部规则）共用这里，不可逆动作用最重的一档；取消不震——取消什么也没做。
 */
export function showConfirmDialog(ui: UIContext, options: ConfirmDialogOptions): void {
  ui.getPromptAction().showDialog({
    title: options.title,
    message: options.message,
    buttons: [
      { text: $r('app.string.common_cancel'), color: $r('sys.color.ohos_id_color_text_primary_activated') },
      {
        text: options.confirmText !== undefined ? options.confirmText : $r('app.string.common_delete'),
        color: $r('app.color.action_delete_bg')
      }
    ]
  })
    .then((result: promptAction.ShowDialogSuccessResponse) => {
      if (result.index === 1) {
        Haptics.heavy();
        options.onConfirm();
      }
    })
    .catch((error: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'confirm dialog failed: %{public}d %{public}s', error.code, error.message);
    });
}

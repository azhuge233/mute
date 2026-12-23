import { bundleManager, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FONT_BODY, FONT_HINT } from '../../theme/TypeScale';
import { ACTION_VIEW_DATA } from '../LongPressActions';
import { viewportGate, WIDE_CONTENT_MAX } from '../../store/ViewportGate';
import { PADDING_H, ROW_HEIGHT } from './SettingsRow';

const DOMAIN: number = 0x0001;
const TAG: string = 'WeiboHN';
const PADDING_V: number = 8;
/** 源码与反馈仓库（需求 F17 / 设计 §2.7.9）：关于页链接行点击交系统浏览器打开。 */
const REPO_URL: string = 'https://github.com/azhuge233/mute';

/**
 * 关于子页（需求 F6 第七组，设计 §2.7.5）：应用名、版本号、作者。
 *
 * 三处取值各有来源：应用名取模块字符串 `EntryAbility_label`（与标题栏同一个 MUTE，不新建第二条文案）；
 * 版本号读 bundle 信息，读失败留空并记错误码，不编一个版本号顶上；作者是编译期常量
 * `settings_about_author`（与 `AppScope/app.json5` 的 vendor 同值），不读 bundle。
 *
 * 改版删掉两行：包名（内部标识，不值得占一行界面）与「仅自用，不分发、不上架」。
 */
@ComponentV2
export struct AboutPage {
  @Local version: string = '';

  aboutToAppear(): void {
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.version = info.versionName;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'bundle info read failed: %{public}d %{public}s', err.code, err.message);
    }
  }

  @Builder
  infoRow(label: Resource, value: ResourceStr) {
    Row() {
      Text(label)
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.title_text'))
        .layoutWeight(1)
      Text(value)
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
    }
    .width('100%')
    .height(ROW_HEIGHT)
  }

  /**
   * 仓库链接行点击（需求 F17）：交系统浏览器打开公开仓库；打不开记错误码并 toast，不静默。
   */
  private openRepo(): void {
    try {
      const host = this.getUIContext().getHostContext();
      // 与 LongPressActions.openLink 同口径：上下文缺席先判、记固定文案，再走 startAbility
      if (host === undefined) {
        hilog.error(DOMAIN, TAG, 'host context unavailable: repo link not opened');
        this.getUIContext().getPromptAction().showToast({ message: $r('app.string.toast_link_failed') });
        return;
      }
      const context = host as common.UIAbilityContext;
      // startAbility 返回 promise：拒绝（如无浏览器可开）走 .catch，与 LongPressActions.openLink 同口径
      context.startAbility({ action: ACTION_VIEW_DATA, uri: REPO_URL })
        .catch((error: BusinessError) => {
          hilog.error(DOMAIN, TAG, 'open repo failed: %{public}d %{public}s', error.code, error.message);
          this.getUIContext().getPromptAction().showToast({ message: $r('app.string.toast_link_failed') });
        });
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'open repo failed: %{public}d %{public}s', err.code, err.message);
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.toast_link_failed') });
    }
  }

  build() {
    Scroll() {
      // Stack 的 Top = 上中：限宽内容块水平居中、与 B 的网页居中列同中线（需求 F18，批 #74）；
      // Scroll 的 align 枚举没有顶中组合，水平居中交给 Stack
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          this.infoRow($r('app.string.settings_about_app'), $r('app.string.EntryAbility_label'))
          this.infoRow($r('app.string.settings_about_version'), this.version)
          this.infoRow($r('app.string.settings_about_author_label'), $r('app.string.settings_about_author'))
          // 源码与反馈行（需求 F17 / 设计 §2.7.9）：整行可点，点击经系统浏览器打开公开仓库。
          Row() {
            Text($r('app.string.settings_about_repo_label'))
              .fontSize(FONT_BODY)
              .fontColor($r('app.color.title_text'))
              .layoutWeight(1)
            Text($r('app.string.settings_about_repo_value'))
              .fontSize(FONT_HINT)
              .fontColor($r('app.color.link_text'))
              // 只点地址文本才跳转（用户 2026-12-23 反馈）：标签与行内空白不触发
              .onClick(() => {
                this.openRepo();
              })
          }
          .width('100%')
          .height(ROW_HEIGHT)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        // 宽形态单列适配（需求 F18 / 设计 §2.7.10，批 #74）：内容块限宽与 B 的网页居中列同中线；窄态不限
        .constraintSize({ maxWidth: viewportGate.wide ? WIDE_CONTENT_MAX : '100%' })
        .padding({
          left: PADDING_H,
          right: PADDING_H,
          top: PADDING_V,
          bottom: ROW_HEIGHT
        })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .backgroundColor($r('app.color.page_bg'))
  }
}

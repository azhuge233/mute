import { FONT_BODY } from '../theme/TypeScale';
import { PADDING_H } from './settings/SettingsRow';

/**
 * 空表提示共用件（设计 §5.4）：一行正文级文字、辅助色，垂直与水平居中。
 *
 * 四处空态与搜索零命中（关键词 / 作者 / 组合屏蔽 / 组合关键字）以及账号列表空表共用这一份形状。
 * 高度给法只有一只开关 `fillRemainder`：
 * - 默认：`height('100%')` 铺满父容器——四页把它叠在 `Stack` 上；
 * - `true`：`layoutWeight(1)` 吃掉 `Column` 的剩余高度——账号列表的空表用它，
 *   底部「新增账号」按钮因此仍贴页底。
 * 整块带 `hitTestBehavior(HitTestMode.None)`：浮层不吃手势。
 */
@ComponentV2
export struct EmptyNotice {
  @Require @Param text: ResourceStr;
  /** true：`layoutWeight(1)` 吃剩余高度（放在 `Column` 里）；false：`height('100%')` 铺满（叠在 `Stack` 上）。 */
  @Param fillRemainder: boolean = false;

  build() {
    Column() {
      Text(this.text)
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .height('100%')
    .layoutWeight(this.fillRemainder ? 1 : 0)
    .justifyContent(FlexAlign.Center)
    .padding({ left: PADDING_H, right: PADDING_H })
    .hitTestBehavior(HitTestMode.None)
  }
}

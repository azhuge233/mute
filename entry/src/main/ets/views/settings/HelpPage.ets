import { FONT_BODY, FONT_HINT } from '../../theme/TypeScale';
import { viewportGate, WIDE_CONTENT_MAX } from '../../store/ViewportGate';
import { PADDING_H, ROW_HEIGHT } from './SettingsRow';

const GAP: number = 14;
const PADDING_V: number = 16;

/**
 * 帮助子页（设计 §2.12.4 / §8，路由 `settings/help`）：三类规则各一段判据 + 一个例句，末尾一段添加方式。
 *
 * 文案的措辞见设计 §10 第 44 条（该条已收口）。每类规则后面跟一句具体例子，用次级颜色
 * （`loading_text` + `FONT_HINT`）区分，不引入新颜色。
 * 六个字符串键（`help_keywords` / `help_keywords_example` / `help_authors` / `help_authors_example` /
 * `help_combos` / `help_combos_example`）加 `help_add`，不拆句、不引规则数据——这一页读不到用户的规则。
 * 入口是屏蔽规则页标题栏右上角的问号按钮，由 `SettingsRoutes.ets` 的标题栏配置给。
 */
@ComponentV2
export struct HelpPage {
  @Builder
  section(title: Resource, note: Resource) {
    Column({ space: 6 }) {
      Text(title)
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.title_text'))
        .width('100%')
      Text(note)
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Scroll() {
      // Stack 的 Top = 上中：限宽内容块水平居中、与 B 的网页居中列同中线（需求 F18，批 #74）；
      // Scroll 的 align 枚举没有顶中组合，水平居中交给 Stack
      Stack({ alignContent: Alignment.Top }) {
        Column({ space: GAP }) {
          this.section($r('app.string.help_keywords'), $r('app.string.help_keywords_example'))
          this.section($r('app.string.help_authors'), $r('app.string.help_authors_example'))
          this.section($r('app.string.help_combos'), $r('app.string.help_combos_example'))
          Text($r('app.string.help_add'))
            .fontSize(FONT_HINT)
            .fontColor($r('app.color.loading_text'))
            .width('100%')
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

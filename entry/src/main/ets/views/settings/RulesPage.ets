import { MuteStore } from '../../store/MuteStore';
import { EntryRow, PADDING_H, ROW_HEIGHT } from './SettingsRow';

const GAP: number = 8;

/**
 * 屏蔽规则入口页（需求 F6 / A51，设计 §2.7.1，路由 `settings/rules`）：
 * 四行入口——关键词 / 作者 / 组合屏蔽 / 导入导出（导入导出始终垫底），各自 push 到对应页面。
 *
 * 为什么多这一层：这四件事在语义上是一组（规则与规则数据），摆回首页会让首页超过一屏；
 * 关键词页与作者页本身各三百多行，合成一页又过长——所以只加一层入口，不动那几页。
 * 路由名由 `SettingsRoutes.ets` 映射，本页只说「要开哪一件事」，与 `SettingsHome` 同一口径。
 *
 * 帮助入口不在这里：它在标题栏右上角，由 `SettingsRoutes.ets` 的标题栏配置按路由给（§2.12.4）。
 */
@ComponentV2
export struct RulesPage {
  @Require @Param store: MuteStore;
  @Event onOpenKeywords: () => void = () => {
  };
  @Event onOpenAuthors: () => void = () => {
  };
  @Event onOpenCombos: () => void = () => {
  };
  @Event onOpenTransfer: () => void = () => {
  };

  build() {
    Scroll() {
      Column({ space: GAP }) {
        EntryRow({
          label: $r('app.string.settings_group_keywords'),
          value: $r('app.string.settings_entry_keywords_count', this.store.keywords.length),
          onTap: () => {
            this.onOpenKeywords();
          }
        })
        EntryRow({
          label: $r('app.string.settings_group_authors'),
          value: $r('app.string.settings_entry_authors_count', this.store.authors.length),
          onTap: () => {
            this.onOpenAuthors();
          }
        })
        EntryRow({
          label: $r('app.string.settings_combos'),
          value: $r('app.string.settings_entry_combos_count', this.store.combos.length),
          onTap: () => {
            this.onOpenCombos();
          }
        })
        EntryRow({
          label: $r('app.string.settings_group_transfer'),
          onTap: () => {
            this.onOpenTransfer();
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: PADDING_H,
        right: PADDING_H,
        top: PADDING_H,
        bottom: ROW_HEIGHT
      })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .backgroundColor($r('app.color.page_bg'))
  }
}

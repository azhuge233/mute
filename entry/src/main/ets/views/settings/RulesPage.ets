import { MuteStore } from '../../store/MuteStore';
import { EntryRow, PADDING_H, ROW_HEIGHT, SwitchRow } from './SettingsRow';
import { showToast } from '../Toast';

const GAP: number = 8;

/**
 * 屏蔽规则页（需求 F6 / A51，设计 §2.7.1，路由 `settings/rules`）：
 * 顶部是「启用过滤」总开关（2026-12-03 从设置首页搬来，用户裁定：开关管的就是这四类规则，
 * 与它们同屏语义闭合）；其下四行入口——关键词 / 作者 / 组合屏蔽 / 导入导出（导入导出始终垫底），各自 push 到对应页面。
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
  /** 总开关或规则变了：宿主据此推 `applyConfig` / `rescan`（与首页同一口径）。 */
  @Event onChanged: () => void = () => {
  };
  @Event onOpenKeywords: () => void = () => {
  };
  @Event onOpenAuthors: () => void = () => {
  };
  @Event onOpenCombos: () => void = () => {
  };
  @Event onOpenTransfer: () => void = () => {
  };

  private setFilterEnabled(enabled: boolean): void {
    if (!this.store.setFilterEnabled(enabled)) {
      showToast(this.getUIContext(), $r('app.string.toast_save_failed'));
      return;
    }
    this.onChanged();
  }

  @Builder
  switchBlock() {
    Column({ space: GAP }) {
      SwitchRow({
        label: $r('app.string.settings_filter_enabled'),
        desc: $r('app.string.settings_filter_enabled_desc'),
        isOn: this.store.settings.filterEnabled,
        onChange: (value: boolean) => {
          this.setFilterEnabled(value);
        }
      })
      Divider().color($r('app.color.loading_text')).opacity(0.3)
    }
    .width('100%')
  }

  build() {
    Scroll() {
      Column({ space: GAP }) {
        this.switchBlock()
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

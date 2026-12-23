import { AccountMeta } from '../../account/AccountService';
import { AccountViewState } from '../../account/AccountViewState';
import { CacheService, CacheView } from '../../data/CacheService';
import { MuteStore } from '../../store/MuteStore';
import { viewportGate } from '../../store/ViewportGate';
import { FONT_HINT, LINE_HEIGHT_HINT } from '../../theme/TypeScale';
import { EntryRow, PADDING_H, ROW_HEIGHT } from './SettingsRow';

const SECTION_GAP: number = 12;

/**
 * 五个入口指向哪一页：本页只说「要开哪一件事」，路由名与 builder 在 `SettingsRoutes.ets`。
 * 枚举定义在这里（而不是路由层）是为了让依赖只有「路由层 → 页面」一个方向，不成环。
 */
export enum SettingsTarget {
  APPEARANCE = 0,
  RULES = 1,
  ACCOUNT = 2,
  STORAGE = 3,
  ABOUT = 4
}

/**
 * 主设置页（设计 §2.7.1）：一个入口行列表——五项入口。
 *
 * 五项入口：外观与行为（颜色、强制网页深色、侧键滑动）、屏蔽规则（关键词 / 作者 / 组合 / 导入导出）、
 * 账号、存储、关于。规则三件事合为一个入口页后首页回到五项，与「一屏一层」的口径一致；
 * 本页只做显示与转发，所以不再有分组标题。过滤总开关不在本页——在屏蔽规则页顶部（2026-12-03 搬移）。
 *
 * 只做显示与动作转发：规则读写与落盘顺序在 `store/MuteStore.ets`，主题映射在 `theme/ThemeService.ets`，
 * 页面跳转由路由层（`SettingsRoutes.ets`）接。
 */
@ComponentV2
export struct SettingsHome {
  @Require @Param store: MuteStore;
  /** 账号表与活动账号：只用来在账号入口右端显示当前账号名。 */
  @Param accountView: AccountViewState = new AccountViewState();
  /** 存储入口右端那个缓存大小：与存储页读同一份（设计 §2.7.7）。 */
  @Require @Param cacheView: CacheView;
  @Event onChanged: () => void = () => {
  };
  /** 打开子页：只说要开哪一件事，路由名由 `SettingsRoutes.ets` 映射。 */
  @Event onOpen: (target: SettingsTarget) => void = (target: SettingsTarget) => {
  };

  /**
   * 进主设置页读一次（设计 §2.7.7「读数时机」三个时刻的第一个）：入口行右端要用这个数。
   * 从存储子页回来时本页不重建（设计 §2.7.3），那一次的变化由存储页写进同一个 `CacheView` 后直接重绘。
   * 不 `await`：读回来时 `CacheView` 的 `@Trace` 字段自己触发重绘，本页没有下一步要等这个数。
   */
  aboutToAppear(): void {
    CacheService.readStats(this.cacheView);
  }

  // ---- 账号名读取（设计 §2.7.4）----

  /** 账号入口右端的值：当前账号名；没保存过账号时留空，不编一个名字。 */
  private accountName(): string {
    const active: AccountMeta | undefined =
      this.accountView.accounts.find((item: AccountMeta) => item.id === this.accountView.activeId);
    return active !== undefined ? active.name : '';
  }

  @Builder
  entryBlock() {
    Column({ space: SECTION_GAP }) {
      // 宽形态双列（需求 F18 / 设计 §2.7.10，批 #74）：五项入口左右对称分列（3 / 2）；
      // 直板机与折叠态走 else 单列、零改动——门禁是折叠屏展开态，不是宽度阈值。
      if (viewportGate.wide) {
        Row({ space: SECTION_GAP }) {
          Column({ space: SECTION_GAP }) {
            this.rowAppearance()
            this.rowRules()
            this.rowAccount()
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Column({ space: SECTION_GAP }) {
            this.rowStorage()
            this.rowAbout()
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        this.rowAppearance()
        this.rowRules()
        this.rowAccount()
        this.rowStorage()
        this.rowAbout()
      }
      this.statementBlock()
    }
    .width('100%')
  }

  // ---- 五个入口行（宽形态下进左 / 右列，窄态进单列；行本体零改动）----

  @Builder
  rowAppearance() {
    // 外观与行为排第一；右端不挂值——它管三件事（颜色、强制网页深色、侧键滑动），一个颜色档代表不了整页
    EntryRow({
      label: $r('app.string.settings_appearance'),
      onTap: () => {
        this.onOpen(SettingsTarget.APPEARANCE);
      }
    })
  }

  @Builder
  rowRules() {
    // 关键词、作者、组合屏蔽、导入导出合成「屏蔽规则」一个入口（F6 / A51）：四件事是一组，首页因此回到五项
    EntryRow({
      label: $r('app.string.settings_rules'),
      onTap: () => {
        this.onOpen(SettingsTarget.RULES);
      }
    })
  }

  @Builder
  rowAccount() {
    EntryRow({
      label: $r('app.string.settings_account_manage'),
      value: this.accountName(),
      onTap: () => {
        this.onOpen(SettingsTarget.ACCOUNT);
      }
    })
  }

  @Builder
  rowStorage() {
    // 存储入口右端是当前缓存大小（设计 §2.7.1 / §2.7.7）：没取到过读数时是 `—`，不写一个默认的 `0 B`
    EntryRow({
      label: $r('app.string.settings_storage'),
      value: this.cacheView.cacheText,
      onTap: () => {
        this.onOpen(SettingsTarget.STORAGE);
      }
    })
  }

  @Builder
  rowAbout() {
    EntryRow({
      label: $r('app.string.settings_group_about'),
      onTap: () => {
        this.onOpen(SettingsTarget.ABOUT);
      }
    })
  }

  @Builder
  statementBlock() {
    // 分发声明常驻正文（需求 F17 / 设计 §2.7.9，批 #73）：跟随末项「关于」之后；
    // 无标题、辅助级字号与次级色——与入口行标题拉开层级，不喧宾夺主（用户 2026-12-23 反馈）。
    Text($r('app.string.statement_body'))
      .fontSize(FONT_HINT)
      .fontColor($r('app.color.loading_text'))
      .width('100%')
      .lineHeight(LINE_HEIGHT_HINT)
      .margin({ top: 8 })
  }

  build() {
    Scroll() {
      Column({ space: SECTION_GAP }) {
        this.entryBlock()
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

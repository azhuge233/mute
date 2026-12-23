import { MuteStore, RuleChange } from '../../store/MuteStore';
import { viewportGate } from '../../store/ViewportGate';
import { ComboRule } from '../../data/RuleData';
import { Haptics } from '../Haptics';
import { FONT_BODY, FONT_HINT } from '../../theme/TypeScale';
import { matchAuthor, RuleSearchBar, RuleSearchState } from './RuleSearch';
import { CircleAction, SWIPE_EDGE, SWIPE_END, SWIPE_GAP } from '../CircleAction';
import { showConfirmDialog } from '../ConfirmDialog';
import { EmptyNotice } from '../EmptyNotice';
import { showToast } from '../Toast';
import { PADDING_H, ROW_HEIGHT } from './SettingsRow';

const GAP: number = 8;
const PADDING_V: number = 8;
const INPUT_HEIGHT: number = 40;
const CHEVRON_SIZE: number = 20;

/**
 * 规则变更的结果 → 提示。返回 undefined = 成功。
 * `WRITE_FAILED` 那一支同时给失败振动（需求 F15）——本函数因此**有副作用**；
 * 现有调用点都会把返回值弹成 toast，两者一起出。
 */
function comboMessage(change: RuleChange): Resource | undefined {
  if (change === RuleChange.NOT_FOUND) {
    return $r('app.string.toast_rule_missing');
  }
  if (change === RuleChange.WRITE_FAILED) {
    Haptics.failure();
    return $r('app.string.toast_save_failed');
  }
  return undefined;
}

/** 一行显示什么：保存的昵称（添加时存、手动改名才改），空串退回 uid（设计 §2.12.1）。 */
function comboLabel(item: ComboRule): string {
  return item.nickname.length > 0 ? item.nickname : item.uid;
}

/** 昵称是不是「真的昵称」：存的就是 uid 时不再重复显示第二行。 */
function hasNickname(item: ComboRule): boolean {
  return item.nickname.length > 0 && item.nickname !== item.uid;
}

/**
 * 组合屏蔽的作者列表（需求 F14 / A52，设计 §2.7.1 / §2.12.4，路由 `settings/combo`）：
 * 名字（昵称或 uid）+ 作者层开关 + 右端 `chevron_right`（整行可点进该 uid 的关键字页）；
 * 左滑两个圆——编辑行内改作者名、删除走确认（正文写同时删除的关键字个数）；空表居中提示。
 *
 * 本页没有添加入口：组合规则只从两条长按入口进表（设计 §2.12.5），所以也没有撤销条。
 * 列表本体是 `List` + `ListItem`：`swipeAction` 只能挂 `ListItem`。删除走共用确认层。
 */
@ComponentV2
export struct ComboPage {
  @Require @Param store: MuteStore;
  /** 搜索态（设计 §2.7.1 修订）：放大镜在标题栏、搜索框在本页。 */
  @Require @Param search: RuleSearchState;
  @Event onChanged: () => void = () => {
  };
  /** 整行可点：进该 uid 的关键字页（路由参数是 `ComboKeywordsParam`）。 */
  @Event onOpenKeywords: (uid: string) => void = (uid: string) => {
  };

  @Local editingUid: string = '';
  @Local editText: string = '';
  /** 列表控制器：左滑动作点完要收起已展开的条目。 */
  private scroller: ListScroller = new ListScroller();
  /** 宽形态双列的两个列控制器（需求 F18 / 设计 §2.7.10，批 #74）：收起左滑要两列都收。 */
  private scrollerL: ListScroller = new ListScroller();
  private scrollerR: ListScroller = new ListScroller();

  /**
   * 进页复位搜索态：`RuleSearchState` 活在应用生命周期里（标题栏要读它）。
   * 从子页返回不复位（§2.7.1）。
   */
  aboutToAppear(): void {
    this.search.close();
  }

  /** 当前可见的条目：未搜索时全表，搜索时按昵称或 uid 过滤。 */
  private visible(): ComboRule[] {
    const key: string = this.search.key();
    if (!this.search.active || key.length === 0) {
      return this.store.combos;
    }
    const out: ComboRule[] = [];
    for (let i = 0; i < this.store.combos.length; i++) {
      const item: ComboRule = this.store.combos[i];
      if (matchAuthor(key, item.nickname, item.uid)) {
        out.push(item);
      }
    }
    return out;
  }

  private closeSwipe(): void {
    try {
      this.scroller.closeAllSwipeActions();
    } catch (error) {
      // 列表还没绑上时平台会拒（100004）：此时也没有展开的条目可收，忽略即可
    }
    try {
      this.scrollerL.closeAllSwipeActions();
    } catch (error) {
      // 窄态下宽形态的两个列表没绑上，同上一行忽略
    }
    try {
      this.scrollerR.closeAllSwipeActions();
    } catch (error) {
      // 同上一行
    }
  }

  /** 宽形态双列的分界（需求 F18）：左列取前半（向上取整）、右列取其余；窄态不用。 */
  private splitAt(): number {
    return Math.ceil(this.visible().length / 2);
  }

  private leftItems(): ComboRule[] {
    return this.visible().slice(0, this.splitAt());
  }

  private rightItems(): ComboRule[] {
    return this.visible().slice(this.splitAt());
  }

  private startEdit(item: ComboRule): void {
    this.editingUid = item.uid;
    this.editText = item.nickname;
  }

  /** 保存：空串 = 清空昵称、退回显示 uid（设计 §2.12.6），由 store 落盘、本页不另判。 */
  private commitEdit(uid: string): void {
    const text: string = this.editText;
    this.editingUid = '';
    this.editText = '';
    const change: RuleChange = this.store.combo.renameCombo(uid, text);
    const message: Resource | undefined = comboMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private remove(uid: string): void {
    const change: RuleChange = this.store.combo.removeCombo(uid);
    const message: Resource | undefined = comboMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private setEnabled(uid: string, isOn: boolean): void {
    const change: RuleChange = this.store.combo.setComboEnabled(uid, isOn);
    const message: Resource | undefined = comboMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  /**
   * 删除确认（设计 §2.12.4 / §8）：标题「删除组合规则」，正文「<名字>（<uid>）· 同时删除 N 个关键字」。
   * 个数从 store 现取，不用行里捕获的那份：词表可能在关键字页改过而本行没重建（`ForEach` 键不含词数），
   * 确认框要写的是此刻真实会删掉的数量。
   */
  private confirmRemove(item: ComboRule): void {
    const current: ComboRule | undefined = this.store.combo.comboOf(item.uid);
    const name: string = comboLabel(current !== undefined ? current : item);
    const count: number = current !== undefined ? current.keywords.length : 0;
    showConfirmDialog(this.getUIContext(), {
      title: $r('app.string.combo_delete_confirm'),
      message: $r('app.string.combo_delete_confirm_msg', name, item.uid, count),
      onConfirm: () => {
        this.remove(item.uid);
      }
    });
  }

  @Builder
  comboListItem(item: ComboRule) {
    ListItem() {
      this.comboRow(item)
    }
    .swipeAction({
      end: {
        builder: () => {
          this.swipeButtons(item)
        },
        onStateChange: (state: SwipeActionState) => {
          if (state === SwipeActionState.EXPANDED) {
            Haptics.tap();
          }
        }
      },
      edgeEffect: SwipeEdgeEffect.Spring
    })
  }

  @Builder
  editRow(item: ComboRule) {
    Column({ space: 2 }) {
      Text($r('app.string.author_rename_title'))
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
      Row({ space: GAP }) {
        TextInput({ text: this.editText, placeholder: $r('app.string.author_rename_hint') })
          .height(INPUT_HEIGHT)
          .layoutWeight(1)
          .fontSize(FONT_BODY)
          .onChange((value: string) => {
            this.editText = value;
          })
        Button($r('app.string.common_save'))
          .height(INPUT_HEIGHT)
          .fontSize(FONT_BODY)
          .onClick(() => {
            this.commitEdit(item.uid);
          })
        Button($r('app.string.common_cancel'))
          .height(INPUT_HEIGHT)
          .fontSize(FONT_BODY)
          .backgroundColor(Color.Transparent)
          .fontColor($r('app.color.title_text'))
          .onClick(() => {
            this.editingUid = '';
            this.editText = '';
          })
      }
      .width('100%')
      .height(INPUT_HEIGHT)
    }
    .width('100%')
    .padding({ top: 2, bottom: 2 })
  }

  /** 左滑两个圆（设计 §2.7.1 / §2.12.4）：编辑改作者名，删除走确认。 */
  @Builder
  swipeButtons(item: ComboRule) {
    Row({ space: SWIPE_GAP }) {
      CircleAction({
        symbol: $r('sys.symbol.square_and_pencil'),
        bg: $r('app.color.action_edit_bg'),
        text: $r('app.string.common_edit'),
        onTap: () => {
          this.closeSwipe();
          this.startEdit(item);
        }
      })
      CircleAction({
        symbol: $r('sys.symbol.trash'),
        bg: $r('app.color.action_delete_bg'),
        text: $r('app.string.common_delete'),
        onTap: () => {
          this.closeSwipe();
          this.confirmRemove(item);
        }
      })
    }
    .height(ROW_HEIGHT)
    .padding({ left: SWIPE_EDGE, right: SWIPE_END })
  }

  @Builder
  comboRow(item: ComboRule) {
    if (item.uid === this.editingUid) {
      this.editRow(item)
    } else {
      Row({ space: GAP }) {
        Column({ space: 2 }) {
          Text(comboLabel(item))
            .fontSize(FONT_BODY)
            .fontColor($r('app.color.title_text'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          // 有真昵称时才写第二行 uid；昵称就是 uid 时不重复
          if (hasNickname(item)) {
            Text(item.uid)
              .fontSize(FONT_HINT)
              .fontColor($r('app.color.loading_text'))
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        Toggle({ type: ToggleType.Switch, isOn: item.enabled })
          .onChange((isOn: boolean) => {
            this.setEnabled(item.uid, isOn);
          })
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(CHEVRON_SIZE)
          .fontColor([$r('app.color.loading_text')])
      }
      .width('100%')
      .height(ROW_HEIGHT)
      .onClick(() => {
        this.onOpenKeywords(item.uid);
      })
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (viewportGate.wide) {
        // 宽形态双列（需求 F18 / 设计 §2.7.10，批 #74）：搜索框（开时）全宽在上，
        // 列表左右对称分两个 List（左滑动作照挂每个 ListItem、两列各持一个 scroller）；
        // 直板机与折叠态走 else 单 List、零改动。
        Column({ space: GAP }) {
          if (this.search.active) {
            RuleSearchBar({ state: this.search, placeholder: $r('app.string.search_combo_placeholder') })
          }
          Row({ space: GAP }) {
            List({ space: GAP, scroller: this.scrollerL }) {
              ForEach(this.leftItems(), (item: ComboRule) => {
                this.comboListItem(item)
              }, (item: ComboRule) => item.uid + ':' + (item.enabled ? '1' : '0') + ':' + item.nickname)
            }
            .layoutWeight(1)
            .height('100%')
            .align(Alignment.Top)
            List({ space: GAP, scroller: this.scrollerR }) {
              ForEach(this.rightItems(), (item: ComboRule) => {
                this.comboListItem(item)
              }, (item: ComboRule) => item.uid + ':' + (item.enabled ? '1' : '0') + ':' + item.nickname)
            }
            .layoutWeight(1)
            .height('100%')
            .align(Alignment.Top)
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(VerticalAlign.Top)
        }
        .width('100%')
        .height('100%')
        .padding({
          left: PADDING_H,
          right: PADDING_H,
          top: PADDING_V,
          bottom: ROW_HEIGHT
        })
      } else {
        List({ space: GAP, scroller: this.scroller }) {
          if (this.search.active) {
            ListItem() {
              RuleSearchBar({ state: this.search, placeholder: $r('app.string.search_combo_placeholder') })
            }
          }
          if (this.visible().length > 0) {
            // 键里带 `enabled` 与 `nickname`：`ForEach` 对同键子节点不重建。`enabled` 管写盘失败后
            // `store.reload()` 换回旧值时 Toggle 要跟着回退；`nickname` 管手动改名与导入覆盖。
            ForEach(this.visible(), (item: ComboRule) => {
              this.comboListItem(item)
            }, (item: ComboRule) => item.uid + ':' + (item.enabled ? '1' : '0') + ':' + item.nickname)
          }
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .padding({
          left: PADDING_H,
          right: PADDING_H,
          top: PADDING_V,
          bottom: ROW_HEIGHT
        })
      }

      if (this.store.combos.length === 0) {
        EmptyNotice({ text: $r('app.string.combo_empty') })
      } else if (this.search.active && this.visible().length === 0) {
        EmptyNotice({ text: $r('app.string.search_combo_empty') })
      }

    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
}

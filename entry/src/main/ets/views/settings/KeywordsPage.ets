import { MuteStore, RuleChange } from '../../store/MuteStore';
import { viewportGate } from '../../store/ViewportGate';
import { KeywordRule, normalizeKeyword } from '../../data/RuleData';
import { Haptics } from '../Haptics';
import { FONT_BODY, FONT_HINT } from '../../theme/TypeScale';
import { CircleAction, SWIPE_EDGE, SWIPE_END, SWIPE_GAP } from '../CircleAction';
import { showConfirmDialog } from '../ConfirmDialog';
import { EmptyNotice } from '../EmptyNotice';
import { showToast } from '../Toast';
import { UndoBar } from '../UndoBar';
import { PADDING_H, ROW_HEIGHT } from './SettingsRow';
import { matchKeyword, RuleSearchBar, RuleSearchState } from './RuleSearch';

const GAP: number = 8;
const PADDING_V: number = 8;
const INPUT_HEIGHT: number = 40;

/**
 * 规则变更的结果 → 提示。返回 undefined = 成功，调用方继续走成功分支。
 *
 * 每一条失败都有自己的话：入参不合法（空、重复）与「写不进盘」不是一件事，「条目已不在表里」
 * 又是第三件——把三者都说成「保存失败」等于把不同原因记成一笔账。
 *
 * `WRITE_FAILED` 那一支除了返回文案，还给一记失败振动（需求 F15）：本函数因此**有副作用**。
 * 四处调用点都会把返回值弹成 toast，两者一起出；若写出只取返回值不弹 toast 的调用，振动仍会响。
 */
function keywordMessage(change: RuleChange): Resource | undefined {
  if (change === RuleChange.EMPTY) {
    return $r('app.string.keyword_empty');
  }
  if (change === RuleChange.DUP) {
    return $r('app.string.keyword_dup');
  }
  if (change === RuleChange.NOT_FOUND) {
    return $r('app.string.toast_rule_missing');
  }
  if (change === RuleChange.WRITE_FAILED) {
    Haptics.failure();
    return $r('app.string.toast_save_failed');
  }
  return undefined;
}

/**
 * 关键词子页（需求 F2 / F6，设计 §2.7.1 / §8）：添加框、列表（开关；左滑露出圆形编辑 / 删除按钮）、
 * 添加后 5 秒撤销条。
 *
 * 本页有搜索（设计 §2.7.1 修订版，2026-12-02）：标题栏放大镜开合搜索框，按关键词文本过滤；
 * 未搜索时列表恒显示全表。修订理由：条目上百后翻找的代价超过搜索的维护成本（原判断以「十几条」为前提）。
 *
 * 左滑（A12）：条目用 `ListItem.swipeAction` 的 `end` 侧露出两个圆形按钮（`views/CircleAction.ets`，
 * 编辑绿 / 删除红），点完调 `closeAllSwipeActions()` 收起。列表本体是 `List`：`swipeAction` 只挂在
 * `ListItem` 上，整页因此是 `List`（添加框也是列表项），不套一层 `Scroll`——嵌套滚动会把手指交给内层列表。
 *
 * 只做显示与动作转发：判空、规范化判重、落盘顺序都在 `store/MuteStore.ets`。
 */
@ComponentV2
export struct KeywordsPage {
  @Require @Param store: MuteStore;
  /** 搜索态（设计 §2.7.1 修订）：放大镜在标题栏、搜索框在本页，两份入口改同一对象。 */
  @Require @Param search: RuleSearchState;
  /** 规则变了：宿主据此推 `applyConfig` / `rescan`。 */
  @Event onChanged: () => void = () => {
  };

  @Local input: string = '';
  @Local editingId: string = '';
  @Local editText: string = '';
  @Local undoVisible: boolean = false;
  /** 撤销条令牌：每添加一次加一，浮条据此重开 5 秒（浮条不重建）。 */
  @Local undoToken: number = 0;
  /** 撤销目标：规范化之后的文本。 */
  private undoText: string = '';
  /** 列表控制器：左滑动作点完要收起已展开的条目，靠它 `closeAllSwipeActions()`（`Scroller` 没有这个方法，用 `ListScroller`）。 */
  private scroller: ListScroller = new ListScroller();
  /** 宽形态双列的两个列控制器（需求 F18 / 设计 §2.7.10，批 #74）：收起左滑要两列都收。 */
  private scrollerL: ListScroller = new ListScroller();
  private scrollerR: ListScroller = new ListScroller();

  /**
   * 进页复位搜索态：本页的 `RuleSearchState` 由宿主持有（标题栏要读它），进页即清空 = 一次全新的打开。
   * 从子页返回不复位（§2.7.1）。
   */
  aboutToAppear(): void {
    this.search.close();
  }

  /** 当前可见的条目：未搜索时全表，搜索时按关键词过滤（设计 §2.7.1 修订）。 */
  private visible(): KeywordRule[] {
    const key: string = this.search.key();
    if (!this.search.active || key.length === 0) {
      return this.store.keywords;
    }
    const out: KeywordRule[] = [];
    for (let i = 0; i < this.store.keywords.length; i++) {
      const item: KeywordRule = this.store.keywords[i];
      if (matchKeyword(key, item.text)) {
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

  private leftItems(): KeywordRule[] {
    return this.visible().slice(0, this.splitAt());
  }

  private rightItems(): KeywordRule[] {
    return this.visible().slice(this.splitAt());
  }

  private add(): void {
    const text: string = normalizeKeyword(this.input);
    const change: RuleChange = this.store.addKeyword(text);
    const message: Resource | undefined = keywordMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.input = '';
    this.onChanged();
    this.undoText = text;
    this.undoToken++;
    this.undoVisible = true;
    // 添加成功：给一记「成功」震动（需求 F15）——撤销条在底部，用户视线还在列表上
    Haptics.success();
    // 单字关键词允许，但提示可能误杀（需求 F2）
    if (text.length === 1) {
      showToast(this.getUIContext(), $r('app.string.keyword_single_char_hint'));
    }
  }

  private undo(): void {
    const text: string = this.undoText;
    this.undoVisible = false;
    this.undoText = '';
    const change: RuleChange = this.store.removeKeyword(this.store.keywordIdByText(text));
    const message: Resource | undefined = keywordMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private startEdit(item: KeywordRule): void {
    this.editingId = item.id;
    this.editText = item.text;
  }

  private commitEdit(id: string): void {
    const text: string = this.editText;
    this.editingId = '';
    this.editText = '';
    const change: RuleChange = this.store.updateKeyword(id, text);
    const message: Resource | undefined = keywordMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private remove(id: string): void {
    const change: RuleChange = this.store.removeKeyword(id);
    const message: Resource | undefined = keywordMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private setEnabled(id: string, isOn: boolean): void {
    const change: RuleChange = this.store.setKeywordEnabled(id, isOn);
    const message: Resource | undefined = keywordMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  /**
   * 删除确认（设计 §8「删除确认」/ A37）：走系统默认弹窗（共用 `views/ConfirmDialog.ets` 的 `showConfirmDialog`）——
   * 确认钮红字、取消钮系统默认色。标题点明对象（`keyword_delete_confirm`「删除关键词」，与作者页
   * `author_delete_confirm` 同形），正文是这个关键词的原文；点确认才真的删。
   */
  private confirmRemove(item: KeywordRule): void {
    showConfirmDialog(this.getUIContext(), {
      title: $r('app.string.keyword_delete_confirm'),
      message: item.text,
      onConfirm: () => {
        this.remove(item.id);
      }
    });
  }

  @Builder
  editRow(item: KeywordRule) {
    Column({ space: 2 }) {
      Text($r('app.string.keyword_edit_title'))
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
      Row({ space: GAP }) {
        TextInput({ text: this.editText, placeholder: $r('app.string.keyword_input_placeholder') })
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
            this.commitEdit(item.id);
          })
        Button($r('app.string.common_cancel'))
          .height(INPUT_HEIGHT)
          .fontSize(FONT_BODY)
          .backgroundColor(Color.Transparent)
          .fontColor($r('app.color.title_text'))
          .onClick(() => {
            this.editingId = '';
            this.editText = '';
          })
      }
      .width('100%')
      .height(INPUT_HEIGHT)
    }
    .width('100%')
    .padding({ top: 2, bottom: 2 })
  }

  /**
   * 左滑露出的两个圆形按钮（设计 §2.7.1 / §8「关键词行」）：编辑进行内编辑态，删除走确认。
   * 三档间距与圆的尺寸取自 `views/CircleAction.ets`（D28）：贴条目 20、两圆之间 12、面板右端 8。
   */
  @Builder
  swipeButtons(item: KeywordRule) {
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
  keywordRow(item: KeywordRule) {
    if (item.id === this.editingId) {
      this.editRow(item)
    } else {
      Row({ space: GAP }) {
        Text(item.text)
          .fontSize(FONT_BODY)
          .fontColor($r('app.color.title_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: item.enabled })
          .onChange((isOn: boolean) => {
            this.setEnabled(item.id, isOn);
          })
      }
      .width('100%')
      .height(ROW_HEIGHT)
    }
  }

  @Builder
  keywordListItem(item: KeywordRule) {
    ListItem() {
      this.keywordRow(item)
    }
    .swipeAction({
      end: {
        builder: () => {
          this.swipeButtons(item)
        },
        // 左滑到位（需求 F15）：从「滑着」到「露出完整面板」是一次状态跳变，
        // 用状态回调而不是偏移量——后者会在拖动过程里反复触发，变成一路嗡嗡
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
  addBlock() {
    Column({ space: GAP }) {
      Text($r('app.string.keyword_add_title'))
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
      Row({ space: GAP }) {
        TextInput({ text: this.input, placeholder: $r('app.string.keyword_input_placeholder') })
          .height(INPUT_HEIGHT)
          .layoutWeight(1)
          .fontSize(FONT_BODY)
          .onChange((value: string) => {
            this.input = value;
          })
        Button($r('app.string.settings_keywords_add'))
          .height(INPUT_HEIGHT)
          .fontSize(FONT_BODY)
          .onClick(() => {
            this.add();
          })
      }
      .width('100%')
      if (normalizeKeyword(this.input).length === 1) {
        Text($r('app.string.keyword_single_char_hint'))
          .fontSize(FONT_HINT)
          .fontColor($r('app.color.loading_text'))
          .width('100%')
      }
    }
    .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (viewportGate.wide) {
        // 宽形态双列（需求 F18 / 设计 §2.7.10，批 #74）：添加 / 搜索块全宽在上，
        // 列表左右对称分两个 List（左滑动作照挂每个 ListItem、两列各持一个 scroller）；
        // 直板机与折叠态走 else 单 List、零改动。
        Column({ space: GAP }) {
          if (this.search.active) {
            RuleSearchBar({ state: this.search, placeholder: $r('app.string.search_keyword_placeholder') })
          } else {
            this.addBlock()
          }
          Row({ space: GAP }) {
            List({ space: GAP, scroller: this.scrollerL }) {
              ForEach(this.leftItems(), (item: KeywordRule) => {
                this.keywordListItem(item)
              }, (item: KeywordRule) => item.id + ':' + (item.enabled ? '1' : '0') + ':' + item.text)
            }
            .layoutWeight(1)
            .height('100%')
            .align(Alignment.Top)
            List({ space: GAP, scroller: this.scrollerR }) {
              ForEach(this.rightItems(), (item: KeywordRule) => {
                this.keywordListItem(item)
              }, (item: KeywordRule) => item.id + ':' + (item.enabled ? '1' : '0') + ':' + item.text)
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
              RuleSearchBar({ state: this.search, placeholder: $r('app.string.search_keyword_placeholder') })
            }
          } else {
            ListItem() {
              this.addBlock()
            }
          }
          if (this.visible().length > 0) {
            // 键里带 `enabled` 与 `text`：`ForEach` 对同键子节点不重建。`enabled` 管写盘失败后
            // `store.reload()` 换回旧值时 Toggle 要跟着回退；`text` 管编辑——改一条关键词时 `id` 与
            // `enabled` 都不变，文本不进键，行就停在旧文本，编辑框也会拿旧 `item.text` 预填、
            // 再保存一次把上次编辑静默撤销
            ForEach(this.visible(), (item: KeywordRule) => {
              this.keywordListItem(item)
            }, (item: KeywordRule) => item.id + ':' + (item.enabled ? '1' : '0') + ':' + item.text)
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

      if (this.store.keywords.length === 0) {
        EmptyNotice({ text: $r('app.string.settings_keywords_empty') })
      } else if (this.search.active && this.visible().length === 0) {
        EmptyNotice({ text: $r('app.string.search_keyword_empty') })
      }

      if (this.undoVisible) {
        UndoBar({
          message: $r('app.string.toast_added_keyword'),
          token: this.undoToken,
          onUndo: () => {
            this.undo();
          },
          onExpire: () => {
            this.undoVisible = false;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
}

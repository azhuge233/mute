import { ComboAddOutcome, MuteStore, RuleChange } from '../../store/MuteStore';
import { viewportGate } from '../../store/ViewportGate';
import { ComboKeyword, ComboRule, normalizeKeyword } from '../../data/RuleData';
import { Haptics } from '../Haptics';
import { FONT_BODY, FONT_HINT } from '../../theme/TypeScale';
import { matchKeyword, RuleSearchBar, RuleSearchState } from './RuleSearch';
import { CircleAction, SWIPE_EDGE, SWIPE_END, SWIPE_GAP } from '../CircleAction';
import { showConfirmDialog } from '../ConfirmDialog';
import { EmptyNotice } from '../EmptyNotice';
import { showToast } from '../Toast';
import { PADDING_H, ROW_HEIGHT } from './SettingsRow';

const GAP: number = 8;
const PADDING_V: number = 8;
const INPUT_HEIGHT: number = 40;
const HEADER_GAP: number = 6;
/** 词长上限：与 §2.12.5 的 `KEYWORD_MAX_LENGTH`（`views/LongPressActions.ets` 里为 30）同值。 */
const WORD_MAX: number = 30;

/**
 * 规则变更的结果 → 提示。返回 undefined = 成功。
 * `WRITE_FAILED` 那一支同时给失败振动（需求 F15）——本函数因此**有副作用**；
 * 现有调用点都会把返回值弹成 toast，两者一起出。
 */
function wordMessage(change: RuleChange): Resource | undefined {
  if (change === RuleChange.EMPTY) {
    return $r('app.string.combo_keyword_empty');
  }
  if (change === RuleChange.DUP) {
    return $r('app.string.combo_keyword_dup');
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
 * 某个作者的关键字列表（需求 F14 / A52，设计 §2.7.1 / §2.12.4，路由 `settings/combo/keywords`）：
 * 表头写作者名与 uid；每行词 + 独立开关（作者层关掉时置灰、不可操作）；左滑两个圆（编辑改词 / 删除走确认）；
 * 空表居中提示；表头下方是与关键词页同形的加词块（输入框 + 按钮，落在同一个 `addComboKeyword`）。
 *
 * 加词路径共三条：两条长按入口（设计 §2.12.5）与本页的页内加词块——前者要「选中的正文」或「卡片作者」，
 * 后者给「首次由长按建出规则之后继续追加」这条场景。
 * 路由参数按 `ComboKeywordsParam` 取 uid；规则被别处删掉时按空表显示，不编作者名——此时加词块拒绝而不再建条。
 */
@ComponentV2
export struct ComboKeywordsPage {
  @Require @Param store: MuteStore;
  /** 搜索态（设计 §2.7.1 修订）：放大镜在标题栏、搜索框在本页。 */
  @Require @Param search: RuleSearchState;
  /** 要看的那个组合作者 uid（来自路由参数 `ComboKeywordsParam`）。 */
  @Require @Param uid: string;
  @Event onChanged: () => void = () => {
  };

  @Local editingText: string = '';
  @Local editText: string = '';
  /** 手动加词输入框的值（用户 2026-12-03：与关键词页同形的添加块）。 */
  @Local input: string = '';
  private scroller: ListScroller = new ListScroller();
  /** 宽形态双列的两个列控制器（需求 F18 / 设计 §2.7.10，批 #74）：收起左滑要两列都收。 */
  private scrollerL: ListScroller = new ListScroller();
  private scrollerR: ListScroller = new ListScroller();

  private combo(): ComboRule | undefined {
    return this.store.combo.comboOf(this.uid);
  }

  private words(): ComboKeyword[] {
    const rule: ComboRule | undefined = this.combo();
    return rule === undefined ? [] : rule.keywords;
  }

  /**
   * 进页复位搜索态：`RuleSearchState` 活在应用生命周期里（标题栏要读它）。
   * 从子页返回不复位（§2.7.1）——在组合页留着词进关键字页、再回来仍在。
   */
  aboutToAppear(): void {
    this.search.close();
  }

  /**
   * 手动追加一个关键字：与两条长按入口落到同一个 `addComboKeyword`，判重与规范化都在它里面。
   * 规则已被别处删掉时（本页只是空表）不再新建——页内加词的语义是「往这个作者追加」，不是复活一条已删的规则。
   */
  private addWord(): void {
    const rule: ComboRule | undefined = this.combo();
    if (rule === undefined) {
      showToast(this.getUIContext(), $r('app.string.toast_rule_missing'));
      return;
    }
    if (normalizeKeyword(this.input).length > WORD_MAX) {
      showToast(this.getUIContext(), $r('app.string.combo_keyword_too_long'));
      return;
    }
    const outcome: ComboAddOutcome = this.store.combo.addComboKeyword(this.uid, rule.nickname, this.input);
    const message: Resource | undefined = wordMessage(outcome.change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.input = '';
    this.onChanged();
    // 添加成功：与关键词页同一口径（需求 F15）
    Haptics.success();
  }

  /** 当前可见的词：未搜索时全表，搜索时按关键字过滤（组合关键字页只按词匹配，不按作者名）。 */
  private visibleWords(): ComboKeyword[] {
    const all: ComboKeyword[] = this.words();
    const key: string = this.search.key();
    if (!this.search.active || key.length === 0) {
      return all;
    }
    const out: ComboKeyword[] = [];
    for (let i = 0; i < all.length; i++) {
      const item: ComboKeyword = all[i];
      if (matchKeyword(key, item.text)) {
        out.push(item);
      }
    }
    return out;
  }

  /** 作者层开关：关掉后词层开关一律置灰（设计 §2.12.4）。 */
  private authorEnabled(): boolean {
    const rule: ComboRule | undefined = this.combo();
    return rule === undefined ? false : rule.enabled;
  }

  /** 表头第一行：保存的昵称，空串退回 uid（与组合页同一个口径）。 */
  private displayName(): string {
    const rule: ComboRule | undefined = this.combo();
    if (rule === undefined || rule.nickname.length === 0) {
      return this.uid;
    }
    return rule.nickname;
  }

  /** 表头第二行只在其昵称不是 uid 本身时出现，避免同一串写两遍。 */
  private showUidLine(): boolean {
    const rule: ComboRule | undefined = this.combo();
    return rule !== undefined && rule.nickname.length > 0 && rule.nickname !== rule.uid;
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
    return Math.ceil(this.visibleWords().length / 2);
  }

  private leftWords(): ComboKeyword[] {
    return this.visibleWords().slice(0, this.splitAt());
  }

  private rightWords(): ComboKeyword[] {
    return this.visibleWords().slice(this.splitAt());
  }

  private startEdit(text: string): void {
    this.editingText = text;
    this.editText = text;
  }

  private commitEdit(text: string): void {
    const next: string = this.editText;
    this.editingText = '';
    this.editText = '';
    const change: RuleChange = this.store.combo.updateComboKeyword(this.uid, text, next);
    const message: Resource | undefined = wordMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private setEnabled(text: string, isOn: boolean): void {
    const change: RuleChange = this.store.combo.setComboKeywordEnabled(this.uid, text, isOn);
    const message: Resource | undefined = wordMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private remove(text: string): void {
    const change: RuleChange = this.store.combo.removeComboKeyword(this.uid, text);
    const message: Resource | undefined = wordMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  /** 删除确认（设计 §2.12.4）：标题「删除关键字」，正文就是该词（`combo_keyword_delete_confirm_msg` 的 `%s`）。 */
  private confirmRemove(text: string): void {
    showConfirmDialog(this.getUIContext(), {
      title: $r('app.string.combo_keyword_delete_confirm'),
      message: $r('app.string.combo_keyword_delete_confirm_msg', text),
      onConfirm: () => {
        this.remove(text);
      }
    });
  }

  @Builder
  wordListItem(item: ComboKeyword) {
    ListItem() {
      this.wordRow(item)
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
  editRow(item: ComboKeyword) {
    Column({ space: 2 }) {
      Text($r('app.string.combo_keyword_edit_title'))
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
      Row({ space: GAP }) {
        TextInput({ text: this.editText, placeholder: $r('app.string.combo_keyword_hint') })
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
            this.commitEdit(item.text);
          })
        Button($r('app.string.common_cancel'))
          .height(INPUT_HEIGHT)
          .fontSize(FONT_BODY)
          .backgroundColor(Color.Transparent)
          .fontColor($r('app.color.title_text'))
          .onClick(() => {
            this.editingText = '';
            this.editText = '';
          })
      }
      .width('100%')
      .height(INPUT_HEIGHT)
    }
    .width('100%')
    .padding({ top: 2, bottom: 2 })
  }

  /** 左滑两个圆（设计 §2.7.1 / §2.12.4）：编辑改词，删除走确认。 */
  @Builder
  swipeButtons(item: ComboKeyword) {
    Row({ space: SWIPE_GAP }) {
      CircleAction({
        symbol: $r('sys.symbol.square_and_pencil'),
        bg: $r('app.color.action_edit_bg'),
        text: $r('app.string.common_edit'),
        onTap: () => {
          this.closeSwipe();
          this.startEdit(item.text);
        }
      })
      CircleAction({
        symbol: $r('sys.symbol.trash'),
        bg: $r('app.color.action_delete_bg'),
        text: $r('app.string.common_delete'),
        onTap: () => {
          this.closeSwipe();
          this.confirmRemove(item.text);
        }
      })
    }
    .height(ROW_HEIGHT)
    .padding({ left: SWIPE_EDGE, right: SWIPE_END })
  }

  @Builder
  wordRow(item: ComboKeyword) {
    if (item.text === this.editingText) {
      this.editRow(item)
    } else {
      Row({ space: GAP }) {
        Text(item.text)
          .fontSize(FONT_BODY)
          .fontColor($r('app.color.title_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        // 作者层关掉时整行开关置灰、不可操作（设计 §2.12.4）
        Toggle({ type: ToggleType.Switch, isOn: item.enabled })
          .enabled(this.authorEnabled())
          .onChange((isOn: boolean) => {
            this.setEnabled(item.text, isOn);
          })
      }
      .width('100%')
      .height(ROW_HEIGHT)
    }
  }

  @Builder
  headerBlock() {
    Column({ space: 2 }) {
      Text(this.displayName())
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.title_text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      if (this.showUidLine()) {
        Text(this.uid)
          .fontSize(FONT_HINT)
          .fontColor($r('app.color.loading_text'))
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ bottom: HEADER_GAP })
  }

  @Builder
  addBlock() {
    Column({ space: GAP }) {
      Text($r('app.string.combo_keyword_add_title'))
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
      Row({ space: GAP }) {
        TextInput({ text: this.input, placeholder: $r('app.string.combo_keyword_input_placeholder') })
          .height(INPUT_HEIGHT)
          .layoutWeight(1)
          .fontSize(FONT_BODY)
          .maxLength(WORD_MAX)
          .onChange((value: string) => {
            this.input = value;
          })
        Button($r('app.string.combo_keyword_add_title'))
          .height(INPUT_HEIGHT)
          .fontSize(FONT_BODY)
          .onClick(() => {
            this.addWord();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ bottom: HEADER_GAP })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (viewportGate.wide) {
        // 宽形态双列（需求 F18 / 设计 §2.7.10，批 #74）：表头 + 加词块（或搜索框）全宽在上，
        // 词表左右对称分两个 List（左滑动作照挂每个 ListItem、两列各持一个 scroller）；
        // 直板机与折叠态走 else 单 List、零改动。
        Column({ space: GAP }) {
          if (this.search.active) {
            RuleSearchBar({ state: this.search, placeholder: $r('app.string.search_combo_keyword_placeholder') })
          } else {
            Column({ space: GAP }) {
              this.headerBlock()
              this.addBlock()
            }
            .width('100%')
          }
          Row({ space: GAP }) {
            List({ space: GAP, scroller: this.scrollerL }) {
              ForEach(this.leftWords(), (item: ComboKeyword) => {
                this.wordListItem(item)
              }, (item: ComboKeyword) => item.text + ':' + (item.enabled ? '1' : '0') + ':'
                + (this.authorEnabled() ? '1' : '0'))
            }
            .layoutWeight(1)
            .height('100%')
            .align(Alignment.Top)
            List({ space: GAP, scroller: this.scrollerR }) {
              ForEach(this.rightWords(), (item: ComboKeyword) => {
                this.wordListItem(item)
              }, (item: ComboKeyword) => item.text + ':' + (item.enabled ? '1' : '0') + ':'
                + (this.authorEnabled() ? '1' : '0'))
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
              RuleSearchBar({ state: this.search, placeholder: $r('app.string.search_combo_keyword_placeholder') })
            }
          } else {
            ListItem() {
              Column({ space: GAP }) {
                this.headerBlock()
                this.addBlock()
              }
              .width('100%')
            }
          }
          if (this.visibleWords().length > 0) {
            // 键里带 `enabled`、`text` 与作者层状态：`ForEach` 对同键子节点不重建。
            // `enabled` 管写盘失败后 Toggle 回退；`text` 管编辑；作者层状态管词开关的置灰跟着变。
            ForEach(this.visibleWords(), (item: ComboKeyword) => {
              this.wordListItem(item)
            }, (item: ComboKeyword) => item.text + ':' + (item.enabled ? '1' : '0') + ':'
              + (this.authorEnabled() ? '1' : '0'))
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

      if (this.words().length === 0) {
        EmptyNotice({ text: $r('app.string.combo_keywords_empty') })
      } else if (this.search.active && this.visibleWords().length === 0) {
        EmptyNotice({ text: $r('app.string.search_combo_keyword_empty') })
      }

    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
}

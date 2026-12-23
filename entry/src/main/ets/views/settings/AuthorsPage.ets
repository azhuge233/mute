import { promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Haptics } from '../Haptics';
import { MuteStore, RuleChange } from '../../store/MuteStore';
import { viewportGate } from '../../store/ViewportGate';
import { AuthorParseResult, AuthorRule, parseAuthorInput } from '../../data/RuleData';
import { FONT_BODY, FONT_HINT } from '../../theme/TypeScale';
import { matchAuthor, RuleSearchBar, RuleSearchState } from './RuleSearch';
import { CircleAction, SWIPE_EDGE, SWIPE_END, SWIPE_GAP } from '../CircleAction';
import { showConfirmDialog } from '../ConfirmDialog';
import { EmptyNotice } from '../EmptyNotice';
import { showToast } from '../Toast';
import { UndoBar } from '../UndoBar';
import { PADDING_H, ROW_HEIGHT } from './SettingsRow';

const DOMAIN: number = 0x0001;
const TAG: string = 'WeiboHN';
const GAP: number = 8;
const PADDING_V: number = 8;
const INPUT_HEIGHT: number = 40;

/**
 * 规则变更的结果 → 提示。返回 undefined = 成功。
 * `WRITE_FAILED` 那一支同时给失败振动（需求 F15）——本函数因此**有副作用**；
 * 现有调用点都会把返回值弹成 toast，两者一起出。
 */
function authorMessage(change: RuleChange): Resource | undefined {
  if (change === RuleChange.PARSE_FAILED) {
    return $r('app.string.author_parse_failed');
  }
  if (change === RuleChange.DUP) {
    return $r('app.string.author_dup');
  }
  if (change === RuleChange.NOT_FOUND) {
    return $r('app.string.toast_rule_missing');
  }
  if (change === RuleChange.WRITE_FAILED) {
    // 写盘失败：toast + 失败震动（需求 F15）。空词 / 重复 / 已不在都不走这里
    Haptics.failure();
    return $r('app.string.toast_save_failed');
  }
  return undefined;
}

/** 一行作者显示什么：有昵称显示昵称，没有就显示 uid（命中按 uid，昵称只作显示，需求 F3）。 */
function authorLabel(item: AuthorRule): string {
  return item.nickname.length > 0 ? item.nickname : item.uid;
}

/**
 * 作者子页（需求 F3 / F6，设计 §2.7.1 / §2.7.6 / §2.12.6）：添加框（uid 或主页链接）、列表（开关；左滑露出
 * 编辑（绿）与删除（红）两个圆形按钮，编辑进入行内改名）、添加后 5 秒撤销条。
 *
 * 本页有搜索（设计 §2.7.1 修订版，2026-12-02）：标题栏放大镜开合搜索框，按昵称或 uid 过滤
 * （无昵称的条目保留在表里、可按 uid 搜中）；未搜索时列表恒显示全表。
 *
 * **左滑两个圆**（A36，2026-12-02 同步改）：作者条目与组合页一样——编辑圆只改作者名（行内输入框 +
 * 保存 / 取消；保存空串 = 清空昵称、列表退回显示 uid），删除圆走确认；两处入口一致（F14）。
 * 圆的尺寸、配色与面板三档间距与关键词页共用 `views/CircleAction.ets`。列表本体是 `List` + `ListItem`：
 * `swipeAction` 只能挂 `ListItem`，整页因此是 `List`（添加框也是列表项），不套一层 `Scroll`。
 *
 * 删除走共用确认弹窗（设计 §8「删除确认」）：与关键词页、账号列表、清空全部规则同一形。
 *
 * 添加分两步（设计 §2.4「添加作者的确认弹窗」）：`parseAuthorInput` 解析出 uid → 弹「屏蔽作者」+ uid
 * → 点确定才落盘。设置页入口没有昵称来源（纯字符串处理、不发请求），所以弹窗只显示 uid；
 * 长按卡片入口带昵称，那条在 `views/LongPressActions.ets`。
 */
@ComponentV2
export struct AuthorsPage {
  @Require @Param store: MuteStore;
  /** 搜索态（设计 §2.7.1 修订）：放大镜在标题栏、搜索框在本页。 */
  @Require @Param search: RuleSearchState;
  @Event onChanged: () => void = () => {
  };

  @Local input: string = '';
  @Local editingUid: string = '';
  @Local editText: string = '';
  @Local undoVisible: boolean = false;
  @Local undoToken: number = 0;
  /** 撤销目标：uid。 */
  private undoUid: string = '';
  /** 列表控制器：左滑动作点完要收起已展开的条目，靠它 `closeAllSwipeActions()`（`Scroller` 没有这个方法）。 */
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

  /** 当前可见的条目：未搜索时全表，搜索时按昵称或 uid 过滤（无昵称的条目可按 uid 搜中）。 */
  private visible(): AuthorRule[] {
    const key: string = this.search.key();
    if (!this.search.active || key.length === 0) {
      return this.store.authors;
    }
    const out: AuthorRule[] = [];
    for (let i = 0; i < this.store.authors.length; i++) {
      const item: AuthorRule = this.store.authors[i];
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

  private leftItems(): AuthorRule[] {
    return this.visible().slice(0, this.splitAt());
  }

  private rightItems(): AuthorRule[] {
    return this.visible().slice(this.splitAt());
  }

  private add(): void {
    const parsed: AuthorParseResult = parseAuthorInput(this.input);
    if (!parsed.ok) {
      showToast(this.getUIContext(), $r('app.string.author_parse_failed'));
      return;
    }
    if (this.store.hasAuthor(parsed.uid)) {
      showToast(this.getUIContext(), $r('app.string.author_dup'));
      return;
    }
    this.confirmAdd(parsed.uid);
  }

  /** 确认弹窗：标题「屏蔽作者」、正文只有 uid（设置页入口没有昵称来源）。 */
  private confirmAdd(uid: string): void {
    this.getUIContext().getPromptAction().showDialog({
      title: $r('app.string.author_add_title'),
      message: uid,
      buttons: [
        { text: $r('app.string.common_confirm'), color: $r('sys.color.ohos_id_color_text_primary_activated') },
        { text: $r('app.string.common_cancel'), color: $r('sys.color.ohos_id_color_text_primary_activated') }
      ]
    })
      .then((result: promptAction.ShowDialogSuccessResponse) => {
        if (result.index !== 0) {
          return;
        }
        this.commitAdd(uid);
      })
      .catch((error: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'author dialog failed: %{public}d %{public}s', error.code, error.message);
      });
  }

  private commitAdd(uid: string): void {
    // 设置页没有 Web 控制器，读不到昵称——传空串，列表与条带退回 uid（D79）
    const change: RuleChange = this.store.addAuthor(uid, '');
    const message: Resource | undefined = authorMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.input = '';
    this.onChanged();
    this.undoUid = uid;
    this.undoToken++;
    this.undoVisible = true;
    Haptics.success();
  }

  private undo(): void {
    const uid: string = this.undoUid;
    this.undoVisible = false;
    this.undoUid = '';
    const change: RuleChange = this.store.removeAuthor(uid);
    const message: Resource | undefined = authorMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private remove(uid: string): void {
    const change: RuleChange = this.store.removeAuthor(uid);
    const message: Resource | undefined = authorMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  /**
   * 删除确认（设计 §8「删除确认」/ A37）：走系统默认弹窗（共用 `views/ConfirmDialog.ets` 的 `showConfirmDialog`）——
   * 确认钮红字、取消钮系统默认色。标题点明对象（「删除作者？」），正文写这一条是谁——昵称读不到时写 uid，
   * 与列表同一口径。
   */
  private confirmRemove(item: AuthorRule): void {
    showConfirmDialog(this.getUIContext(), {
      title: $r('app.string.author_delete_confirm'),
      message: authorLabel(item),
      onConfirm: () => {
        this.remove(item.uid);
      }
    });
  }

  private setEnabled(uid: string, isOn: boolean): void {
    const change: RuleChange = this.store.setAuthorEnabled(uid, isOn);
    const message: Resource | undefined = authorMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  private startEdit(item: AuthorRule): void {
    this.editingUid = item.uid;
    this.editText = item.nickname;
  }

  /** 保存：空串 = 清空昵称、列表退回显示 uid（A36 / 设计 §2.12.6），落盘由 store 做。 */
  private commitEdit(uid: string): void {
    const text: string = this.editText;
    this.editingUid = '';
    this.editText = '';
    const change: RuleChange = this.store.renameAuthor(uid, text);
    const message: Resource | undefined = authorMessage(change);
    if (message !== undefined) {
      showToast(this.getUIContext(), message);
      return;
    }
    this.onChanged();
  }

  @Builder
  authorListItem(item: AuthorRule) {
    ListItem() {
      this.authorRow(item)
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
  addBlock() {
    Column({ space: GAP }) {
      Row({ space: GAP }) {
        TextInput({ text: this.input, placeholder: $r('app.string.author_input_placeholder') })
          .height(INPUT_HEIGHT)
          .layoutWeight(1)
          .fontSize(FONT_BODY)
          .onChange((value: string) => {
            this.input = value;
          })
        Button($r('app.string.settings_authors_add'))
          .height(INPUT_HEIGHT)
          .fontSize(FONT_BODY)
          .onClick(() => {
            this.add();
          })
      }
      .width('100%')
      Text($r('app.string.author_input_hint'))
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
    }
    .width('100%')
  }

  /**
   * 左滑露出的两个圆形按钮（设计 §2.7.1 / §2.12.6 / A36）：编辑进行内改名，删除走确认。
   * 三档间距与圆的尺寸取自 `views/CircleAction.ets`（D28）：贴条目 20、两圆之间 12、面板右端 8。
   */
  @Builder
  swipeButtons(item: AuthorRule) {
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
  editRow(item: AuthorRule) {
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

  @Builder
  authorRow(item: AuthorRule) {
    if (item.uid === this.editingUid) {
      this.editRow(item)
    } else {
      Row({ space: GAP }) {
        Column({ space: 2 }) {
          // 昵称只作显示，命中按 uid（需求 F3）；没有昵称时显示 uid
          Text(authorLabel(item))
            .fontSize(FONT_BODY)
            .fontColor($r('app.color.title_text'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          // 有真昵称时才写第二行 uid；昵称就是 uid 时不重复
          if (item.nickname.length > 0 && item.nickname !== item.uid) {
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
      }
      .width('100%')
      .height(ROW_HEIGHT)
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (viewportGate.wide) {
        // 宽形态双列（需求 F18 / 设计 §2.7.10，批 #74）：添加块全宽在上，
        // 列表左右对称分两个 List（左滑动作照挂每个 ListItem、两列各持一个 scroller）；
        // 直板机与折叠态走 else 单 List、零改动。
        Column({ space: GAP }) {
          if (this.search.active) {
            RuleSearchBar({ state: this.search, placeholder: $r('app.string.search_author_placeholder') })
          } else {
            this.addBlock()
          }
          Row({ space: GAP }) {
            List({ space: GAP, scroller: this.scrollerL }) {
              ForEach(this.leftItems(), (item: AuthorRule) => {
                this.authorListItem(item)
              }, (item: AuthorRule) => item.uid + ':' + (item.enabled ? '1' : '0') + ':' + item.nickname)
            }
            .layoutWeight(1)
            .height('100%')
            .align(Alignment.Top)
            List({ space: GAP, scroller: this.scrollerR }) {
              ForEach(this.rightItems(), (item: AuthorRule) => {
                this.authorListItem(item)
              }, (item: AuthorRule) => item.uid + ':' + (item.enabled ? '1' : '0') + ':' + item.nickname)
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
              RuleSearchBar({ state: this.search, placeholder: $r('app.string.search_author_placeholder') })
            }
          } else {
            ListItem() {
              this.addBlock()
            }
          }
          if (this.visible().length > 0) {
            // 键里带 `enabled` 与 `nickname`：`ForEach` 对同键子节点不重建。`enabled` 管写盘失败后
            // `store.reload()` 换回旧值时 Toggle 要跟着回退；`nickname` 管导入覆盖——同一 uid 的昵称变了，
            // `uid` 与 `enabled` 都没变时文本进不了键，行就会停在旧昵称
            ForEach(this.visible(), (item: AuthorRule) => {
              this.authorListItem(item)
            }, (item: AuthorRule) => item.uid + ':' + (item.enabled ? '1' : '0') + ':' + item.nickname)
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

      if (this.store.authors.length === 0) {
        EmptyNotice({ text: $r('app.string.settings_authors_empty') })
      } else if (this.search.active && this.visible().length === 0) {
        EmptyNotice({ text: $r('app.string.search_author_empty') })
      }

      if (this.undoVisible) {
        UndoBar({
          message: $r('app.string.toast_added_author'),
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
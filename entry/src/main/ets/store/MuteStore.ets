import {
  AuthorRule,
  ComboRule,
  defaultSettings,
  isDigits,
  isKnownColorMode,
  KeywordRule,
  MuteSettings,
  normalizeKeyword,
  PAGE_ZOOM_MAX,
  PAGE_ZOOM_MIN,
  percentOr,
  RuleData,
  WEB_FONT_MAX,
  WEB_FONT_MIN
} from '../data/RuleData';
import { ExportSettings } from '../data/Transfer';
import { ComboMerge, ComboStore } from './ComboStore';
import { ApplyAuthor, ApplyCombo, ApplyConfig, MergeWrite, RuleChange, RulesWrite } from './RuleTypes';

/** 规则结果类型与载荷形状在 `store/RuleTypes.ets`；这里一并转出，调用方仍只认本文件。 */
export { ApplyAuthor, ApplyCombo, ApplyConfig, ComboAddOutcome, MergeWrite, RuleChange, RulesWrite } from './RuleTypes';

let idSeed: number = 0;

function nextId(prefix: string): string {
  idSeed++;
  return prefix + Date.now().toString(36) + '-' + idSeed;
}

/**
 * 设置、关键词表、作者表、组合表的单一内存副本（设计 §2.7「单一内存副本」/ §2.12.1）。
 *
 * 读写顺序是「先落盘，再改内存副本」：`RuleData` 写失败时按盘重读（`reload()`），界面跟着退回原值，
 * 不出现「界面上有、盘上没有」。账号表与活动账号不在这里，它们属于 `account/AccountMetaStore.ets`。
 *
 * 状态管理 V2：`@ObservedV2` + `@Trace` 六个字段——`settings` / `keywords` / `authors` / `combos`
 * 四个业务字段，加两个不落盘的系统态 `systemDark` 与 `zoom`（批 #72）。设置页与宿主读同一份，改了界面自己跟着变。
 */
@ObservedV2
export class MuteStore {
  @Trace settings: MuteSettings = defaultSettings();
  @Trace keywords: KeywordRule[] = [];
  @Trace authors: AuthorRule[] = [];
  @Trace combos: ComboRule[] = [];
  /**
   * 系统实际明暗（设计 §2.6 / D50）：跟随档的 `forceDarkAccess` 与 `Web.darkMode` 按它映射。
   *
   * **不落盘**：它是系统状态，不是用户设置——写成偏好就会在系统翻色后把上一次的值当成用户的选择读回来。
   * 由宿主在启动（`ThemeService.apply`）与系统翻色（`ColorModeWatcher` 回调）两处写入。
   */
  @Trace systemDark: boolean = false;

  /**
   * 整页缩放合成值（批 #72 / 需求 F1 · A58；批 #79 起 = 形态缩放 × 用户缩放 / 100，设计 D81）：
   * **不落盘**——用户偏好落 `settings.userZoomPercent`，这里是宿主按形态与用户值合成后的推送值。
   */
  @Trace zoom: number = 1;

  private data: RuleData;
  /** 组合表读写拆到 `store/ComboStore.ets`；内存副本仍是本类的 `@Trace combos`。 */
  readonly combo: ComboStore;

  constructor(data: RuleData) {
    this.data = data;
    this.combo = new ComboStore(data,
      () => this.combos,
      (next: ComboRule[]) => {
        this.combos = next;
      },
      () => {
        this.reload();
      });
    this.reload();
  }

  /**
   * 从盘上重读四份数据；启动、一次导入写了几处之后、以及任何一次写失败之后都以盘为准。
   * 字段整体赋值会触发 `@Trace`，界面（已翻过去的 Toggle、已选中的单选）因此回到盘上的值。
   */
  reload(): void {
    this.settings = this.data.loadSettings();
    this.keywords = this.data.loadKeywords();
    this.authors = this.data.loadAuthors();
    this.combos = this.data.loadCombos();
  }

  // ---- 设置（需求 F6 / F8）----

  private saveSettings(next: MuteSettings): boolean {
    if (!this.data.saveSettings(next)) {
      this.reload();
      return false;
    }
    this.settings = next;
    return true;
  }

  setFilterEnabled(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: enabled, colorMode: s.colorMode, forceWebDark: s.forceWebDark,
      autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll, hapticFeedback: s.hapticFeedback,
      webFontPercent: s.webFontPercent, userZoomPercent: s.userZoomPercent });
  }

  /** 三模式只认三个合法值：不认识的值不落盘，按非法入参返回，与写失败分开报。 */
  setColorMode(mode: string): RuleChange {
    if (!isKnownColorMode(mode)) {
      this.reload();
      return RuleChange.INVALID;
    }
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: mode, forceWebDark: s.forceWebDark,
      autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll, hapticFeedback: s.hapticFeedback,
      webFontPercent: s.webFontPercent, userZoomPercent: s.userZoomPercent })
      ? RuleChange.OK
      : RuleChange.WRITE_FAILED;
  }

  setForceWebDark(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode, forceWebDark: enabled,
      autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll, hapticFeedback: s.hapticFeedback,
      webFontPercent: s.webFontPercent, userZoomPercent: s.userZoomPercent });
  }

  /**
   * 自动清理开关（设计 §2.7.7，需求 F12）：落 `mute.settings` 的 `autoClearCache`，默认关。
   * 写失败按盘重读，界面上的 Toggle 跟着退回原值，不出现「界面上开了、盘上没开」。
   */
  setAutoClearCache(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode,
      forceWebDark: s.forceWebDark, autoClearCache: enabled, sideKeyScroll: s.sideKeyScroll,
      hapticFeedback: s.hapticFeedback, webFontPercent: s.webFontPercent, userZoomPercent: s.userZoomPercent });
  }

  /**
   * 侧键滑动开关（设计 §2.7.8，需求 F13）：落 `mute.settings` 的 `sideKeyScroll`，默认开。
   * 与自动清理同形：写失败按盘重读，界面上的 Toggle 跟着退回原值。
   */
  setSideKeyScroll(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode,
      forceWebDark: s.forceWebDark, autoClearCache: s.autoClearCache, sideKeyScroll: enabled,
      hapticFeedback: s.hapticFeedback, webFontPercent: s.webFontPercent, userZoomPercent: s.userZoomPercent });
  }

  /**
   * 触感反馈开关（设计 §8，需求 F15）：落 `mute.settings` 的 `hapticFeedback`，默认开。
   * 与旁边两个同形：写失败按盘重读，界面上的 Toggle 跟着退回原值，不出现「界面上关了、盘上还开着」。
   */
  setHapticFeedback(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode,
      forceWebDark: s.forceWebDark, autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll,
      hapticFeedback: enabled, webFontPercent: s.webFontPercent, userZoomPercent: s.userZoomPercent });
  }

  /**
   * 网页字体大小（设计 §2.7.1 / 需求 F19，批 #79）：落 `mute.settings` 的 `webFontPercent`，默认 100。
    * 只收 50–200 的整数（业务门）：越界 / 非整数不落盘，按盘重读退回原值，界面跟着回到真实值。
   */
  setWebFontPercent(value: number): boolean {
    if (percentOr(value, WEB_FONT_MIN, WEB_FONT_MAX) !== value) {
      this.reload();
      return false;
    }
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode, forceWebDark: s.forceWebDark,
      autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll, hapticFeedback: s.hapticFeedback,
      webFontPercent: value, userZoomPercent: s.userZoomPercent });
  }

  /**
   * 用户页面缩放（设计 §2.7.1 / 需求 F20，批 #79）：落 `mute.settings` 的 `userZoomPercent`，默认 100。
   * 只收 50–300 的整数（业务门）：越界 / 非整数不落盘，按盘重读退回原值。
   * 合成推送在宿主 `syncZoom`（形态缩放 × 本值 / 100，设计 D81），本 setter 只落盘。
   */
  setUserZoomPercent(value: number): boolean {
    if (percentOr(value, PAGE_ZOOM_MIN, PAGE_ZOOM_MAX) !== value) {
      this.reload();
      return false;
    }
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode, forceWebDark: s.forceWebDark,
      autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll, hapticFeedback: s.hapticFeedback,
      webFontPercent: s.webFontPercent, userZoomPercent: value });
  }

  // ---- 关键词（需求 F2 / F6）----

  private keywordIndex(text: string): number {
    for (let i = 0; i < this.keywords.length; i++) {
      if (this.keywords[i].text === text) {
        return i;
      }
    }
    return -1;
  }

  /** 撤销添加用：按规范化文本找回 id（长按入口与设置页添加共用一条）。找不到返回空串。 */
  keywordIdByText(text: string): string {
    const index: number = this.keywordIndex(text);
    return index >= 0 ? this.keywords[index].id : '';
  }

  /** 添加：空白拒绝、规范化后判重（需求 F2 / 设计 §7 的两条错误行）。 */
  addKeyword(raw: string): RuleChange {
    const text: string = normalizeKeyword(raw);
    if (text.length === 0) {
      return RuleChange.EMPTY;
    }
    if (this.keywordIndex(text) >= 0) {
      return RuleChange.DUP;
    }
    const rule: KeywordRule = { id: nextId('k'), text: text, enabled: true, createdAt: Date.now() };
    const next: KeywordRule[] = this.keywords.slice();
    next.push(rule);
    if (!this.data.saveKeywords(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.keywords = next;
    return RuleChange.OK;
  }

  /** 编辑：改成规范化后的文本；与自己相同不算重复。 */
  updateKeyword(id: string, raw: string): RuleChange {
    const text: string = normalizeKeyword(raw);
    if (text.length === 0) {
      return RuleChange.EMPTY;
    }
    const next: KeywordRule[] = this.keywords.slice();
    let found: boolean = false;
    for (let i = 0; i < next.length; i++) {
      if (next[i].id === id) {
        next[i] = { id: id, text: text, enabled: next[i].enabled, createdAt: next[i].createdAt };
        found = true;
      } else if (next[i].text === text) {
        return RuleChange.DUP;
      }
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveKeywords(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.keywords = next;
    return RuleChange.OK;
  }

  setKeywordEnabled(id: string, enabled: boolean): RuleChange {
    const next: KeywordRule[] = this.keywords.slice();
    let found: boolean = false;
    for (let i = 0; i < next.length; i++) {
      if (next[i].id === id) {
        next[i] = { id: id, text: next[i].text, enabled: enabled, createdAt: next[i].createdAt };
        found = true;
      }
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveKeywords(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.keywords = next;
    return RuleChange.OK;
  }

  removeKeyword(id: string): RuleChange {
    const next: KeywordRule[] = [];
    for (let i = 0; i < this.keywords.length; i++) {
      if (this.keywords[i].id !== id) {
        next.push(this.keywords[i]);
      }
    }
    if (next.length === this.keywords.length) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveKeywords(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.keywords = next;
    return RuleChange.OK;
  }

  // ---- 作者（需求 F3 / F6）----

  private authorIndex(uid: string): number {
    for (let i = 0; i < this.authors.length; i++) {
      if (this.authors[i].uid === uid) {
        return i;
      }
    }
    return -1;
  }

  /** 设置页在弹确认框之前先问一次，省掉一次「点了确定才知道重复」的确认。 */
  hasAuthor(uid: string): boolean {
    return this.authorIndex(uid.trim()) >= 0;
  }

  /**
   * 添加作者：只收**已解析**的 uid——解析（uid / 主页链接）在 `data/RuleData.ets` 的 `parseAuthorInput`，
   * 由调用方各做一次（设置页要拿解析结果弹确认框，长按入口的 uid 由页面给出），本处不再解析第二次。
   * 昵称由调用方传入（设计 §2.12.6 / D79）：长按入口先 `readAuthorNickname` 再传；设置页路径读不到、传空串，
   * 列表与条带都会退回 uid。
   */
  addAuthor(uid: string, nickname: string): RuleChange {
    const clean: string = uid.trim();
    if (!isDigits(clean)) {
      return RuleChange.PARSE_FAILED;
    }
    if (this.authorIndex(clean) >= 0) {
      return RuleChange.DUP;
    }
    const rule: AuthorRule = { uid: clean, nickname: nickname.trim(), enabled: true, createdAt: Date.now() };
    const next: AuthorRule[] = this.authors.slice();
    next.push(rule);
    if (!this.data.saveAuthors(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.authors = next;
    return RuleChange.OK;
  }

  /**
   * 手动改名（A36 / 设计 §2.12.6）：只改昵称，不动 uid、不改命中判据。
   * 保存空串 = 清空昵称，列表与条带退回显示 uid。
   */
  renameAuthor(uid: string, raw: string): RuleChange {
    const next: AuthorRule[] = this.authors.slice();
    let found: boolean = false;
    for (let i = 0; i < next.length; i++) {
      if (next[i].uid === uid) {
        next[i] = { uid: uid, nickname: raw.trim(), enabled: next[i].enabled, createdAt: next[i].createdAt };
        found = true;
      }
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveAuthors(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.authors = next;
    return RuleChange.OK;
  }

  setAuthorEnabled(uid: string, enabled: boolean): RuleChange {
    const next: AuthorRule[] = this.authors.slice();
    let found: boolean = false;
    for (let i = 0; i < next.length; i++) {
      if (next[i].uid === uid) {
        next[i] = { uid: uid, nickname: next[i].nickname, enabled: enabled, createdAt: next[i].createdAt };
        found = true;
      }
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveAuthors(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.authors = next;
    return RuleChange.OK;
  }

  removeAuthor(uid: string): RuleChange {
    const next: AuthorRule[] = [];
    for (let i = 0; i < this.authors.length; i++) {
      if (this.authors[i].uid !== uid) {
        next.push(this.authors[i]);
      }
    }
    if (next.length === this.authors.length) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveAuthors(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.authors = next;
    return RuleChange.OK;
  }

  // ---- 清空与导入（需求 F6 / F9）----

  /**
   * 清空三张规则表。三个键分开写，任一处写成就已经动了盘，`touched` 把这件事告诉调用方：
   * 部分生效时照样重推配置，提示也不说成「保存失败」。
   */
  clearRules(): RulesWrite {
    const okKeywords: boolean = this.data.saveKeywords([]);
    const okAuthors: boolean = this.data.saveAuthors([]);
    const okCombos: boolean = this.data.saveCombos([]);
    // 一次失败后不能让内存与盘分叉，重新读盘为准
    this.reload();
    return { ok: okKeywords && okAuthors && okCombos, touched: okKeywords || okAuthors || okCombos };
  }

  /** 导入覆盖（设计 §2.7 / §2.12.7）：只换三张规则表，不动设置与账号。写失败时以盘为准重读。 */
  replaceRules(keywords: KeywordRule[], authors: AuthorRule[], combos: ComboRule[]): RulesWrite {
    const okKeywords: boolean = this.data.saveKeywords(keywords);
    const okAuthors: boolean = this.data.saveAuthors(authors);
    const okCombos: boolean = this.data.saveCombos(combos);
    this.reload();
    return { ok: okKeywords && okAuthors && okCombos, touched: okKeywords || okAuthors || okCombos };
  }

  /**
   * 导入合并（去重）：关键词按规范化文本、作者与组合按 uid 判重。
   * 组合已有条目把新词追加进词表（按文本去重），没有则整条新建（设计 §2.12.7）；
   * `added` 与覆盖导入同读法：新建的整条算 1 条（按组合条目），追加进已有条目的词各算 1 条。
   * 这样同一个文件合并导入与覆盖导入报出的「条」是同一把尺。
   */
  mergeRules(keywords: KeywordRule[], authors: AuthorRule[], combos: ComboRule[]): MergeWrite {
    const nextKeywords: KeywordRule[] = this.keywords.slice();
    let added: number = 0;
    for (let i = 0; i < keywords.length; i++) {
      let dup: boolean = false;
      for (let j = 0; j < nextKeywords.length; j++) {
        if (nextKeywords[j].text === keywords[i].text) {
          dup = true;
        }
      }
      if (!dup) {
        nextKeywords.push({ id: nextId('k'), text: keywords[i].text, enabled: keywords[i].enabled,
          createdAt: keywords[i].createdAt });
        added++;
      }
    }
    const nextAuthors: AuthorRule[] = this.authors.slice();
    for (let i = 0; i < authors.length; i++) {
      let dup: boolean = false;
      for (let j = 0; j < nextAuthors.length; j++) {
        if (nextAuthors[j].uid === authors[i].uid) {
          dup = true;
        }
      }
      if (!dup) {
        nextAuthors.push({ uid: authors[i].uid, nickname: authors[i].nickname, enabled: authors[i].enabled,
          createdAt: authors[i].createdAt });
        added++;
      }
    }
    const merged: ComboMerge = this.combo.mergeIncoming(combos);
    const okKeywords: boolean = this.data.saveKeywords(nextKeywords);
    const okAuthors: boolean = this.data.saveAuthors(nextAuthors);
    const okCombos: boolean = this.data.saveCombos(merged.next);
    this.reload();
    return { ok: okKeywords && okAuthors && okCombos, touched: okKeywords || okAuthors || okCombos,
      added: added + merged.added };
  }

  // ---- 推给页面（设计 §2.2 / §2.7）----

  /**
   * 推给注入侧的配置：总开关关闭时推空规则（占位行随之移除），只带启用的条目。
   * 组合只带启用的整条与启用的词；`name` 空则退 uid（条带直接写它）。
   * 关键词原文只走这条内存通道进页面，不写日志（需求 F10）。
   */
  config(): ApplyConfig {
    const keywords: string[] = [];
    const authors: ApplyAuthor[] = [];
    let combos: ApplyCombo[] = [];
    if (this.settings.filterEnabled) {
      for (let i = 0; i < this.keywords.length; i++) {
        if (this.keywords[i].enabled) {
          keywords.push(this.keywords[i].text);
        }
      }
      for (let i = 0; i < this.authors.length; i++) {
        if (this.authors[i].enabled) {
          const saved: string = this.authors[i].nickname;
          authors.push({ uid: this.authors[i].uid, name: saved.length > 0 ? saved : this.authors[i].uid });
        }
      }
      combos = this.combo.applyPayload();
    }
    return {
      filterEnabled: this.settings.filterEnabled,
      keywords: keywords,
      authors: authors,
      combos: combos,
      colorMode: this.settings.colorMode,
      zoom: this.zoom
    };
  }

  configJson(): string {
    return JSON.stringify(this.config());
  }

  /** 导出用的一份拷贝（设计 §2.4 / §2.12.7：`settings` + `keywords` + `authors` + `combos`，不含账号与 cookie）。 */
  exportRules(): KeywordRule[] {
    return this.keywords.slice();
  }

  exportAuthors(): AuthorRule[] {
    return this.authors.slice();
  }

  exportCombos(): ComboRule[] {
    return this.combos.slice();
  }

  /**
   * 导出的设置：**显式剔除**五个本机偏好键（设计 §2.4 / 批 #79）——`autoClearCache`（本机缓存策略）、
   * `sideKeyScroll`（本机侧键能力偏好）、`hapticFeedback`（本机马达）、`webFontPercent` 与 `userZoomPercent`
   * （本机观看偏好）——换设备导入不该带走。导出处不走 `this.settings` 直接交出去，就是为了让这项剔除
   * 只有一处，不靠每个调用方记得剥一层。
   */
  exportSettings(): ExportSettings {
    const s: MuteSettings = this.settings;
    return { filterEnabled: s.filterEnabled, colorMode: s.colorMode, forceWebDark: s.forceWebDark };
  }

  // ---- 分发声明（需求 F17 / 设计 §2.7.9，批 #73）----

  /** 该不该弹声明弹窗：盘上的关闭记录缺失或 ≠ 当前 versionName（首启与升级都算该弹）。 */
  statementDialogPending(version: string): boolean {
    return this.data.loadStatementDismissed() !== version;
  }

  /** 关闭弹窗后落盘当前 versionName：同版本不再弹（升级或卸载重装才再弹）。 */
  dismissStatement(version: string): boolean {
    return this.data.saveStatementDismissed(version);
  }
}

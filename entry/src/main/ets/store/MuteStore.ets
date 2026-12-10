import {
  AuthorRule,
  ComboKeyword,
  ComboRule,
  defaultSettings,
  isDigits,
  isKnownColorMode,
  KeywordRule,
  MuteSettings,
  normalizeKeyword,
  RuleData
} from '../data/RuleData';
import { ExportSettings } from '../data/Transfer';

/** 规则增删改的结果：界面据此给提示，不把失败当成功记账（设计 §7 的错误类）。 */
export enum RuleChange {
  OK = 0,
  EMPTY = 1,
  DUP = 2,
  PARSE_FAILED = 3,
  WRITE_FAILED = 4,
  NOT_FOUND = 5,
  /** 入参本身不合法（如三模式收到不认识的值）：既不落盘，也不是写失败。 */
  INVALID = 6
}

/**
 * 三张规则表一次写盘的结果（清空 / 导入覆盖 / 导入合并）：
 * `ok` = 三张都写成；`touched` = 至少一处写成，也就是盘上已经变了。
 *
 * 两个值必须分开：一处失败时界面既不能谎称「保存失败」（另一半已经落地），
 * 也不能不推配置（盘上变了而页面还按旧规则隐藏）。
 */
export interface RulesWrite {
  ok: boolean;
  touched: boolean;
}

/** 导入合并的结果：`added` 只在 `ok` 为真时才有意义。 */
export interface MergeWrite {
  ok: boolean;
  touched: boolean;
  added: number;
}

/**
 * 推给页面的组合规则一条（设计 §2.12.2）：只带启用的组合与启用的词。
 * `name` 是保存的昵称，空则 uid——条带直接写它，页面侧不再回读任何昵称。
 */
export interface ApplyCombo {
  uid: string;
  name: string;
  keywords: string[];
}

/** 作者载荷的一项（设计 §2.3 / D79）：`name` 是添加时保存的昵称，空则填 uid。 */
export interface ApplyAuthor {
  uid: string;
  name: string;
}

/** `window.__mute.applyConfig(json)` 的载荷（设计 §2.2 / §2.12.2）：开关、两张规则表、组合表、主题。 */
export interface ApplyConfig {
  /** 与设计 §2.3 的 core 契约同名：`judge` 读的就是这个字段。 */
  filterEnabled: boolean;
  keywords: string[];
  authors: ApplyAuthor[];
  combos: ApplyCombo[];
  colorMode: string;
}

/** 组合词添加的结果（设计 §2.12.5）：`created` 决定撤销删整条还是只删该词。 */
export interface ComboAddOutcome {
  change: RuleChange;
  /** 规范化后的词；被拒绝时为空串（`DUP` 时带原词，供调用方判重提示）。 */
  text: string;
  created: boolean;
}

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
 * 状态管理 V2：`@ObservedV2` + `@Trace` 五个字段——`settings` / `keywords` / `authors` / `combos`
 * 四个业务字段，加一个不落盘的系统态 `systemDark`。设置页与宿主读同一份，改了界面自己跟着变。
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

  private data: RuleData;

  constructor(data: RuleData) {
    this.data = data;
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
      autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll, hapticFeedback: s.hapticFeedback });
  }

  /** 三模式只认三个合法值：不认识的值不落盘，按非法入参返回，与写失败分开报。 */
  setColorMode(mode: string): RuleChange {
    if (!isKnownColorMode(mode)) {
      this.reload();
      return RuleChange.INVALID;
    }
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: mode, forceWebDark: s.forceWebDark,
      autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll, hapticFeedback: s.hapticFeedback })
      ? RuleChange.OK
      : RuleChange.WRITE_FAILED;
  }

  setForceWebDark(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode, forceWebDark: enabled,
      autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll, hapticFeedback: s.hapticFeedback });
  }

  /**
   * 自动清理开关（设计 §2.7.7，需求 F12）：落 `mute.settings` 的 `autoClearCache`，默认关。
   * 写失败按盘重读，界面上的 Toggle 跟着退回原值，不出现「界面上开了、盘上没开」。
   */
  setAutoClearCache(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode,
      forceWebDark: s.forceWebDark, autoClearCache: enabled, sideKeyScroll: s.sideKeyScroll,
      hapticFeedback: s.hapticFeedback });
  }

  /**
   * 侧键滑动开关（设计 §2.7.8，需求 F13）：落 `mute.settings` 的 `sideKeyScroll`，默认开。
   * 与自动清理同形：写失败按盘重读，界面上的 Toggle 跟着退回原值。
   */
  setSideKeyScroll(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode,
      forceWebDark: s.forceWebDark, autoClearCache: s.autoClearCache, sideKeyScroll: enabled,
      hapticFeedback: s.hapticFeedback });
  }

  /**
   * 触感反馈开关（设计 §8，需求 F15）：落 `mute.settings` 的 `hapticFeedback`，默认开。
   * 与旁边两个同形：写失败按盘重读，界面上的 Toggle 跟着退回原值，不出现「界面上关了、盘上还开着」。
   */
  setHapticFeedback(enabled: boolean): boolean {
    const s: MuteSettings = this.settings;
    return this.saveSettings({ filterEnabled: s.filterEnabled, colorMode: s.colorMode,
      forceWebDark: s.forceWebDark, autoClearCache: s.autoClearCache, sideKeyScroll: s.sideKeyScroll,
      hapticFeedback: enabled });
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

  // ---- 组合屏蔽（需求 F14 / 设计 §2.12）----

  private comboIndex(uid: string): number {
    for (let i = 0; i < this.combos.length; i++) {
      if (this.combos[i].uid === uid) {
        return i;
      }
    }
    return -1;
  }

  /** 组合关键字页按 uid 取那一条；页面进入时找不到（被别处删了）返回 undefined。 */
  comboOf(uid: string): ComboRule | undefined {
    const index: number = this.comboIndex(uid);
    return index >= 0 ? this.combos[index] : undefined;
  }

  /**
   * 加一个组合词（设计 §2.12.5）：两条长按入口共用这一处。
   *
   * - 已有该 uid 的组合 → 按文本判重（同一作者内），追加到词表尾部；
   * - 没有 → 新建整条（带添加时保存的昵称）。`name` 由调用方先 `readAuthorNickname`，读不到传 uid。
   * `created` 回给撤销条：新建的撤销删整条，追加的只删该词。
   */
  addComboKeyword(uid: string, name: string, raw: string): ComboAddOutcome {
    const clean: string = uid.trim();
    if (!isDigits(clean)) {
      return { change: RuleChange.PARSE_FAILED, text: '', created: false };
    }
    const text: string = normalizeKeyword(raw);
    if (text.length === 0) {
      return { change: RuleChange.EMPTY, text: '', created: false };
    }
    const index: number = this.comboIndex(clean);
    const next: ComboRule[] = this.combos.slice();
    if (index >= 0) {
      const rule: ComboRule = next[index];
      for (let i = 0; i < rule.keywords.length; i++) {
        if (rule.keywords[i].text === text) {
          return { change: RuleChange.DUP, text: text, created: false };
        }
      }
      const words: ComboKeyword[] = rule.keywords.slice();
      words.push({ text: text, enabled: true });
      next[index] = { uid: rule.uid, nickname: rule.nickname, enabled: rule.enabled, keywords: words,
        createdAt: rule.createdAt };
      if (!this.data.saveCombos(next)) {
        this.reload();
        return { change: RuleChange.WRITE_FAILED, text: text, created: false };
      }
      this.combos = next;
      return { change: RuleChange.OK, text: text, created: false };
    }
    const nickname: string = name.trim();
    const rule: ComboRule = {
      uid: clean,
      nickname: nickname.length > 0 ? nickname : clean,
      enabled: true,
      keywords: [{ text: text, enabled: true }],
      createdAt: Date.now()
    };
    next.push(rule);
    if (!this.data.saveCombos(next)) {
      this.reload();
      return { change: RuleChange.WRITE_FAILED, text: text, created: false };
    }
    this.combos = next;
    return { change: RuleChange.OK, text: text, created: true };
  }

  /** 作者层开关（设计 §2.12.4）：关掉后整组不生效，词层开关置灰。 */
  setComboEnabled(uid: string, enabled: boolean): RuleChange {
    const next: ComboRule[] = this.combos.slice();
    let found: boolean = false;
    for (let i = 0; i < next.length; i++) {
      if (next[i].uid === uid) {
        next[i] = { uid: uid, nickname: next[i].nickname, enabled: enabled, keywords: next[i].keywords,
          createdAt: next[i].createdAt };
        found = true;
      }
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveCombos(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.combos = next;
    return RuleChange.OK;
  }

  /** 整条删除（作者层删除）：确认框写明同时删掉的关键字个数。 */
  removeCombo(uid: string): RuleChange {
    const next: ComboRule[] = [];
    for (let i = 0; i < this.combos.length; i++) {
      if (this.combos[i].uid !== uid) {
        next.push(this.combos[i]);
      }
    }
    if (next.length === this.combos.length) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveCombos(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.combos = next;
    return RuleChange.OK;
  }

  /**
   * 组合作者改名（A52 / 设计 §2.12.6）：只改昵称，不动 uid；保存空串 = 清空，列表与条带退回 uid。
   * 添加时保存的昵称只被这一处改（导入、滚动、站点重渲染都不回写）。
   */
  renameCombo(uid: string, raw: string): RuleChange {
    const next: ComboRule[] = this.combos.slice();
    let found: boolean = false;
    for (let i = 0; i < next.length; i++) {
      if (next[i].uid === uid) {
        next[i] = { uid: uid, nickname: raw.trim(), enabled: next[i].enabled, keywords: next[i].keywords,
          createdAt: next[i].createdAt };
        found = true;
      }
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveCombos(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.combos = next;
    return RuleChange.OK;
  }

  /** 组合词层开关（设计 §2.12.4）：只影响该词。 */
  setComboKeywordEnabled(uid: string, text: string, enabled: boolean): RuleChange {
    const next: ComboRule[] = this.combos.slice();
    let found: boolean = false;
    for (let i = 0; i < next.length; i++) {
      if (next[i].uid !== uid) {
        continue;
      }
      const words: ComboKeyword[] = [];
      for (let j = 0; j < next[i].keywords.length; j++) {
        const word: ComboKeyword = next[i].keywords[j];
        if (word.text === text) {
          words.push({ text: text, enabled: enabled });
          found = true;
        } else {
          words.push(word);
        }
      }
      next[i] = { uid: uid, nickname: next[i].nickname, enabled: next[i].enabled, keywords: words,
        createdAt: next[i].createdAt };
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.data.saveCombos(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.combos = next;
    return RuleChange.OK;
  }

  /** 组合词编辑：改成规范化后的文本；与同组其他词重名拒绝，与自己相同不算重复。 */
  updateComboKeyword(uid: string, text: string, raw: string): RuleChange {
    const nextText: string = normalizeKeyword(raw);
    if (nextText.length === 0) {
      return RuleChange.EMPTY;
    }
    const next: ComboRule[] = this.combos.slice();
    let found: boolean = false;
    const index: number = this.comboIndex(uid);
    if (index < 0) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    const words: ComboKeyword[] = [];
    for (let j = 0; j < next[index].keywords.length; j++) {
      const word: ComboKeyword = next[index].keywords[j];
      if (word.text === text) {
        words.push({ text: nextText, enabled: word.enabled });
        found = true;
      } else {
        if (word.text === nextText) {
          return RuleChange.DUP;
        }
        words.push(word);
      }
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    next[index] = { uid: uid, nickname: next[index].nickname, enabled: next[index].enabled, keywords: words,
      createdAt: next[index].createdAt };
    if (!this.data.saveCombos(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.combos = next;
    return RuleChange.OK;
  }

  /** 组合词删除：只删该词（设计 §2.12.5 的撤销口径同一条）；最后一条删空也不连带删作者层。 */
  removeComboKeyword(uid: string, text: string): RuleChange {
    const index: number = this.comboIndex(uid);
    if (index < 0) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    const next: ComboRule[] = this.combos.slice();
    const words: ComboKeyword[] = [];
    let found: boolean = false;
    for (let j = 0; j < next[index].keywords.length; j++) {
      if (next[index].keywords[j].text === text) {
        found = true;
      } else {
        words.push(next[index].keywords[j]);
      }
    }
    if (!found) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    next[index] = { uid: uid, nickname: next[index].nickname, enabled: next[index].enabled, keywords: words,
      createdAt: next[index].createdAt };
    if (!this.data.saveCombos(next)) {
      this.reload();
      return RuleChange.WRITE_FAILED;
    }
    this.combos = next;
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
    const nextCombos: ComboRule[] = this.combos.slice();
    for (let i = 0; i < combos.length; i++) {
      let index: number = -1;
      for (let j = 0; j < nextCombos.length; j++) {
        if (nextCombos[j].uid === combos[i].uid) {
          index = j;
        }
      }
      if (index < 0) {
        const copied: ComboKeyword[] = [];
        for (let k = 0; k < combos[i].keywords.length; k++) {
          copied.push({ text: combos[i].keywords[k].text, enabled: combos[i].keywords[k].enabled });
        }
        nextCombos.push({ uid: combos[i].uid, nickname: combos[i].nickname, enabled: combos[i].enabled,
          keywords: copied, createdAt: combos[i].createdAt });
        added++;
      } else {
        const rule: ComboRule = nextCombos[index];
        const words: ComboKeyword[] = rule.keywords.slice();
        for (let k = 0; k < combos[i].keywords.length; k++) {
          let dup: boolean = false;
          for (let m = 0; m < words.length; m++) {
            if (words[m].text === combos[i].keywords[k].text) {
              dup = true;
            }
          }
          if (!dup) {
            words.push({ text: combos[i].keywords[k].text, enabled: combos[i].keywords[k].enabled });
            added++;
          }
        }
        nextCombos[index] = { uid: rule.uid, nickname: rule.nickname, enabled: rule.enabled, keywords: words,
          createdAt: rule.createdAt };
      }
    }
    const okKeywords: boolean = this.data.saveKeywords(nextKeywords);
    const okAuthors: boolean = this.data.saveAuthors(nextAuthors);
    const okCombos: boolean = this.data.saveCombos(nextCombos);
    this.reload();
    return { ok: okKeywords && okAuthors && okCombos, touched: okKeywords || okAuthors || okCombos, added: added };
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
    const combos: ApplyCombo[] = [];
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
      for (let i = 0; i < this.combos.length; i++) {
        const rule: ComboRule = this.combos[i];
        if (!rule.enabled) {
          continue;
        }
        const words: string[] = [];
        for (let j = 0; j < rule.keywords.length; j++) {
          if (rule.keywords[j].enabled) {
            words.push(rule.keywords[j].text);
          }
        }
        combos.push({ uid: rule.uid, name: rule.nickname.length > 0 ? rule.nickname : rule.uid, keywords: words });
      }
    }
    return {
      filterEnabled: this.settings.filterEnabled,
      keywords: keywords,
      authors: authors,
      combos: combos,
      colorMode: this.settings.colorMode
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
   * 导出的设置：**显式剔除** `autoClearCache`、`sideKeyScroll` 与 `hapticFeedback`（设计 §2.4）。
   * 前者是本机的缓存策略，中者是本机侧键能力偏好，后者也是本机偏好（换设备马达不同）——换设备导入不该带走。
   * 导出处不走 `this.settings` 直接交出去，就是为了让这项剔除只有一处，不靠每个调用方记得剥一层。
   */
  exportSettings(): ExportSettings {
    const s: MuteSettings = this.settings;
    return { filterEnabled: s.filterEnabled, colorMode: s.colorMode, forceWebDark: s.forceWebDark };
  }
}

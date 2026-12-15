import { ComboKeyword, ComboRule, isDigits, normalizeKeyword, RuleData } from '../data/RuleData';
import { ApplyCombo, ComboAddOutcome, RuleChange } from './RuleTypes';

/** 导入合并时组合表那一半的产物：下一张表 + 新增条数（新建整条算 1，追加进已有条目的词各算 1）。 */
export interface ComboMerge {
  next: ComboRule[];
  added: number;
}

/**
 * 组合屏蔽表的读写（设计 §2.12.1 / §2.12.6 / §2.12.7）：从 `store/MuteStore.ets` 拆出。
 *
 * 内存副本仍是 `MuteStore.combos`（`@Trace`，界面直接观察它）——本类不持有第二份，
 * 只通过三个回调读写：`read` 取当前表、`write` 写回新表、`reload` 在落盘失败时按盘重读。
 * 口径与另两张表同一条：先落盘、再改内存；写失败返回 `WRITE_FAILED`，内存回到盘上的值。
 */
export class ComboStore {
  private data: RuleData;
  private read: () => ComboRule[];
  private write: (next: ComboRule[]) => void;
  private reload: () => void;

  constructor(data: RuleData, read: () => ComboRule[], write: (next: ComboRule[]) => void, reload: () => void) {
    this.data = data;
    this.read = read;
    this.write = write;
    this.reload = reload;
  }

  private indexIn(combos: ComboRule[], uid: string): number {
    for (let i = 0; i < combos.length; i++) {
      if (combos[i].uid === uid) {
        return i;
      }
    }
    return -1;
  }

  /** 组合关键字页按 uid 取那一条；页面进入时找不到（被别处删了）返回 undefined。 */
  comboOf(uid: string): ComboRule | undefined {
    const combos: ComboRule[] = this.read();
    const index: number = this.indexIn(combos, uid);
    return index >= 0 ? combos[index] : undefined;
  }

  /** 先落盘、再改内存；写失败按盘重读（与另两张表同一条口径）。 */
  private commit(next: ComboRule[]): boolean {
    if (!this.data.saveCombos(next)) {
      this.reload();
      return false;
    }
    this.write(next);
    return true;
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
    const combos: ComboRule[] = this.read();
    const index: number = this.indexIn(combos, clean);
    const next: ComboRule[] = combos.slice();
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
      if (!this.commit(next)) {
        return { change: RuleChange.WRITE_FAILED, text: text, created: false };
      }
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
    if (!this.commit(next)) {
      return { change: RuleChange.WRITE_FAILED, text: text, created: false };
    }
    return { change: RuleChange.OK, text: text, created: true };
  }

  /** 作者层开关（设计 §2.12.4）：关掉后整组不生效，词层开关置灰。 */
  setComboEnabled(uid: string, enabled: boolean): RuleChange {
    const next: ComboRule[] = this.read().slice();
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
    if (!this.commit(next)) {
      return RuleChange.WRITE_FAILED;
    }
    return RuleChange.OK;
  }

  /** 整条删除（作者层删除）：确认框写明同时删掉的关键字个数。 */
  removeCombo(uid: string): RuleChange {
    const combos: ComboRule[] = this.read();
    const next: ComboRule[] = [];
    for (let i = 0; i < combos.length; i++) {
      if (combos[i].uid !== uid) {
        next.push(combos[i]);
      }
    }
    if (next.length === combos.length) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    if (!this.commit(next)) {
      return RuleChange.WRITE_FAILED;
    }
    return RuleChange.OK;
  }

  /**
   * 组合作者改名（A52 / 设计 §2.12.6）：只改昵称，不动 uid；保存空串 = 清空，列表与条带退回 uid。
   * 添加时保存的昵称只被这一处改（导入、滚动、站点重渲染都不回写）。
   */
  renameCombo(uid: string, raw: string): RuleChange {
    const next: ComboRule[] = this.read().slice();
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
    if (!this.commit(next)) {
      return RuleChange.WRITE_FAILED;
    }
    return RuleChange.OK;
  }

  /** 组合词层开关（设计 §2.12.4）：只影响该词。 */
  setComboKeywordEnabled(uid: string, text: string, enabled: boolean): RuleChange {
    const next: ComboRule[] = this.read().slice();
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
    if (!this.commit(next)) {
      return RuleChange.WRITE_FAILED;
    }
    return RuleChange.OK;
  }

  /** 组合词编辑：改成规范化后的文本；与同组其他词重名拒绝，与自己相同不算重复。 */
  updateComboKeyword(uid: string, text: string, raw: string): RuleChange {
    const nextText: string = normalizeKeyword(raw);
    if (nextText.length === 0) {
      return RuleChange.EMPTY;
    }
    const combos: ComboRule[] = this.read();
    const index: number = this.indexIn(combos, uid);
    if (index < 0) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    const next: ComboRule[] = combos.slice();
    let found: boolean = false;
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
    if (!this.commit(next)) {
      return RuleChange.WRITE_FAILED;
    }
    return RuleChange.OK;
  }

  /** 组合词删除：只删该词（设计 §2.12.5 的撤销口径同一条）；最后一条删空也不连带删作者层。 */
  removeComboKeyword(uid: string, text: string): RuleChange {
    const combos: ComboRule[] = this.read();
    const index: number = this.indexIn(combos, uid);
    if (index < 0) {
      this.reload();
      return RuleChange.NOT_FOUND;
    }
    const next: ComboRule[] = combos.slice();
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
    if (!this.commit(next)) {
      return RuleChange.WRITE_FAILED;
    }
    return RuleChange.OK;
  }

  /**
   * 推给页面的组合载荷（设计 §2.12.2）：只带启用的整条与启用的词；`name` 空则退 uid（条带直接写它）。
   * 总开关关闭时 `MuteStore.config()` 不调它（载荷里组合为空表）。
   */
  applyPayload(): ApplyCombo[] {
    const combos: ComboRule[] = this.read();
    const out: ApplyCombo[] = [];
    for (let i = 0; i < combos.length; i++) {
      const rule: ComboRule = combos[i];
      if (!rule.enabled) {
        continue;
      }
      const words: string[] = [];
      for (let j = 0; j < rule.keywords.length; j++) {
        if (rule.keywords[j].enabled) {
          words.push(rule.keywords[j].text);
        }
      }
      out.push({ uid: rule.uid, name: rule.nickname.length > 0 ? rule.nickname : rule.uid, keywords: words });
    }
    return out;
  }

  /**
   * 导入合并（去重）的组合那一半（设计 §2.12.7）：已有条目追加词（按文本去重），没有的整条新建。
   * 返回下一张表与新增条数（新建整条算 1，追加进已有条目的词各算 1）。
   * 本方法不落盘：`MuteStore.mergeRules()` 把三张表一起写、一起 `reload()`。
   */
  mergeIncoming(incoming: ComboRule[]): ComboMerge {
    const combos: ComboRule[] = this.read();
    const next: ComboRule[] = combos.slice();
    let added: number = 0;
    for (let i = 0; i < incoming.length; i++) {
      let index: number = -1;
      for (let j = 0; j < next.length; j++) {
        if (next[j].uid === incoming[i].uid) {
          index = j;
        }
      }
      if (index < 0) {
        const copied: ComboKeyword[] = [];
        for (let k = 0; k < incoming[i].keywords.length; k++) {
          copied.push({ text: incoming[i].keywords[k].text, enabled: incoming[i].keywords[k].enabled });
        }
        next.push({ uid: incoming[i].uid, nickname: incoming[i].nickname, enabled: incoming[i].enabled,
          keywords: copied, createdAt: incoming[i].createdAt });
        added++;
      } else {
        const rule: ComboRule = next[index];
        const words: ComboKeyword[] = rule.keywords.slice();
        for (let k = 0; k < incoming[i].keywords.length; k++) {
          let dup: boolean = false;
          for (let m = 0; m < words.length; m++) {
            if (words[m].text === incoming[i].keywords[k].text) {
              dup = true;
            }
          }
          if (!dup) {
            words.push({ text: incoming[i].keywords[k].text, enabled: incoming[i].keywords[k].enabled });
            added++;
          }
        }
        next[index] = { uid: rule.uid, nickname: rule.nickname, enabled: rule.enabled, keywords: words,
          createdAt: rule.createdAt };
      }
    }
    return { next: next, added: added };
  }
}

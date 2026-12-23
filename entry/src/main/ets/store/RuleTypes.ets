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

/** `window.__mute.applyConfig(json)` 的载荷（设计 §2.2 / §2.12.2）：开关、两张规则表、组合表、主题、整页缩放（第六项）。 */
export interface ApplyConfig {
  /** 与设计 §2.3 的 core 契约同名：`judge` 读的就是这个字段。 */
  filterEnabled: boolean;
  keywords: string[];
  authors: ApplyAuthor[];
  combos: ApplyCombo[];
  colorMode: string;
  /** 整页按比例缩放（批 #72 / 需求 F1 · A58）：只收 (0, 1] 内的数，其余按 1；原生按折叠态与朝向算，页面经 CSS 变量落。不是用户设置、不落盘。 */
  zoom: number;
}

/** 组合词添加的结果（设计 §2.12.5）：`created` 决定撤销删整条还是只删该词。 */
export interface ComboAddOutcome {
  change: RuleChange;
  /** 规范化后的词；被拒绝时为空串（`DUP` 时带原词，供调用方判重提示）。 */
  text: string;
  created: boolean;
}

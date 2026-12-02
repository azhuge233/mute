import { normalizeKeyword } from '../../data/RuleData';
import { FONT_BODY } from '../../theme/TypeScale';
import { PADDING_H } from './SettingsRow';

const INPUT_HEIGHT: number = 40;
const GAP: number = 8;

/**
 * 规则列表页的搜索态（设计 §2.7.1 修订版，需求 F6 / A12 改写后）。
 *
 * 为什么是观察对象而不是页面里的 `@Local`：放大镜挂在标题栏，标题栏由
 * `SettingsRoutes` 的 `navDestinationOptions` 配置——那是个普通函数，读不到页面的成员；
 * 两个入口（标题栏按钮、搜索框内取消）都要改同一份状态，所以状态必须活在页面之外。
 * 与 `accountView` / `sideKeyState` 同一先例：页面只取自己那几个字段，不建第二份。
 */
@ObservedV2
export class RuleSearchState {
  /** 搜索框是否展开。 */
  @Trace active: boolean = false;
  /** 输入框原文。 */
  @Trace query: string = '';

  /** 放大镜点击：展开 / 收起。收起时清词——下次打开是干净的搜索，不惦记上次。 */
  toggle(): void {
    this.active = !this.active;
    if (!this.active) {
      this.query = '';
    }
  }

  /** 搜索框内的取消。 */
  close(): void {
    this.active = false;
    this.query = '';
  }

  /** 过滤用的查询词：走 `normalizeKeyword`（全角转半角、合并空白、拉丁小写），与添加路径同一份。 */
  key(): string {
    return normalizeKeyword(this.query);
  }
}

/** 搜索条：输入框 + 右侧取消（用户 2026-12-02 定形）。放大镜不在这里——它在标题栏。 */
@ComponentV2
export struct RuleSearchBar {
  @Require @Param state: RuleSearchState;
  /** 占位文案由页面给：四个列表的「搜什么」不一样。 */
  @Param placeholder: ResourceStr = '';

  build() {
    Row({ space: GAP }) {
      TextInput({ text: this.state.query, placeholder: this.placeholder })
        .height(INPUT_HEIGHT)
        .layoutWeight(1)
        .fontSize(FONT_BODY)
        .defaultFocus(true)
        .onChange((value: string) => {
          this.state.query = value;
        })
      // 与 `editRow` 的取消同形（Button + 透明底），不拿裸 Text：热区与读屏语义都要跟另三处一致
      Button($r('app.string.common_cancel'))
        .height(INPUT_HEIGHT)
        .backgroundColor(Color.Transparent)
        .fontColor($r('app.color.title_text'))
        .fontSize(FONT_BODY)
        .onClick(() => {
          this.state.close();
        })
    }
    .width('100%')
  }
}

/**
 * 关键词匹配：规范化后包含。走 `normalizeKeyword`（与小写化的添加规则同一份），
 * 否则用户搜「AI」搜不到已存成「ai」的词。
 */
export function matchKeyword(query: string, text: string): boolean {
  return normalizeKeyword(text).includes(query);
}

/**
 * 作者匹配：昵称或 uid 包含（用户 2026-12-02 定：无昵称的条目保留在结果里，可按 uid 搜中）。
 * 昵称为空时只剩 uid 那一支。
 */
export function matchAuthor(query: string, nickname: string, uid: string): boolean {
  const name: string = normalizeKeyword(nickname);
  if (name.length > 0 && name.includes(query)) {
    return true;
  }
  return uid.includes(query);
}

import { FONT_BODY, FONT_HINT } from '../../theme/TypeScale';
import { isDigits } from '../../data/RuleData';

/** 行高与左右内边距：主设置页与八个子页共用同一套（设计 §2.7.1）。 */
export const ROW_HEIGHT: number = 48;
export const PADDING_H: number = 16;
const GAP: number = 8;
/**
 * 右向指示符（设计 §2.7.1 / D27）：系统符号 `chevron_right`，20fp、取辅助文字色。
 *
 * 原来是文本字 `›`——一个字符的字形偏小、基线偏高，与鸿蒙的列表观感不同。换符号之后全应用只有
 * 这一处指示符来源（各个入口行都调 `EntryRow`），原来那个字面量已删除，不留着等下一次分叉。
 */
const CHEVRON_SIZE: number = 20;
/** 置灰时文字的不透明度：同账号页「登录流程进行中」那一档，全应用一个数。 */
const DISABLED_OPACITY: number = 0.4;
/** 长按阈值（批 #79 反馈第 5 条）：按住超过阈值开始连续加减。 */
const HOLD_THRESHOLD_MS: number = 400;
/**
 * 连续步进的节奏（批 #80 反馈 2026-12-27：长按观感「卡卡的」要更丝滑）：起步间隔、每步收窄量与下限。
 * 链式 `setTimeout`（上一步落定后再排下一步）取代定周期 `setInterval`——后者在主线程忙时积压掉拍，
 * 步进忽快忽慢就是「卡卡的」的来源之一；间隔随按住时长逐步收窄，观感上越按越快、不停顿。
 */
const REPEAT_START_MS: number = 150;
const REPEAT_ACCEL_MS: number = 10;
const REPEAT_MIN_MS: number = 60;

/**
 * 入口行（设计 §2.7.1）：标签 + 右端值 + 系统符号 `chevron_right`，整行可点。
 *
 * 右端的值承担两种含义——计数（关键词 `N 条`）与当前档（颜色模式）——都按辅助说明 13fp 排（§2.7.2）。
 * 值为空串时右端只留指示符：账号入口在没有保存过账号时就是这个形态。
 */
@ComponentV2
export struct EntryRow {
  @Require @Param label: ResourceStr;
  @Param value: ResourceStr = '';
  @Event onTap: () => void = () => {
  };

  build() {
    Row({ space: GAP }) {
      Text(this.label)
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.title_text'))
        .layoutWeight(1)
      Text(this.value)
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '50%' })
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(CHEVRON_SIZE)
        .fontColor([$r('app.color.loading_text')])
    }
    .width('100%')
    .height(ROW_HEIGHT)
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 开关行（设计 §2.7.1）：左标签 + 辅助说明 +（需要时）一句置灰原因，右开关。
 *
 * `desc` 是必填而不是可选：本应用里每个开关都有一句「关掉会发生什么」，没有说明的开关
 * 会让用户拿开关当试验。说明的排版固定两行（标签 + 13fp 说明），不留第三种形态。
 *
 * `available` 为假时开关不可用、标签与说明变淡，`hint` 解释为什么（外观页的「仅在深色模式下生效」）：
 * 一个不能用的开关不写理由，用户只会反复点它。
 */
@ComponentV2
export struct SwitchRow {
  @Require @Param label: ResourceStr;
  @Require @Param desc: ResourceStr;
  @Param isOn: boolean = false;
  /**
   * 开关是否可用。假时开关不响应，标签与说明变淡。
   *
   * 名字不叫 `enabled`：`CustomComponent` 自带同名通用属性，同名声明会与基类型冲突（`check arkts` 直接报错）。
   */
  @Param available: boolean = true;
  /** 置灰原因：给了就排第三行（13fp）。未置灰时不传，不占位。 */
  @Param hint: Resource | undefined = undefined;
  @Event onChange: (value: boolean) => void = (value: boolean) => {
  };

  build() {
    Row({ space: GAP }) {
      Column({ space: 2 }) {
        Text(this.label)
          .fontSize(FONT_BODY)
          .fontColor($r('app.color.title_text'))
          .opacity(this.available ? 1 : DISABLED_OPACITY)
          .width('100%')
        Text(this.desc)
          .fontSize(FONT_HINT)
          .fontColor($r('app.color.loading_text'))
          .opacity(this.available ? 1 : DISABLED_OPACITY)
          .width('100%')
        // 置灰原因不跟着变淡：它就是给「为什么不能点」看的，读不清等于没写
        if (this.hint !== undefined) {
          Text(this.hint)
            .fontSize(FONT_HINT)
            .fontColor($r('app.color.loading_text'))
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      // `isOn` 读的是 store 的值：写失败时 store 按盘重读，这个 Toggle 会跟着退回原状
      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .enabled(this.available)
        .onChange((value: boolean) => {
          this.onChange(value);
        })
    }
    .width('100%')
    // 最小行高与入口行 / 下拉行 / 读数行对齐（设计 §2.7.2）：两行文字落在 48vp 里垂直居中，
    // 带 `hint` 的三行文字按内容增高；只给最小高而不固定高，否则那句置灰原因会被截掉。
    .constraintSize({ minHeight: ROW_HEIGHT })
  }
}

/**
 * 下拉行（设计 §2.7.1 / §8，需求 A8，D78）：标签 + 右端系统 `Select`，下拉箭头由组件自己画，行高 48。
 *
 * 右端原来是「当前档 + 文本字 `⌄`」挂 `bindMenu`：箭头是字符、下拉是自绘的，与入口行那个系统符号
 * `chevron_right` 是两套观感。换成 `Select` 之后本应用不再自绘任何下拉指示符，形态就是鸿蒙的内置下拉框；
 * 菜单外观一律不覆盖（`optionBgColor` 一类不设），也就是用户点名要的那个内置样式。
 *
 * 选项顺序就是菜单顺序：`selected` 是这个数组里的下标，两者一一对应，索引到值的映射由调用方持有。
 *
 * `fontColor` 显式给色：`Select` 的字色默认取系统主题文字色（`sys.color.ohos_id_color_text_primary` 按
 * 内容主色不透明度），不跟本应用的辅助文字色走；不给的话右端文字与其余行的右端值不在同一档。
 */
@ComponentV2
export struct ChoiceRow {
  @Require @Param label: ResourceStr;
  /** 三项的显示文案，顺序即菜单顺序。 */
  @Require @Param options: SelectOption[];
  /** 当前档在 `options` 里的下标。 */
  @Param selected: number = 0;
  /** 右端显示的当前档文案。 */
  @Param value: ResourceStr = '';
  @Event onSelect: (index: number) => void = (index: number) => {
  };

  build() {
    Row({ space: GAP }) {
      Text(this.label)
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.title_text'))
        .layoutWeight(1)
      Select(this.options)
        .selected(this.selected)
        .value(this.value)
        .font({ size: FONT_HINT })
        .fontColor($r('app.color.loading_text'))
        .onSelect((index: number) => {
          this.onSelect(index);
        })
    }
    .width('100%')
    .height(ROW_HEIGHT)
  }
}

/**
 * 读数行（设计 §2.7.1 / §2.7.7）：标签 + 右端值，无指示符、不可点。
 *
 * 两格都走 `@Param`：行右端是活值时用它，不用按值收参数的 `@Builder`——`@Builder` 拿到的是调用那一刻的
 * 副本，`@Trace` 字段变了它不重画，存储页三行读数原来就是这个缺陷。
 * 关于页仍用页内 `AboutPage.infoRow`：那三行的值首帧就位、之后不再变（§2.7.1「一处例外：关于页」）。
 */
@ComponentV2
export struct ReadoutRow {
  @Require @Param label: ResourceStr;
  @Param value: ResourceStr = '';

  build() {
    Row() {
      Text(this.label)
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.title_text'))
        .layoutWeight(1)
      Text(this.value)
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
    }
    .width('100%')
    .height(ROW_HEIGHT)
  }
}

/**
 * 步进行（设计 §2.7.1 / D80，需求 F19 / F20，批 #79）：标签 + 胶囊步进（−/+ 与数值）+ 恢复入口。
 *
 * 胶囊是 `stepper_bg` 底色的圆角矩形（批 #80 反馈第 3 条：底色对齐系统 `Select` 静止态实测值，区别于 `row_active_bg` 的选中态高亮）：内从左到右 − 钮、数值文字、+ 钮；恢复入口在胶囊外、行右端
 * （系统符号 `arrow_counterclockwise`，默认值时置灰不可点）——同一设置的三个动作摆在一起，用户一眼
 * 看得出「恢复」在哪（D-d：不藏得太深）。
 *
 * 单一事件 `onCommit(value)`：夹持（−/+ 到界停住）、校验（行内输入非法 / 越界 / 空退回原值）与恢复值
 * 全在组件内部，值真变且合法才发出；页面只落盘、不做二次判定。行内输入态与草稿是本组件内部 `@Local`，
 * 页面不持；输入态只替换数值文字、不动胶囊与恢复入口，正常点击与输入不受干扰。
 */
@ComponentV2
export struct StepperRow {
  @Require @Param label: ResourceStr;
  @Require @Param value: number;
  @Require @Param min: number;
  @Require @Param max: number;
  @Param step: number = 5;
  @Require @Param resetValue: number;
  @Param suffix: string = '%';
  /** 行内输入框的唯一标识（批 #79 反馈第 2 条）：`TextInput` 的 `.id()`，`onAppear` 据此主动走焦弹键盘；应用内唯一，外观页两行各一。 */
  @Require @Param inputId: string;
  @Event onCommit: (value: number) => void = () => {
  };

  /** 行内输入态：假 = 显数值文字；真 = 显 `TextInput`。 */
  @Local editing: boolean = false;
  /** 输入草稿：只在 `editing` 态读写。 */
  @Local draft: string = '';
  /** 长按定时器（批 #79 反馈第 5 条）：按住阈值定时器与连续步进定时器；-1 为未启动。 */
  private holdTimer: number = -1;
  private repeatTimer: number = -1;
  /** 当前步进间隔（批 #80 反馈 2026-12-27）：链式 `setTimeout` 每步收窄，到 `REPEAT_MIN_MS` 封底。 */
  private repeatDelay: number = REPEAT_START_MS;

  private commit(next: number): void {
    if (next === this.value) {
      return;
    }
    this.onCommit(next);
  }

  private stepBy(delta: number): void {
    let next: number = this.value + delta;
    if (next < this.min) {
      next = this.min;
    }
    if (next > this.max) {
      next = this.max;
    }
    this.commit(next);
  }

  /** 进入输入态：草稿预填当前值。键盘自动弹出由 `TextInput` 的 `.onAppear` 主动走焦完成——`defaultFocus` 对动态插入的组件不生效（见 build）。 */
  private startEdit(): void {
    // 评审 #2（批 #80）：进输入态也清在飞的长按链——否则值在输入框背后被暗改（§2.7.1「输入态禁用 −/+」）
    this.stopRepeat();
    this.draft = this.value.toString();
    this.editing = true;
  }

  /** 提交输入：只认纯数字（`isDigits` 与 uid 同一把尺，拒空串 / `-` / `12.5` / `12abc`）且落在范围内；
   * 否则退回原值并退出输入态，不静默夹到边界（D-c）。 */
  private submitEdit(): void {
    this.editing = false;
    const text: string = this.draft.trim();
    if (!isDigits(text)) {
      return;
    }
    const num: number = Number.parseInt(text);
    if (num < this.min || num > this.max) {
      return;
    }
    this.commit(num);
  }

  /**
   * ± 钮触摸（批 #79 反馈第 5 条；2026-12-27 调优）：按下立即走一步，按住超过 `HOLD_THRESHOLD_MS` 起
   * 链式 `setTimeout` 连续加减、间隔逐步收窄（`scheduleRepeat`）。停止只认 `Up` / `Cancel`：
   * `Move` 一律忽略——手指按着移动不清定时器（反馈：移动点击位置数值不应停，只有不再按住才停）。
   * 官方文档的 `Cancel` 示例只列系统打断（按 Home 回桌面、折叠屏折叠切外屏），不含移动；
   * 此前「移动即停」的根因是本方法把 `Move` 与抬起同等处理。按住不足阈值即单击一步。
   * 取代原来的 `.onClick` 单步与定周期 `setInterval`。
   */
  private onStepTouch(delta: number, type: TouchType): void {
    if (type === TouchType.Down) {
      // 评审 #2（批 #80）：新按下接管前先清在飞的链——多指同压 ± 时被覆盖的链会失去引用、
      // `stopRepeat` 清不掉，抬手后数值继续步进（与「只有不再按住才停」相冲）
      this.stopRepeat();
      this.stepBy(delta);
      this.repeatDelay = REPEAT_START_MS;
      this.holdTimer = setTimeout(() => {
        this.scheduleRepeat(delta);
      }, HOLD_THRESHOLD_MS);
      return;
    }
    if (type === TouchType.Move) {
      return;
    }
    this.stopRepeat();
  }

  /** 链式排下一步：走一步、间隔收窄 `REPEAT_ACCEL_MS`（封底 `REPEAT_MIN_MS`）、再排下一步。 */
  private scheduleRepeat(delta: number): void {
    this.repeatTimer = setTimeout(() => {
      this.stepBy(delta);
      this.repeatDelay = Math.max(REPEAT_MIN_MS, this.repeatDelay - REPEAT_ACCEL_MS);
      this.scheduleRepeat(delta);
    }, this.repeatDelay);
  }

  /** 停连续步进：清两支定时器（阈值与链式步进）。 */
  private stopRepeat(): void {
    clearTimeout(this.holdTimer);
    clearTimeout(this.repeatTimer);
    this.holdTimer = -1;
    this.repeatTimer = -1;
  }

  aboutToDisappear(): void {
    this.stopRepeat();
  }

  build() {
    Row({ space: GAP }) {
      Text(this.label)
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.title_text'))
        .layoutWeight(1)
      // 胶囊：−/+ 与数值。点数值进入输入态。
      Row({ space: 0 }) {
        Text('−')
          .fontSize(FONT_BODY)
          .fontColor($r('app.color.loading_text'))
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          // 输入态置灰不可点（反馈第 4 条）：防 ± 在输入框背后偷偷改值
          .enabled(!this.editing)
          .opacity(this.editing ? DISABLED_OPACITY : 1)
          .onTouch((event: TouchEvent) => {
            this.onStepTouch(-this.step, event.type);
          })
        if (this.editing) {
          TextInput({ text: this.draft })
            .type(InputType.Number)
            .fontSize(FONT_BODY)
            .fontColor($r('app.color.title_text'))
            .width(64)
            .height(32)
            .textAlign(TextAlign.Center)
            .id(this.inputId)
            // 动态插入的组件 `defaultFocus` 不生效（反馈第 2 条）：挂载时主动走焦，手机默认走焦即弹键盘
            .onAppear(() => {
              this.getUIContext().getFocusController().requestFocus(this.inputId);
            })
            .onChange((value: string) => {
              this.draft = value;
            })
            .onSubmit(() => {
              this.submitEdit();
            })
            .onBlur(() => {
              this.submitEdit();
            })
        } else {
          Text(this.value.toString() + this.suffix)
            .fontSize(FONT_BODY)
            .fontColor($r('app.color.title_text'))
            .height(32)
            // 定宽（批 #80 反馈 2026-12-27：长按观感丝滑）：位数随值变化（100%→95%）时变宽会把 ± 钮与
            // 胶囊内容每步推着挪，观感上就是「卡卡的」抖动来源之一；定宽让胶囊内容纹丝不动，
            // 也与输入态 `TextInput` 的宽度对齐。「200%」在 15fp 下约 40vp，64 装得下。
            .width(64)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.startEdit();
            })
        }
        Text('+')
          .fontSize(FONT_BODY)
          .fontColor($r('app.color.loading_text'))
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .enabled(!this.editing)
          .opacity(this.editing ? DISABLED_OPACITY : 1)
          .onTouch((event: TouchEvent) => {
            this.onStepTouch(this.step, event.type);
          })
      }
      .padding({ left: 4, right: 4 })
      .borderRadius(16)
      .backgroundColor($r('app.color.stepper_bg'))
      // 恢复入口：常驻行右端，默认值时置灰不可点（D-d）；输入态也置灰不可点（反馈第 4 条）。
      SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
        .fontSize(20)
        .fontColor([$r('app.color.loading_text')])
        // 评审 #3（批 #80）：只有字形的控件要有可达名——`settings_stepper_reset` 键就是为它建的
        .accessibilityText($r('app.string.settings_stepper_reset'))
        .enabled(!this.editing)
        .opacity(this.editing || this.value === this.resetValue ? DISABLED_OPACITY : 1)
        .onClick(() => {
          if (!this.editing && this.value !== this.resetValue) {
            this.commit(this.resetValue);
          }
        })
    }
    .width('100%')
    .height(ROW_HEIGHT)
  }
}

/**
 * 规则副本没建起来时的占位（取不到宿主上下文，几乎不会发生，但不能装出空表）。
 * 八个路由共用这一句，不各写一遍文案——判断在 `SettingsRoutes.ets` 一处。
 */
@ComponentV2
export struct SettingsUnavailable {
  build() {
    Text($r('app.string.toast_rules_not_loaded'))
      .fontSize(FONT_HINT)
      .fontColor($r('app.color.loading_text'))
      .width('100%')
      .padding({ left: PADDING_H, right: PADDING_H, top: ROW_HEIGHT })
  }
}

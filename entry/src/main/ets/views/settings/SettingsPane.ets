import { HdsNavigation, HdsNavDestination } from '@kit.UIDesignKit';
import { AccountMeta } from '../../account/AccountService';
import { FONT_BODY, FONT_HINT, FONT_TITLE_BAR, LINE_HEIGHT_HINT } from '../../theme/TypeScale';
import { ROW_HEIGHT } from './SettingsRow';
import { AppearancePage } from './AppearancePage';
import { RulesPage } from './RulesPage';
import { KeywordsPage } from './KeywordsPage';
import { AuthorsPage } from './AuthorsPage';
import { ComboPage } from './ComboPage';
import { ComboKeywordsPage } from './ComboKeywordsPage';
import { HelpPage } from './HelpPage';
import { AccountPage } from './AccountPage';
import { StoragePage } from './StoragePage';
import { TransferPage } from './TransferPage';
import { AboutPage } from './AboutPage';
import {
  ComboKeywordsParam,
  ROUTE_ABOUT,
  ROUTE_ACCOUNT,
  ROUTE_APPEARANCE,
  ROUTE_AUTHORS,
  ROUTE_COMBO,
  ROUTE_COMBO_KEYWORDS,
  ROUTE_HELP,
  ROUTE_KEYWORDS,
  ROUTE_RULES,
  ROUTE_STORAGE,
  ROUTE_TRANSFER,
  ROUTE_SETTINGS,
  SettingsEnv,
  titleBarOf
} from './SettingsTypes';

const GAP: number = 8;
/** 左菜单列宽（vp）：官方设置左 pane 同量级；最小保真默认，上机观感后再调。 */
const MENU_WIDTH: number = 240;
const MENU_GAP: number = 4;
/** 选中行圆角：与账号列表当前行同一档（`AccountList` 的 ACTIVE_RADIUS = 12）。 */
const ROW_RADIUS: number = 12;
/** 左栏父标题行高（vp）：与 HDS 标题栏同档，让右栏标题栏与左栏标题行落在同一行（批 #76 第二轮）。 */
const TITLE_ROW_HEIGHT: number = 56;
const STATEMENT_GAP: number = 8;
/** 右栏内层导航的根目的地路由名（只在内层栈里，不推外层栈）：内容 = 当前选中的一级页。 */
export const PANE_ROOT: string = 'settings/pane-root';

/**
 * 右栏能显示的所有页面（需求 F18 主从分栏，批 #76）：五个一级入口 + 六个下钻页。
 * 下钻关系由回调接线表达（规则页四行、组合页作者行、规则页帮助），
 * 本文件只认页面身份与内层路由名——外层路由层与本文件之间因此没有 import 环。
 */
export enum PanePage {
  APPEARANCE = 0,
  RULES = 1,
  ACCOUNT = 2,
  STORAGE = 3,
  ABOUT = 4,
  KEYWORDS = 5,
  AUTHORS = 6,
  COMBO = 7,
  COMBO_KEYWORDS = 8,
  TRANSFER = 9,
  HELP = 10
}

/**
 * 面板状态单例（仿 `store/ViewportGate.ets` 的形状）：宽形态主从分栏的选中项与内层栈读数。
 *
 * - `current`：左菜单选中的一级页；初值与每次进设置都回到第一项「外观与行为」（对齐官方设置：右栏恒有内容）。
 * - `topName`：右栏内层栈的栈顶路由名；由每个内层目的地的 `onShown` 同步——HDS 返回钮、系统返回键、
 *   菜单切换三条弹出路径都收敛到 `onShown`，不靠某个方法记得更新。
 * - `drillUid`：下钻到组合关键字页时携带的作者 uid（窄形态走路由参数 `ComboKeywordsParam`，宽形态走这里）。
 * - `stack`：右栏内层栈的引用；分栏组件挂载时写入、卸载时清空。
 *
 * 只有宽形态读写它：窄形态一切照旧走外层 `NavPathStack`，本单例恒为初值，
 * 「窄态零改动」由数据流保证——窄态没有任何代码路径会写它。
 */
@ObservedV2
export class SettingsPaneState {
  @Trace current: PanePage = PanePage.APPEARANCE;
  @Trace topName: string = PANE_ROOT;
  @Trace drillUid: string = '';
  stack: NavPathStack | null = null;

  /** 右栏是否有下钻历史（`ExitGuard` 第⓪步与外层 `onBackPressed` 读它）：内层栈顶不是根。 */
  get drilled(): boolean {
    return this.stack !== null && this.topName !== PANE_ROOT;
  }

  /** 内层目的地的 `onShown` 同步栈顶：任何弹出路径都经过这里。 */
  syncTop(name: string): void {
    this.topName = name;
  }

  /** 点左菜单：直达该一级页；有下钻史时把内层栈弹回根。 */
  select(page: PanePage): void {
    this.current = page;
    this.drillUid = '';
    // topName 直接归位（批 #76 评审轮 3 #15）：归位不依赖根目的地的 `onShown` 回调——
    // 平台若在某些路径不重触发 onShown，drilled 残留为真会让返回键守卫空吃一次返回。
    this.topName = PANE_ROOT;
    // ensureRoot（批 #76 第三轮用户读数）：系统返回键把内层栈弹空后 `popToIndex(0)` 是空栈 no-op，
    // 切菜单右栏会永久空白——栈空时重铺根目的地。
    if (this.stack !== null) {
      if (this.stack.size() === 0) {
        this.stack.pushPathByName(PANE_ROOT, null);
      } else if (this.stack.size() > 1) {
        this.stack.popToIndex(0);
      }
    }
  }

  /** 从当前页下钻一页（规则页四行、组合页作者行、帮助）。 */
  drillTo(page: PanePage, uid?: string): void {
    if (this.stack === null) {
      return;
    }
    this.drillUid = uid === undefined ? '' : uid;
    if (page === PanePage.COMBO_KEYWORDS) {
      const param: ComboKeywordsParam = { uid: this.drillUid };
      this.stack.pushPathByName(paneRouteOf(page), param);
      return;
    }
    this.stack.pushPathByName(paneRouteOf(page), null);
  }

  /** 退回上一层；栈顶读数由根目的地的 `onShown` 同步回来。 */
  popDrill(): void {
    if (this.stack !== null && this.stack.size() > 1) {
      this.stack.pop();
    }
  }

  /** 进设置时复位（组件 `aboutToAppear` 调）：HDS 返回钮关设置页不走出栈链，残留的下钻态由这里清掉。 */
  reset(): void {
    this.current = PanePage.APPEARANCE;
    this.topName = PANE_ROOT;
    this.drillUid = '';
  }
}

/** 唯一面板实例：分栏组件与 `ExitGuard` 读同一份。 */
export const settingsPane: SettingsPaneState = new SettingsPaneState();

/** 页面身份 → 内层路由名（内层栈只认路由名）。 */
function paneRouteOf(page: PanePage): string {
  if (page === PanePage.APPEARANCE) {
    return ROUTE_APPEARANCE;
  }
  if (page === PanePage.RULES) {
    return ROUTE_RULES;
  }
  if (page === PanePage.ACCOUNT) {
    return ROUTE_ACCOUNT;
  }
  if (page === PanePage.STORAGE) {
    return ROUTE_STORAGE;
  }
  if (page === PanePage.ABOUT) {
    return ROUTE_ABOUT;
  }
  if (page === PanePage.KEYWORDS) {
    return ROUTE_KEYWORDS;
  }
  if (page === PanePage.AUTHORS) {
    return ROUTE_AUTHORS;
  }
  if (page === PanePage.COMBO) {
    return ROUTE_COMBO;
  }
  if (page === PanePage.COMBO_KEYWORDS) {
    return ROUTE_COMBO_KEYWORDS;
  }
  if (page === PanePage.TRANSFER) {
    return ROUTE_TRANSFER;
  }
  return ROUTE_HELP;
}

/** 内层路由名 → 页面身份；认不出的名字按第一项兜底（内层名字全部来自 `paneRouteOf`，兜底走不到）。 */
function pageOfRoute(name: string): PanePage {
  if (name === ROUTE_RULES) {
    return PanePage.RULES;
  }
  if (name === ROUTE_KEYWORDS) {
    return PanePage.KEYWORDS;
  }
  if (name === ROUTE_AUTHORS) {
    return PanePage.AUTHORS;
  }
  if (name === ROUTE_COMBO) {
    return PanePage.COMBO;
  }
  if (name === ROUTE_COMBO_KEYWORDS) {
    return PanePage.COMBO_KEYWORDS;
  }
  if (name === ROUTE_TRANSFER) {
    return PanePage.TRANSFER;
  }
  if (name === ROUTE_HELP) {
    return PanePage.HELP;
  }
  if (name === ROUTE_APPEARANCE) {
    return PanePage.APPEARANCE;
  }
  if (name === ROUTE_ACCOUNT) {
    return PanePage.ACCOUNT;
  }
  if (name === ROUTE_STORAGE) {
    return PanePage.STORAGE;
  }
  return PanePage.ABOUT;
}

/** 左栏父标题（批 #76 第三轮裁定）：左栏恒为设置总页面的菜单，标题恒「设置」——不随下钻变化
 *  （旧口径「钻三级显示屏蔽规则」被用户 2026-12-24 读数否掉）。 */
function parentTitleOf(): Resource {
  return $r('app.string.settings_title');
}

/** 右栏当前栈顶对应的页面身份：下钻时取栈顶，未下钻时取菜单选中项。 */
function topPageOf(): PanePage {
  return settingsPane.drilled ? pageOfRoute(settingsPane.topName) : settingsPane.current;
}

/**
 * 左菜单行（批 #76）：标签 + 右端值（账号名 / 缓存大小，与窄形态入口行同数据）+ 选中圆角高亮。
 *
 * 做成 `@ComponentV2` 而不是 `@Builder`：值要跟着账号表与缓存读数变，`@Builder` 按值传参会冻结
 * （记忆里的两次实证）；组件走 `@Param`，`@Trace` 变了行跟着重画。无 `chevron_right`——
 * 菜单的「可点进」语义由选中高亮承担，与官方设置左 pane 同形。
 */
@ComponentV2
struct MenuRow {
  @Require @Param label: ResourceStr;
  /** 右端值：账号名 / 缓存读数，两个来源都是 string（用 ResourceStr 会没有 `length` 可判）。 */
  @Param value: string = '';
  @Require @Param selected: boolean;
  @Event onTap: () => void = () => {
  };

  build() {
    Row({ space: GAP }) {
      Text(this.label)
        .fontSize(FONT_BODY)
        .fontColor($r('app.color.title_text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.value.length > 0) {
        Text(this.value)
          .fontSize(FONT_HINT)
          .fontColor($r('app.color.loading_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '50%' })
      }
    }
    .width('100%')
    .height(ROW_HEIGHT)
    .padding({ left: 12, right: 12 })
    .borderRadius(ROW_RADIUS)
    .backgroundColor(this.selected ? $r('app.color.row_active_bg') : Color.Transparent)
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 右栏内层目的地的内容（批 #76 第二轮；第三轮评审 #10 改按目的地自身身份渲染）：十一个页面按页面身份分支，
 * 回调一律写下钻栈。页面身份与 uid **在 builder 体内自读**（`page` getter / `settingsPane.drillUid`），不按值传参——
 * 顶层 `@Builder` 值传参会冻结参数（记忆里 MenuRow 两次实证）：根目的地的内容会停在初值页，
 * 只有属性链上的标题跟着 `@Trace` 更新。体内读则依赖跟踪正常。
 * 根目的地渲染菜单选中项（`routeName` 空串），下钻目的地渲染自己的路由名——每个目的地只渲染自己那一页：
 * 下层目的地保持挂载（搜索态 / 滚动位置随组件实例留下，§2.7.3），也不再出现三个目的地渲染同一页的重复实例。
 */
@ComponentV2
struct PanePageContent {
  @Require @Param env: SettingsEnv;
  /** 目的地自身的路由名；根目的地传空串（内容 = 菜单选中项）。 */
  @Param routeName: string = '';

  /** 页面身份自读：根目的地 = 菜单选中项，下钻目的地 = 自己的路由名；getter 读 `@Trace`，依赖跟踪正常。 */
  private get page(): PanePage {
    if (this.routeName === '') {
      return settingsPane.current;
    }
    return pageOfRoute(this.routeName);
  }

  build() {
    if (this.page === PanePage.APPEARANCE) {
    AppearancePage({
      store: this.env.store,
      sideKeyState: this.env.sideKeyState,
      onChanged: () => {
        this.env.onChanged();
      }
    })
  } else if (this.page === PanePage.RULES) {
    RulesPage({
      store: this.env.store,
      onOpenKeywords: () => {
        settingsPane.drillTo(PanePage.KEYWORDS);
      },
      onOpenAuthors: () => {
        settingsPane.drillTo(PanePage.AUTHORS);
      },
      onOpenCombos: () => {
        settingsPane.drillTo(PanePage.COMBO);
      },
      onOpenTransfer: () => {
        settingsPane.drillTo(PanePage.TRANSFER);
      },
      onChanged: () => {
        this.env.onChanged();
      }
    })
  } else if (this.page === PanePage.KEYWORDS) {
    KeywordsPage({
      store: this.env.store,
      search: this.env.searchKeywords,
      onChanged: () => {
        this.env.onChanged();
      }
    })
  } else if (this.page === PanePage.AUTHORS) {
    AuthorsPage({
      store: this.env.store,
      search: this.env.searchAuthors,
      onChanged: () => {
        this.env.onChanged();
      }
    })
  } else if (this.page === PanePage.COMBO) {
    ComboPage({
      store: this.env.store,
      search: this.env.searchCombo,
      onOpenKeywords: (authorUid: string) => {
        settingsPane.drillTo(PanePage.COMBO_KEYWORDS, authorUid);
      },
      onChanged: () => {
        this.env.onChanged();
      }
    })
  } else if (this.page === PanePage.COMBO_KEYWORDS) {
    ComboKeywordsPage({
      store: this.env.store,
      search: this.env.searchComboKeywords,
      uid: settingsPane.drillUid,
      onChanged: () => {
        this.env.onChanged();
      }
    })
  } else if (this.page === PanePage.TRANSFER) {
    TransferPage({
      store: this.env.store,
      onChanged: () => {
        this.env.onChanged();
      }
    })
  } else if (this.page === PanePage.HELP) {
    HelpPage()
  } else if (this.page === PanePage.ACCOUNT) {
    AccountPage({
      state: this.env.accountView,
      onSwitch: (id: string) => {
        this.env.onSwitchAccount(id);
      },
      onAdd: () => {
        this.env.onAddAccount();
      },
      onRename: (id: string, name: string) => {
        this.env.onRenameAccount(id, name);
      },
      onDelete: (id: string) => {
        this.env.onDeleteAccount(id);
      },
      onReLogin: () => {
        this.env.onReLogin();
      },
      avatarOf: (id: string) => this.env.avatarOf(id)
    })
  } else if (this.page === PanePage.STORAGE) {
    StoragePage({
      store: this.env.store,
      cacheView: this.env.cacheView
    })
  } else {
    AboutPage()
  }
  }
}

/**
 * 右栏内层目的地（批 #76 第二轮）：标题栏归 HDS——返回钮与沉浸光感都是 HDS 原生件
 * （`titleBarOf` 统一开 `systemMaterialEffect`），不再自绘圆钮。
 * 根目的地不显示返回钮（内层栈底，弹无可弹）；下钻目的地由 HDS 返回钮弹内层栈。
 * `onShown` 同步栈顶读数：任何弹出路径（HDS 返回钮 / 系统返回键 / 菜单切换）都收敛到 `syncTop`。
 * 内容按目的地自身身份渲染：`PanePageContent` 吃本目的地的 `routeName`（根 = 空串 = 菜单选中项，
 * 下钻 = 自己的路由名）——只有菜单选中项随 `@Trace` 变，页面身份不随栈顶变，下层目的地保持挂载。
 */
@Builder
export function paneDestination(name: string, env: SettingsEnv, param: Object) {
  HdsNavDestination() {
    Column() {
      PanePageContent({ env: env, routeName: name === PANE_ROOT ? '' : name })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
  .titleBar(name === PANE_ROOT ?
    titleBarOf(paneRouteOf(settingsPane.current), env) : titleBarOf(name, env))
  .hideBackButton(name === PANE_ROOT)
  // 返回键守卫（批 #76 第三轮）：平板与折叠屏钩子都可达（2026-12-25 平板模拟器实测）——
  // 有下钻史弹内层一层；根态弹外层栈关设置。内层栈弹空后由 `select` 的 ensureRoot 救回。
  .onBackPressed(() => {
    if (settingsPane.drilled) {
      settingsPane.popDrill();
      return true;
    }
    const names: string[] = env.stack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === ROUTE_SETTINGS) {
      env.stack.pop();
      return true;
    }
    return false;
  })
  .onShown(() => {
    settingsPane.syncTop(name);
  })
}

/**
 * 宽形态设置主从分栏（需求 F18 改版，批 #76；设计 §2.7.10）：左 = 父标题行 + 五个一级菜单（选中高亮），
 * 右 = 内层 `HdsNavigation`（根目的地放一级页，下钻页推内层栈，标题栏与返回钮全 HDS 原生 + 沉浸光感）。
 *
 * 本组件替换的是 `settings` 这一个路由目标的内容（外层仍是同一个 `HdsNavDestination`、同一套 HDS 标题栏），
 * 十一个子页组件原样复用——它们只吃参数包，不认自己是被推入的还是被分栏渲染的。
 * 下钻（规则页四行、组合页作者行、帮助）推内层栈，不推外层路由栈；
 * 返回键由外层目的地的 `onBackPressed` 与 `ExitGuard` 第⓪步接栈：栈顶是设置页且有下钻史时先弹内层。
 */
@ComponentV2
export struct SettingsMasterDetail {
  @Require @Param env: SettingsEnv;
  /** 右栏内层栈：与外层 `pathStack` 互不相干，只活在这个组件的存在期内。 */
  private paneStack: NavPathStack = new NavPathStack();

  /** 进设置复位面板并铺根目的地：默认选中第一项、内层栈清空后只剩根（HDS 返回钮关页不走出栈链，残留由这里清）。
   * 根目的地必须在 `aboutToAppear` 推：改挂 `onAppear` 实测会让弹出后根丢失、右栏空白不可恢复（批 #76 用户读数）。 */
  aboutToAppear(): void {
    settingsPane.reset();
    settingsPane.stack = this.paneStack;
    this.paneStack.clear();
    this.paneStack.pushPathByName(PANE_ROOT, null);
  }

  aboutToDisappear(): void {
    if (settingsPane.stack === this.paneStack) {
      settingsPane.stack = null;
    }
  }

  /** 账号入口右端的值：与窄形态 `SettingsHome.accountName()` 同一口径（设计 §2.7.4）。 */
  private accountName(): string {
    const active: AccountMeta | undefined =
      this.env.accountView.accounts.find((item: AccountMeta) => item.id === this.env.accountView.activeId);
    return active !== undefined ? active.name : '';
  }

  /** 菜单高亮：当前栈顶是一级页本体，或是它下钻出来的页（规则入口的六个后代都亮「屏蔽规则」）。 */
  private menuSelected(page: PanePage): boolean {
    const top: PanePage = topPageOf();
    if (top === page) {
      return true;
    }
    return page === PanePage.RULES &&
      (top === PanePage.KEYWORDS || top === PanePage.AUTHORS || top === PanePage.COMBO ||
        top === PanePage.COMBO_KEYWORDS || top === PanePage.TRANSFER || top === PanePage.HELP);
  }

  @Builder
  menuColumn() {
    Column({ space: MENU_GAP }) {
      // 左栏父标题行（批 #76 第二轮）：与右栏 HDS 标题栏同高同行——官方设置多级菜单的形态
      Text(parentTitleOf())
        .fontSize(FONT_TITLE_BAR)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.title_text'))
        .width('100%')
        .height(TITLE_ROW_HEIGHT)
        .padding({ left: 12 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      MenuRow({
        label: $r('app.string.settings_appearance'),
        selected: this.menuSelected(PanePage.APPEARANCE),
        onTap: () => {
          settingsPane.select(PanePage.APPEARANCE);
        }
      })
      MenuRow({
        label: $r('app.string.settings_rules'),
        selected: this.menuSelected(PanePage.RULES),
        onTap: () => {
          settingsPane.select(PanePage.RULES);
        }
      })
      MenuRow({
        label: $r('app.string.settings_account_manage'),
        value: this.accountName(),
        selected: this.menuSelected(PanePage.ACCOUNT),
        onTap: () => {
          settingsPane.select(PanePage.ACCOUNT);
        }
      })
      MenuRow({
        label: $r('app.string.settings_storage'),
        value: this.env.cacheView.cacheText,
        selected: this.menuSelected(PanePage.STORAGE),
        onTap: () => {
          settingsPane.select(PanePage.STORAGE);
        }
      })
      MenuRow({
        label: $r('app.string.settings_group_about'),
        selected: this.menuSelected(PanePage.ABOUT),
        onTap: () => {
          settingsPane.select(PanePage.ABOUT);
        }
      })
      Blank()
      // 分发声明常驻正文（需求 F17）：窄形态跟随末项「关于」之后；主从形态里菜单列就是它的家
      Text($r('app.string.statement_body'))
        .fontSize(FONT_HINT)
        .fontColor($r('app.color.loading_text'))
        .width('100%')
        .lineHeight(LINE_HEIGHT_HINT)
        .margin({ top: STATEMENT_GAP })
    }
    .width(MENU_WIDTH)
    .height('100%')
    .padding({ left: GAP, right: GAP, bottom: 16 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  paneDestinationBuilder(name: string, param: Object) {
    paneDestination(name, this.env, param);
  }

  build() {
    Row() {
      this.menuColumn()
      Divider()
        .vertical(true)
        .strokeWidth(1)
        .color($r('app.color.row_active_bg'))
      HdsNavigation(this.paneStack)
        .mode(NavigationMode.Stack)
        .navDestination(this.paneDestinationBuilder)
        .layoutWeight(1)
        .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
}
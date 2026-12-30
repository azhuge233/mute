import { webview } from '@kit.ArkWeb';
import { bundleManager } from '@kit.AbilityKit';
import { display, promptAction } from '@kit.ArkUI';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HdsNavigation, HdsNavigationTitleBarOptions, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import { MuteBridge } from '../bridge/MuteBridge';
import { ExitGuard } from '../views/ExitGuard';
import { MuteContent } from '../views/MuteContent';
import { StatusBanner } from '../views/MuteBanner';
import { AccountSheet } from '../views/AccountSheet';
import { AccountActions, AccountHooks, activeAccount } from '../account/AccountActions';
import { WebLoadGuard } from '../views/WebLoadGuard';
import { muteTitleBar } from '../views/NavTitleBar';
import { ROUTE_HELP, ROUTE_SETTINGS, SettingsEnv, settingsDestination } from '../views/settings/SettingsRoutes';
import { ROUTE_RULES } from '../views/settings/SettingsTypes';
import { PanePage, settingsPane } from '../views/settings/SettingsPane';
import { RuleSearchState } from '../views/settings/RuleSearch';
import { showToast } from '../views/Toast';
import { MuteStore } from '../store/MuteStore';
import { viewportGate } from '../store/ViewportGate';
import { RuleData } from '../data/RuleData';
import { SystemTheme, ThemeService } from '../theme/ThemeService';
import { HOME_URL, loadWhenAttached } from '../views/MuteWeb';
import { SideKeyScroll } from '../views/SideKeyScroll';
import { Haptics } from '../views/Haptics';
import { AccountMeta, AccountService, LOGIN_URL, LoginMode } from '../account/AccountService';
import { AccountAvatar } from '../account/AccountAvatar';
import { AccountViewState } from '../account/AccountViewState';
import { CacheService, CacheView } from '../data/CacheService';

const DOMAIN: number = 0x0001;
const TAG: string = 'WeiboHN';
/** 半屏弹层的高度（设计 §2.7.4「弹层是半屏（`SheetSize.MEDIUM`），高度由系统给」）。 */
const SHEET_HEIGHT: SheetSize = SheetSize.MEDIUM;
/** 整页缩放系数（批 #72 / 需求 F1 · A58）：形态缩放——折叠设备展开横屏时微博界面按比例缩小的档位；与用户缩放在 syncZoom 合成（批 #79 / D81）。 */
const WIDE_ZOOM: number = 0.8;

/**
 * MUTE 的 HDS 导航宿主（需求 F1、设计 §2.7.3 / §2.9）：`HdsNavigation` 承载全部页面，标题栏与返回按钮都归 HDS
 * （`titleBar(...)` + `titleMode(MINI)` 紧凑态，两个图标按钮走标题栏菜单）；内容层 `views/MuteContent.ets` 延伸到
 * 标题栏下方，设置八个子页是同一个 `NavPathStack` 上的 `HdsNavDestination`（D6：不加页面路由）。
 *
 * 本文件只做接线：账号动作与登录流程在 `account/AccountActions.ets`，启动看门狗在 `views/WebLoadGuard.ts`，
 * 标题栏配置在 `views/NavTitleBar.ets`，`Web` 装配与长按在 `views/MuteContent.ets`，主题映射在 `theme/ThemeService.ets`。
 * 状态管理 V2：宿主 `@Local`，子组件 `@Param` / `@Event` 单向连接。
 */
@Entry
@ComponentV2
struct MuteNavigation {
  /**
   * Web 控制器。`@Local` 而非普通字段：启动卡住时它会被换新（设计 §2.9 ③），换新要传到 `MuteContent` 与
   * `MuteWeb` 的 `@Param` 上，普通字段的变化不会触发重绘。
   */
  @Local controller: webview.WebviewController = new webview.WebviewController();
  private bridge: MuteBridge = new MuteBridge(this.controller);
  private pathStack: NavPathStack = new NavPathStack();
  /** 只拿提供者，不拿控制器值：重建后返回键自动打到新控制器上（§2.9 ③ 的对象清单）。 */
  private exitGuard: ExitGuard = new ExitGuard(() => this.controller, this.pathStack);
  private accountService: AccountService | undefined = undefined;
  private themeService: ThemeService | undefined = undefined;
  /** 启动看门狗（设计 §2.9 ③④）：计时、判定与重建次数都在它里面，宿主只接两个回调。 */
  private loadGuard: WebLoadGuard = new WebLoadGuard();
  @Local loading: boolean = true;
  /** 自动重建用尽仍没有 `page begin`：标题栏下挂可点重试横幅（§2.9 ④）。 */
  @Local loadFailed: boolean = false;
  /** 账号半屏弹层（设计 §2.7.4，B 方案）。 */
  @Local sheetShown: boolean = false;
  /** 重建键：`MuteWeb` 的键，自增即销毁重建组件（§2.9 ③）。 */
  @Local webEpoch: number = 0;
  /** 账号四个输入的观察对象：账号页、弹层与入口行只显示它们，读写都在 `account/AccountService.ets`。 */
  private accountView: AccountViewState = new AccountViewState();
  /**
   * 缓存读数的观察对象（设计 §2.7.7）：主设置页入口行右端与存储页读同一份，所以由宿主建一次、
   * 经 `SettingsEnv` 递进去——存储页清完缓存后主设置页那个值要跟着变，而设置页从子页返回时不重建。
   */
  private cacheView: CacheView = new CacheView();
  /** 四个规则列表页的搜索态（设计 §2.7.1 修订）：放大镜在标题栏、搜索框在页面，两份入口改同一对象。 */
  private searchKeywords: RuleSearchState = new RuleSearchState();
  private searchAuthors: RuleSearchState = new RuleSearchState();
  private searchCombo: RuleSearchState = new RuleSearchState();
  private searchComboKeywords: RuleSearchState = new RuleSearchState();
  /** 侧键滑动的订阅器（设计 §2.7.8）：控制器取提供者（重建后会换），高度由 `MuteWeb` 报进来。 */
  private sideKey: SideKeyScroll = new SideKeyScroll(() => this.controller, () => this.viewportHeight);
  /** `Web` 可视高度（vp）：侧键步长 = 它 × 60%；0 表示还没量到（首次滑动丢弃，不猜默认值）。 */
  private viewportHeight: number = 0;
  /** 页面前台标志：`onPageShow` / `onPageHide` 维护——`probe` 的异步往返期间页可能已经隐藏。 */
  private pageVisible: boolean = false;
  /** 本人主页被动捕获与头像解码（设计 §2.5）：宿主上下文不可用时为 undefined，标题栏退回系统符号。 */
  private avatarStore: AccountAvatar | undefined = undefined;
  /** 当前账号头像：传给标题栏账号按钮的图标位（A18）；无文件或解码失败时为 undefined。 */
  @Local avatarImage: PixelMap | undefined = undefined;
  /** 资料探针的键（设计 §2.5.1）：起探自增、读完置 0——探针销毁不能连带重建主 `Web`，所以与 `webEpoch` 分开。 */
  @Local probeEpoch: number = 0;
  /** 探针要回填的账号（账号表 id）与地址来源（账号表里的 uid，空串走发现档）。 */
  @Local probeAccountId: string = '';
  @Local probeUid: string = '';
  /** 设置、关键字表、作者表的单一内存副本；取不到宿主上下文时为 undefined（设置页出提示，不假装空表）。 */
  @Local store: MuteStore | undefined = undefined;
  /** 状态栏内容色：读不到时保持 undefined，不设该属性、保留平台默认（设计 §2.6）。 */
  @Local barStyle: SystemBarStyle | undefined = undefined;
  /** 折叠态与朝向两路监听的回调身份：退订要拿同一个引用（批 #72）。 */
  private foldListener: Callback<display.FoldStatus> = (): void => {
    this.syncZoom();
    this.syncViewport();
  };
  private displayListener: Callback<number> = (): void => {
    this.syncZoom();
    this.syncViewport();
  };
  /** 分发声明（需求 F17 / 设计 §2.7.9，批 #73）：当前版本号（启动读一次，与关于页同口径）；弹窗每页面实例至多弹一次。 */
  private versionName: string = '';
  private statementShown: boolean = false;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      hilog.error(DOMAIN, TAG, 'host context unavailable: store, theme and account services not created');
      return;
    }
    this.accountService = new AccountService(context);
    this.avatarStore = new AccountAvatar(context.filesDir);
    // 主题服务带一个回调：系统翻深浅色时把「系统明暗 + 状态栏内容色」一次交过来（设计 §2.6 / A38）——
    // 明暗写进 store，`MuteWeb` 的属性链随之重算；内容色重设一次状态栏。
    this.themeService = new ThemeService(context, (systemDark: boolean, color: string | undefined) => {
      this.applySystemDark(systemDark);
      this.applyBarStyle(color);
    });
    this.store = new MuteStore(new RuleData(context));
    // 触感反馈（需求 F15）：把总开关的读法绑给震动出口。它每次触发时现读，
    // 用户在设置里关了开关不用重新绑——也不会出现「绑定时开着、之后关了就忘了」的分叉
    Haptics.bind(() => this.store !== undefined && this.store.settings.hapticFeedback);
    this.reloadAccounts();
    this.applyTheme();
    // 引擎装好后回推一次（设计 §2.3 第 11 条）：`ready` 之前引擎不判定，不回推就等于过滤不生效
    this.bridge.onReady = () => {
      this.publish();
    };
    // 站内跳转的第二触发（设计 §2.5 / D38 的触发 ②）：站点是 SPA，从时间线点进 /profile/<uid> 不发
    // 整页加载，`onPageEnd` 一次都不跑（读数：11:33 那次点击，日志没有第二条 page end）。注入侧在地址
    // 真变了时自报一条 `navigated`，这里接进与网页事件「页面结束」同一套判定，不另写一套。
    this.bridge.onNavigated = (url: string) => {
      if (url.length === 0) {
        return;
      }
      this.accountActions().handlePageEnd(url);
    };
    // 条带「管理」按钮被点（批 #82 / 设计 §2.3 第 23 条）：直达屏蔽规则页——ROUTE_RULES 是独立目的地，
    // 不经过设置首页；与标题栏设置按钮同一条 pushPathByName 通道。
    this.bridge.onManageRules = () => {
      this.pathStack.pushPathByName(ROUTE_RULES, null);
    };
    this.startWatchdog();
    // 侧键滑动（设计 §2.7.8）：先查设备是否上报这两个键（开关关着也要知道，否则界面上的开关没有依据）；
    // 查询是异步的，结果落在 `sideKeyState` 上，设置页读的是同一个对象
    void this.sideKey.probe(() => this.sideKeyOn());
    // 整页缩放（批 #72 / 需求 F1 · A58）：折叠态变化与屏幕旋转两路都重算一次；启动先算一次
    display.on('foldStatusChange', this.foldListener);
    display.on('change', this.displayListener);
    this.syncZoom();
    // 宽形态门初值（需求 F18）：与 zoom 同源同次回调，之后由监听更新
    this.syncViewport();
    // 分发声明（需求 F17）：版本号读一次；弹窗判定推迟到页面加载完成后（onPageEnd）
    this.readVersionName();
  }

  aboutToDisappear(): void {
    // 页面走了还挂着计时器，回调会打在一次不该发生的重建上
    this.loadGuard.clear();
    // 侧键订阅必须退掉：不退订就是替下一个前台应用吃掉一次滑动（设计 §2.7.8 的生命周期约束）；
    // 清前台标志同理，拦住销毁后可能返回的那次异步订阅
    this.pageVisible = false;
    this.sideKey.unsubscribe();
    display.off('foldStatusChange', this.foldListener);
    display.off('change', this.displayListener);
  }

  /**
   * 整页缩放合成值（批 #72 / 需求 F1 · A58；批 #79 起叠加用户缩放，设计 D81）：形态缩放——
   * 折叠设备**展开且横屏**时 0.8，其余 1；合成值 = 形态缩放 × 用户缩放 / 100。
   * 折叠态与朝向每次现读 display；读不到（不可折叠 / 查询抛错）形态按 1——宁可没缩也不误缩。
   * 变化才推：`publish()` 三条幂等推送走同一条通道；用户缩放落 `settings.userZoomPercent`，
   * 合成值只推不落盘。
   */
  private syncZoom(): boolean {
    const store: MuteStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    let formZoom: number = 1;
    let foldable: boolean = false;
    let fold: number = -1;
    let w: number = 0;
    let h: number = 0;
    try {
      foldable = display.isFoldable();
      fold = foldable ? display.getFoldStatus() : -1;
      const d: display.Display = display.getDefaultDisplaySync();
      w = d.width;
      h = d.height;
      if (foldable && fold === display.FoldStatus.FOLD_STATUS_EXPANDED && w > h) {
        formZoom = WIDE_ZOOM;
      }
    } catch (error) {
      formZoom = 1;
    }
    // 合成值 = 形态缩放 × 用户缩放 / 100（批 #79 / 设计 D81）：默认 100% 时与 1.8.0 一致；
    // 用户缩放落 settings，合成值只推不落盘。
    const next: number = formZoom * (store.settings.userZoomPercent / 100);
    hilog.info(DOMAIN, TAG, 'zoom sync: foldable=%{public}d fold=%{public}d w=%{public}d h=%{public}d form=%{public}f user=%{public}d next=%{public}f visible=%{public}d',
      foldable, fold, w, h, formZoom, store.settings.userZoomPercent, next, this.pageVisible ? 1 : 0);
    if (store.zoom !== next) {
      store.zoom = next;
      // 只在前台推：冷启动时 web 层还没挂上，展开横屏下这一次推送与窗口装配竞态（批 #73 的退出现场）；
      // 冷启动的首推由 onPageEnd 的 publish 兜底（configJson 带 zoom），热路径在前台、照旧即推。
      // 返回值告诉调用方这一次推没推：onPageShow 靠它避免回前台双推（评审第 2 轮发现 13）。
      if (this.pageVisible) {
        this.publish();
        return true;
      }
    }
    return false;
  }

  // ---- 侧键滑动（设计 §2.7.8 / 需求 F13）----

  /**
   * 该不该订阅（设计 §2.7.8）：前台 + 开关两条都成立，缺一不可。
   * 设备支不支持由 `supportKeysSync` 的查询结果决定，不由开关决定。
   */
  private sideKeyOn(): boolean {
    return this.pageVisible && this.store !== undefined && this.store.settings.sideKeyScroll;
  }

  /** 让订阅状态跟上「前台 + 开关」：开着就订阅，否则退订（退订才恢复系统默认响应）。 */
  private syncSideKey(): void {
    if (this.sideKeyOn()) {
      this.sideKey.subscribe();
    } else {
      this.sideKey.unsubscribe();
    }
  }

  /** 进前台：先置前台标志再恢复订阅（退后台时已经退订过）；页面已加载时补推一次 zoom（批 #72 评审发现 2）。 */
  onPageShow(): void {
    this.pageVisible = true;
    this.syncSideKey();
    // 缓存读数单点触发（批 #76 第三轮用户读数）：宽形态主从分栏不经过 SettingsHome，
    // 存储行右端值会停在初值「—」；readStats 收到这个形态无关的单点，SettingsHome 的重复触发已删。
    CacheService.readStats(this.cacheView);
    // 回前台对账（评审第 2 轮发现 13）：后台期间形态变化且平台派发了事件时，syncZoom 只写了
    // store.zoom（前台门挡住推送），回前台重算相等、返回 false，这里补一发；平台没派发事件时
    // store.zoom 仍是旧值，syncZoom 重算有变、自己推掉并返回 true，这里不再推——一次回前台
    // 至多一发推送。冷启动 loading 仍为真、跳过（批 #73 的退出现场）。
    if (!this.loading) {
      // 宽形态门回前台对账（评审轮 1 发现 1）：后台期间折叠 / 展开且平台没派发事件时，
      // 门还停旧值；与 syncZoom 同形重算一次，变化才写
      this.syncViewport();
      if (!this.syncZoom()) {
        this.publish();
      }
    }
  }

  /** 离开前台：先清标志再退订——清标志也拦住异步查询返回后的那次订阅。 */
  onPageHide(): void {
    this.pageVisible = false;
    this.sideKey.unsubscribe();
  }

  /**
   * 宽形态门（需求 F18 / 设计 §2.7.10，批 #74 / #75）：与 zoom 同一条回调里写 viewportGate——
   * 平板（deviceInfo.deviceType === 'tablet'，横竖持都进）或折叠屏展开态 = wide，
   * 其余（直板机、折叠态、查询抛错）= false。变化才写，避免无谓重画。
   */
  private syncViewport(): void {
    let wide: boolean = false;
    try {
      wide = deviceInfo.deviceType === 'tablet' ||
        (display.isFoldable() && display.getFoldStatus() === display.FoldStatus.FOLD_STATUS_EXPANDED);
    } catch (error) {
      wide = false;
      // 查询抛错也留读数（评审轮 1 发现 5）：上机读到「某机不退双列」时分得清是判假还是抛错
      hilog.error(DOMAIN, TAG, 'viewport gate query failed: %{public}s', JSON.stringify(error));
    }
    if (viewportGate.wide !== wide) {
      viewportGate.wide = wide;
      hilog.info(DOMAIN, TAG, 'viewport gate: wide=%{public}d', wide ? 1 : 0);
    }
  }

  /** 读当前版本号（bundle 信息，与关于页同口径）；读失败留空——空着不弹弹窗（宁可晚弹不可误判版本）。 */
  private readVersionName(): void {
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.versionName = info.versionName;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'bundle info read failed: %{public}d %{public}s', err.code, err.message);
    }
  }

  /**
   * 分发声明弹窗（需求 F17 / 设计 §2.7.9）：页面加载完成后弹一次（首启或升级后）；
   * 关闭时把当前版本号落盘，同版本不再弹。每页面实例至多弹一次，重载不重复弹。
   */
  private maybeShowStatement(): void {
    const store: MuteStore | undefined = this.store;
    if (this.statementShown || store === undefined || this.versionName.length === 0) {
      return;
    }
    if (!store.statementDialogPending(this.versionName)) {
      return;
    }
    this.statementShown = true;
    this.getUIContext().getPromptAction().showDialog({
      message: $r('app.string.statement_body'),
      buttons: [{
        text: $r('app.string.statement_dialog_ok'),
        color: $r('sys.color.ohos_id_color_text_primary_activated')
      }]
    })
      .then((result: promptAction.ShowDialogSuccessResponse) => {
        // 关闭时落盘当前版本号（批 #73 / 需求 F17）：同版本不再弹
        if (result.index === 0) {
          // 落盘失败不吞（设计 §2.7.6 口径）：记错误码，失败可观测
          if (!store.dismissStatement(this.versionName)) {
            hilog.error(DOMAIN, TAG, 'statement dismiss write failed');
          }
        }
      })
      .catch((error: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'statement dialog failed: %{public}d %{public}s', error.code, error.message);
      });
  }

  // ---- 启动看门狗（设计 §2.9 ③④）----

  /** 接上两个回调并开表：8 秒没有 `page begin` 判 `web stalled`，重建最多两次，用尽转可点出口。 */
  private startWatchdog(): void {
    this.loadGuard.watch(() => {
      this.rebuildWeb();
    }, () => {
      hilog.error(DOMAIN, TAG, 'web load failed: attempts=%{public}d', this.loadGuard.usedAttempts());
      this.loading = false;
      this.loadFailed = true;
    });
    this.loadGuard.start(Date.now());
  }

  /**
   * 重建 `Web`（设计 §2.9 ③ 的对象清单）：换新控制器 → 桥重挂控制器 → epoch 自增。
   * 旧控制器绑在没建起来的 NWeb 上，复用只会再失败一次；`MuteWeb` 随 epoch 换键销毁重建，`src` 重新发起首屏。
   */
  private rebuildWeb(): void {
    hilog.info(DOMAIN, TAG, 'web stalled: attempt=%{public}d', this.loadGuard.usedAttempts());
    this.controller = new webview.WebviewController();
    this.bridge.attachController(this.controller);
    this.webEpoch++;
    hilog.info(DOMAIN, TAG, 'web rebuilt: epoch=%{public}d', this.webEpoch);
  }

  /** 点重试横幅（设计 §2.9 ④）：重建一次，不再自动重试；再卡住时又是这张横幅。 */
  private retryLoad(): void {
    this.loadFailed = false;
    this.loading = true;
    this.loadGuard.retry(Date.now());
    this.rebuildWeb();
  }

  // ---- 设置与主题的接线（设计 §2.6 / §2.7）----

  /**
   * 三模式一处发出（设计 §2.6）：原生 `setColorMode` + 系统明暗落 store + 状态栏内容色。
   * 网页那两档是 `Web` 组件的声明式属性，由 `MuteWeb` 从 store 的三个 `@Trace` 字段算出来——
   * 本函数只把系统明暗交给 store，中间没有第二份副本。
   */
  private applyTheme(): void {
    const store: MuteStore | undefined = this.store;
    const theme: ThemeService | undefined = this.themeService;
    if (store === undefined || theme === undefined) {
      return;
    }
    const result: SystemTheme = theme.apply(store.settings.colorMode);
    this.applySystemDark(result.systemDark);
    this.applyBarStyle(theme.statusBarContentColor());
  }

  /**
   * 系统明暗落 store（设计 §2.6 / D50）：启动与翻色两处都走它。
   * store 还没建起来（取不到宿主上下文）时什么也不做——那时 `MuteWeb` 也还没挂。
   */
  private applySystemDark(systemDark: boolean): void {
    const store: MuteStore | undefined = this.store;
    if (store !== undefined) {
      store.systemDark = systemDark;
    }
  }

  /** 状态栏内容色只在这一处落地：`applyTheme` 与系统深浅色变化回调都走它；读不到就不设该属性。 */
  private applyBarStyle(color: string | undefined): void {
    this.barStyle = color !== undefined ? { statusBarContentColor: color } : undefined;
  }

  /**
   * 推规则与配色给注入侧（设计 §2.7「即时生效」；总开关关闭时推的是空规则）。
   * 三条都是幂等推送：分不清这次改的是规则还是主题也不吃亏，代价只是一次 `runJavaScript`。
   */
  private publish(): void {
    const store: MuteStore | undefined = this.store;
    if (store === undefined) {
      return;
    }
    this.bridge.applyConfig(store.configJson());
    this.bridge.rescan();
    this.bridge.setTheme(store.settings.colorMode);
  }

  /**
   * 返回键（需求 F1、设计 §8「返回键」）：实现与文案在 `views/ExitGuard.ets`，此处恒返回 true——
   * 返回 false 等于把这次返回交回系统，应用会直接退出、绕过二次确认。
   */
  onBackPress(): boolean {
    return this.exitGuard.handleBack(this.getUIContext());
  }

  // ---- 账号（S2，需求 F7）----

  /** 重新读账号表与活动账号；横幅跟随活动账号的失效标记。 */
  private reloadAccounts(): void {
    const service = this.accountService;
    if (service === undefined) {
      return;
    }
    this.accountView.accounts = service.listAccounts();
    this.accountView.activeId = service.activeAccountId();
    const active: AccountMeta | undefined = activeAccount(this.accountView);
    this.accountView.expired = active !== undefined ? active.expired : false;
    // 头像跟着账号表一起重读：本人主页回填后由 `reloadView` 一次走到这里（A18 / A24）
    this.refreshAvatar();
  }

  /**
   * 取当前账号的头像文件（本地已有则同步解码）；没有文件、没活动账号、取不到上下文时均为 undefined。
   *
   * 换下来的那一张必须显式释放：`PixelMap` 持有原生解码内存，只在界面状态里换引用的话，
   * 每次 `reloadAccounts()`（切账号、改名、本人主页回填、删除都走它）都会多留一张不回收的图。
   */
  private refreshAvatar(): void {
    const store: AccountAvatar | undefined = this.avatarStore;
    const activeId: string = this.accountView.activeId;
    const image: PixelMap | undefined = (store !== undefined && activeId.length > 0)
      ? store.loadAvatar(activeId) : undefined;
    const previous: PixelMap | undefined = this.avatarImage;
    this.avatarImage = image;
    if (previous !== undefined && previous !== image) {
      previous.release()
        .catch((error: BusinessError) => {
          hilog.info(DOMAIN, TAG, 'avatar release failed: %{public}d', error.code);
        });
    }
  }

  /** 载入地址：给地址就载入它（取消登录、在登录页上点「完成」之后回时间线）。 */
  private loadUrl(url: string): void {
    try {
      this.controller.loadUrl(url);
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'web load failed: %{public}d %{public}s', err.code, err.message);
    }
  }

  /**
   * 刷新当前页（切账号、删除活动账号之后）。与 `loadUrl` 分开：刷新不覆盖地址，
   * 用户在子页刷新后仍停在子页，不会被拽回时间线。
   */
  private refreshWeb(): void {
    try {
      this.controller.refresh();
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, 'web refresh failed: %{public}d %{public}s', err.code, err.message);
    }
  }

  /**
   * 取某个账号的头像（设计 §2.7.4 / A29）：账号弹层与账号管理页共用的同一个回调。
   * 读盘与裁圆只在 `account/AccountAvatar.ets` 一处，两个列表挂载点都只拿到 `PixelMap`。
   */
  private avatarOf(id: string): PixelMap | undefined {
    const store: AccountAvatar | undefined = this.avatarStore;
    return store !== undefined ? store.loadAvatar(id) : undefined;
  }

  /** 账号动作的全部依赖（`account/AccountActions.ets` 的接口）：宿主只给接线，判定与提示都在那边。 */
  private accountActions(): AccountActions {
    const hooks: AccountHooks = {
      homeUrl: HOME_URL,
      reloadView: () => {
        this.reloadAccounts();
      },
      toast: (message: Resource) => {
        showToast(this.getUIContext(), message);
      },
      refreshWeb: () => {
        this.refreshWeb();
      },
      loadUrl: (url: string) => {
        this.loadUrl(url);
      },
      controllerOf: () => this.controller,
      avatar: this.avatarStore,
      loadLoginPage: () => loadWhenAttached(this.controller, LOGIN_URL),
      // 资料探针（设计 §2.5.1 / A24）：登录收尾与切换成功后由动作层喊一声，宿主挂出隐藏 Web。
      // 自增键 = 新建一个探针（上一个读完就已经置 0 掉了）。
      onProfileProbe: (accountId: string, uid: string) => {
        this.probeAccountId = accountId;
        this.probeUid = uid;
        this.probeEpoch++;
      },
      onLoginStarted: () => {
        // 登录在 Web 上完成：先退回时间线，登录页与「正在登录微博…」横幅都在那一层
        this.pathStack.clear();
        this.sheetShown = false;
      }
    };
    return new AccountActions(this.accountService, this.accountView, this.pathStack, hooks);
  }

  /**
   * 设置页一组的状态与回调（设计 §2.7.1）：九个 `HdsNavDestination` 的 builder 在
   * `views/settings/SettingsRoutes.ets`，全局 builder 拿不到宿主状态，只能由这一处送进去。
   */
  private settingsEnv(): SettingsEnv {
    return {
      store: this.store,
      stack: this.pathStack,
      accountView: this.accountView,
      cacheView: this.cacheView,
      onChanged: () => {
        this.applyTheme();
        // 用户缩放可能刚变（批 #79 / D81）：先重算合成值再发布——syncZoom 把新合成值写进 store.zoom，
        // publish 随 config 推出去；syncZoom 自己的前台推与这一发 publish 是同一条幂等通道，多一发不吃亏。
        this.syncZoom();
        this.publish();
        // 侧键开关可能刚变：让订阅状态跟上来（关掉时立刻退订，不等下一次切页）
        this.syncSideKey();
      },
      // 帮助钮随形态分叉（批 #76 评审 #1）：宽形态且分栏在场走内层下钻栈，否则推外层路由栈
      onOpenHelp: () => {
        if (viewportGate.wide && settingsPane.stack !== null) {
          settingsPane.drillTo(PanePage.HELP);
          return;
        }
        this.pathStack.pushPathByName(ROUTE_HELP, null);
      },
      onSwitchAccount: (id: string) => {
        this.accountActions().switchAccount(id);
      },
      onAddAccount: () => {
        this.accountActions().startLoginFlow(LoginMode.ADD);
      },
      onRenameAccount: (id: string, name: string) => {
        this.accountActions().renameAccount(id, name);
      },
      onDeleteAccount: (id: string) => {
        this.accountActions().deleteAccount(id);
      },
      onReLogin: () => {
        this.accountActions().startLoginFlow(LoginMode.RELOGIN);
      },
      avatarOf: (id: string) => this.avatarOf(id),
      sideKeyState: this.sideKey.state,
      searchKeywords: this.searchKeywords,
      searchAuthors: this.searchAuthors,
      searchCombo: this.searchCombo,
      searchComboKeywords: this.searchComboKeywords
    };
  }

  /**
   * 路由表：逐页的 builder 在 `views/settings/SettingsRoutes.ets`，这里只把状态递进去。
   * `param` 是 `NavPathStack.pushPathByName` 带过来的路由参数（设计 §2.7.1 / §2.12.4），
   * 宿主不读它、原样转交；目前只有组合关键字页用它（`ComboKeywordsParam`）。
   */
  @Builder
  destinationBuilder(name: string, param: Object) {
    settingsDestination(name, this.settingsEnv(), param);
  }

  /** 半屏账号弹层的内容（设计 §2.7.4）：与账号页同一个列表组件，两个挂载点一份实现。
   * 「新增账号」按钮在列表组件里（D21），弹层只把这件事转给宿主——否则弹层里就只剩切换可用。 */
  @Builder
  accountSheet() {
    AccountSheet({
      state: this.accountView,
      onSwitch: (id: string) => {
        this.sheetShown = false;
        this.accountActions().switchAccount(id);
      },
      onAdd: () => {
        // 关弹层的事归 `onLoginStarted`：登录流程真的开始了才关，没开始就留在原地
        this.accountActions().startLoginFlow(LoginMode.ADD);
      },
      onRename: (id: string, name: string) => {
        this.accountActions().renameAccount(id, name);
      },
      onDelete: (id: string) => {
        this.accountActions().deleteAccount(id);
      },
      onReLogin: () => {
        this.sheetShown = false;
        this.accountActions().startLoginFlow(LoginMode.RELOGIN);
      },
      avatarOf: (id: string) => this.avatarOf(id)
    })
  }

  /** 标题栏配置在 `views/NavTitleBar.ets`，三处回调与当前账号头像在这里接上（A30 的刷新按钮是第三个）。 */
  private titleBarOptions(): HdsNavigationTitleBarOptions {
    return muteTitleBar(() => {
      this.sheetShown = true;
    }, () => {
      this.pathStack.pushPathByName(ROUTE_SETTINGS, null);
    }, () => {
      // 刷新（反馈④ / A30 / §2.5.2）：切换卡住或页面卡在渲染上时的手动出口，重载当前页
      this.refreshWeb();
    }, this.avatarImage);
  }

  /**
   * 资料探针读完了（设计 §2.5.1 / A24）：先把键置 0 销毁组件，再回填。
   * 三样都为空（对方主页 / 未登录 / 超时）由 `applyProbeProfile` 自己挡下，不回写空值——
   * 「不写空值」只留一处判据。
   */
  private handleProbeDone(uid: string, nickname: string, avatarUrl: string): void {
    const accountId: string = this.probeAccountId;
    this.probeEpoch = 0;
    this.accountActions().applyProbeProfile(accountId, uid, nickname, avatarUrl)
      .catch((error: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'profile probe apply failed: %{public}d %{public}s', error.code, error.message);
      });
  }

  /**
   * 页面加载失败（设计 §8 加载层）：主框架失败且登录流程在途时按「取消」收尾——
   * 不收尾的话快照写入一直挂着，原账号快照回不来。子资源失败不算（`isMainFrame` 为假）。
   */
  private handlePageFailed(isMainFrame: boolean): void {
    this.loading = false;
    const service: AccountService | undefined = this.accountService;
    if (isMainFrame && service !== undefined && service.loginMode() !== LoginMode.NONE) {
      this.accountActions().cancelLoginFlow();
    }
  }

  build() {
    // 外层 Stack 只为满足「@Entry 的 build 根必须是容器」：HdsNavigation 是 HDS 的容器组件，
    // 但构建期的根容器判据不认外部库组件，包一层上层容器即可。
    Stack() {
      HdsNavigation(this.pathStack) {
        Stack({ alignContent: Alignment.Top }) {
          // 内容层（Web + 长按菜单层 + 加载层）在 `views/MuteContent.ets`：三者共用一个 Stack，
          // 整块延伸到标题栏下方（需求 F1 的沉浸），宿主只接它抛回的四件事与「规则改了」这一条。
          MuteContent({
            controller: this.controller,
            bridge: this.bridge,
            store: this.store,
            loading: this.loading,
            webEpoch: this.webEpoch,
            probeEpoch: this.probeEpoch,
            probeUid: this.probeUid,
            onProbeDone: (uid: string, nickname: string, avatarUrl: string) => {
              this.handleProbeDone(uid, nickname, avatarUrl);
            },
            onFirstPaint: () => {
              this.loading = false;
              this.loadFailed = false;
            },
            onPageBegin: (url: string) => {
              // 页面真的开始了：停看门狗，撤掉失败横幅（正常启动的路径不触发重建与出口）
              this.loadGuard.pageBegin();
              this.loadFailed = false;
            },
            onPageEnd: (url: string) => {
              // 撤加载层 → 账号判定 → 补推一次规则与配色（注入侧此刻才装好）
              this.loading = false;
              this.loadFailed = false;
              this.accountActions().handlePageEnd(url);
              this.publish();
              // 分发声明弹窗（需求 F17）：页面加载完成后才弹，避开装配期
              this.maybeShowStatement();
            },
            onPageError: (isMainFrame: boolean) => {
              this.handlePageFailed(isMainFrame);
            },
            onRulesChanged: () => {
              this.publish();
            },
            onViewportHeight: (height: number) => {
              this.viewportHeight = height;
            }
          })
            .width('100%')
            .height('100%')
          // 横幅层：贴在内容层顶边（与内容一起落在标题栏之下），状态就在网页顶上一条
          Column() {
            StatusBanner({
              loginBusy: this.accountView.loginBusy,
              loadFailed: this.loadFailed,
              expired: this.accountView.expired,
              onLoginDone: () => {
                this.accountActions().finishLoginFlow(true);
              },
              onLoginCancel: () => {
                this.accountActions().cancelLoginFlow();
              },
              onRetry: () => {
                this.retryLoad();
              },
              onReLogin: () => {
                this.accountActions().startLoginFlow(LoginMode.RELOGIN);
              }
            })
          }
          .width('100%')
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.page_bg'))
        // 账号按钮开半屏弹层（设计 §2.7.4）：与设置页里的账号管理页并存，两个挂载点共用同一个列表组件
        .bindSheet(this.sheetShown, this.accountSheet(), {
          height: SHEET_HEIGHT,
          dragBar: true,
          showClose: true,
          title: { title: $r('app.string.account_title') },
          onDisappear: () => {
            this.sheetShown = false;
          }
        })
      }
      .titleBar(this.titleBarOptions())
      .titleMode(HdsNavigationTitleMode.MINI)
      // 主界面没有上一层，紧凑态下 HDS 会默认画一个返回按钮：点它只会走到网页历史或退出确认，
      // 一个「回上一页」的字形做的是这两件事。子页的返回按钮长在各自的 `HdsNavDestination` 上，不受这行影响
      .hideBackButton(true)
      .mode(NavigationMode.Stack)
      .systemBarStyle(this.barStyle, this.barStyle)
      .navDestination(this.destinationBuilder)
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}

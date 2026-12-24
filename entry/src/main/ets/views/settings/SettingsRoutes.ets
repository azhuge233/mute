import { HdsNavDestination } from '@kit.UIDesignKit';
import { CacheService } from '../../data/CacheService';
import { viewportGate } from '../../store/ViewportGate';
import { AboutPage } from './AboutPage';
import { AccountPage } from './AccountPage';
import { AppearancePage } from './AppearancePage';
import { AuthorsPage } from './AuthorsPage';
import { ComboKeywordsPage } from './ComboKeywordsPage';
import { ComboPage } from './ComboPage';
import { HelpPage } from './HelpPage';
import { KeywordsPage } from './KeywordsPage';
import { RulesPage } from './RulesPage';
import { SettingsHome, SettingsTarget } from './SettingsHome';
import { SettingsMasterDetail, settingsPane } from './SettingsPane';
import { SettingsUnavailable } from './SettingsRow';
import { StoragePage } from './StoragePage';
import { TransferPage } from './TransferPage';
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
  ROUTE_SETTINGS,
  ROUTE_STORAGE,
  ROUTE_TRANSFER,
  SettingsEnv,
  comboUidOf,
  titleBarOf
} from './SettingsTypes';

/** 回导：外层调用方（`pages/Index.ets`）认的还是这一个入口拿路由名与环境包（批 #76 第二轮类型下沉后保持旧 import 路径）。 */
export { ROUTE_SETTINGS, ROUTE_HELP, SettingsEnv } from './SettingsTypes';

/**
 * 主设置页的五个入口 → 路由名：入口只说「要开哪一件事」（`SettingsTarget`），映射收在这里。
 */
function routeOf(target: SettingsTarget): string {
  if (target === SettingsTarget.APPEARANCE) {
    return ROUTE_APPEARANCE;
  }
  if (target === SettingsTarget.RULES) {
    return ROUTE_RULES;
  }
  if (target === SettingsTarget.ACCOUNT) {
    return ROUTE_ACCOUNT;
  }
  if (target === SettingsTarget.STORAGE) {
    return ROUTE_STORAGE;
  }
  if (target === SettingsTarget.ABOUT) {
    return ROUTE_ABOUT;
  }
  return ROUTE_SETTINGS;
}

/**
 * 设置页十二个 `HdsNavDestination` 的 builder（设计 §2.7.1 / §2.7.3 / §2.12.4）：宿主只挂这一处，
 * 逐页的 builder 不占宿主的行数（宿主在单文件 500 行判据上没有余量）。
 *
 * 每页的路由名与标题都来自这一个入口：返回值只有一个 `HdsNavDestination`，页面按 `name` 分支长在它里面——
 * 外层容器与标题栏只有一份，十二个分支只换内容。规则副本没建起来时不装出空表，各路由都只显示
 * 一句「规则还没加载完」。`param` 是 `NavPathStack.pushPathByName` 带过来的路由参数（设计 §2.12.4：
 * 目前只有组合关键字页用它）。
 *
 * 宽形态的主设置页是主从分栏（批 #76）：左菜单列 + 右内层 `HdsNavigation`，分栏自带父标题行、
 * 内层标题栏与返回钮（全 HDS 原生 + 沉浸光感）；窄形态走整屏单列首页、零改动。
 */
@Builder
export function settingsDestination(name: string, env: SettingsEnv, param: Object) {
  HdsNavDestination() {
    Column() {
      if (env.store === undefined) {
        SettingsUnavailable()
      } else if (name === ROUTE_SETTINGS) {
        if (viewportGate.wide) {
          // 宽形态主从分栏（需求 F18 改版，设计 §2.7.10，批 #76）：左菜单列 + 右内层导航；
          // 下钻推内层栈、不推外层路由栈；窄形态走 else 单列首页、零改动。
          SettingsMasterDetail({
            env: env
          })
        } else {
          SettingsHome({
            store: env.store,
            accountView: env.accountView,
            cacheView: env.cacheView,
            onChanged: () => {
              env.onChanged();
            },
            onOpen: (target: SettingsTarget) => {
              env.stack.pushPathByName(routeOf(target), null);
            }
          })
        }
      } else if (name === ROUTE_APPEARANCE) {
        AppearancePage({
          store: env.store,
          sideKeyState: env.sideKeyState,
          onChanged: () => {
            env.onChanged();
          }
        })
      } else if (name === ROUTE_RULES) {
        RulesPage({
          store: env.store,
          onOpenKeywords: () => {
            env.stack.pushPathByName(ROUTE_KEYWORDS, null);
          },
          onOpenAuthors: () => {
            env.stack.pushPathByName(ROUTE_AUTHORS, null);
          },
          onOpenCombos: () => {
            env.stack.pushPathByName(ROUTE_COMBO, null);
          },
          onOpenTransfer: () => {
            env.stack.pushPathByName(ROUTE_TRANSFER, null);
          },
          onChanged: () => {
            env.onChanged();
          }
        })
      } else if (name === ROUTE_COMBO) {
        ComboPage({
          store: env.store,
          search: env.searchCombo,
          onChanged: () => {
            env.onChanged();
          },
          onOpenKeywords: (uid: string) => {
            const routeParam: ComboKeywordsParam = { uid: uid };
            env.stack.pushPathByName(ROUTE_COMBO_KEYWORDS, routeParam);
          }
        })
      } else if (name === ROUTE_COMBO_KEYWORDS) {
        ComboKeywordsPage({
          store: env.store,
          search: env.searchComboKeywords,
          uid: comboUidOf(param),
          onChanged: () => {
            env.onChanged();
          }
        })
      } else if (name === ROUTE_HELP) {
        HelpPage()
      } else if (name === ROUTE_KEYWORDS) {
        KeywordsPage({
          store: env.store,
          search: env.searchKeywords,
          onChanged: () => {
            env.onChanged();
          }
        })
      } else if (name === ROUTE_AUTHORS) {
        AuthorsPage({
          store: env.store,
          search: env.searchAuthors,
          onChanged: () => {
            env.onChanged();
          }
        })
      } else if (name === ROUTE_ACCOUNT) {
        AccountPage({
          state: env.accountView,
          onSwitch: (id: string) => {
            env.onSwitchAccount(id);
          },
          onAdd: () => {
            env.onAddAccount();
          },
          onRename: (id: string, newName: string) => {
            env.onRenameAccount(id, newName);
          },
          onDelete: (id: string) => {
            env.onDeleteAccount(id);
          },
          onReLogin: () => {
            env.onReLogin();
          },
          avatarOf: (id: string) => env.avatarOf(id)
        })
      } else if (name === ROUTE_STORAGE) {
        StoragePage({
          store: env.store,
          cacheView: env.cacheView
        })
      } else if (name === ROUTE_TRANSFER) {
        TransferPage({
          store: env.store,
          onChanged: () => {
            env.onChanged();
          }
        })
      } else {
        AboutPage()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
  .titleBar(titleBarOf(name, env))
  .onShown(() => {
    // 进设置读一次（批 #77，用户 2026-12-25 裁定 A 方案；评审 #1 收窄到根目的地）：
    // 形态无关的单点触发 onPageShow 早于 ArkWeb 首屏缓存写出，存储行会停在加载前快照；
    // 设置**根**目的地 shown 时重读一次（从子页返回根也重触发），窄宽两形态都覆盖。
    // 不收窄到全部 settings 目的地：窄态进存储子页会与 StoragePage.aboutToAppear 双读竞态。
    if (name === ROUTE_SETTINGS) {
      CacheService.readStats(env.cacheView);
    }
  })
  .onBackPressed(() => {
    // 宽主从分栏的下钻退出（需求 F18 改版，批 #76）：栈顶是设置页且宽形态时，右栏有下钻史
    // 就先弹内层栈一层并吃掉这次返回；没有下钻史交还系统照旧弹本页。实测（批 #76）：NavDestination
    // 在栈顶时系统返回键由 Navigation 自己消费、页级 `onBackPress` 不会被调，所以下钻退出
    // 必须挂在这一层；`ExitGuard` 的第⓪步是同一动作的双保险。窄形态下钻栈恒空、恒返回 false。
    if (name !== ROUTE_SETTINGS || !viewportGate.wide) {
      return false;
    }
    if (settingsPane.drilled) {
      settingsPane.popDrill();
      return true;
    }
    return false;
  })
}
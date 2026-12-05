# L3 展示层内部架构：UI 与交互逻辑双子层 / L3 Internal Architecture: UI vs Interaction

> **状态 / Status**：权威契约（规范域最高效力，与 [`ARCHITECTURE.md`](ARCHITECTURE.md) 同级裁决 L3 内部）
> **生效 / Effective**：自 v17.1.0 起
> **更新时间 / Last Updated**：2026-12-05

本文件裁决 L3（`lib/surface/`）**内部**的细分架构。L3 对外的四层纪律（surface → domain → base → kernel）见 [`ARCHITECTURE.md`](ARCHITECTURE.md) §4，本文件不重复。

This document governs the internal split of L3. The external four-layer discipline is out of scope here.

---

## 一、为什么 L3 要再分层 / Why split L3

L3 是迭代最频繁的层：设计体系已经三次推倒重来（MD3→MD1→MD3+HIG），每次重写都因为**视觉件与交互逻辑混放**而伤及业务逻辑——改一处玻璃效果要 diff 一个 3000 行的 State 类，动效档位升级要重跑全部页面测试。将「会经常性迭代的 UI」从「承载业务语义的交互逻辑」中剥离，让两者**独立演进、独立测试、独立重写**。

L3 iterates most often: the design system was overturned three times, and each rewrite damaged interaction logic because visuals and logic live in the same file. Splitting makes them evolve, test and rewrite independently.

## 二、双子层定义 / The two sub-layers

| 子层 | 目录 | 职责 | 允许依赖 | 禁止 |
| --- | --- | --- | --- | --- |
| **UI 层 / View** | `lib/surface/view/` | 纯视觉与纯展示件：组件库、设计令牌、主题、动效、图标、玻璃、大标题 | Flutter SDK、`view/` 内部、`core/i18n`（文案键只读） | **一切业务**：`SurfaceBridge`、`types.dart` 的服务面、`controller/`、导航、弹窗、SnackBar、持久化 |
| **交互层 / Controller** | `lib/surface/controller/` | 交互状态与流程编排：异步状态机、分页、通知中心、设置控制器、路由守卫 | `view/`（读令牌/主题）、`types.dart`、domain 桥（经 `SurfaceBridge`，由页面注入） | 直接绘制像素级视觉（自定义 paint / 复杂布局） |
| **页面装配层 / Pages** | `lib/surface/pages/`（现状保留） | 把两者装配成可导航页面：注入桥、绑定控制器、选视觉件 | 全部子层 + 桥 | 绕过 controller 直接 `setState` 承载业务流程（≥3 步的流程必须进 controller） |

判断口诀：**一个文件被删掉后，丢的是「长相」进 view；丢的是「行为」进 controller；丢的是「长相+行为的接线」进 pages。**
Heuristic: delete a file — losing *looks* means view; losing *behaviour* means controller; losing *wiring* means pages.

## 三、分类裁决表（对存量文件的一次性判决 / Disposition of existing files)

### 3.1 `app/` → 拆分去向

| 文件 | 裁决 | 理由 |
| --- | --- | --- |
| `animations.dart`（OgLAnim/OgLSpring/OgLReveal） | → `view/motion/` | 纯视觉动效，零业务 |
| `motion.dart`（档位质量表） | → `view/motion/` | 视觉规格 |
| `async.dart` | **拆二**：`AsyncController` → `controller/async_controller.dart`；`AsyncView/Skeleton/ErrorPane/EmptyPane/SoftErrorBar/Sliver` → `view/async/` | 控制器是状态机，View 是展示件；现混一文件 |
| `error_surface.dart` | **整份** → `controller/notice_center.dart` | `OgLNoticeHost` 需 `Navigator` / `ScaffoldMessenger`（交互 API，view 禁用）→ 宿主与中心同属交互层 |
| `notifier.dart` | → `controller/notifier.dart` | 提示语气编排（行为） |
| `paged_controller.dart` | → `controller/` | 分页状态机 |
| `og_l_app_bar.dart` | → `view/` | 纯视觉应用栏 |
| `refresh_indicator.dart` | → `view/` | 纯视觉 |
| `boot_splash.dart` | → `view/` | 纯视觉 |
| `og_l_app.dart` / `OgLBootFailureApp` / `OgLScrollBehavior` | → `pages/og_l_app.dart` | 根组件消费 `SurfaceBridge`（业务面）→ 属**装配层**，不是纯视觉 |
| `client_shell.dart` | → `pages/client_shell.dart`（装配）；切页滑入动画 `_OgLShellSlide` → `view/shell/shell_slide.dart`（纯视觉） | 外壳消费桥并装配各页 → 装配层；动画无状态 → 视觉层 |
| `overlays.dart` / `back_guard.dart` / `keyboard_guard.dart` / `token_exit_warning.dart` / `shortcuts.dart` / `permission_selftest.dart` / `permissions.dart` / `system_notifier.dart` | → `controller/`（`token_exit_warning` 的对话框视觉部分随页面走） | 行为守卫 |
| `desktop_window.dart` / `font_loader.dart` / `font_pick.dart` / `project_info.dart` | → `controller/` | 平台/资产编排 |
| `error_surface.dart` 中 `OgLAppLogEntry` 等 DTO | → `types.dart`（或 controller 文件内私有） | 数据形状 |

### 3.2 `util/` → 拆分去向

| 文件 | 裁决 | 理由 |
| --- | --- | --- |
| `og_l_space.dart` / `og_l_radius.dart` / `og_l_icons.dart` / `og_l_font.dart` / `og_l_code_palette.dart` / `og_l_window_widths.dart` | → `view/tokens/` | **设计令牌**（设计宪法第一条的「唯一来源」） |
| `file_icons.dart` | → `view/tokens/` | 图标视觉 |
| `gh_format.dart` / `path_rules.dart` / `file_preview.dart` / `download_proxy.dart` / `accel.dart` | → `controller/`（格式化/校验/判定是**行为**） | 纯逻辑，零绘制 |
| `clipboard_x.dart` / `link_opener.dart` | → `controller/` | 系统交互编排 |

### 3.3 其余

| 位置 | 裁决 |
| --- | --- |
| `theme.dart` | → `view/theme.dart`（主题是视觉规格） |
| `types.dart` / `surface_bridge.dart` / `settings.dart` | 留顶层不动（门面/装配根/设置控制器——settings 是 `ChangeNotifier`，归 `controller/settings_controller.dart`，文件留顶层重导出以保 import 稳定） |
| `widgets/`（现名） | → `view/widgets/`（全为视觉件；`code_editor_field` 的编辑器语义归 view，其持久化回调由页面注入） |
| `settings/`、`anim/` 子目录 | 随 widgets → `view/` |
| `i18n/` | → `core/i18n/`（见 §四） |

## 四、`core/` 第三子层：被两个子层共同消费的部分 / The shared core

`i18n` 与未来的「文案键契约」被 view 和 controller 双向消费，放入任一方都会造成交叉依赖。设：

```
lib/surface/
├── core/            # 两子层共同依赖的最小内核（i18n、共享常量）
├── view/            # UI 子层：tokens / motion / widgets / async / theme / app_root / shell
├── controller/      # 交互子层：async / notice / paged / settings / guards / format / rules
├── pages/           # 装配层（现状）
├── types.dart       # 类型门面（不动）
├── surface_bridge.dart  # 装配根（不动）
└── settings.dart → 重导出 controller/settings_controller.dart
```

**子层依赖规则（CI 强制）**：
```
pages → controller → view → core
pages → view            （页面可直接取视觉件）
controller ↛ pages      （controller 不得认识页面）
view ↛ controller       （view 不得认识控制器——单向！）
view → core, controller → core, pages → core
```

**唯一例外**：`controller/` 允许读 `view/tokens/` 的**常量**（间距/圆角用于系统对话框等），但不允许实例化 view 的 Widget 类。

## 五、门禁 / Gates

新门禁 `tool/surface_audit.py --fatal`：
1. `view/**` 文件出现 `SurfaceBridge|widget\.surface|\.domain\.|Navigator\.of|showDialog|showSnackBar|SharedPreferences|OgLSettingsController` 即违规；
2. `view/**` import `controller/` 即违规；
3. `controller/**` import `pages/` 即违规；
4. `controller/**` 实例化 `view/` 的 Widget 类（`extends StatelessWidget|StatefulWidget` 的类型）即违规（引用常量放行）；
5. 文档头 `/// L3-view` / `/// L3-controller` / `/// L3-page` 前缀与所在目录不符即违规（对齐 `contract_audit` 既有机制）。

迁移期间豁免登记在脚本 `MIGRATION_ALLOW`（带过期版本号，逾期即失效），禁止无限期白名单。

## 六、迁移路线 / Migration roadmap

| 批 | 内容 | 状态 |
| --- | --- | --- |
| 1 | 建目录 + `core/`（i18n 移入）+ `view/tokens/`（七个令牌文件）+ 门禁路径同步 | ✅ 已落地 |
| 2 | `view/` 视觉件迁移（motion / app_bar / refresh / splash / glass / widgets / theme）+ 逻辑件入 `controller/`（file_preview / gh_format / path_rules / accel / download_proxy / clipboard_x / link_opener）+ 两处**依赖倒置**（readme_view 的提示回调、settings 选择弹窗拆出） | ✅ 已落地 |
| 3 | `app/` 内状态件迁入 `controller/`（async / notice / paged / guards / overlays / notifier…），`app/` 目录清空；`async.dart` 拆为 `controller/async_controller.dart` + `view/async/async_view.dart`；`client_shell.dart` 与 `og_l_app.dart` 归 `pages/`（装配），滑入动画入 `view/shell/` | ✅ 已落地 |
| 4 | `pages/` 全量改 import + 页面内 ≥3 步流程下沉 controller | ⏳ 待办（页面 import 已随迁移全部同步；仅剩余流程下沉） |
| 5 | 豁免表清零 + `ARCHITECTURE.md` §4.4 引用本文件 + 门禁纳入 `gate_of_gates` 元验证 | ✅ 门禁已上线（豁免表为空，13 支门禁全部元验证通过） |

每批独立提交、独立过 CI；回滚单位 = 批。

### 6.1 当前落位

```
lib/surface/
├── core/i18n/            # i18n（唯一文案入口）
├── view/                 # 视觉子层
│   ├── tokens/           # 设计令牌（space/radius/icons/font/palette/widths/file_icons）
│   ├── motion/           # 动效档位表 + 视觉动效
│   ├── widgets/          # 组件库（含 settings/ anim/）
│   ├── theme.dart        # 主题与语义色
│   ├── og_l_app_bar.dart · refresh_indicator.dart · boot_splash.dart
├── controller/           # 交互子层
│   ├── async_controller.dart   # 异步状态机（AsyncController implements AsyncSource）
│   ├── notice_center.dart      # 通知中心 + 宿主（需 Navigator/ScaffoldMessenger）
│   ├── overlays.dart · notifier.dart · paged_controller.dart · back_guard.dart
│   ├── keyboard_guard.dart · shortcuts.dart · permissions.dart · system_notifier.dart
│   ├── choice_dialog.dart · font_loader.dart · font_pick.dart · desktop_window.dart
│   ├── project_info.dart · permission_selftest.dart · token_exit_warning.dart
│   └── accel / clipboard_x / download_proxy / file_preview / gh_format / link_opener / path_rules
├── pages/                # 装配层（含 client_shell.dart 与 og_l_app.dart 两个应用骨架件）
├── types.dart · surface_bridge.dart · settings.dart
```

### 6.2 已验证的倒置范例（新增视觉件照此办理）

| 需求 | 错误做法 | 正确做法 |
| --- | --- | --- |
| 视觉件要提示用户 | view 直接 `OgLNotifier.of(context)` | view 暴露 `onInvalidLink` 之类**回调**，页面接线 |
| 视觉件要弹选择框 | view 调 `ogLShowDialog` | 弹窗函数归 controller（`app/choice_dialog.dart`），view 只留 `onPick` 回调 |

# OGL · UI 分级规范（UI Grading）

> 更新时间 / Last Updated：2027-01-02　**对应版本 / Version**：v29.0.1
> 权威关系：本文件是 [`DESIGN_CONSTITUTION.md`](DESIGN_CONSTITUTION.md) 的**配套细则**（宪法 §五）。
> 冲突时：宪法（MD3 单一权威）> 本文件 > 页面局部实现。本文件只描述**持续有效**的规则，
> 不放一次性考古结论（QUALITY_STANDARD §56）。

本规范回答四个问题：**这一层该用多大字号 / 多远间距 / 多大圆角与图标 / 多快动效**，以及
**一屏能放几个主按钮**、**新代码用哪个行型**。

---

## 1. 字阶分级（T0–T5）

| 级 | 角色 | `textTheme` | 本项目承载 |
| --- | --- | --- | --- |
| **T0** | 展示级（Display） | `display*` / `headlineSmall` | **仅**首次引导 / 营销式 hero（`onboarding_page`）。页内**禁**用作区块标题 |
| **T1** | 页面级标题 + 指标数值 | `titleLarge`(22) | 页面 hero 标题（议题标题、PR 标题、用户 displayName、仓库 fullName）；指标卡大数字 |
| **T2** | 区块标题 + 卡片标题 + 对话框标题 | `titleMedium`(16) | **区块标题唯一实现 = `OgLSectionHeader`**；卡片标题、`AlertDialog.title`、空态主文案 |
| **T3** | 行标题 | `titleSmall`(14) / `bodyLarge` | 列表行标题（`OgLListRow` 主标题 `bodyLarge`；`OgLSettingsActionRow` 同规格） |
| **T4** | 正文 / 说明 / 元信息 | `bodyMedium` / `bodySmall` | `bodySmall` **只**承担元信息与说明，**不得**当标题用 |
| **T5** | 标签 / 徽标 / 按钮 | `labelLarge` / `labelMedium` / `labelSmall` | 按钮文案、状态药丸、chip、字段标签 |

### 1.1 区块标题（唯一实现）

```dart
OgLSectionHeader('可见性');                          // 自带左右 16
OgLSectionHeader('可见性', inset: true);             // 外层容器已带左右留白时
OgLSectionHeader('危险区', color: cs.error);         // 危险区
```

- 样式唯一：`titleMedium`，颜色默认 `onSurface`，危险区传 `colorScheme.error`；
- 纵向节奏唯一：**上 `OgLSpace.xl`（24）/ 下 `OgLSpace.sm`（8）**；
- 水平留白：默认自带左右 `lg`（16）；外层容器**已经**给左右留白时（表单页
  `ogLFormPadding`、`padding: EdgeInsets.all(OgLSpace.lg)` 的列表、已带
  `horizontal: lg` 的 Column）用 `inset: true`，**不许**出现「容器 16 + 组件 16 = 32」；
- 页面里**不得**再手写 `Text(..., style: theme.textTheme.titleMedium)` 当区块标题
  （同一角色的第二套实现：padding / 宽度都不跟随）；
- 「`OgLFormSection`」的 `title` 已内部走 `OgLSectionHeader(inset: true)`，表单页无需再包。

### 1.2 页面标题

- AppBar 标题由主题给（`titleLarge`）；页内**不再**重复一层 `titleLarge` 标题；
- 例外：议题 / PR / Release / Gist 详情页的「页内主标题」用 `titleLarge`（T1），
  同屏**最多 1 处**；区块标题仍是 T2。

---

## 2. 间距分级（`OgLSpace`）

| 角色 | 令牌 | 值 |
| --- | --- | --- |
| chip / 行内极紧凑 | `xxs` | 4 |
| 同组行内 | `sm` | 8 |
| **卡片内边距 / 字段之间** | `md`（角色名 `cardInner`） | 12 |
| **卡片之间 / 区块起始 / 页面左右** | `lg` | 16 |
| **区块标题上 / 页级纵向** | `xl` | 24 |
| 页级大留白 | `xxl` | 32 |
| hero / 首屏引导 | `huge` / `mega` | 48 / 64 |

- 领取值必取刻度：`4/8/12/16/24/32/48/64`，**不许写刻度外数字**，也**不许算术派生**
  （`OgLSpace.xxs / 2` → 2dp 曾是一条隐形违禁值；`ui_audit` 的「令牌派生值」规则拦除法）；
- 卡片内边距上界 `md`（`lg` 只给 hero 卡）；`xl`/`xxl` 属**页级**留白，不用于卡片内（存量 `EdgeInsets.all(xl|xxl)` 13 处待内边距批次归一——圆角已在 v29 B1 归位）。

---

## 3. 圆角分级（`OgLRadius`）

| 角色 | 令牌 | 值 |
| --- | --- | --- |
| chip / 徽标 / 进度条 | `cXs` | 4 |
| 输入框 / 次级按钮 / 缩略图 | `cSm` | 8 |
| **卡片 / 内块 / 列表容器** | `cMd` | 12 |
| 底部弹层上沿 / FAB / 抽屉 / 页面级大块 | `cLg` | 16 |
| 对话框 / 大圆角面板 | `cXl` | 28 |
| 全圆（按钮 / 胶囊 / 头像） | `cPill` | 999 |

> ✅ **卡片圆角已归位（v29 裁决 B1）**：卡片 / 列表容器 / 内块统一 `cMd`(12)，与宪法
> §三之二（Card = `medium` 12）一致；`cLg`(16) 不再是任何卡片的档位。
>
> 现存 `cLg` 仅出现在**非卡片件**上，按上表属另一档位问题，不在卡片档位范围内：
> `dashboard_page` 搜索入口、`action_log_page` / `repo_code_tab` 的 `TextField` 边框
> （输入族）、`user_page` 统计格的水波纹（其容器是 `cXl` 面板）。这些待输入框 /
> 内块档位批次单独归一。**新代码按上表选档**。
>
> ⚠️ 仍有一处主题级欠账：`lib/surface/view/theme.dart` 的 `cardTheme.shape`
> （`shapeLg`）还是 `cLg`(16)，因此在白名单外未随本批修改；卡片一律显式写
> `shape: RoundedRectangleBorder(borderRadius: OgLRadius.cMd)` 可立即生效，
> 主题侧归 `cMd` 需单独提交（改完可删掉页面里的显式 `shape`）。

---

## 4. 图标分级（`OgLIconSize`）

| 角色 | 令牌 | 值 |
| --- | --- | --- |
| 状态点 | `mini` | 12 |
| 行内极小（徽标 / 箭头） | `xs` | 14 |
| 行内小 | `sm` | 16 |
| 默认（按钮 / 行 leading） | `md` | 18 |
| 强调（导航 / 页头 / 容器内图标） | `lg` | 20 |
| 特大（横幅 / 对话框 icon） | `xl` | 24 |
| **行内大图块** | `avatar` | 40 |
| **空态底块** | `empty` | 48 |
| 页头主图标 | `hero` | 56 |

- 尺寸**只取档位**，不写裸数字（`ui_audit` 新规则「裸 Icon size」）；
- **不设 36 档**：列表行的大图标块统一 `avatar`(40) + `iconSize: OgLIconSize.lg`(20)；
- `OgLTonalIcon.size` / `.iconSize` 类型**保持 `double`**（v29 裁决 G1：不改公共件签名），
  约束由本规范 + 门禁承担；默认值已是 `avatar` / `lg`。

### 4.1 空态（唯一档）

```dart
OgLTonalIcon(icon, size: OgLIconSize.empty, iconSize: OgLIconSize.lg) // 48 / 20
```

空态一律经 `OgLAsyncEmptyPane`（`async_view.dart`）走这一档；页面不得自建第二套空态尺寸。

---

## 5. 动效分级（M0–M3）

| 档 | 名称 | 用途 | 字段 |
| --- | --- | --- | --- |
| **M0** | 关档（quality 0） | 低端机 / 无障碍「减少动效」 | `OgLAnim.enabled(context) == false` → 零时长，功能不变 |
| **M1** | 快档 | 按压反馈、状态切换、**尺寸变化**、展开/收起 | `OgLAnim.fast(context)` |
| **M2** | 中档 | 入场/退场、列表 stagger 单元、页面内区块过渡 | `OgLAnim.medium(context)` |
| **M3** | 慢档 | 整页转场、共享元素飞行 | `OgLAnim.slow(context)` / `OgLAnim.largeCurve` |

### 5.1 交互 → 时长字段对照表

| 交互 | 字段 | 曲线 |
| --- | --- | --- |
| 按压 / 点按反馈、开关、chip 选中 | `OgLAnim.fast(context)` | `OgLAnim.curve(context)` |
| **容器尺寸变化**（`AnimatedSize` / 展开收起） | `OgLAnim.fast(context)` | `OgLAnim.curve(context)` |
| 行/块入场（`OgLReveal`，含 stagger 单元） | `OgLAnim.medium(context)` | `OgLAnim.curve(context)` |
| 状态互换（空/错/数据三态切换） | `OgLAnim.stateSwapDuration(context)` | `OgLAnim.settleCurve(context)` |
| 页面级容器切换（shell） | `OgLAnim.shellDuration(context)` | `OgLAnim.largeCurve(context)` |
| Tab / PageView 切换 | `OgLAnim.pageViewDuration(context)` | `OgLAnim.largeCurve(context)` |
| 底部弹层进出 | `OgLAnim.sheetDuration(context)` | `OgLAnim.settleCurve(context)` |
| 共享元素（`OgLSharedElement` / `Hero`） | `OgLAnim.sharedElement(context)` 门控 + `OgLAnim.slow(context)` | `OgLAnim.largeCurve(context)` |
| 加载骨架呼吸 | `OgLAnim.medium(context)` 往返 | `OgLAnim.curve(context)` |

纪律：

- 一律走 `OgLAnim.*`，**不写 `Duration(milliseconds: N)`**（`ui_audit`）；不写裸 `Curves.*`
  （允许清单见 `ui_audit.CURVES_ALLOWED`）；
- 共享元素**只**经 `OgLSharedElement`（`ui_audit` 新规则「裸 Hero」拦其它入口）；
- 入场**不叠加**：外层 `OgLRevealList` 已统一驱动时，子件不再自带 `OgLReveal`（双重动画 + 两层 RepaintBoundary）；
- **覆盖率是评审项不是门禁**：是否「需要入场」是体验判断，长列表滥用 `OgLRevealList` 反而违反性能纪律（M0 档下全部跳过）。

### 5.2 M0（档位 0 / 系统「减少动效」）例外清单

M0 下**必须静止**且已接入的：页面转场、弹层 / 对话框进出、`OgLReveal` / `OgLRevealList`、
`OgLSurfaceSwitch`、shell 滑动、按压缩放、共享元素、展开收起（`expansionAnimationStyle`）、
**不定量进度环**（一律 `OgLProgressRing` / `OgLInlineSpinner`：M0 退化为固定 3/4 弧，
不再 `repeat()` —— 页面里禁止裸写 `CircularProgressIndicator`）。

以下动画由 **Flutter 框架内部驱动且没有公开时长/开关**，M0 下仍会动（v29 B7 结论，
`SnackBar.createAnimationController` 为内部静态方法、`SnackBarThemeData` 无动画字段，
`RefreshIndicator` 无公开控制器参数；不引第三方 / 不自建第二套提示）：

| 例外 | 位置 | 为何不可关 |
| --- | --- | --- |
| SnackBar 出入场（~250ms） | 框架 `ScaffoldMessenger` | 时长写死在框架；仓库唯一的提示入口 `OgLNotifier` 只统一样式与停留时长 |
| `RefreshIndicator` 下拉自转 | 框架 `RefreshIndicator` | 无公开时长参数；`OgLRefreshIndicator` 只调 `displacement` / `strokeWidth` |
| `TabBar` 点击后的手势竞技场残留 | 框架 `TabBar` | 各页 `onTap` 已改为档位时长 / 零时长直切（`TabBarView` 的拖拽物理在 M0 已关） |
| 平台水波纹（InkWell / Switch / Checkbox） | 框架 Material | 属系统交互反馈，关掉会让控件"点了没反应" |
| 启动屏（`boot_splash.dart`） | 主题编译前 | `OgLMotionScope` 尚未注入，读不到档位 |

---

## 6. 按钮层级与主 CTA 上限

| 层级 | 组件 | 用途 |
| --- | --- | --- |
| 主 | `FilledButton` / `FilledButton.icon` | **唯一的**主操作 |
| 次 | `FilledButton.tonal` / `OutlinedButton` | 并列或次级动作 |
| 轻 | `TextButton` | 取消 / 对话框次要动作 |
| 危险 | `FilledButton` + `backgroundColor: error` | 破坏性确认（**仅危险区 / 危险确认框**） |
| 图标 | `IconButton` | 行内动作（复制、更多、展开） |

### 6.1 主 CTA 上限（v29 裁决 H2）

> **每个对话框 / 每个表单 / 每个页面主干，主 `FilledButton` ≤ 1。**

- 「同屏」口径 = **一个 `AlertDialog` / 一个表单 / 一个页面主滚动区**（不是「一个文件」，
  也不是「一个 `Scaffold` 下的所有弹窗」）；
- 违例形态：同一对话框内两个 `FilledButton`；同一表单底部两个主按钮；
- 允许：危险区的破坏性按钮（`error` 底色）与主 CTA 并存（语义不同、位置分离，如设置页
  「保存基本信息」+ 危险区「删除仓库」）；`FilledButton.tonal` / `OutlinedButton` 不计入上限；
- 3.2× 大字号下按钮显著变高 —— 上限是防 320dp 溢出的第一道闸。

---

## 7. 行型分级（v29 裁决 E1）

| 行型 | 状态 | 说明 |
| --- | --- | --- |
| `OgLListRow`（`widgets/rows/og_l_list.dart`） | ✅ **新代码唯一选择** | 带完整规格：左右 16、有副标题最小高 72（无则 56）、标题单行省略、主标题 `bodyLarge`、副标题 `bodyMedium` + `onSurfaceVariant` |
| `OgLDivider` / `OgLStatusPill` | ✅ | 同文件的状态件 |
| `OgLSettingsActionRow` / `OgLSettingsSwitchRow` / `OgLSettingsSliderRow` | ✅ 设置页专用 | 统一 `kOgLSettingsRowPadding` |
| `OgLMd3Row`（`widgets/rows/og_l_md3_row.dart`） | 🕒 **legacy**（只维护不扩展） | 存量调用点（`about_page` 等约 21 处）留待后续批次分批迁移 |
| 裸 `ListTile` | ⚠️ 存量 | 新代码不新增；批次迁移时替换 |

新代码约束：**列表行一律 `OgLListRow`**（无卡片容器需求时）或页面内的专用设置行；
禁止再新写第三套行实现。行内图标走 `OgLTonalIcon` + `OgLIconSize.*` 档位。

---

## 8. 令牌保留 / 当前未使用（v29 裁决 C1）

以下成员业务 **0 处引用**，**本轮不删**（避免混批），已在源文件注释标注「保留 / 当前未使用」：

- `OgLSpace`：`gapSm/gapMd/gapLg/gapXl`、`vXs…vXxl`、`hXs…hLg`、`pageAll`、`pageTop`、
  `cardInner`、`sectionVertical`、`pageHorizontalBottom`、`mega`；
- `OgLRadius`：裸 `xs/md/lg/xl/pill`、`verticalTopLg/verticalTopXl`（业务只用 `c*` 系列）；
- `OgLIconSize`：`mini`。

其中 `OgLSpace.cardInner` / `pageHorizontal` 仍是规范里的**角色名**，新代码优先使用它们
（`padding: OgLSpace.cardInner` 而不是 `EdgeInsets.all(OgLSpace.md)`）。
清理留待 v30。

---

## 9. 门禁与评审的分工

### 9.1 已启用（`ui_audit.py`，全仓 0 命中后落地）

| 规则 | 拦什么 |
| --- | --- |
| 裸 `EdgeInsets.*(数字)` / 裸 `SizedBox` / 裸 `BorderRadius.circular(数字)` / 裸 `fontSize:` | 令牌外字面值 |
| 字面色 / 裸动画时长 / 裸曲线 / 裸动作图标 | 语义色与动效档位 |
| **裸 `Icon(..., size: 数字)`** | 图标尺寸必须取 `OgLIconSize.*` |
| **令牌派生值 `OgLSpace.x / 数字`** | 刻度外算术派生 |
| **裸 `Hero(`** | 共享元素只走 `OgLSharedElement`（`animations.dart` 已按标签登记 `ALLOW`） |
| **`VisualDensity.compact`** | 触控目标 ≥48dp：密度只由主题层 `ogLDensityOf()` 决定（`theme.dart` 登记 `ALLOW`） |

> 前三条新规则是 **v29 新增**，第四条是 **v29 B7 新增**：落地前实测全仓 **0 命中**
> （防回归型）。两轮均**未**改 `tool/gate_manifest.json` 的 fatal 列表，也**未**改
> `gate_of_gates` 断言。

### 9.2 只靠评审（门禁会误报）

区块标题/页面标题的**层级正确性**（需判语义）、主 CTA 同屏数（运行时布局）、卡片圆角归属、
空态档位、行型迁移、动效覆盖率、3.2×/320dp 版式（由 `test/screenshots/screenshot_matrix_test.dart`
的 `narrow320` / `text320` 做回归）。

### 9.3 拒绝进门的候选（本轮基线未归零）

| 候选规则 | 本轮为何不启用 |
| --- | --- |
| 「区块标题多实现」计数（`repo_settings_tab` 6 处） | 已在本轮改为 `OgLSectionHeader`，但 `titleMedium` 仍有卡片/对话框等合法用法 ⇒ 只能计数基线，进不了 fatal |
| 卡片内边距越档（`EdgeInsets.all(xl\|xxl)` 13 处） | 圆角已归位（v29 B1），内边距越档仍待独立批次归一 |
| `AnimatedSize` 必须 `fast` | 已修 `settings_group.dart`，但 `settings_*_part.dart` 仍有 `OgLAnim.medium` 用法需逐个判语义 |
| 自建尺寸常量绕令牌 | `settings.dart` 的 `minFontScale` 等是**数据边界**而非设计漂移 ⇒ 无法零违规 |

---

## 10. 与 v29 裁决的对应关系

| 裁决 | 落地 |
| --- | --- |
| **A1** 区块标题 → `titleMedium` | `OgLSectionHeader` / `OgLFormSection` 统一；`repo_settings_tab` 6+1 处裸标题改用组件 |
| **B** 卡片圆角 16→12 | **已归位（B1 批次）**：卡片 / 列表容器 / 内块 37 处 `cLg` → `cMd`；非卡片件（输入框边框、搜索入口、统计格水波纹）保持原档位并在回执登记 |
| **C1** 0 使用令牌 | 不删，源码注释标注 |
| **D1** 空态 `empty`(48) + `iconSize: lg` | `async_view.dart` 64/30 → 48/20，全部空态页跟随 |
| **E1** 行型 | 只写文档：新代码 `OgLListRow`，`OgLMd3Row` 标 legacy；不做 21 处迁移 |
| **F2** 不新增 36 档 | 7 处 36 → `OgLIconSize.avatar`(40)（+ `iconSize: lg`） |
| **G1** `OgLTonalIcon.size` 保持 `double` | 补文档约束，默认值改走令牌 |
| **H2** 主 CTA 上限 | 写入 §6.1 |
| **I1** 规范文档 | 本文件 + 宪法 §五 配套链接 + 宪法 §三之五 摘要 |

## 十一、触控目标与 RTL（v29 跟进）

- **触控目标 ≥48dp**：禁止用 `VisualDensity.compact` 把按钮 / 分段 / IconButton 削到 40dp；主题里分段按钮显式 `minimumSize: Size(0, 48)`。头像等小对象若可点，视觉尺寸可保持 24/40dp，但命中区以 `SizedBox(width/height: OgLSpace.huge)` 包到 48×48，并配 `Semantics(button: true, label: …)`。
- **文字缩放不得挤小按钮**：`FittedBox(scaleDown)` 只能包文字（label），不得包整颗按钮。
- **RTL**：方向性图标用 `OgLIcons.chevronRight`（已带 `matchTextDirection: true`，RTL 自动镜像）；左右内边距用 `EdgeInsetsDirectional`，对齐用 `AlignmentDirectional`，禁止裸 `EdgeInsets.only(left/right:)` 与 `Alignment.centerLeft/Right`。
- **已进门禁**（v29 B7）：`ui_audit` 规则「禁 VisualDensity.compact」——`lib/surface/**` 内一律禁止，例外只有 `view/theme.dart` 的密度档位实现自身（`ALLOW` 登记）；`rg 'VisualDensity\.compact' lib` 现为 0 处（仅注释里的历史叙述）。
- **可静态化检查**（建议后续进 `ui_audit`）：`rg 'EdgeInsets\.only\((left|right):' lib/surface` 应为 0。

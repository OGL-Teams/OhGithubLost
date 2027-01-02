# HIG 差距审计报告（iOS Human Interface Guidelines × OGL）

> 文档戳：2026-12-01 23:26:31 +0800 · 版本 v16.0.0
> 审计范围：`lib/surface/theme.dart`、`lib/surface/app/og_l_app.dart`、`lib/surface/app/client_shell.dart`、`lib/surface/app/og_l_app_bar.dart`、`lib/surface/md1/*`、`lib/surface/pages/{dashboard,repo,settings}_page.dart`。
> 基线说明：当前页面层仍为 MD1（OgMd1 自绘控件），`theme.dart` 已恢复 MD3 基座并预置 iOS 玻璃令牌（`kOgLGlassDark/Light/Border`）。本报告只审「HIG 差距清单」，不迁移。
> 证据格式：HIG 原文引用（文件›标题）→ 现状（file:line）→ HIG 正确形态（Flutter 建议）→ 分级。
> 差距总计：**16 条**（P0×5、P1×8、P2×3）。

---

## 一、大标题收缩（large title）

### GAP-01 · P0 —— 固定 AppBar，无 Large Title 收缩形态
- **HIG**：`typography.md›iOS, iPadOS Dynamic Type sizes` 定义 Large Title（Regular 34pt，xSmall 档 31pt）为一号文字样式；`designing-for-ios.md›Best practices` 要求「让控件位于显示区中/下部更易触达」。iOS 惯例（UIKit `largeTitleDisplayMode`）是：页面顶部为大标题、随内容上滚收缩为标准导航栏标题（17pt semibold）。
- **现状**：`og_l_app_bar.dart:28-48` `OgLAppBar` 是固定高度 `kToolbarHeight` 的单一标题栏；`theme.dart:324-338` `appBarTheme.titleTextStyle = titleLarge`（≈22pt）恒定，无 34pt 大标题阶段，无收缩行为。dashboard/repo/settings 全部消费同一固定 AppBar。
- **正确形态**：新建 `OglLargeTitleAppBar`（迁移期）：外层 `CustomScrollView` + `SliverAppBar.large` 语义自实现——`SliverAppBar(pinned: true, expandedHeight: …, flexibleSpace: …)`，titleTextStyle 在展开态用 34pt/Regular、收缩态插值到 17pt/w600（HIG Large Title→titleLarge 收缩）。仅顶级页（dashboard/repo/settings/profile）启用；详情页保持普通标题栏（iOS 惯例：push 进入的页面不开大标题）。

### GAP-02 · P1 —— 顶栏「滚动渐变」语义与 iOS 材质方向相反
- **HIG**：`materials.md›Liquid Glass`：「Liquid Glass forms a distinct functional layer for controls and navigation elements… floats above the content layer」——导航栏应是**恒定玻璃层浮在内容上**（内容从其下方滚过并被 blur），而不是「顶栏颜色随滚动渐变显形」。
- **现状**：`og_l_app_bar.dart:54-58`（`_kRange=120` 连续色阶插值）+ `theme.dart:321-323` 注释「滚动时…色阶显形」：是 MD2 的色阶方案，边界靠颜色变化而非材质。
- **正确形态**：迁移期改为 `BackdropFilter(blur: sigma 20)` + `kOgLGlassDark/Light` 半透明底（宪法四件套之二，BackdropFilter 白名单三处之一），内容 `Scaffold.extendBodyBehindAppBar` 从其下方滚过。色阶插值保留为 blur 失效时的降级路径（Reduce Transparency）。

---

## 二、TabBar / 底栏毛玻璃材质

### GAP-03 · P0 —— 底栏无玻璃材质，是 MD1/MD2 硬底
- **HIG**：`tab-bars.md›Phone (iOS)`：「A tab bar floats above content at the bottom of the screen. Its items rest on a **Liquid Glass** background that allows content beneath to peek through」；`liquid-glass.md›Liquid Glass` 把 tab bars 列为玻璃功能层的首要成员。
- **现状**：`client_shell.dart:338-370` `bottomNavigationBar: BottomNavigationBar(...)`，无任何 blur/半透明底；`theme.dart:386-388` NavigationBar 主题也是不透明 `surfaceContainerLow`。内容不会从底栏下「peek through」。
- **正确形态**：底栏包 `ClipRect+BackdropFilter(sigma 20)`，底色 `kOgLGlassDark`（暗）/`kOgLGlassLight`（亮），1px 上缘线 `kOgLGlassBorder`；页面 body `extendBody: true` 让列表滚到栏下。glass 令牌已备（`theme.dart:31-40`），迁移即接。

### GAP-04 · P1 —— 底栏形态不是 HIG TabBar 语义（无标签外的 badges/search 尾位）
- **HIG**：`tab-bars.md›Best practices`：「Include tab labels…Use single words」「Use a badge to indicate that critical information is available」「A tab bar can include a dedicated search tab at the trailing end」。
- **现状**：`client_shell.dart:346-370` 四项（首页/发现/我的/设置）有 label 有 icon，语义合格；但「发现=search」未按 HIG 置于 **trailing end**（现居第 2 位），通知类 critical 信息无 badge 通道。
- **正确形态**：迁移期把搜索 tab 移至末位（HIG search-tab 惯例），通知/未读经 `BottomNavigationBarItem` 无法直接 badge——迁移 NavigationBar 后用 `NavigationDestination(badge:)` 等价物（`Badge` + label）承载未读数。仅对 critical 未读计数使用，避免稀释 badge 含义。

### GAP-05 · P1 —— 玻璃材质缺少 reduce-transparency / increase-contrast 降级
- **HIG**：`materials.md›Liquid Glass`：「The appearance of these variants can differ in response to…accessibility settings that reduce transparency or increase contrast」；`dark-mode.md›Best practices`：「Test…with Increase Contrast and Reduce Transparency turned on」。
- **现状**：`theme.dart:31-40` 玻璃令牌只有「明/暗」两态，无高对比/低透明降级分支；全项目无 `MediaQuery.highContrast`/`accessibleNavigation` 消费。
- **正确形态**：玻璃控件（widgets/og_l_glass.dart）读 `MediaQuery.of(context)`：`disableAnimations`+系统高对比时把底色 alpha 提到 ≥0.94（近不透明）并把 blur 降为 0，描边换 `outlineVariantStrong`。HIG 语义：regular variant 在可读性受损时自动「blurs and adjusts luminosity」，Flutter 无系统等价物需手动档。

---

## 三、列表 inset 分隔线 / 分组卡

### GAP-06 · P0 —— 分隔线全宽、无 inset，分组语义缺失
- **HIG**：`lists-and-tables.md›Style`：「the grouped style uses headers, footers, and additional space to separate groups of data」；iOS Settings 范式的 inset grouped 列表 = 分组圆角卡 + **缩进至文字起点**的内嵌分隔线（`UITableView.Style.insetGrouped`）。
- **现状**：`md1_painters.dart:2027-2044` `OgMd1Divider`（默认 `indent: 0`）；`settings_page.dart:48,452,504,561,607,624,639,649,662,670` 十处 `OgMd1Divider()` 全部零缩进全宽横线；页面无「分组卡」容器概念（divider 直接铺在页面底色上）。
- **正确形态**：迁移期设页改用 `ListView` 分组模型：每组建 `Card`/圆角容器（`OgLRadius.cMd`），组内行间分隔线 `Divider(indent: 16 + leading 宽)`（iOS 16pt 页边距 + 图标位）；组间用 `OgLSpace.lg` 空白分隔。HIG 原文即「additional space to separate groups」。

### GAP-07 · P1 —— 列表行缺 trailing 语义（chevron / checkmark 区分导航与选项）
- **HIG**：`lists-and-tables.md›Mobile (iOS)`：「If you need to let people drill into a list or table row's subviews, use a disclosure indicator accessory control」；「a table that lists options often highlights a row only briefly before adding an image — such as a **checkmark** — indicating that the item is selected」。
- **现状**：`theme.dart:384-397` listTileTheme 只有选中态 `primaryContainer` 填色；settings/repo 行无 chevron 尾件约定，导航行与选项行视觉同权。
- **正确形态**：约定两个尾件 token：导航行 `trailing: Icon(Icons.chevron_right)`（对应 disclosureIndicator，但注意 HIG 的 info-button 区别——chevron 只用于层级下钻）；单选项行 trailing 用 `Icon(Icons.check)`。主题加 `listTileTheme` 无法表达，需封装 `OglListRow(type: nav|option|action)`。

---

## 四、按钮 / 控件语义

### GAP-08 · P1 —— Filled/Outlined 药丸形不是 iOS 按钮几何
- **HIG**：`buttons.md›Best practices`（iOS 节）：iOS 按钮为 **borderless、tinted/填充的圆角矩形**（系统默认圆角 ≈12pt 连续曲率），无描边按钮这一iOS 形态；`buttons.md›Anatomy` 强调文字按钮无边框。
- **现状**：`theme.dart:472-500` FilledButton/TextButton/OutlinedButton 全部 `shapePill`（全圆药丸），OutlinedButton 保留 1px 描边——是 Google 风格胶囊 + Material 描边混合体。
- **正确形态**：迁移期主按钮改「填充 + r12 连续圆角」（`OgLRadius.cMd` 或新 `cIosSm`），文字按钮保持无边框（现 textButton 已无边框 ✓）。OutlinedButton 场景收敛为 iOS **tinted**（`primary.withValues(alpha:0.12)` 底 + primary 文字、无描边），描边仅留输入框。触摸下限 48dp ≥ HIG 44pt（`accessibility.md›Mobility` 表）✓ 保留。

### GAP-09 · P2 —— 图标按钮无 tooltip/语义标签强制
- **HIG**：`accessibility.md›Vision`：「Describe your app's interface and content for VoiceOver」（Flutter 对应 Semantics/accessibilityLabel，见 `cross-platform.md` 词汇表「VoiceOver → TalkBack, Semantics」）。
- **现状**：全库 IconButton 调用未统一要求 `tooltip:`；`og_l_app_bar.dart` actions 多为裸 `IconButton(icon:…)`。
- **正确形态**：封装 `OglIconAction(icon, label)`：内部 `IconButton(tooltip: label)` + `Semantics(label: label, button: true)`，AppBar actions 强制走它。P2 因为不阻塞视觉迁移但阻塞无障碍验收。

---

## 五、Alert / Sheet 形态

### GAP-10 · P0 —— 破坏性确认用居中 AlertDialog，HIG 要求 ActionSheet 底部滑出
- **HIG**：`alerts.md›Platform considerations (iOS)`：「Use an action sheet — not an alert — to offer choices related to an intentional action」；`action-sheets.md` 定义 iOS 取消编辑等 intentional-action 确认为底部滑出的 action sheet（含独立 Cancel）。
- **现状**：`settings_page.dart:272,365,856,1177,1311,1728,1797` 七处 `AlertDialog`（居中弹窗）；含退出登录、清数据类操作。`showDialog` 全库 13 处。**无一处 action sheet**。
- **正确形态**：迁移期区分两类：①不可逆破坏性/与当前意图相关的选择 → 底部 action sheet（`showModalBottomSheet` 封装 `OglActionSheet`：暗玻璃底 + 纵列大字按钮 + 分隔 + 独立 Cancel，破坏项红色）；②纯信息确认（如输入 URL）保留居中 alert。`theme.dart:336-343` 弹层已有 iOS 连续圆角 ✓。

### GAP-11 · P1 —— Sheet 缺 grabber 语义已具备但缺 Cancel/Done 成对约束
- **HIG**：`sheets.md›Best practices`：「Provide an alternative to the Done button. If you provide a Done button, always pair it with a Cancel button…Avoid showing all three buttons — Cancel, Done, and Back — together」；「Include a grabber in a resizable sheet」。
- **现状**：`theme.dart:346-356` bottomSheetTheme 已有 `showDragHandle: true`（≈grabber ✓）；但页面级 sheet 无按钮成对规范，无 detent（medium/full）约束。
- **正确形态**：封装 `OglSheetScaffold(actions: cancel/done)` 强制成对、禁三件同现；表单类 sheet 固定 full detent（`isScrollControlled: true` + max 高度），浏览类允许 medium。

### GAP-12 · P2 —— Alert 文案与按钮命名未校准
- **HIG**：`alerts.md›Buttons`：「Avoid using OK as the default button title unless the alert is purely informational」「Always use 'Cancel'」；「Create succinct, logical button titles…Prefer verbs」。
- **现状**：settings 多处 AlertDialog 动作按钮为通用确认词（中文「确定」），未逐个用动词。
- **正确形态**：迁移期 i18n 文案审计：确认按钮按动作命名（删除/退出/覆盖），仅纯信息弹窗保留「好」。

---

## 六、Dynamic Type / 无障碍

### GAP-13 · P0 —— MD1 页面写死字号令牌，绕过 textScaler 联动与最小字号红线
- **HIG**：`typography.md›Supporting Dynamic Type`：「Make sure your app's layout adapts to all font sizes…verify…remains comfortably readable」；`accessibility.md›Vision`：iOS 默认字号 17pt、最小 11pt。
- **现状**：两处问题：①`md1_tokens.dart:113-124` `OgMd1Type` 写死 34/24/20/16/14/12/10（MD1 2014 sp 值），`repo_page.dart:198,208` 等页面引用裸 `fontSize: OgMd1Type.subhead`——虽 Flutter `fontSize` 会随 textScaler 缩放，但整条 MD1 字阶比例锁死，且 overline=10 < HIG 最小 11pt；②`theme.dart` MD3 侧已正确（`tt.*` 派生，theme.dart:211-217 注释 ✓）。但 MD1 层的 10pt 与 14pt body 均低于 HIG 默认 17pt 的可读档。
- **正确形态**：迁移期页面全部改用 `Theme.of(context).textTheme`（body≈17 基准），MD1 令牌标记 `@Deprecated`；`og_l_app.dart:111-120` 的 textScaler 桥接（系统×用户系数 clamp 0.85–2.0）保留 ✓——但注意 clamp 下限 0.85 会削弱系统放大意愿，建议下限提到 1.0 仅允许用户调小到 0.85 作为显式偏好（HIG 不反对用户自选，但系统无障碍档必须能完整生效：上限 2.0 ✓）。

### GAP-14 · P1 —— 布局未按超大字号切换堆叠形态
- **HIG**：`typography.md›Supporting Dynamic Type`：「Consider adjusting your layout at large font sizes…consider using a stacked layout where text appears above secondary items」。
- **现状**：repo_page 数据行（SHA/时间等宽行）横向排布固定，无 `MediaQuery.textScalerOf(context).scale(1)>1.3` 分支。
- **正确形态**：行组件在可访问性字号档（`TextScaler>1.3`）把 trailing 元数据换行到第二行（Column 堆叠），保住「保持层级、减少截断」语义。

---

## 七、暗色适配

### GAP-15 · P1 —— 玻璃在暗色下的对比校验缺失 + 令牌与 MD1 色板脱节
- **HIG**：`dark-mode.md›Dark Mode colors`：「Aim for sufficient color contrast in all appearances…strive for a contrast ratio of 7:1, especially in small text」；`materials.md›Standard materials`：「Help ensure legibility by using vibrant colors on top of materials」。
- **现状**：`kOgLGlassDark = 0xB81E1E20`（黑 72%）无对 `onSurface` 的对比测算记录；MD1 暗色板（`OgMd1Colors.dark`）与玻璃令牌、MD3 scheme 三套底色并存，玻璃叠 MD1 页面时文字底 = 玻璃色而非页面色，未验证 4.5:1（正文）/7:1（小字）。
- **正确形态**：玻璃层上的文字一律用 `scheme.onSurface`（近白/近黑，对 0xB81E1E20 ≈ 11:1 ✓），次级文字不低于 secondaryLabel 档；把「玻璃上禁用 onSurfaceVariant 以下档」写进 widgets/og_l_glass.dart 的 doc 约束。HIG「vibrancy」在 Flutter 无原生等价物，用「高对比 label + 材质」替代（cross-platform.md 词汇表已认可 BackdropFilter ≈ system vibrancy）。

---

## 八、动效克制

### GAP-16 · P2 —— 导航切换动效存在，但无系统 Reduce Motion 全量对账
- **HIG**：`motion.md›Best practices`：「Add motion purposefully…Make motion optional…supplement visual feedback by also using alternatives like haptics」；`accessibility.md›Cognitive`：「When Reduce Motion is active, ensure…reducing automatic and repetitive animations…Replacing transitions…with fades」。
- **现状**：`client_shell.dart` 底部 `_OgLShellSlide` 注释「关闭动画时（档位 0 / 系统减少动效）不做任何位移」✓；`og_l_app.dart` 传 `disableAnimations` ✓。但页面级 OgMd1 自绘控件（FAB 收边、展开动效）未逐一挂 `OgLMotionScope` 对账。
- **正确形态**：迁移期动效收敛为两族：导航位移（受 Reduce Motion 门）+ 反馈微动（受 `disableAnimations` 门）；补充 Haptics 反馈替代路径（宪法四件套一的「配触感反馈」恰好满足 HIG 的 haptics-alternative 要求 ✓）。

---

## 迁移优先级排序（P0 先修）

| 顺位 | 差距 | 一句话修法 |
|---|---|---|
| 1 | GAP-01 大标题 | `OglLargeTitleAppBar`（SliverAppBar 收缩，顶级页启用） |
| 2 | GAP-03 底栏玻璃 | BackdropFilter + `kOgLGlass*` + `extendBody`（令牌已备，接线即亮） |
| 3 | GAP-06 分组分隔 | inset grouped：分组卡 + `Divider(indent:16+图标位)` |
| 4 | GAP-10 ActionSheet | 破坏性/意图性确认改底部 `OglActionSheet`（暗玻璃 + 红色破坏项 + Cancel） |
| 5 | GAP-13 Dynamic Type | 页面脱离 `OgMd1Type` 写死字阶 → textTheme；overline 10pt≥11pt 红线清除 |
| 6 | GAP-02 顶栏材质 | OgLAppBar 换玻璃层，色阶插值降级保留 |
| 7 | GAP-08 按钮几何 | 药丸→r12 填充；Outlined→tinted 无描边 |
| 8 | GAP-04 TabBar 语义 | search tab 移尾位 + badge 通道 |
| 9 | GAP-05 玻璃降级 | 高对比/低透明档（alpha≥0.94、blur→0） |
| 10 | GAP-07 行尾件 | chevron/check 尾件 token（`OglListRow`） |
| 11 | GAP-11 Sheet 成对 | Cancel/Done 成对约束 + detent 策略 |
| 12 | GAP-15 暗色对比 | 玻璃上文字档位约束写入 og_l_glass.dart |
| 13 | GAP-14 大字堆叠 | 字号>1.3 档行内堆叠 |
| 14 | GAP-09 语义标签 | `OglIconAction` 强制 tooltip+Semantics |
| 15 | GAP-12 Alert 文案 | 确认按钮动词化文案审计 |
| 16 | GAP-16 动效对账 | OgMd1 控件逐一挂 MotionScope 门 |

## 设计宪法核对（特色四件套 × HIG 冲突标注）

| 特色 | 宪法条目 | HIG 冲突判定 |
|---|---|---|
| ① ScrollAware 靠边 FAB | 「用户唯一点名的交互」 | **无冲突**。`tab-bars.md` 的 minimize 行为（TabBarMinimizeBehavior）证明 HIG 认可滚动收边模式；FAB 属 actions 非导航，不违反「tab bar 只做导航」。保持触感反馈（满足 motion.md 的 haptics 备选）✓ |
| ② 暗色磨砂玻璃 | 「AppBar/TabBar/Sheet 三处 BackdropFilter」 | **无冲突**。`materials.md›Liquid Glass` 首选场景恰是 tab bars/sidebars 等功能层；暗 72%/亮 68% 的厚度差符合「Thicker materials…better contrast」。注意勿扩散到内容层（GAP-06 的分组卡用不透明卡，勿上玻璃）⚠️ |
| ③ 终端点缀色（#3FB950/#D29922/#58A6FF） | 「成功/警示/链接」 | **轻微注意**：暗色下需验 4.5:1（`dark-mode.md›contrast`）。#3FB950 对 #1E1E20 ≈ 6.5:1 ✓；#D29922 ≈ 7.8:1 ✓；#58A6FF ≈ 6.8:1 ✓。亮色模式需单独验算（黄橙系在白底易跌破）⚠️ |
| ④ 数据行等宽 | 「SHA/大小/路径等宽」 | **无冲突**。HIG 无等宽禁令；`typography.md›Minimize the number of typefaces`——限正文/UI 用平台字体、等宽仅限数据场景（现状即如此 ✓）。注意等宽小字号（monoSm）不低于 11pt 红线 |

宪法「BackdropFilter 限三处」与 HIG「Use Liquid Glass effects sparingly」**同向**，无冲突。宪法「冲突时可用性>特色>花哨」与 `motion.md›Make motion optional`、`accessibility.md›Adaptable` 一致。

## 报告尾注

- 分级汇总：**P0×5、P1×8（GAP-02/04/05/07/08/11/14/15）、P2×3（GAP-09/12/16）**
- 引用 HIG 文件：accessibility / typography / color / layout / designing-for-ios / liquid-glass / materials / dark-mode / tab-bars / lists-and-tables / buttons / motion / alerts / sheets / modality / cross-platform（16 个）
- 亮点（已合规项，迁移时勿回退）：48dp 触摸下限（theme.dart:226）、textScaler 桥接（og_l_app.dart:111）、iOS 连续圆角弹层（theme.dart:336）、sheet grabber（theme.dart:353）、Reduce Motion 门（client_shell.dart 底注）、玻璃令牌集中（theme.dart:31-40）、组件字号走 textTheme 派生（theme.dart:211-217）。

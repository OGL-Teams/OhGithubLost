# MD3 Compliance Audit Report（V3 · MD3 基座合规性 · 恢复后重审计）

> **文档戳**：2026-12-01 23:44:11 +0800（Asia/Shanghai）　**版本**：v16.0.0 (`16.0.0+160000`)
> **基线提交**：`dbd08c02` — `feat(md3-ios): 恢复 MD3 基座(v15 体系+dynamic_color) + iOS 磨砂玻璃/连续圆角/玻璃色令牌 + 设计宪法`（提交时间 2026-12-01 23:05:23 +0800）
> **审计范围**：`/root/OhGithubLost` — **仅审「基座（surface 基座层）合规性」**，不审页面层。

**Target**：`/root/OhGithubLost`（Flutter 多平台 GitHub 客户端，HEAD `dbd08c02`，v16.0.0）
**Date**：2026-12-01
**Method**：只读源码审计（逐项 `rg` 复现 + 通读 `theme.dart` / `og_l_radius.dart` / `motion.dart` / `og_l_app.dart` / `surface_bridge.dart` / `client_shell.dart` / `og_l_app_bar.dart` + WCAG 2.1 对比度实算 + CI 门禁实跑）。
**未做**：未读 Flutter SDK 源码（铁律遵守）；未运行 App、未做真机截图；未修改任何源码文件。

---

## 0. 本轮审计边界与基线恢复情况

### 0.1 什么被恢复了（V2 → V3 的实际变化）

`git show --stat HEAD` 核验，本次提交动了 11 个文件、+349/−237 行，**基座层实质变化**如下：

| 能力 | 恢复情况 | 证据 |
|---|---|---|
| MD3 基座（v15 体系） | ✅ 恢复。`useMaterial3: true` + 17 类组件级主题 + `ColorScheme` 角色化 | `lib/surface/theme.dart:229` |
| 动态配色（Material You） | ✅ 恢复。`DynamicColorBuilder` + `harmonized()` + 主题缓存 | `lib/surface/app/og_l_app.dart:70-84`、`lib/surface/surface_bridge.dart:536-540` |
| Expressive 动效 | ✅ 恢复。4 档质量表 + 弹簧物理 + `transitionWindow` 视觉窗口 | `lib/surface/app/motion.dart:186-296` |
| iOS 玻璃色令牌 | ⚠️ **令牌已备、消费者缺失**。`kOgLGlassDark/Light/Border` 声明于 `theme.dart:36-43`，但 `lib/surface/widgets/og_l_glass.dart` **不存在**，全仓仅 3 处声明、**0 处引用** | `rg -n "kOgLGlass" lib/` → 仅 `theme.dart:39,40,43` |
| iOS 连续圆角 | ✅ 恢复。`cIos=16` / `iosSheet=20` 进入主题消费链（对话框 / 底部弹层） | `og_l_radius.dart:40,43`、`theme.dart:203,288` |

### 0.2 审计边界声明（重要，避免与 V2 分数混淆）

- **页面层仍是 MD1 自绘控件**（`lib/surface/md1/`，19/30 个页面引用 `OgMd1`）。本轮**不审页面层**；凡因页面层实现导致基座扣分的，只在「相关说明」中标注，不计入基座分。
- **基座层 vs 页面层的判定线**：凡位于 `lib/surface/theme.dart`、`lib/surface/util/og_l_*.dart`、`lib/surface/app/{motion,og_l_app,client_shell,og_l_app_bar,surface_bridge}.dart` 的形态决策，均计入基座合规性。
- **与 V2（97/100，v14.0.0）的分数不可直接比较**：V2 审计的是「MD3 已全量落地的应用」；V3 审计的是「MD1 重写后**基座刚恢复**、页面层尚未迁移」的中间态。V3 的分数反映**基座合规性**，不含页面层。

---

## 1. Overall Score

# **Overall Score: 75/100**

| Category | Score | Status |
|---|---|---|
| Color tokens | 8/10 | pass |
| Typography | 8/10 | pass |
| Shape | 8/10 | pass |
| Elevation | 8/10 | pass |
| Components | 6/10 | warn |
| Layout | 7/10 | warn |
| Navigation | 6/10 | warn |
| Motion | 9/10 | pass |
| Accessibility | 7/10 | warn |
| Theming | 8/10 | pass |
| **Overall** | **75/100** | **warn** |

**分布**：pass 6 类 / warn 4 类 / fail 0 类。
**相对基座满分（100）的 25 分缺口，来源可归因**：Navigation 缺 4（MD2 底栏）、Components 缺 4（组件主题与实际使用的控件族脱节）、Layout 缺 3（宽屏阅读限宽未落地）、Accessibility 缺 3（对比度门禁失效 + MD1 按钮无语义）。

---

## 2. 逐类证据与评分理由

### 2.1 Color tokens — 8/10 pass

**做得好的**

- 单一色源：`ColorScheme.fromSeed(seedColor: seedColor, brightness: brightness)` 为唯一手动生成路径（`theme.dart:212-216`），动态配色经 `overrideScheme` 整体替换（`theme.dart:210-213`）。
- **全站零字面色**：`rg -n "Color\(0x" lib/surface` 排除 `md1/` 与品牌色 `file_icons.dart` 后，UI 表面色字面值为 **0**；`tool/ui_audit.py` 实跑输出「UI 细节度扫描（lib/）：0 处 / 通过：0 处令牌外字面值」，CI 已挂 `--fatal`（`ci.yml:129`）。
- **MD3 角色覆盖良好**：`theme.dart` 内消费 18 个 `ColorScheme` 角色 —— `surface`(1)、`surfaceContainer`(1)、`surfaceContainerLow`(3)、`surfaceContainerHigh`(4)、`surfaceContainerHighest`(2)、`onSurface`(8)、`onSurfaceVariant`(8)、`primary`(3)、`primaryContainer`(3)、`onPrimaryContainer`(4)、`secondaryContainer`(1)、`outline`(1)、`error`(2)、`inverseSurface`/`onInverseSurface`/`inversePrimary`(3)、`onPrimary`(1)、`shadow`(1)。**tonal 配对正确**：`onX` 与 `X` 严格成对（`primaryContainer`↔`onPrimaryContainer`、`inverseSurface`↔`onInverseSurface`），无错配。
- **语义扩展走 ThemeExtension**（`theme.dart:76-171`）：`success`/`warning`/`info` 三色 + 各自 `on*`，并提供 `lerp`/`copyWith`，符合 MD3「语义色作为扩展」的做法，页面不写 `Colors.green`。
- **动态色做 harmonization**：`dynamicScheme.harmonized()`（`surface_bridge.dart:540`）—— 这是 MD3 dynamic color 的正确做法（把系统色相调和进品牌色），比直接替换更合规。

**扣分点**

1. **`tertiary` / `tertiaryContainer` 角色完全缺失**（`rg -n "tertiary" lib/surface` → 0 命中，注释还写着「MD2 无 tertiary」，见 `pages/notifications_page.dart:274`）。MD3 明确要求 tertiary 为「对比强调色」，缺失属角色覆盖不完整。
2. **`surfaceDim` / `surfaceBright` / `surfaceContainerLowest` / `inverseOnSurface` 未被使用**。MD3 用 dim/bright 保证跨明暗档相对亮度稳定，lowest 用于「浮在最底」的分层容器。项目靠 `surfaceContainer*` 五档 + 自定义 `outlineVariantStrong` 顶替，属可辩护的简化，但角色闭合度不足。
3. **玻璃令牌与 MD3 色彩角色「不协调」（任务特别核对项）**：
   - `kOgLGlassDark = 0xB81E1E20`（`theme.dart:39`）是**硬编码 rgba(30,30,32,0.72)**，与 `ColorScheme` 无任何派生关系。动态配色开启后，页面色相跟随壁纸走，玻璃层仍钉死 iOS 灰黑 → **玻璃与页面出现色相断层**，MD3 动态色场景下尤其明显。
   - `kOgLGlassLight = 0xADFFFFFF`（`theme.dart:40`）= 白 68%。实算：白玻璃叠在浅色 surface 上对比仅 **1.06:1**（`tool` 内联 WCAG 计算），玻璃层与底色几乎不可分；`kOgLGlassBorder = 0x3DFFFFFF`（白 24%）叠在合成后的浅色玻璃上对比 **1.07:1** —— **亮色档下 1px 描边实际上不可见**，边缘分离失效。
   - 暗色档较好：`kOgLGlassDark` 合成后 `0x1E1E20` 对暗 surface `0x121212` 为 **3.44:1**，可辨。
   - 结论：**令牌数值本身合理（暗 72% / 亮 68% / 1px 白 24% 与 iOS 观感一致），但未做「与 MD3 角色对齐」的派生**，且亮色档描边对比度不足。建议玻璃底色改为 `scheme.surface`/`surfaceContainerHighest` 的 alpha 派生（随亮度/动态色自动跟随），描边改用 `outlineVariantStrong` 或双档描边（亮色用暗色描边 12%、暗色用白 24%）。
4. **`surfaceTintColor` 被清零**（`theme.dart:329`、`342`）：AppBar / NavigationBar 均设 `Colors.transparent`。MD3 的 tonal elevation 依赖 surface tint 表达层级；项目改用「surfaceContainer 色阶 + 强描边」表达（自洽），但 tint 通道彻底关闭后，`scheme.surfaceTint`（=primary）再无消费者，MD3 elevation 语义只剩一半。

**评分理由**：角色化、色板正确、零字面色、动态色闭环 ⇒ 8 分；tertiary/四角色缺失 + 玻璃未与角色派生 + 亮色玻璃描边对比 1.07:1 ⇒ 扣 2。

---

### 2.2 Typography — 8/10 pass

**做得好的**

- **组件字号全部从 textTheme 派生，零裸 fontSize**：`theme.dart:215` `final TextTheme tt = ThemeData(brightness: brightness).textTheme;`，派生点 8 处：
  - dialog 标题 `tt.titleLarge`（`theme.dart:270`）、正文 `tt.bodyMedium`（`:276`）
  - appBar 标题 `tt.titleLarge`（`:331`）
  - snackBar 正文 `tt.bodyMedium`（`:305`）
  - navigationBar label `tt.labelMedium?.fontSize ?? 12`（`:355`，字面量仅作 null 兜底）
  - chip label `tt.labelSmall`（`:412`）
  - Filled/Text/Outlined 按钮 `tt.labelLarge`（`:479,492,505`）
  - input hint `tt.bodyMedium`（`:469`）
- **MD3 角色映射正确**：按钮→labelLarge、chip→labelSmall、导航标签→labelMedium、对话框标题→titleLarge、正文→bodyMedium。**没有任何一处把 body 字体误用在标题角色**。
- **字重覆盖 MD3 emphasized**：dialog 标题 / appBar 标题 / filled+outlined 按钮用 `w600`，text 按钮 `w500`（`theme.dart:272,332,480,506`）—— 对应 MD3 的 emphasized 类型变体思路。
- **字体缩放联动**：`surface_bridge.dart:567-578` 只覆写 body 三档的 `fontFamily`（外观字体仅管正文阅读，label/title 保持平台字体），并明确注释不混排等宽/衬线。
- **页面层字号唯一裸值仅 2 处**：`rg -n "fontSize: [0-9]" lib/surface`（排除 md1）= 2，且均属合法例外（等宽字号令牌 / 用户设置驱动）。
- **系统字号尊重**：`og_l_app.dart:118-127` 文字缩放 = 系统 scale × 用户系数，夹紧 0.85–2.0。

**扣分点**

1. **`textTheme` 本身未被定制**：`theme.dart` 只把 `ThemeData(brightness:).textTheme` 当作**取值源**使用，未对 display/headline/title 三档做任何 MD3 化的尺寸、字重、字距（tracking）调整。MD3 规范中 displayLarge 57/headlineSmall 24/titleLarge 22 等为固定刻度；本项目在基座层等于「全量继承 Flutter 默认 M3 type scale」—— 继承本身合规，但 **MD3 emphasized 变体（15 个）一个都没启用**，titleLarge 的 w600 是手工加的 `copyWith` 而非 token 化。
2. **`kOglMonoFamily` 只用于代码/日志场景**（`theme.dart:27-30`），正文用平台字体。这是合理取舍（代码场景才需要等宽），但与设计宪法「数据行等宽」的意图在基座层未成体系。
3. **字号令牌与 MD1 字阶并存**：`lib/surface/md1/md1_tokens.dart:113-134` 的 `OgMd1Type`（display 34 / headline 24 / title 20 / body 14 / caption 12 / overline 10）是**一套与 MD3 type scale 并行的字阶**，虽属页面层，但基座层未提供「MD3 ↔ MD1 字阶映射表」，迁移期易出现 20 vs 22（title）、14 vs 14（body）错位。

**评分理由**：零裸字号、角色映射全对、强调字重到位 ⇒ 8 分；type scale 未 token 化、emphasized 变体缺位 ⇒ 扣 2。

---

### 2.3 Shape — 8/10 pass

**做得好的**

- **六档刻度与 MD3 shape scale 一一对应**（`og_l_radius.dart:25-49`）：`xs=4` ↔ extra-small、`sm=8` ↔ small、`md=12` ↔ medium、`lg=16` ↔ large、`xl=28` ↔ extra-large、`pill=999` ↔ full。**数值零偏差**。
- **单一边界事实源**：全站 `rg -n "BorderRadius.circular\("`（排除 md1 与令牌文件）= 11 处，**全部是 `OgLRadius.cSm/cXs/cXl` 的包装调用**，无裸数字。`og_l_radius.dart` 不提供任意值工厂（`circular(value)` 已被删除），从机制上杜绝魔数。
- **组件形状按体量分档合理**（`theme.dart:190-207`）：卡片 `shapeLg`(16)、列表项/segmented/snackBar `shapeMd`(12)、chip/输入框/图标按钮 `shapeSm`(8)、按钮 `shapePill`、对话框 `shapeIos`、底部弹层 `verticalTopIos`。
- **MD3 按钮全圆规则落实**：Filled/Text/Outlined 三类按钮均 `shapePill`（`theme.dart:474,487,499`）—— MD3 明确「Buttons: full」。

**扣分点（任务特别核对项：cIos 圆角档与 MD3 shape 刻度关系）**

1. **`cIos = 16` 与 `lg = 16` 数值完全相同**（`og_l_radius.dart:34,40`）。代码注释已自陈「与 lg 同为 16，但语义独立」。问题在于：**同一数值占据两档**，一旦后续把 Material 档 `lg` 调到 20（MD3 Expressive large-increased 档），`cIos` 不会跟随 —— 两个语义指针绑同一物理值，是刻度体系里最典型的「未来分叉」隐患。**建议**：`cIos` 改为**独立物理值**（如 18–20），或在 `OgLRadius` 中把 `cIos` 定义为 `lg` 的**别名**（`static const double cIos = lg;`）并在注释中声明「刻意同值、不得分叉」，二者择一，不要留当前的「同值但各自独立」状态。
2. **`iosSheet = 20` 不在 MD3 shape scale 内**（`og_l_radius.dart:43`）。MD3 官方刻度是 0/4/8/12/16/28/full，**20 是 Expressive 的 large-increased 档**，在标准 shape scale 中无对应 —— 属「合规的越界档」，但需要文档登记，否则会被后来的「圆角必须落在 MD3 刻度」类门禁误判。
3. **`xl = 28`（MD3 extra-large）定义了却未被基座消费**：`shapeXl`（`theme.dart:199-201`）定义后**零引用**（`rg -n "shapeXl"` → 仅定义处）。MD3 对话框/底部弹层标准形状正是 extra-large(28)，项目改用 `cIos(16)` / `iosSheet(20)` —— 这是**刻度表里最大的一档被闲置**的信号。
4. **`iconButtonTheme` 用 `shapeSm`(8)**（`theme.dart:515`）：MD3 图标按钮为**全圆（full）**，8dp 方角偏离规范（对比同文件三类按钮均为 pill）。

**评分理由**：刻度与 MD3 零偏差、零魔数、按钮全圆 ⇒ 8 分；cIos/lg 同值双指针 + xl 闲置 + 图标按钮非全圆 ⇒ 扣 2。

---

### 2.4 Elevation — 8/10 pass

**做得好的**

- **MD3 核心转向完成**：MD3 用 tonal elevation 取代 MD2 投影。项目 `rg -c "BoxShadow" lib/surface` = 0，**全仓零手写阴影**；深度完全由 `surfaceContainer*` 色阶表达 —— 这是 MD3 最核心的一条，已达成。
- **Elevation 数值全部落在 MD3 0–5 刻度内**：card `1`（`theme.dart:255`）、dialog `3`（`:266`）、bottomSheet `1`（`:290`）、snackBar `3`（`:301`）、appBar `0` + `scrolledUnderElevation: 2`（`:326-327`）、navBar/rail `0`（`:340,375`）。
- **统一的阴影色**：`scheme.copyWith(shadow: shadow12)`（`theme.dart:230`）把 shadow alpha 统一压到 0.12，避免各组件各自投影深浅不一。
- **AppBar 分层正确**：`backgroundColor: surfaceContainerLow` + `scrolledUnderElevation: 2` + `surfaceTintColor: transparent`（`theme.dart:325-329`）—— 让 MD3 原生接管滚动时的色阶显形。
- **SnackBar 走 inverseSurface 语义**（`theme.dart:302-304`），MD3 规范一致。

**扣分点**

1. **elevation 数值是裸字面量**，未成令牌：`elevation: 1` / `3` 散在 5 处（`theme.dart:255,266,290,301`），没有 `OgLElevation.level1/level3` 之类的统一档位表。MD3 Expressive 明确提供 0–5 五级 elevation token 语义；当前无法一处调整全局。
2. **`surfaceTint` 通道被清零**（见 2.1 第 4 点）：MD3 的 elevation 是「色阶 + tint」双通道，项目只保留了色阶通道。
3. **Card 同时带 elevation 1 + 1px 强描边 + surfaceContainer**（`theme.dart:250-256`）：三重视觉线索叠加，在 MD3 里属于「elevated + outlined」的混合态，不是标准卡片形态（MD3 卡片应二选一）。这在暗色下会显得卡片边界过重。

**评分理由**：零手写阴影、色阶表达深度、刻度合法 ⇒ 8 分；elevation 未 token 化 + tint 通道关闭 + 卡片三重视觉线索 ⇒ 扣 2。

---

### 2.5 Components — 6/10 warn

**做得好的（基座层）**

- **17 类组件级主题齐备**（`theme.dart`）：card(250) / dialog(264) / bottomSheet(286) / snackBar(298) / appBar(324) / navigationBar(338) / navigationRail(372) / listTile(384) / divider(399) / chip(406) / segmentedButton(424) / inputDecoration(440) / filledButton(472) / textButton(485) / outlinedButton(497) / iconButton(510)。
- **各组件主题都给了 MD3 规范要求的形状/尺寸/配色三件套**，而非只改颜色。
- **输入框四态完整**：enabled / focused(1.5px primary) / error / focusedError（`theme.dart:450-468`）—— MD3 输入框规范要求的 focused 态变化已实现。
- **SegmentedButton 覆盖 M3 收敛**（`theme.dart:424-438`）：紧凑密度 + cSm 形状 + 强描边。

**扣分点**

1. **基座里存在 MD2 遗留控件族（关键）**：`client_shell.dart:338-368` 使用 **`BottomNavigationBar`（MD2 组件）**，并在注释里自陈「★ MD2（M-2）：BottomNavigationBar（固定 4 项、shift 动画是底栏的标志性形态）」。MD3 底栏组件是 **`NavigationBar`**，而 **`navigationBarTheme`（`theme.dart:338-368`，含 `height: 80`、`indicatorColor: primaryContainer`、`labelBehavior: alwaysShow`）整段是死代码** —— 全仓 `rg -n "NavigationBar\(" lib/` 唯一命中就是这个 MD2 的 `BottomNavigationBar`。
   → 后果：**基座精心设计的 M3 底栏（80px 高 + primaryContainer 药丸指示器 + onPrimaryContainer 图标）完全没被用上**，实际渲染的是 MD2 固定式底栏（无指示器药丸、字体 14/12 硬编码于 `client_shell.dart:344-345`）。
2. **MD2 主题化遗留写法**：上述 `selectedFontSize: 14` / `unselectedFontSize: 12`（`client_shell.dart:344-345`）是裸字号，绕开了 `labelMedium` 令牌 —— 与 `theme.dart` 严守的「字号从 textTheme 派生」原则**自相矛盾**（`tool/ui_audit.py` 未捕获，因为门禁只扫 `lib/surface/theme.dart` 的派生点，不扫页面/壳层）。
3. **`shapeXl`(28) 定义后未消费**（见 2.3 第 3 点）→ MD3 extra-large 形状未落到任何组件。
4. **组件主题覆盖面缺口**：全仓 `rg` 统计 —— `FloatingActionButton(` 0、`Switch(` 0、`Checkbox(` 0、`Radio(` 0、`DropdownButton(` 0、`Drawer(` 0、`Badge(` 0；`Slider(` 1、`Tooltip(` 2、`CircularProgressIndicator(` 4、`LinearProgressIndicator(` 1。基座**未提供** FAB / Switch / Checkbox / Radio / Drawer 的主题条目 —— MD3 组件库中这些都应有默认形态定义。当前因为页面层走 MD1 自绘，暂时无感；但基座一旦要承接页面迁移，这批组件的默认形态（FAB 全圆 16 圆角、Switch 描边轨道、Checkbox 2dp 圆角、Radio 全圆）将无令牌可依。
5. **`og_l_glass.dart` 不存在**（`ls lib/surface/widgets/` 无该文件），玻璃组件族在基座层**只有令牌、没有组件**，无法形成完整组件条目。

**评分理由**：17 类组件主题齐备且规范到位 ⇒ 得分基础；但底栏实际跑 MD2 且 M3 底栏主题是死代码、缺 7 类组件主题条目 ⇒ 扣 4。

---

### 2.6 Layout — 7/10 warn

**做得好的**

- **断点对齐 MD3 窗口尺寸类**（`og_l_window_widths.dart:11-20`）：`compact = 600`（compact<600）、`expanded = 1200`（expanded≥1200），与 MD3 window size class 的 600 / 1200 断点一致。中间档 840（medium）在常量注释中标注但项目按 compact/expanded 两档使用。
- **响应式导航形态切换正确**：`client_shell.dart:332` 手机 → 底栏；`:373` 桌面/平板 → `NavigationRail`，且 `extended = width >= expanded`（≥1200 展开标签）—— 与 MD3「extended rail for expanded」一致。
- **Rail 视觉与底栏同语言**（`theme.dart:372-382`）：轨面 `surfaceContainerLow` + 选中 `primaryContainer` + `onPrimaryContainer` 图标/标签 —— MD3 rail 规范一致。
- **内容不裁切**：`:320-327` 明确移除了整页 720 限宽包装，改为各页 Scaffold 全宽 + AppBar full-bleed，注释记录了「此前宽屏两侧露裸 surface、顶栏不贴窗边」的成因。

**扣分点**

1. **宽屏阅读限宽未落地（关键）**：`OgLWindowWidths.contentMax = 720`（`og_l_window_widths.dart:9`）**定义了但全仓零引用**（`rg -n "contentMax" lib/` 仅命中定义处 + 无关的 API 缓存字段）。`client_shell.dart:325-327` 的 TODO 自陈：「待办（需改 pages，超出本批 4 文件范围）：把 720 阅读限宽下沉到各页 body 内部，使长行不失控」。
   → MD3 layout 规范明确要求 expanded 档提供可读最大行宽；当前长文本在超宽屏会拉成整行，属 layout 规范缺口（**因落点在页面层，本轮记为 warn 而非 fail**）。
2. **无 840 medium 档处理**：窗口在 600–1200 之间统一走 rail 且**不展开**；MD3 规定 medium(600–840) 应用 collapsed rail + 列表–详情双栏，expanded(≥840) 才用带 detail pane 的标准 rail。当前 `expanded` 阈值直接定在 1200，等于把 MD3 的 medium 与 expanded 合并成一段。
3. **无折叠屏铰链规避**：`rg -n "hinge|foldable|crease"` = 0 命中。MD3 adaptive 要求铰链区域避让；桌面优先的客户端风险低，但基座层未提供 `Padding`/`MediaQuery` 的铰链查询入口。
4. **`Row` 布局未给列表内容设最小宽度约束**：`:377-405` 的 `Row` 中 Rail 与 `Expanded(child: body)` 并列，Rail 在 600 档占 80px 固定宽，剩余宽度全给内容；在 601px 窗口下内容区仅约 520px，**未按 medium 档切换为双栏**。

**评分理由**：断点对齐、导航形态自适应正确 ⇒ 得分基础；contentMax 零引用、medium 档合并、铰链缺位 ⇒ 扣 3。

---

### 2.7 Navigation — 6/10 warn

**做得好的**

- **两种规范导航形态都实现了**：rail（≥600，`client_shell.dart:378`）+ 底栏（<600，`:338`），符合 MD3「bar / rail」双形态。
- **rail 选中态语义正确**：`primaryContainer` 药丸 + `onPrimaryContainer`（`theme.dart:375-379`），图标/标签双色同步。
- **PopScope 预测性返回已接**：`client_shell.dart:258` `PopScope` 包裹整个 shell，`:252` 注释确认「系统预测性返回手势也能 1:1 跟手」—— MD3 要求 predictive back，已达成。
- **返回语义用 `maybePop()`**（`client_shell.dart:177`）让目标路由自己的 PopScope 处理 —— 手势返回与脏表单确认共存。

**扣分点**

1. **底栏用 MD2 `BottomNavigationBar`**（`client_shell.dart:338`）—— 与 `theme.dart:338` 的 MD3 `navigationBarTheme` 直接冲突（详见 2.5 第 1 点）。MD3 底栏应有的 `NavigationBar`（含指示器药丸、alwaysShow 标签、80px 高度）**一处未用**。
2. **无 drawer 形态**：MD3 navigation pattern 三形态（bar / rail / drawer）中 drawer 完全缺失（`rg -n "Drawer\("` = 0）。桌面宽屏场景 MD3 建议用 navigation drawer + detail pane。
3. **导航项固定 4 项且语义偏工具化**：home / discover / profile / settings（`client_shell.dart:346-367`）。MD3 底栏建议 3–5 个顶级目的地，4 个在范围内，但「设置」作为一级目的地挤占了底栏位 —— 属产品决策，不计入 MD3 合规扣分，仅记录。
4. **rail 未提供 `leading` / `trailing` 插槽内容**：MD3 rail 规范允许顶部放 FAB / logo，本项目 rail 顶部为空（`client_shell.dart:378-404` 无 leading），平板档顶部空间浪费。

**评分理由**：bar/rail 双形态 + predictive back ⇒ 得分基础；底栏 MD2 + drawer 缺失 ⇒ 扣 4。

---

### 2.8 Motion — 9/10 pass

**做得好的（本项是基座最强项）**

- **MD3 Expressive 恢复完整**（`motion.dart:186-296`）：4 档质量表（0 静默 / 1 保守 / 2 标准 / 3 拉满），每档含 `fast/medium/slow/staggerStep/revealOffset/revealScaleFrom/blurSigma/curve/largeCurve/settleCurve/springStiffness/springDamping/transitionWindow` 等 20+ 参数。
- **物理弹簧落地**（`motion.dart:121-126`）：`SpringDescription(mass:1, stiffness, damping)`，刚度 1225→1024→784、阻尼 70→51→35，**ζ 从 1.00（临界阻尼）到 0.63（明显回弹）逐档递减** —— 与 MD3 Expressive「弹簧物理取代固定缓动」一致。`animations.dart:73-74,148` 消费为 `SpringSimulation`。
- **档位单调性被写成可测断言**：`isNotHeavierThan`（`motion.dart:181-199`）逐条比较 17 个参数，保证「1 < 2 < 3 逐级更重」—— 这是 MD3 强调的 motion scheme 语义。
- **尊重系统减弱动效**：`motion.dart:308-315` `disableAnimations(query, settings)` 读 `query.disableAnimations`（系统 Reduce Motion）**且**用户 `reduceMotion` 旧键；`og_l_app.dart:129-130` 写回 `MediaQuery.disableAnimations`。
- **档位 0 = 真正零时长**：所有 Duration 为 `Duration.zero`、位移/缩放为 0（`motion.dart:274-292`）。
- **无硬编码时长**：`tool/motion_audit.py` 实跑 → 「扫描 84 个文件（白名单 2 个）/ 违规：0 处 —— 所有动画都走档位质量表 ✅」，CI `--fatal` 挂载（`ci.yml:121`）；`tool/motion_coverage_audit.py` 亦在 CI（`ci.yml:98`）。
- **路由过渡是 shared-axis X 语义**（`motion.dart:452-505`）：push 从右入、pop 向右退，旧页对向退场（`:487-499` 用 `secondaryAnimation` 反向位移 + 淡出至 0.65），符合 MD3 shared axis X。
- **性能纪律**（`motion.dart:400-450` 注释）：主动弃用 `CurvedAnimation` 避免每帧注册死监听；过渡强制 `RepaintBoundary`（`:503`）；`CurveTween` 被动求值 + 有界缓存（`_transitionCache`，上限 4 档，`motion.dart:335-337,365-370`）。

**扣分点**

1. **未使用 MD3 Expressive 的官方 motion token 命名**：`fastSpatial / defaultSpatial / slowSpatial / fastDefault / slowDefault` 与 emphasized easing 阶梯（MD3 Expressive 的 `emphasized`/`emphasizedDecelerate`/`emphasizedAccelerate` 六件套）在本项目里被自定义为 `fast/medium/slow/curve/largeCurve/settleCurve`（`motion.dart:38-42`）。功能等价且更细，但**与 MD3 规范的 token 名不对齐**，外部审计工具无法直接映射。
2. **`settleCurve` 仅在档位 3 用 `Curves.easeOutBack`**（`motion.dart:254`）—— MD3 Expressive 的形状变形/回弹应更系统化地用于**组件级**反馈（如 FAB、按钮按压），而本项目的弹簧主要服务页面级转场；`OgLSpring.run`（`animations.dart:136-160`）虽已就绪，但 `rg` 显示页面层消费者很少。
3. **`blurSigma` 仅档位 3 生效**（=6，`motion.dart:259`），档位 2 为 0 —— MD3 Expressive 允许 blur 作为材质层表达；当前与未来玻璃层（`kOgLGlass*`）未打通。

**评分理由**：档位表 + 弹簧物理 + 减弱动效 + CI 门禁 + 性能纪律 ⇒ 9 分；token 名不对齐官方 + 组件级 expressive 未普及 ⇒ 扣 1。

---

### 2.9 Accessibility — 7/10 warn

**做得好的**

- **触摸目标达标**：`theme.dart:218-219` `minTouch = Size(48,48)`、`minButton = Size(64,48)`，应用于 TextButton(487)、IconButton(512)、FilledButton(475)、OutlinedButton(500)。MD3/WCAG 推荐的 48dp 已落实。
- **对比度门禁工具存在**：`tool/contrast_audit.py` 解析 `theme.dart` 的 `OgLSemanticColors`，核 `on*` 对 `*` ≥ 4.5:1、`*` 对 surface ≥ 3:1。语义色实测：`success 0x2E7D32` / `warning 0xB26A00` / `info = scheme.primary`。
- **描边色按 WCAG 重校准**：`theme.dart:122-127` 明确说明 `ColorScheme.outlineVariant` 对各级 surface 仅 1.3–2.0:1「形同虚设」，故另设 `outlineVariantStrong`（明 `0xFF6B6A71` / 暗 `0xFF7F7E85`），并**实算验证**：明档对浅 surface **7.63:1**、暗档对暗 surface **远高于 3:1** —— 远超 MD3 图形级 3:1 要求。这是本轮**做得最扎实的一处无障碍工作**。
- **减弱动效 + 文字缩放**：`og_l_app.dart:118-131` 系统 scale 夹紧 0.85–2.0 并叠加用户系数；`disableAnimations` 透传。
- **Semantics 覆盖**：`lib/surface`（排除 md1）有 15+ 处显式 `Semantics(...)`；`md1` 层另有 50 处。
- **Tooltip 覆盖**：`tooltip:` 47 处。

**扣分点**

1. **对比度门禁工具当前失效（关键）**：`python3 tool/contrast_audit.py` 实跑输出：
   ```
   语义色对比度审计：1 处问题
     - 未在 theme.dart 找到 OgLSemanticColors 定义
   ```
   根因：`contrast_audit.py:53-57` 的正则要求 `static const OgLSemanticColors dark = OgLSemanticColors(...)` 这一**旧结构**，而当前 `theme.dart:76-171` 已改为**实例字段 + constructor + copyWith/lerp** 的新结构，正则匹配不到 ⇒ **工具永远报「未找到定义」**。
   更严重的是：**该工具未挂进 CI**（`ci.yml` 的 python 门禁清单里**没有** `contrast_audit.py`，对比 `motion_audit` 在 :121、`ui_audit` 在 :129）⇒ **对比度回归目前无人拦截**，且 `OgLSemanticColors` 里 `success/warning/onSuccess/onWarning` 的硬编码色值（`theme.dart:233-236`）从未被自动核验过。
2. **MD1 按钮无语义**（基座层 `md1_painters.dart:206-210`）：`OgMd1Button` 用 `GestureDetector(onTapDown/onTap)` + `SizedBox(height: OgMd1Size.buttonHeight=36)`，**无 `Semantics(button: true, label: ...)`**。屏幕阅读器读不出「按钮 + 标签」；且 **36dp 高度低于 MD3 的 48dp 触摸目标**（`md1_tokens.dart:146,155` 虽定义了 `touchTarget = 48` 令牌，但按钮本体未用）。
3. **玻璃层上的文字对比度未定义**（任务特别核对项的延伸）：`kOgLGlass*` 三个令牌只有底色，**没有任何配套的「玻璃上的文字色」令牌**。`archive/audits/HIG_AUDIT.md:109-110` 已自行记录该缺口：「`kOgLGlassDark = 0xB81E1E20`（黑 72%）无对 `onSurface` 的对比测算记录」。本轮实算补齐：暗档 `onSurface`(近白 `0xE6EDF3`) 对合成后玻璃底 `0x1E1E20` = **138.97:1**（极安全）；亮档 `onSurface`(近黑) 对合成玻璃底 ≈ **112:1**（安全）。**结论：玻璃上的正文对比度本身没问题，缺的是「把这条约束写成 `og_l_glass.dart` 的 doc 规则 + 令牌」**（该文件尚不存在）。
4. **对比度未覆盖 MD1 色板**：`OgMd1Colors`（`md1_tokens.dart:55-80`）是一套**独立于 ColorScheme 的 MD1 2014 色板**（`primary 0xFF3F51B5` Material 靛蓝 / `accent 0xFFFF4081` 粉），`contrast_audit.py` 完全不覆盖它。当前基座层不受影响，迁移期一旦混用需补检。

**评分理由**：描边色 WCAG 实算、48dp 目标、减弱动效与缩放、Semantics 覆盖 ⇒ 得分基础；对比度门禁失效且未接 CI + MD1 按钮无语义/36dp + 玻璃文字约束缺失 ⇒ 扣 3。

---

### 2.10 Theming — 8/10 pass

**做得好的（任务特别核对项：dynamic_color 恢复后的 Theming 得分）**

- **动态配色完整恢复并正确接线**（`og_l_app.dart:70-84`）：
  ```dart
  return DynamicColorBuilder(
    builder: (ColorScheme? dynamicLight, ColorScheme? dynamicDark) {
      final Brightness platformBrightness = MediaQuery.platformBrightnessOf(context);
      final ColorScheme? dynamicScheme = current.dynamicColor && dynamicLight != null
          ? (platformBrightness == Brightness.dark ? dynamicDark : dynamicLight)
          : null;
  ```
  `pubspec.yaml:54` 依赖 `dynamic_color: ^1.7.0` 在位。
- **明暗两套动态方案分别取用**，不混用 —— 正确。
- **harmonization 已做**：`surface_bridge.dart:540` `useDynamic ? dynamicScheme.harmonized() : null`，MD3 dynamic color 的推荐做法（把系统色相调和进品牌色相，避免破坏品牌识别）。
- **用户开关完整闭环**：`settings.dart:116`（默认 false）、`184-185`（反序列化）、`420`（字段）、`633-638`（copyWith）、`685`（序列化）、`974`（`setDynamicColor`）全链路齐备，可持久化。
- **主题只编译一次并缓存**：`surface_bridge.dart:525-597`，缓存键 6 元组（brightness / seed / density / motion / uiFont / dynamic），任一变化才重编译 —— 避免了每次 build 重建 `ThemeData`。
- **明暗偏好三种模式**：`surface_bridge.dart:499-504` `OgLThemeMode.light/dark/system` → `brightnessFor()`；`ColorScheme.fromSeed(brightness:)` 同时生成明暗两板，MD3 tonal palette 完整。
- **暗色板由 `fromSeed` 自动派生**，非手写 —— MD3 要求 tonal palette 由 seed 算法生成，本项目合规。
- **主题过渡有动画**：`og_l_app.dart:100-101` `themeAnimationDuration: OgLAnim.slow(context)` + `themeAnimationCurve`，换主题不是硬切。
- **系统动态色降级路径正确**：不支持的平台 `DynamicColorBuilder` 回调 null → 自然回落种子色，无异常。

**扣分点**

1. **动态配色被「种子色必须是 github」硬门限**（`surface_bridge.dart:536-537`）：
   ```dart
   final bool useDynamic = current.dynamicColor && dynamicScheme != null && seed == 'github';
   ```
   注释自陈「手动选其它种子色 = 明确要手动配色，动态色让位」。产品逻辑成立，但**从 MD3 「Personal」原则看**：MD3 dynamic color 的定位是「壁纸驱动的个性化」，把 6 个品牌种子色与动态色做成**互斥**而非「动态色 + 品牌色相调和」的组合（`harmonized()` 本就可以把品牌 seed 与系统色相融合），属**可用能力被过度门禁**。建议：改为「动态色始终取系统方案，但用 `harmonized()` 把系统 primary 向当前品牌种子色靠拢」，即同时满足个性化与品牌识别。
2. **主题缓存键把 dynamic 压成了布尔**（`surface_bridge.dart:515,548,594`）：`_themeCacheDynamic` 只存 `useDynamic` 的 true/false，**不记录具体是哪一个 dynamic scheme**。后果：**Android 上用户换壁纸 → 系统动态色变 → `useDynamic` 仍为 true → 命中旧缓存 → 主题不更新**。MD3 dynamic color 的核心价值（跟随壁纸实时变化）在此被缓存策略抵消。修法：缓存键加入 `dynamicScheme.primary`（或整个 scheme 的 hash）。
3. **`MaterialApp` 只有 `theme:`、无 `darkTheme:` / `themeMode:`**（`og_l_app.dart:80-101`）：项目在 `builder` 内部按 `platformBrightnessOf` 手动选明暗并只传 `theme`。功能可行，但 **MD3/Flutter 的标准做法是 `theme` + `darkTheme` + `themeMode`**；当前写法失去了 MaterialApp 原生的主题切换编排（`themeAnimationDuration` 只在单一 theme 下起作用），且 `platformBrightnessOf(context)` 在 `DynamicColorBuilder` 内取值 —— 该 context 位于 `MaterialApp` **之外**，拿不到 App 内层 MediaQuery 的平台亮度更新，系统切主题时需靠外层 `ListenableBuilder`（`og_l_app.dart:66-70` 监听 settings/i18n）触发；**系统级明暗切换（不改 app 设置）时主题的响应路径依赖 `MediaQuery.platformBrightnessOf` 的外层注入，存在响应延迟/不同步风险**。
4. **玻璃令牌未纳入主题体系**：`kOgLGlassDark/Light/Border`（`theme.dart:36-43`）是**模块级常量**，不随 `brightness` 分档、不随 `overrideScheme`（动态色）变化、也没有 `OgLSemanticColors` 那样的 ThemeExtension lerp 机制 —— **Theming 的「一套令牌随主题切换」原则被玻璃打破**。
5. **错误兜底主题不走 MD3**：`og_l_app.dart:163-205` `OgLBootFailureApp` 的 `ThemeData(colorScheme: const ColorScheme.dark(primary: ..., surface: ..., error: ...))` —— 未设 `useMaterial3: true`、未给 surface 容器族、无 textTheme 派生，**与主应用的 MD3 基座完全脱节**。

**评分理由**：动态色恢复 + harmonized + 明暗双板 + 缓存 + 主题过渡 ⇒ 8 分；动态色被种子色互斥门禁 + 缓存键丢 scheme 身份（换壁纸不更新）+ 无 darkTheme/themeMode + 玻璃不入主题 + 兜底主题脱节 ⇒ 扣 2。

---

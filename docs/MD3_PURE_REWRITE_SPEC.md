# MD3 纯化重写规格 / Pure-MD3 Rewrite Spec

> **状态 / Status**：权威契约（本次重写的唯一裁决依据）
> **生效 / Effective**：自 v17.2.0 起，取代 `docs/DESIGN_CONSTITUTION.md` §三（玻璃大标题）与 §四（落地件清单）中的一切非 MD3 视觉条款
> **适用范围 / Scope**：`lib/surface/view/**` 全部组件 + `lib/surface/pages/**` 全部页面的**视觉呈现**

---

## 一、目标与非目标 / Goal and non-goals

### 目标
1. **视觉 100% 由 Material 3 组件与 MD3 设计令牌表达**：用户在界面上看到的每一个形状、颜色、层级、间距，都来自 MD3 组件或 `colorScheme` / `textTheme` / MD3 形状刻度。
2. **零自绘**：除代码高亮（语法着色）这一**领域数据渲染**外，不存在任何 `CustomPainter` 自绘控件。
3. **零非 MD3 视觉约定**：删除玻璃磨砂、连续圆角（iOS squircle）、自定义阴影层级等一切跨体系视觉语言。
4. **组件即 MD3**：能用 MD3 原生组件表达的，一律直接用原生组件，不做包装层（包装层会形成第二套视觉语言）。
5. **可维护**：MD3 升级时，改一次 `theme.dart` 即可全站生效，无需逐页追改。

### 非目标
- **动效分档制保留**：档位质量表（`OgLOAnimQuality`）是**性能分级**不是视觉风格，保留；但实现改用 MD3 原生转场组件（`AnimatedSwitcher` 等）承载。
- **领域定制件保留**：`OgLCodeViewer` / `OgLCodeField`（语法高亮、多行编辑器）是 GitHub 客户端的**领域能力**，MD3 无对应物，保留；其外壳仍须 MD3（`Surface` / `ListTile` / `FilledButton`）。
- **交互增强保留**：`ScrollAwareAction`（FAB 让位）是交互行为增强，保留；其视觉仍是 MD3 `FloatingActionButton`。
- **功能与业务逻辑零改动**：本次只改「长什么样」，不改任何数据流、文案、导航结构。

---

## 二、组件处置裁决 / Disposition of every existing component

### 2.1 保留并内部 MD3 化（包装层允许，但只能是 MD3 的薄壳）

| 组件 | 处置 | 说明 |
| --- | --- | --- |
| `OgLAppBar` | **重写** | 改为 MD3 `AppBar`；滚动态用 MD3 官方 `scrolledUnderElevation` / `surfaceTintColor`，删除自绘的 `Color.lerp` 染色；大标题形态用 MD3 `SliverAppBar.large` 语义 |
| `OgLRefreshIndicator` | **重写** | 直接用 MD3 `RefreshIndicator`（Android 触感）+ `CupertinoSliverRefreshControl`（iOS 平台分支仍走 platform 门面判定） |
| `OgLLogSearchBar` | **重写** | 用 MD3 `SearchBar` |
| `OgLIssuesFilterChips` | **重写** | 用 MD3 `FilterChip` |
| `OgLSurfaceSwitch` | **重写** | 用 MD3 `AnimatedSwitcher` + `FadeTransition`（MD3 状态切换默认转场） |
| `OgLAsyncSkeleton` | **重写** | 用 MD3 `CircularProgressIndicator`（不确定态）或 `LinearProgressIndicator`（确定态）；不再自绘骨架块 |
| `OgLAsyncEmptyPane` / `OgLAsyncErrorPane` / `OgLAsyncSoftErrorBar` | **保留** | MD3 无对应组件；内部必须用 MD3 `Icon` + `Text` + `FilledButton`/`TextButton` + `Surface` |
| `OgLGlassContainer` | **删除** | 玻璃磨砂非 MD3，改用 MD3 `Surface` / `surfaceContainer*` 色阶 |
| `OgLFlatTile` | **删除** | 直接用 MD3 `ListTile` |
| `OgLFlatSectionLabel` | **删除** | 用 MD3 `Divider` + `ListTile` 的标准分段 |
| `OgLFeedRow` | **删除** | 改为 MD3 `ListTile`（未读标记用 `leading` 的 `Badge`/`Icon`，不用自绘左边框） |
| `OgLSettingsGroup` | **删除** | 改为 MD3 inset grouped 列表：`ListView` + `ListTile` + `Divider` |
| `OgLSettingsInsetGroup` | **删除** | 同上 |
| `OgLSettingsActionRow` | **删除** | 用 MD3 `ListTile` |
| `OgLSettingsSwitchRow` | **删除** | 用 MD3 `SwitchListTile` |
| `OgLSettingsChoiceTile` | **删除** | 用 MD3 `ListTile` + `MenuAnchor`（MD3 菜单） |
| `OgLSettingsSliderRow` | **删除** | 用 MD3 `Slider` + `ListTile` |
| `OgLSettingsDangerCard` | **重写** | 内部用 MD3 `Card` + `error` 色 |
| `OgLSharedTitle` | **删除** | 用 MD3 大标题（`SliverAppBar.large` 或 `ListTile` 标题层级） |
| `OgLLogBody` | **删除** | 用 MD3 `SelectableText` |
| `OgLBootSplash` | **重写** | 用 MD3 `Scaffold` + `CircularProgressIndicator`，无自定义绘制 |
| `OgLCodeViewer` / `OgLCodeField` / `OgLCodeFindPanel` / `OgLCodeEditorToolbar` | **保留** | 领域定制；外壳改用 MD3 `Surface` / `AppBar` / `FilledButton` |
| `OgLReveal` | **保留** | 动效分档承载；但实现只用 MD3 原生转场（`AnimatedOpacity` / `AnimatedSlide` / `AnimatedScale`） |
| `ScrollAwareAction` | **保留** | 交互增强；内部视觉为 MD3 `FloatingActionButton` |
| `ReadmeView` / `_ReadmeImage` | **保留** | Markdown 渲染是领域能力 |
| `OgLAnimPreloadBoundary` | **保留** | 性能优化，无视觉 |

### 2.2 删除后的替代路径（页面改写对照表）

| 旧用法 | 新用法（纯 MD3） |
| --- | --- |
| `OgLGlassContainer` | `Surface`（`colorScheme.surfaceContainerHighest`）或 `Card` |
| `OgLFlatTile` | `ListTile` |
| `OgLFeedRow` | `ListTile`（未读用 `leading` 徽标） |
| `OgLFlatSectionLabel` | `Divider` |
| `OgLSettingsGroup` / `OgLSettingsInsetGroup` | `ListView`（`padding` 用 MD3 档位） |
| `OgLSettingsSwitchRow` | `SwitchListTile` |
| `OgLSettingsActionRow` | `ListTile` |
| `OgLSettingsChoiceTile` | `ListTile` + `MenuAnchor` |
| `OgLSettingsSliderRow` | `ListTile` + `Slider` |
| `OgLSharedTitle` | `AppBar` / `SliverAppBar.large` |
| `OgLLogBody` | `SelectableText` |
| `OgLSurfaceSwitch` | `AnimatedSwitcher` |
| `OgLAsyncSkeleton` | `CircularProgressIndicator` |
| `OgLIssuesFilterChips` | `FilterChip` |
| `OgLLogSearchBar` | `SearchBar` |

---

## 三、设计令牌纪律 / Token discipline

1. **颜色**：只从 `ColorScheme`（含 `surfaceContainer*` 全档）或 `OgLSemanticColors` 取；**禁止** `Color(0x…)` / `Colors.*` 字面色（现有 `ui_audit.py` 已守）。
2. **形状**：只从 MD3 形状刻度取 —— `BorderRadius.circular(4 / 8 / 12 / 16 / 28)`（MD3 extra-small/small/medium/large/extra-large）。**删除** iOS 连续圆角 `OgLRadius.cIos` / `cIosBorder`（16dp squircle 是非 MD3 语言）。
3. **间距**：MD3 档位 4 / 8 / 12 / 16 / 24 / 28（`OgLSpace` 现有档位已对齐，保留）。
4. **字号**：只从 `textTheme.*` 取（MD3 type scale：display / headline / title / body / label）。
5. **动效**：时长与曲线走 `OgLAnim` 档位表（性能分级），**但转场组件用 MD3 原生**。
6. **图标**：MD3 `Icons`（Material Symbols 语义集），经 `OgLIcons` 语义层收编。

---

## 四、门禁 / Gates（新增规则，接入既有审计）

`tool/ui_audit.py` 增加两条规则：
- **R-MD3-1 自绘禁令**：`lib/surface/**` 出现 `CustomPainter` / `Canvas` / `drawRect` / `drawPath` / `Paint(` 即违规（**例外**：`OgLCodeViewer` / `OgLCodeField` 的语法高亮渲染器，须在脚本中登记并写明理由）。
- **R-MD3-2 禁组件清单**：以下组件名在 `lib/surface/**` 出现即违规（已删除的件）：`OgLGlassContainer`、`OgLFlatTile`、`OgLFlatSectionLabel`、`OgLFeedRow`、`OgLSettingsGroup`、`OgLSettingsInsetGroup`、`OgLSettingsActionRow`、`OgLSettingsSwitchRow`、`OgLSettingsChoiceTile`、`OgLSettingsSliderRow`、`OgLSharedTitle`、`OgLLogBody`。

`tool/surface_audit.py` 增加：
- **R8 视觉层禁交互**：view 层不得引用 `OgLGlass*` 之类非 MD3 视觉件（随组件删除自然满足）。

CI 门禁清单同步增加上述两条规则，并纳入 `gate_of_gates` 元验证（反向验证：注入自绘与禁用组件名，门禁必须拦下）。

---

## 五、执行批次 / Batches

| 批 | 内容 | 风险 |
| --- | --- | --- |
| 1 | 规格落地 + 门禁（自绘禁令 + 禁组件清单）+ 豁免表登记存量 | 低（纯规则） |
| 2 | view 层：`OgLAppBar` / `OgLRefreshIndicator` / `OgLLogSearchBar` / `OgLIssuesFilterChips` / `OgLSurfaceSwitch` / `OgLAsyncSkeleton` / `OgLBootSplash` / `OgLSettingsDangerCard` 内部 MD3 化 | 中 |
| 3 | 删除 12 个可替代组件 + 改写全部调用点（pages + 测试） | 高（调用面广） |
| 4 | 主题层 MD3 对齐：删除 iOS 连续圆角与玻璃相关令牌；`theme.dart` 补齐 MD3 组件主题覆盖 | 中 |
| 5 | 豁免表清零 + 文档定稿（设计宪法改写为纯 MD3 条款） | — |

每批独立提交、独立过 CI；回滚单位 = 批。

---

## 六、验收标准 / Acceptance

1. `tool/ui_audit.py --fatal`：自绘 0（除语法高亮登记例外）、禁组件 0。
2. `tool/surface_audit.py --fatal`：0 违规。
3. `rg "OgLGlass|OgLFlat|OgLSettings(Group|InsetGroup|ActionRow|SwitchRow|ChoiceTile|SliderRow)|OgLSharedTitle|OgLLogBody"` 于 `lib/` **0 命中**。
4. `flutter analyze --fatal-infos --fatal-warnings`：0 问题。
5. `flutter test`：全绿。
6. 门禁反向验证：注入自绘与禁用组件名 → 必须被拦下。

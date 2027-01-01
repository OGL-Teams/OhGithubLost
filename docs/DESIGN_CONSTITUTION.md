# OGL 设计宪法（纯 MD3 定稿）

> 文档戳：2026-12-05 · 基线 v17.2.0
> 用户定调：**以最高水平重写为纯 Material 3** —— 视觉完全由 MD3 组件与 MD3 设计令牌表达，不留任何跨体系视觉语言。
> 取代：2026-12-01 版（Apple HIG 骨架 + 玻璃特色）——该版的玻璃磨砂与 iOS 连续圆角已在本版废止。

---

## 一、单一权威结构

- **视觉权威 = Material Design 3**：页面上的每一个形状、颜色、层级、间距、字号、图标、动效容器，都来自 MD3 组件或 `colorScheme` / `textTheme` / MD3 形状与间距档位。
- **交互权威 = Flutter + MD3 语义**：导航、选择、输入、反馈各用对应的 MD3 组件（`AppBar` / `ListTile` / `SwitchListTile` / `FilterChip` / `SearchBar` / `MenuAnchor` / `FilledButton` / `SnackBar`）。
- **能力权威 = 领域需求**：GitHub 客户端特有的能力（语法高亮、多行编辑器、分块日志、共享标题过渡）在 MD3 无对应物时保留，但**外壳必须是 MD3**。
- 冲突时：MD3 规范 > 可用性 > 领域能力。

## 二、OGL 特色（全部在 MD3 之内表达）

1. **ScrollAware 靠边 FAB**：列表下滑收边、上滑弹回（用户唯一点名的交互），配触感反馈；视觉仍是 MD3 `FloatingActionButton`。
2. **终端点缀色**：成功 = 终端绿 #3FB950、警示 = GitHub 橙 #D29922、链接 = GitHub 蓝 #58A6FF —— 经 `OgLSemanticColors` 语义色层落地（不写裸色值）。
3. **数据行等宽**：SHA / 文件大小 / 路径用等宽字体（`OgLFont`）。
4. **动效分档制**：按设备性能降档（`OgLOAnimQuality`），但转场容器一律用 MD3 原生（`AnimatedSwitcher` / `AnimatedOpacity` / `AnimatedSlide` / `AnimatedScale`）。

## 三、禁止事项

| 禁止 | 原因 | 门禁 |
| --- | --- | --- |
| `BackdropFilter` / `ImageFilter.blur` / `ColorFiltered` / `ShaderMask` / `CustomPainter` 自绘 | 强制 `saveLayer`，低端机与 Web 卡顿源；且是**非 MD3 视觉语言** | `ui_audit`（自绘禁令）+ `perf_audit`（SHADER 规则） |
| 磨砂玻璃容器 / iOS 连续圆角（squircle） | 跨体系视觉语言，MD3 无对应物 | `ui_audit`（禁组件名单） |
| 裸 `Colors.*` / `Color(0x…)` | 绕过动态配色与明暗主题 | `ui_audit` |
| 裸 `fontSize:` | 字号脱离 `textTheme`，外观设置与系统字号失效 | `ui_audit` |
| 裸 `Animated*` 隐式动效 | 隐式动效不可降档，动效分档制度失效 | `motion_audit` |
| 裸 `BorderRadius.circular(N)` / 裸 `EdgeInsets` | 脱离 MD3 形状与间距档位 | `ui_audit` |
| 裸 `Icon(..., size: N)` / 令牌算术派生 (`OgLSpace.x / N`) | 图标与间距脱离令牌档位 | `ui_audit`（v29 新增） |
| 裸 `Hero(` | 共享元素绕过 `OgLSharedElement`（档位门控失效） | `ui_audit`（v29 新增） |

## 三之二、MD3 形状刻度映射（强制对齐 m3 规范）

| 组件 | MD3 形状档 | 本项目令牌 |
| --- | --- | --- |
| 按钮（全部类型）/ Icon button / Search bar / Badge / Slider / Switch | `full`（全圆） | `OgLRadius.cPill` |
| FAB / Extended FAB / 导航抽屉 | `large`（16） | `OgLRadius.cLg` |
| Chip / 文本框 / 菜单 | `small`（8） | `OgLRadius.cSm` |
| Card | `medium`（12） | `OgLRadius.cMd` |
| Dialog / Bottom sheet / Side sheet | `extra-large`（28） | `OgLRadius.cXl` |
| Snackbar | `extra-small`（4） | `OgLRadius.cXs` |
| 列表项 | **无圆角**（形状归容器） | 不设 |

## 三之三、色板角色边界（强制）

- `outline`（3:1 对比）**只**用于交互边界：文本框边框、导航轨分隔、菜单分隔。
- `outline-variant` 用于**装饰性**元素：分割线、卡片描边、次要图标着色。
- `on-surface-variant` 用于次要文字与状态图标（**不得**用 `outline` 当文字色）。
- 容器层级：`surface`（页面底）< `surface-container-low` < `surface-container` < `surface-container-high` < `surface-container-highest`（最高强调容器，如 Card）。

## 三之四、窗口尺寸类（MD3 Window Size Class）

| 档 | 宽度 (dp) | 本项目 | 导航形态 |
| --- | --- | --- | --- |
| Compact | < 600 | `OgLWindowWidths.compact` | 底部 `NavigationBar` |
| Medium | 600–839 | `OgLWindowWidths.medium` | 侧边 `NavigationRail` |
| Expanded | 840–1199 | `OgLWindowWidths.expanded` | 侧边 `NavigationRail`（多窗格布局） |
| Large | 1200–1599 | `OgLWindowWidths.large` | `NavigationRail` 展开标签 |
| Extra-large | ≥ 1600 | `OgLWindowWidths.extraLarge` | 多栏布局 |

## 三之五、UI 分级（v29 · 细则见配套 `UI_GRADING.md`）

**同一层级只有一个答案**。完整表格（含动效「交互 → 时长字段」对照、令牌角色表）见
[`UI_GRADING.md`](UI_GRADING.md)；下列为强制约束摘要。

### 字阶（T0–T5）

| 级 | `textTheme` | 承载 |
| --- | --- | --- |
| T0 | `display*` / `headlineSmall` | **仅**引导/营销 hero；页内不得当区块标题 |
| T1 | `titleLarge` | 页面 hero 标题（议题 / PR / 用户 displayName / 仓库 fullName）+ 指标大数字 |
| T2 | `titleMedium` | **区块标题（唯一实现 `OgLSectionHeader`）**、卡片标题、对话框标题、空态主文案 |
| T3 | `titleSmall` / `bodyLarge` | 列表行标题 |
| T4 | `bodyMedium` / `bodySmall` | 正文 / 元信息（`bodySmall` 不得当标题） |
| T5 | `label*` | 按钮、chip、状态药丸、字段标签 |

- 区块标题：`OgLSectionHeader(text[, color][, inset: true])` —— 样式 `titleMedium`、
  上 `OgLSpace.xl` 下 `OgLSpace.sm`；页面不得再手写 `Text(style: titleMedium)` 当区块标题。
  `OgLFormSection(title:)` 已内部走它。外层容器已给左右留白时用 `inset: true`。

### 间距 / 圆角 / 图标

- 间距角色：卡片内 `md`(12)、卡片间与区块起始 `lg`(16)、区块标题上 `xl`(24)、页级 `xl/xxl`；
  只取刻度值，**禁刻度外数字与算术派生**（`OgLSpace.xxs / 2` 属违禁）。
- 圆角角色：chip `cXs` → 输入框 `cSm` → **卡片 `cMd`** → 弹层上沿/FAB `cLg` → 对话框 `cXl` → 全圆 `cPill`。
  （v29 裁决：存量 54 处卡片 `cLg`→`cMd` 的批量替换**留独立批次**，本轮不动。）
- 图标角色：`OgLIconSize` 档位为唯一取值来源，**无 36 档**（行内大图块 `avatar`(40)）；
  **空态唯一档 `empty`(48) + `iconSize: lg`(20)**，一律经 `OgLAsyncEmptyPane`。

### 动效（M0–M3）

| 档 | 用途 | 字段 |
| --- | --- | --- |
| M0 关档 | 低端机 / 减少动效 | `OgLAnim.enabled(context)` 为 false → 零时长 |
| M1 快档 | 按压反馈、状态切换、**尺寸变化 / 展开收起** | `OgLAnim.fast(context)` |
| M2 中档 | 入场退场、列表 stagger 单元 | `OgLAnim.medium(context)` |
| M3 慢档 | 整页转场、共享元素 | `OgLAnim.slow(context)` + `largeCurve` |

分段专用字段：状态互换 `stateSwapDuration`、shell `shellDuration`、Tab `pageViewDuration`、
弹层 `sheetDuration`；共享元素只经 `OgLSharedElement`（`OgLAnim.sharedElement` 门控）。
入场不叠加（外层 `OgLRevealList` 驱动时子件不再自带 `OgLReveal`）。

### 按钮与主 CTA 上限

层级：主 `FilledButton` > 次 `FilledButton.tonal` / `OutlinedButton` > 轻 `TextButton` >
危险 `FilledButton` + `error` 底色（仅危险区 / 危险确认框）。
**每个对话框 / 每个表单 / 每个页面主干，主 `FilledButton` ≤ 1**；`tonal` / `Outlined` 不计入。

### 行型

新代码一律 `OgLListRow`（带标题 / 副标题 / 行高规格）；设置页用 `OgLSettings*Row`；
`OgLMd3Row` 为 **legacy**（只维护不扩展，存量调用点分批迁移）；不再新写第三套行件。

---

## 四、验收权威

- UI 批次验收 = **MD3 合规**（组件、令牌、形状、字号、动效容器全部 MD3）+ 特色至少体现一件 + 「毛坯三问」（有锚点吗 / 有呼吸吗 / 有身份吗）。
- 门禁：`ui_audit` / `perf_audit` / `motion_audit` / `layer_audit` / `surface_audit` / `gate_of_gates`（13 支元验证）。
- 反向验证：注入自绘或禁组件名 → 门禁必须拦下。

## 五、配套文档

- [`MD3_PURE_REWRITE_SPEC.md`](MD3_PURE_REWRITE_SPEC.md) —— 纯 MD3 重写规格（组件处置裁决表、门禁规则、批次）
- [`UI_GRADING.md`](UI_GRADING.md) —— **UI 分级规范**（字阶 T0–T5 / 间距 / 圆角 / 图标 / 动效 M0–M3 / CTA 上限 / 行型）
- [`SURFACE_LAYERING.md`](SURFACE_LAYERING.md) —— L3 内部四子层（view / controller / core / pages）
- [`ARCHITECTURE.md`](ARCHITECTURE.md) —— 五层架构与依赖方向

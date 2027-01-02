# OGL 视觉转型 · Art Direction（融合 + 特色）

> 文档戳：2026-12-01 23:30:33 +0800 · 版本 v16.0.0
> 定位：**visible transformation**（宪法「不是 iOS 套壳，也不是毛坯房」）；一句产品感觉——
> **「沉稳的开发者仪表盘：iOS 的克制骨架里，透出终端的冷光与玻璃的纵深。」**
> 输入权威：`DESIGN_CONSTITUTION.md`（双权威 / 特色四件套 / 禁止事项）、`theme.dart`（MD3 基座 + 玻璃令牌 31-40 行 + `OgLSemanticColors` 89-169 行）、`HIG_AUDIT.md`（16 条差距，P0×5/P1×8/P2×3）。
> 本文件只做**设计方向**，不改代码；每条方向都标注落点 GAP 号与令牌来源。

---

## 一、设计签名七要素（融合 HIG 语义 + OGL 暗色玻璃特色）

签名不是效果清单。七项彼此强化：HIG 决定「在哪里、什么语义」，OGL 决定「用什么气质去表达」。每项均给出**融合机制**——同一签名中两套权威如何共存。

| # | 要素 | HIG 骨架（语义/形态） | OGL 特色（气质） | 融合机制（共存方式） |
|---|---|---|---|---|
| 1 | **Background** 背景 | 内容层为 `scheme.surface` 的连续平面；导航层作为**独立功能层浮于内容之上**（GAP-02 `materials.md›Liquid Glass`） | 暗色为主场：近黑 `surface`/`surfaceContainerLow` 递进，玻璃层在其上 `kOgLGlassDark`（黑 72%） | 内容层**不加玻璃**（保持 HIG 分组语义，GAP-06 用不透明卡）；只有 AppBar/TabBar/Sheet 三处玻璃层浮起。宪法「BackdropFilter 限三处」= HIG「Use Liquid Glass sparingly」 |
| 2 | **Surface treatment** 表面处理 | inset grouped：分组圆角卡 + 缩进至文字起点的分隔线 + chevron/check 尾件（GAP-06/07）；ActionSheet 底部滑出（GAP-10） | 暗色磨砂：AppBar/TabBar/Sheet 用 `BackdropFilter(sigma 20)` + 1px `kOgLGlassBorder` 边缘分离 | **材质分层、语义分治**：卡片是不透明分组表面（承载 HIG 列表语义），玻璃是导航/模态的功能层（承载 OGL 气质）。亮底更薄 68%、暗底更厚 72%，符合 HIG「Thicker materials…better contrast」（GAP-02 交叉验证） |
| 3 | **Type character** 字体性格 | Large Title 34pt→17pt 收缩（GAP-01）；Dynamic Type 全档可缩放、正文基准 17pt、最小 11pt 红线（GAP-13/14）；UI 控件用平台字体 | 数据行等宽：SHA/文件大小/路径用 `kOgMonoFamily`（`theme.dart:23`），限定数据场景 | **角色分工**：界面文字全部走 `Theme.of(context).textTheme`（HIG 语义），等宽只出现在「数据事实」行，不抢 UI 字体（GAP-13 交叉验证：MD1 写死字阶清除；GAP-14：>1.3 档元数据换行堆叠保层级） |
| 4 | **Accent behavior** 点缀行为 | 饱和色只用于高价值强调；状态不能只靠色相，须配文字/图标/形状（HIG color + `dark-mode.md›contrast`） | 终端点缀：成功 `#3FB950`、警示 `#D29922`、链接 `#58A6FF`（宪法三色） | **语义色进 `OgLSemanticColors` 扩展**（GAP-15 交叉验证：暗底对比 6.5/7.8/6.8:1 ✓，亮底黄橙需单独验算 ⚠️）。 accent 只标记「状态/链接/选中」，不构成界面主色；每个状态附图标或文案，不裸用色相 |
| 5 | **Shape language** 形状语言 | iOS 连续圆角：按钮 ≈r12、对话框/弹层 r16/20（`OgLRadius.cIos`）、分组卡 `cMd`（GAP-08/06） | 玻璃层用同一圆角族 + 1px 亮边凸显「工具感」 | **一套 `OgLRadius` 家族、按角色分档**（theme.dart:189-207 已具备）：xs/sm 用于 Chip/输入框、md 用于按钮/分组卡/分组行、lg/xl 用于卡/弹层、iOS 专用档用于对话框/ActionSheet。禁止全站统一药丸（GAP-08：药丸→r12 填充）；药丸仅保留在 NavigationBar 选中指示器和状态 Chip |
| 6 | **Motion** 动效 | 导航位移受 Reduce Motion 门；用 haptics 作为视觉反馈的备选通道（GAP-16 `motion.md`）；Alert/Cancel 有明确进入方向 | ScrollAware 靠边 FAB：下滑收边、上滑弹回 + 触感反馈（宪法四件套一，用户唯一点名交互） | **两族动效、各归其门**：导航族（SliverAppBar 收缩/页切）挂 `OgLMotionScope` + `disableAnimations`；反馈族（FAB 收边）挂 Reduce Motion 门且**触感反馈作为等价替代**（GAP-16 交叉验证：宪法「配触感」正合 HIG haptics-alternative）。无装饰性动画 |
| 7 | **Content voice** 内容语气 | 简洁、动词化按钮文案，Alert 避免裸「OK」（GAP-12）；空态给一个明确下一步 | 开发者语气：状态用「已同步 / 冲突 / 离线」等短现在时，数据用原样值（SHA、字节数、分支名） | **专业克制 = 两者交集**：文案审计按 HIG 动词化（删除/退出/覆盖），同时保留工具感短句；空态不写营销腔，写「还没有仓库 → 添加第一个仓库」一句话 + 单一主行动。数据行保留机器原值以维持开发者信任 |

**签名自洽检查**：背景与表面把「冷光玻璃」限定在功能层 → 字体把「等宽」限定在数据 → 点缀把「终端色」限定在状态 → 形状统一到一套半径 → 动效只有导航与反馈 → 文案是开发者短句。七项共同服务「沉稳工具」一个产品概念，无游离效果。

---

## 二、三页主视觉锚点方案

每页设**一个**主视觉锚点（宪法「毛坯三问·有锚点吗」），并至少落一件特色四件套（宪法验收）。锚点遵循 screen-composition「先读任务，再读上下文与核心内容，最后主动作」。

### 2.1 Dashboard（首页）——锚点：**Large Title + 玻璃摘要条**
- **锚点**：顶部 `SliverAppBar.large`（34pt Regular）「Dashboard」随上滚收缩为 17pt semibold（落 **GAP-01**）；其下紧接一条**暗色磨砂玻璃摘要带**（`kOgLGlassDark` + sigma 20，落 **GAP-02**，四件套②），承载「未读通知数 / 待审 PR / 最近同步」——一屏只有一个视觉重心，不多头标高。
- **阅读序**：大标题 → 玻璃摘要条（决策所需的三个数）→ 仓库列表（inset grouped 卡，GAP-06）→ 主行动「+ 添加仓库」。
- **特色四件套落点**：**② 暗色磨砂**（摘要玻璃带）+ **① ScrollAware FAB**（列表下滑收边、上滑弹回，配触感）。
- **状态示例**：仓库行含 SHA 等宽尾注（四件套④），未读 critical 用蓝色 badge（GAP-04）。
- **毛坯三问**：锚点✓（大标题+玻璃带）；呼吸✓（摘要带与列表间 `OgLSpace.lg`）；身份✓（玻璃+终端绿同步指示）。

### 2.2 Repo（仓库详情）——锚点：**分组卡数据矩阵 + 等宽 SHA 行**
- **锚点**：顶部仓库名/分支为普通标题栏（push 页不开大标题 ✓ GAP-01）；正文以一组 **inset grouped 卡**承载「最新提交 / 文件树 / 运行状态」——最新提交行的 **SHA 用 `kOgMonoFamily` 13pt** 作为视觉锚点（四件套④，落 GAP-13 等宽限定 + GAP-14 大字档换行）。
- **阅读序**：仓库身份 → 最新提交（等宽 SHA + 状态图标 + 终端绿 success 标签，GAP-07 check 尾件选发行）→ 文件列表 → 主行动「检出分支」。
- **特色四件套落点**：**④ 数据行等宽**（SHA/文件大小/路径）+ **③ 终端点缀色**（CI 状态 success 绿 / warning 橙）。
- **无障碍**：`TextScaler > 1.3` 时元数据（时间/体积）换行到第二行 Column 堆叠（GAP-14）；等宽 monoSm ≥11pt（GAP-13 红线）。
- **毛坯三问**：锚点✓（等宽 SHA 行 + 分组卡）；呼吸✓（组间留白，组内缩进分隔）；身份✓（等宽+终端绿）。

### 2.3 Settings（设置）——锚点：**iOS inset grouped 分组卡**
- **锚点**：大标题「Settings」+ 多组 **inset grouped 卡**（主题色 / 外观 / 通知 / 数据），组内 `Divider(indent: 16 + leading宽)`（落 **GAP-06**），导航行 chevron、单选项行 check（落 **GAP-07**）。这是 HIG 语义最纯的一页，玻璃只出现在推入的 Sheet/ActionSheet 上。
- **阅读序**：大标题 → 外观组（明暗/主题色/密度）→ 通知组 → 数据组 → 退出登录（破坏项走底部 ActionSheet，落 **GAP-10**）。
- **特色四件套落点**：**② 暗色磨砂**（退出登录 ActionSheet 暗玻璃底）+ **③ 终端点缀色**（保存成功 green toast）。主题色选项受宪法「不恢复 Material 紫种子色」约束——grape 为用户自选色保留，但默认/品牌色仍是 GitHub 蓝 `kOgLSeedColor`。
- **交互约束**：Sheet 内 Cancel/Done 成对、禁三件同现（GAP-11）；确认按钮动词化（GAP-12）。
- **毛坯三问**：锚点✓（大标题+分组卡）；呼吸✓（组间 `OgLSpace.lg`）；身份✓（玻璃 ActionSheet + 终端绿反馈）。

---

## 三、语义 token 扩展清单（玻璃色 / 点缀色进 ThemeExtension）

原则（visual-foundations）：**只在 MD3 `ColorScheme`/`TextTheme` 无法表达的稳定产品概念上扩展**；现有 `OgLSemanticColors`（theme.dart:89-169）已承载 success/warning/info/outlineVariantStrong，本次**扩展而非重建**，不引入第二套主题系统、不写裸色值到页面。字段落点统一为新的 `OgLGlassTokens extends ThemeExtension<OgLGlassTokens>`（与 `OgLSemanticColors` 并列，，`buildOgLTheme` 的 `extensions:` 数组追加一项）。

### 3.1 新增 `OgLGlassTokens`（玻璃功能层，对应宪法四件套② / GAP-02/03/05/15）

| 字段 | 类型 | 亮色值 | 暗色值 | 来源 / 用途 |
|---|---|---|---|---|
| `glassBackground` | Color | `kOgLGlassLight` (0xADFFFFFF, 白 68%) | `kOgLGlassDark` (0xB81E1E20, 黑 72%) | theme.dart:39-40；AppBar/TabBar/Sheet 半透明底 |
| `glassBorder` | Color | `kOgLGlassBorder` (0x3DFFFFFF) | 同值 | theme.dart:43；1px 上缘/边缘分离 |
| `glassBlurSigma` | double | 20 | 20 | GAP-02/03 BackdropFilter 强度 |
| `glassBackgroundAccessible` | Color | alpha ≥0.94 的白 | alpha ≥0.94 的黑 | GAP-05 reduce-transparency / increase-contrast 降级底 |
| `glassBlurAccessible` | double | 0 | 0 | GAP-05 降级时关 blur |
| `glassOnSurface` | Color | `scheme.onSurface` | `scheme.onSurface` | GAP-15：玻璃上文字只用 onSurface（暗底≈11:1），次级不低于 secondaryLabel |

### 3.2 扩展 `OgLSemanticColors`（终端点缀色，对应四件套③ / GAP-15）

> 现有 `success/warning/info` 值来自 MD 色板（#2E7D32/#B26A00/scheme.primary），**不动**旧的语义角色；新增**终端色专属字段**，供暗色工具场景的「链接/状态强调」精确取用（HIG_AUDIT 宪法核对表已给出暗底对比值 ✓）。

| 字段 | 类型 | 值 | 用途 / 交叉验证 |
|---|---|---|---|
| `terminalSuccess` | Color | `0xFF3FB950` | 终端绿，暗底 ≈6.5:1 ✓（GAP-15 表）；CI 通过/同步完成 |
| `terminalWarning` | Color | `0xFFD29922` | GitHub 橙，暗底 ≈7.8:1 ✓；冲突/待处理；亮底需验算 ⚠️ |
| `terminalLink` | Color | `0xFF58A6FF` | GitHub 蓝，暗底 ≈6.8:1 ✓；链接/选中高亮 |
| `onTerminalAccent` | Color | `0xFF0D1117` | 终端色块上的前景（GitHub canvas 深色），保证状态 chip 内文字对比 |

### 3.3 数据行等宽（四件套④，非颜色 token，登记为排版约定）

- 复用现有常量 `kOgMonoFamily`（theme.dart:23），在 `textTheme` 之外**仅为数据行**声明语义：`OgLDataTextStyle`（`fontFamily: kOgMonoFamily`、`fontSize ≥ 11pt`、GAP-13 红线），SHA/大小/路径统一取用；不进 `OgLSemanticColors`（非颜色），以主题内 doc 约定登记。

### 3.4 约束

- 所有字段必须在 `buildOgLTheme` 的 `extensions:` 中按 `brightness` 注入；`copyWith`/`lerp` 必须实现（沿用 `OgLSemanticColors` 的范式，theme.dart:131-168）。
- 页面只读 `Theme.of(context).extension<OgLGlassTokens>()!`，**禁止**字面色值、禁止第二套 theme 系统。
- HIG 语义不违反：扩展均为「MD3 无稳定表达的产品概念」，符合 visual-foundations「ThemeExtension only for stable product-specific concepts」；且 GAP-05/15 的降级与对比要求被显式编码为 token 字段而非散落页面。

---

## 四、状态矩阵（六态 × MD3 形态 × iOS 形态）

> 每态选**一个**主恢复/前进动作（skill 硬要求，不留「重试或取消」二义）。MD3 列写主题/组件形态，iOS 列写 HIG 语义与对应 GAP。玻璃态只出现在 AppBar/TabBar/Sheet 三处（宪法白名单）。

| 状态 | MD3 形态（theme.dart 令牌） | iOS HIG 形态 | 主行动（唯一） | 交叉验证 GAP |
|---|---|---|---|---|
| **empty** 空态 | `scheme.surface` 底 + 一句话说明 + 一个 `FilledButton`（r12，`OgLRadius.cMd`）；无装饰插画 | 首用体验：解释价值 + 一个明确下一步；不摆组件样例（lists-and-tables） | 「添加第一个仓库」 | GAP-06/08（不空卡堆砌；按钮 r12） |
| **loading** 加载 | `CircularProgressIndicator(color: scheme.primary)` + 骨架行用 `scheme.surfaceContainerHigh`；数据行骨架保持等宽占位防跳动 | `UIActivityIndicator` 语义；标签配 spinner（不裸转圈）；骨架保布局稳定（typography/layout） | 无需用户动作；保持可见进度（非阻塞） | GAP-13（字号走 textTheme） |
| **failure** 失败 | 内联错误区：`scheme.errorContainer` 底 + `Icons.error_outline` + 错误文案；破坏性确认不再居中 dialog | 非破坏性错误留在行内；**意图性/破坏性确认走底部 ActionSheet**（GAP-10），破坏项红字 + 独立 Cancel | 行内「重试」一按钮（破坏场景则 ActionSheet 的破坏确认） | GAP-10/12（ActionSheet + 动词化文案） |
| **offline** 离线 | 页面级 banner：`scheme.errorContainer` + `Icons.cloud_off` + 「离线，显示缓存」；缓存数据显示 `stale` 标记 | 状态用文字+图标双通道（不靠色相）；banner 不遮挡内容（HIG color/materials） | 「重试连接」一按钮 | GAP-15/04（状态不裸用色；badge 语义克制） |
| **stale** 陈旧 | 数据行尾注 `Icons.history` + 文案「上次同步 2 小时前」；必要时终端橙 `terminalWarning` 点缀 | 用补充文字而非仅色相表达陈旧；Dynamic Type 大档换行（GAP-14） | 「立即同步」一按钮 | GAP-14/15（大字堆叠 + 橙对比校验） |
| **disabled** 禁用 | `onSurface.withValues(alpha:0.60)` 前景 + `surfaceContainerHigh` 底（theme.dart:478-479 现有）；等宽数据行降对比但不隐藏 | HIG 禁用态弱对比且**仍可读**；不用纯色相区分；触控目标保持 44pt（accessibility） | 无动作（不提供恢复入口，禁用即不可操作） | GAP-09（配 Semantics 说明为何禁用）/13 |

**状态矩阵通用约束**：
- 每个 actionable 状态只有一个主行动（见上表「主行动」列），消除二义。
- 玻璃态只出现在 AppBar/TabBar/Sheet；加载/空/失败/离线/陈旧/禁用均使用不透明 `scheme.*` 表面（GAP-06 交叉验证）。
- 所有状态文案动词化（GAP-12）；所有图标按钮配 tooltip+Semantics（GAP-09）；动效挂 `OgLMotionScope`，Reduce Motion 时用淡入替代位移（GAP-16）。

---

## 五、验收

### 5.1 HIG 语义不违反（引用 HIG_AUDIT.md 条目）

| 本方向决策 | 遵守/落地的 GAP 条目 | 判定 |
|---|---|---|
| 玻璃只在 AppBar/TabBar/Sheet 三处浮层，内容层用不透明分组卡 | GAP-02（材质方向）、GAP-03（底栏玻璃）、GAP-06（分组卡不玻璃） | ✓ 与 HIG Liquid Glass 同向 |
| Large Title 收缩仅顶级页、详情页普通标题栏 | GAP-01 | ✓ |
| 按钮 r12 填充、文字按钮无边框、Outlined→tinted | GAP-08 | ✓ |
| 分组卡 inset 分隔线 + chevron/check 尾件 | GAP-06 / GAP-07 | ✓ |
| 破坏确认走底部 ActionSheet、Cancel/Done 成对、文案动词化 | GAP-10 / GAP-11 / GAP-12 | ✓ |
| 全页 textTheme 派生、等宽限数据场景、≥11pt、大字堆叠 | GAP-13 / GAP-14 | ✓ |
| 玻璃降级档 + 暗底对比 + 玻璃上文字档位约束 | GAP-05 / GAP-15 | ✓（亮底黄橙 ⚠️ 待验算） |
| FAB 触感反馈替代动效、动效两族门控 | GAP-16 | ✓ |
| 图标按钮 tooltip+Semantics、search tab 尾位+badge 通道 | GAP-09 / GAP-04 | ✓ |
| 不恢复 Material 紫种子色、默认 GitHub 蓝 | 宪法禁止事项（HIG_AUDIT 宪法核对表③） | ✓ |

### 5.2 每页特色四件套覆盖

| 页面 | 落地的四件套（≥1） | 主视觉锚点 |
|---|---|---|
| Dashboard | ② 暗色磨砂（摘要玻璃带）+ ① ScrollAware FAB + ④ 等宽 SHA 尾注 | Large Title + 玻璃摘要条 |
| Repo | ④ 数据行等宽（SHA/大小/路径）+ ③ 终端点缀色（CI 状态） | 分组卡数据矩阵 + 等宽 SHA 行 |
| Settings | ② 暗色磨砂（ActionSheet）+ ③ 终端点缀色（保存成功） | iOS inset grouped 分组卡 |

### 5.3 毛坯感三问（每页通过）

| 页面 | 有锚点吗 | 有呼吸吗 | 有身份吗 |
|---|---|---|---|
| Dashboard | ✓ 大标题+玻璃摘要带 | ✓ 摘要带与列表 `OgLSpace.lg` | ✓ 玻璃+终端绿 |
| Repo | ✓ 等宽 SHA 行+分组卡 | ✓ 组间留白/组内缩进 | ✓ 等宽+终端色 |
| Settings | ✓ 大标题+分组卡 | ✓ 组间 `OgLSpace.lg` | ✓ 玻璃 ActionSheet+终端绿 |

### 5.4 验证矩阵（skill Verification 要求；本项目当前不可运行，定义最小 fixture 矩阵待渲染）

- **主题 × 状态**：明/暗 × 正常/放大文字（textScaler 1.0 / 1.3 / 2.0）× 六态中的 populated / empty / failure 三代表态。
- **对比实测**：玻璃上 `onSurface` 对 `kOgLGlassDark/Light`（目标 4.5:1 正文 / 7:1 小字）；终端三色在**亮底**单独验算（暗底已由 HIG_AUDIT 给出 ✓）；禁用态 alpha 0.60 实读对比。
- **形态**：compact 手机 / 宽屏 Rail 两档；必须含一条**长内容 fixture**（长分支名/长路径）验证等宽行 wrapping/truncation 与 GAP-14 堆叠。
- **无障碍**：Reduce Motion / Reduce Transparency / Increase Contrast 三开关下的降级路径（GAP-05/16）；键盘焦点与 Semantics 标签抽查。
- **停止条件**：当前仅产出设计方向（无渲染证据），不声称视觉验证完成；待页面层迁移至 MD3 后按上表渲染 before/after 并逐项过门禁。

### 5.5 门禁沿用

`ui_audit` / `perf_audit` / `gate_of_gates` 不变；BackdropFilter 仍限三处（AppBar/TabBar/Sheet）。本方向所有 token 落点均指向 `theme.dart` 既有结构（`buildOgLTheme.extensions`），不新增 UI 包、不新增字体（等宽复用 `kOgMonoFamily`）、不引入第二套主题系统。

---

## 附录 · 与 HIG_AUDIT.md 交叉验证点速查

- **GAP-01/02**：大标题收缩 + 玻璃材质方向 → 签名要素 1/3、Dashboard 锚点。
- **GAP-03/04/05**：底栏玻璃 + tab 语义 + 降级 → 签名要素 2、`OgLGlassTokens` 全字段。
- **GAP-06/07**：inset grouped + 尾件 → Settings 锚点、签名要素 2/5。
- **GAP-08**：按钮几何 → 签名要素 5、状态矩阵按钮形态。
- **GAP-09/12**：语义标签 + 动词化文案 → 签名要素 7、状态矩阵通用约束。
- **GAP-10/11**：ActionSheet + Cancel/Done 成对 → Settings 锚点、failure 态。
- **GAP-13/14/15**：字阶/大字堆叠/暗色对比 → 签名要素 3/4、`terminal*` token、Repo 锚点、验证矩阵。
- **GAP-16**：动效对账 + haptics → 签名要素 6、Dashboard FAB 落点。
- **宪法核对表四件套**：①FAB 无冲突（haptics 满足）②玻璃同向（勿扩散内容层）③终端色暗底全 ✓/亮底待验 ④等宽无冲突（限数据场景）——全部纳入本方向约束，无新增冲突。

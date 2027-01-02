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

## 5. 动效分级（实现 7 档 0–6 / 语义 4 级 M0–M3）

> **v29 B8 更正（报告 §2.1 / P2 清单 24、31）**：本节旧版只列 M0–M3 四档，
> 与实现漂移——`settings.dart` 的 `motionLevelIds = 0..6`、设置页 7 个标签
> （`motionMin … motionUltra`）、`OgLOAnimQuality.of(level)` 的档位表都是
> **7 档（0–6）**。两者映射如下（`OgLAnim.*` 读取任一字段时已按档位取值，
> `OgLOAnimQuality.isNotHeavierThan` 保证"降档 = 降质量"）：
>
> | 语义级（文档口径） | 实现档位 | 体感 |
> | --- | --- | --- |
> | **M0** 关档 | 0 | 零时长（含系统「减少动效」/ `disableAnimations`） |
> | **M1** 快档 | 1–2 | 保守：仅前 4 项错峰、不模糊、整页只淡入不位移 |
> | **M2** 中档 | 3–4 | 标准：错峰铺到 16–24 项、轻模糊、轻微位移 |
> | **M3** 慢档 | 5–6 | 拉满：全量错峰（上限步长 60ms）、模糊 8–12σ、最大位移 |

| 档（语义） | 用途 | 字段 |
| --- | --- | --- |
| **M0** | 低端机 / 无障碍「减少动效」 | `OgLAnim.enabled(context) == false` → 零时长，功能不变 |
| **M1** | 按压反馈、状态切换、**尺寸变化**、展开/收起 | `OgLAnim.fast(context)` |
| **M2** | 入场/退场、列表 stagger 单元、页面内区块过渡 | `OgLAnim.medium(context)` |
| **M3** | 整页转场（位移 + 窗口前 40% 淡入）、区块级过渡 | `OgLAnim.largeCurve` / `OgLAnim.medium(context)` |

> `OgLAnim.slow(context)` **当前 0 个生产消费者**（保留 API；旧表把它写成
> "共享元素飞行时长"是漂移 —— `Hero` 飞行时长由框架 `Hero` 决定，
> `OgLSharedElement` 只用档位做**门控** `OgLAnim.sharedElement(context)`，
> 见 §5.1 已更正行）。v29 裁决 T-4 维持此状态（不接）。

### 5.1 交互 → 时长字段对照表

| 交互 | 字段 | 曲线 |
| --- | --- | --- |
| 按压 / 点按反馈、开关、chip 选中 | `OgLAnim.fast(context)` | `OgLAnim.curve(context)` |
| **容器内客变**（行内内容换行、徽标尺寸、`AnimatedOpacity`） | `OgLAnim.fast(context)` | `OgLAnim.curve(context)` |
| **区块级展开/收起**（设置分组、评论串、`AnimatedSize` 常规用法） | `OgLAnim.medium(context)` | `OgLAnim.curve(context)` |
| 行/块入场（`OgLReveal`，含 stagger 单元） | `OgLAnim.medium(context)` | `OgLAnim.curve(context)` |
| 状态互换（空/错/数据三态切换） | `OgLAnim.stateSwapDuration(context)` | `OgLAnim.settleCurve(context)` |
| **壳层状态切换**（引导 → 检查 → 登录门 → 壳）与通知中心换段 / 换筛选（v29 B10 批2-A） | `OgLAnim.stateSwapDuration(context)` | `OgLAnim.settleCurve(context)` |
| 页面级容器切换（shell） | `OgLAnim.shellDuration(context)` | `OgLAnim.largeCurve(context)` |
| Tab / PageView 切换 | `OgLAnim.pageViewDuration(context)` | `OgLAnim.largeCurve(context)` |
| 底部弹层进出 | `OgLAnim.sheetDuration(context)` | `OgLAnim.settleCurve(context)` |
| 共享元素（`OgLSharedElement` / `Hero`） | `OgLAnim.sharedElement(context)` **门控**（飞行时长由框架 `Hero` 决定，不经 `OgLAnim.slow`） | `OgLAnim.largeCurve(context)` |
| 加载骨架呼吸（`OgLSkeletonPulse`） | `OgLAnim.slow(context) * 2` 往返（v29 B8 更正：`medium` 往返 120–640ms 太躁） | `OgLAnim.curve(context)` |

纪律：

- 一律走 `OgLAnim.*`，**不写 `Duration(milliseconds: N)`**（`ui_audit`）；不写裸 `Curves.*`
  （允许清单见 `ui_audit.CURVES_ALLOWED`）；
- 共享元素**只**经 `OgLSharedElement`（`ui_audit` 新规则「裸 Hero」拦其它入口）；
- 共享元素的**两侧文案与形态必须一致**（v29 B10 批2-A）：飞行外壳只淡入目标侧子控件
  （`_ogLSharedFlight`），一端 `OgLTonalIcon(40dp 方形底)` / 另一端裸 `Icon(md)` 会让方形底
  在起飞瞬间消失、尺寸跳变；一端 `#N 标题` / 另一端 `#N` 会让文字在起飞瞬间被换掉。
  **文案收敛成 `animations.dart` 的纯函数**（v30 批3-B：`ogLSharedNumberedTitle` /
  `ogLSharedReleaseTitle` / `ogLSharedCommitTitle` / `ogLSharedRunTitle`），两侧调用同一个
  函数 ⇒ 结构上不可能再写歪；语义优先，编号 / 状态等挪到**非共享**的独立元素里（如运行编号
  移到 `action_run_page` 正文首行），不为对齐截断标题。共享 tag 一律由 `ogLSharedTag*`
  工厂产出（v30 批3-B 补 `ogLSharedTagFilePath` / `ogLSharedTagDraft` / `ogLSharedTagWorkflow`，
  **只落工厂、不单侧先挂 Hero**；页面层禁止裸 `'ogl-` 字面量，`ogl-tab-` 预加载组除外）。
  成对断言见 `test/surface/shared_element_test.dart`（repo 图标、gist 图标、5 对共享标题文案、
  tag 工厂 + 裸字面量扫描）；
- 共享元素的 **scope 随「来源页」变**（`home` 首页 / `search` 搜索·发现 / `user` 用户主页），
  仓库页按传入的 scope 生成 tag；**来源侧没有 Hero 的跳转边传 `sharedScope: ''`**（v30 批3-A）：
  目标侧也就不挂 Hero，不留单向死代码。例：发现页动态流卡片（标题是事件摘要 ≠ 仓库名）、
  搜索结果里的文件命中行；
- **切 tab 的观感预算只有位移 2% + 指示器**（v29 B10 批2-A 登记为设计决定）：`OgLShellSlide`
  的位移由 `OgLAnim.shellOffset` 封顶在屏宽 2%，切回已访问 tab 不重播页面入场
  （`OgLReveal._shown` 保留）。这是刻意的"克制"，不要当 bug 反复加码；
- 入场**不叠加**：外层 `OgLRevealList` 已统一驱动时，子件不再自带 `OgLReveal`（双重动画 + 两层 RepaintBoundary）；
- 入场**只播一次**（v29 b8-C）：入场账本放在**页面 State** 上（见发现页 `_entranceDone` /
  `_entranceActive`），不靠子树里的 `OgLReveal._shown` —— `TabBarView` 会销毁不可见页、
  父级 rebuild 会重挂非恒定 child（`ensureUniqueKeysForList`），子树里的标记会清零 → 重播 =「动画闪回」。
  分页追加 / 刷新 / 切分类一律静态（`animateChunks: 0`），瀑布流 key 不得含列数 / 分类等易变维度；
- 表单 / 长文本页的入场（v30 批 2-B）：`new_*_page` 与 `network_page` 用 `OgLRevealList.of` 包**首屏子项**；
  会随状态增减的错误槽（提交错误、重试行）必须占**固定槽位**（无内容时 `SizedBox.shrink()`），
  否则错误出现时后续子项下标整体漂移 → 主按钮被当成新项**重播入场**；
- 长文本页（`license_page`）只给「头部 + 正文前 4 段」入场，其余段落静态上屏（长列表不逐段错峰）；
- 懒加载列表的卡片错峰走 `OgLReveal(delay: OgLAnim.staggerOf(context, index), allowBlur: index < 6)`（`user_page` 仓库卡同首页）；
- 加载门控对齐设置页 `loadPending && !isLoaded`：**只有「还没有任何可展示数据、且加载在途」才画骨架**；
  刷新 / 换维度前不得先清空数据（`数据 → 骨架 → 数据` 是闪回，不是加载）；
- **覆盖率是评审项不是门禁**：是否「需要入场」是体验判断，长列表滥用 `OgLRevealList` 反而违反性能纪律（M0 档下全部跳过）。

### 5.2 M0（档位 0 / 系统「减少动效」）例外清单

M0 下**必须静止**且已接入的：页面转场、弹层 / 对话框进出、`OgLReveal` / `OgLRevealList`、
`OgLSurfaceSwitch`、shell 滑动、按压缩放、共享元素、展开收起（`expansionAnimationStyle`）、
**不定量进度环**（一律 `OgLProgressRing` / `OgLInlineSpinner`：M0 退化为固定 3/4 弧，
不再 `repeat()` —— 页面里禁止裸写 `CircularProgressIndicator`）、**加载骨架呼吸**
（`OgLSkeletonPulse`：M0 不创建控制器，完全静态）。

以下动画由 **Flutter 框架内部驱动且没有公开时长/开关**，M0 下仍会动（v29 B7 结论，
`SnackBar.createAnimationController` 为内部静态方法、`SnackBarThemeData` 无动画字段，
`RefreshIndicator` 无公开控制器参数；不引第三方 / 不自建第二套提示）：

| 例外 | 位置 | 为何不可关 |
| --- | --- | --- |
| SnackBar 出入场（~250ms） | 框架 `ScaffoldMessenger` | 时长写死在框架；仓库唯一的提示入口 `OgLNotifier` 只统一样式与停留时长 |
| `RefreshIndicator` 下拉自转 | 框架 `RefreshIndicator` | 无公开时长参数；`OgLRefreshIndicator` 只调 `displacement` / `strokeWidth` |
| `TabBar` 点击后的手势竞技场残留 | 框架 `TabBar` | 各页 `onTap` 已改为档位时长 / 零时长直切（`TabBarView` 的拖拽物理在 M0 已关） |
| 平台水波纹（InkWell / Switch / Checkbox） | 框架 Material | 属系统交互反馈，关掉会让控件"点了没反应" |
| **桌面 `NavigationRail` 指示器位移**（v29 B10 批2-A 登记） | 框架 `NavigationRail`（`client_shell.dart`） | 与 `NavigationBar` 不同，`NavigationRail` **没有** `animationDuration` 参数（主题 `NavigationRailThemeData` 也没有动画字段），无法像底栏那样接 `OgLAnim.medium(context)`。M0 桌面端因此只剩这一处指示器位移动画；切 tab 的其它预算（`OgLShellSlide` 的 2% 位移）仍随档位静止 |
| 启动屏（`boot_splash.dart`） | 主题编译前 | `OgLMotionScope` 尚未注入，读不到档位 |
| **`PopupMenuButton` 菜单进出场**（v30 批5-C 登记，AC-31） | 框架 `PopupMenuRoute`（仓库页 `…` 菜单、`OgLRepoMenuAction`、各卡片「更多操作」面板） | 走框架 `PopupMenuRoute`：时长写死在框架、`PopupMenuTheme` 没有动画字段，`showMenu` 同样无时长参数；M0 下菜单仍淡入 + 缩放。不引第三方、不自建第二套菜单 |
| **Android 14+ 预测性返回的手势预览**（v29 B8 登记） | `OgLMotion.pageTransitions`（`motion.dart`） | 该预览需要框架 `PredictiveBackPageTransitionsBuilder`，而本仓给 `TargetPlatform.values` 全平台装了自定义滑入淡入 builder（两者不能并存）。**系统返回语义不变**（返回仍触发、路由仍 pop），缺的只是手势过程中的"退后一屏"实时预览。此前 `motion.dart` 注释只说"不破坏返回手势语义"容易被读成预览也在，已在 v29 B8 更正注释 |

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

## 7.1 加载占位（骨架）（v29 B8）

> 唯一实现：`lib/surface/view/async/skeleton.dart`（`OgLSkeletonBox` + 四个同形变体）。
> 页面不得再自己拼灰块；`OgLAsyncSkeleton` / `OgLAsyncTopSkeleton`（`async_view.dart`）
> 只是**兼容转发器**（保留 `rows` / `rowHeight` / `leadingSize` / `showLeading`）。
> 发现页 `pages/search/**` 的 `OgLSearchSkeleton*` / `OgLDiscoverSkeleton` 为独立实现，
> 待后续批次接入 `OgLSkeletonBox` 之后统一。

### 7.1.1 基础与填充

| 项 | 规格 |
| --- | --- |
| 基础块 | `OgLSkeletonBox(height, width?, radius)` —— 唯一灰块实现，**不含文字**（3.2× 字号不溢出） |
| 填充色 | `ogLSkeletonFill(context)`：亮色 `surfaceContainerHighest`；暗色在其上叠 4% `onSurface`（`withAlpha(10)`）略提亮一档 |
| 卡片底 | `surfaceContainerLow`（与真实卡片同底）+ `OgLRadius.cMd` |
| 禁止 | 硬编码颜色 / `onSurface` 低透明灰（旧 14%）/ 描边 / 发光 / 渐变色带 / 真实文案（"加载中…"不进块） |
| 读屏 | 整块 `Semantics(container, liveRegion, label: shell.loading)` + `ExcludeSemantics`，内部灰块不暴露语义 |

### 7.1.2 圆角与行高（与真实行型对齐）

| 角色 | 圆角 | 尺寸 / 行高 |
| --- | --- | --- |
| 文字条（标题 / 副标题 / 正文） | `OgLRadius.cPill` | 标题条 `OgLSpace.md`(12)、副标题条 `OgLSpace.sm`(8)、正文条 `OgLSpace.md`(12)、段落标题条 `OgLSpace.lg`(16) |
| 音调图标位（对齐 `OgLTonalIcon`） | `OgLRadius.cMd` | `OgLIconSize.avatar`(40) |
| 头像位（`CircleAvatar` 行） | `OgLRadius.cPill` | `OgLIconSize.avatar`(40) |
| 裸图标位（`_RepoRow` 类） | `OgLRadius.cXs` | `OgLIconSize.xl`(24) |
| 列表行 | — | 有副标题 **72** / 无副标题 **56** / 仓库行 **76**；左右 `OgLSpace.lg`(16)；leading ↔ 标题 `OgLSpace.lg` |
| 行尾胶囊（状态药丸位） | `OgLRadius.cPill` | 宽 `OgLSpace.huge`(48) × 高 `OgLSpace.lg`(16) |
| 卡片 | `OgLRadius.cMd` | 内边距 `OgLSpace.cardInner`(12)（仓库卡 `lg`）；卡片间距 `OgLSpace.sm`(8) |
| 段落 | — | 行距 `OgLSpace.md`(12)；标题条下 `OgLSpace.xl`(24) |

### 7.1.3 条长比例（相对可用宽度）

- 列表行：标题 **0.62**、副标题 **0.38**；行内两条间距 `OgLSpace.sm`(8)。
- 卡片：标题 **0.56**；正文行按 `1 / 0.94 / 0.72 / 0.86 / 0.6` 循环；带 leading 时标题 0.5、副标题 0.34。
- 段落：标题 **0.48**；正文行按 `1 / 0.96 / 0.88 / 0.74 / 0.92 / 0.62 / 0.84` 循环。
- 瀑布流卡片高 148 / 116 / 124 / 140 / 132 / 108 循环；单列（窄屏 / 大字号）退化单列堆叠。

### 7.1.4 变体与选型

| 变体 | 何时用 |
| --- | --- |
| `OgLSkeletonList`（`OgLAsyncSkeleton`） | 列表页；行型按真实行给 `showLeading` / `leadingRadius` / `showTrailing` / `rowHeight` |
| `OgLSkeletonCards` / `OgLSkeletonCard` | 卡片列表（仓库卡、账号卡、权限卡）；`headerHeight > 0` 表示页头大块 |
| `OgLSkeletonParagraph` | 正文页（协议 / 许可证 / 文件预览）：标题 + 多行长短不一的条 |
| `OgLSkeletonWaterfall` | 双列瀑布 / 发现页（待接入） |

### 7.1.5 动效档位（呼吸）

- 唯一动效：`OgLSkeletonPulse` 的透明度 **0.6 ↔ 1** 往返；半周期 `OgLAnim.slow(context) * 2`
  （往返 ≈ 0.6–1.6 s，比状态切换慢一档才不躁）；
- **M0（档位 0 / 系统「减少动效」）完全静态**：`OgLAnim.enabled(context)` 为假时
  不创建 `AnimationController`，直接返回子件；
- 单一 `FadeTransition` + `RepaintBoundary`（只重合成骨架层，不重绘整页）；
  控制器在 `dispose` 释放；运行中切到减少动效会立即停掉并退回静态；
- **禁止**：扫光（`ShaderMask` / `ImageFilter` —— `perf_audit` 拦）、
  常驻 `repeat` 动画不加 `RepaintBoundary`、`AnimatedOpacity` /
  `AnimatedSize` / 裸 `Duration(...)`（`motion_audit` 拦）、
  渐变 / 位移动画（骨架只呼吸，不扫、不闪、不跳）。

### 7.1.6 布局纪律

- 矮窗（横屏）溢出防护：顶层骨架（`OgLSkeletonList` / `Cards` / `Paragraph` /
  `Waterfall`）默认外包一个不可滚动的 `SingleChildScrollView`；嵌在已滚动父级里
  （翻页尾骨等）传 `scrollable: false`；
- 父级已给页级左右/内边距时传 `padding: EdgeInsets.zero`（或与父级同款内边距），
  不许出现「父 16 + 骨架 16 = 32」双缩进；
- 行数钳制 1–8 行（段落 1–24 行）：骨架表达"内容正在来"，不假装一屏数据。

---

## 7.2 README 内图片（v29 · 图片专项）

> 唯一实现：`lib/surface/view/widgets/content/readme_image.dart`
> （`ReadmeImage` / `ReadmeImageRow` / `ReadmeImageViewerPage`），
> 取图策略仍在 `readme_view.dart` 的既有 `imageBase` / `imageProxyPrefix` /
> `imageLoader` 三件套上，**不得另起一套取图口径**。

| 项 | 规格 |
| --- | --- |
| HTML `<img width="250">` | 净化前先按 `splitReadmeBlocks` 摘成图片块；`Wrap` 并排，放不下自动换行；`align="center"` / `<center>` → 居中（`center` 为真时用 `WrapAlignment.center`） |
| 不支持 / 无法解析 | 降级为「（图：alt）」文案（`common.readmeImageAlt`），**不得整段消失**；`height` 忽略（按图片自身比例，避免并排图被压扁） |
| 宽度 | 固定 `width`（dp）或百分比；超可用宽时收敛到可用宽；未给宽度 → 按内容宽度自适应，高度上限 320dp（给了 `width` 时 480dp） |
| 加载中 | `OgLSkeletonBox` + `OgLSkeletonPulse`（与 §7.1 同一套填充 / `cMd` 圆角）；不许出现裸 `CircularProgressIndicator` |
| 加载失败 | `OgLIcons.brokenImageOutlined` + 文案（`readmeImageAlt`，alt 为空时 `readmeImageOmitted`）+ 「重试」（`common.retry`），整块可点重试 |
| 点击 | 全屏查看页：`InteractiveViewer`（1–4×）双指缩放，点任意处 / 返回关闭，右上 `IconButton.filledTonal` 关闭（自带底色，不硬编码浅色字） |
| 元素共享 | 缩略图与全屏两侧同一个 tag，经 `OgLSharedElement`（Hero 唯一实现）；tag 由「视图 id + 本次 build 的序号」组成，**同一张图重复出现也不撞 tag** |
| 解码宽度 | `cacheWidth` 一律按**显示宽度 × DPR** 取，上限 2048px（全屏 3072px）——不许出现无 `cacheWidth` 的大图解码 |
| SVG / GIF | `.svg` 走 `flutter_svg`（`SvgPicture.memory` / `.network`），GIF 交给 `Image` 自动动图；`data:` URI 仍按 `readme_links.dart` 的策略拒绝（只认 http/https） |
| 无障碍 | `semanticLabel` = `alt`（缺省用文件名兜底） |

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

**共享元素 tag 成对性**：`tool/motion_coverage_audit.py` **没有**这项检查（只查裸时长 +
消费点计数；`animations.dart` 旧注释说"会校验成对出现"是**失实**，v29 B8 已在源码更正）。
当前守卫 = 评审 + `test/surface/shared_element_test.dart`（源码断言各 `ogLSharedTag*` 两侧
都有调用方；0 调用方的 `ogLSharedTagGistTitle` 已删）。要静态化为门禁需改 `tool/`。
v30 批3-B 补的 `ogLSharedTagFilePath` / `ogLSharedTagDraft` / `ogLSharedTagWorkflow`
目前**有意 0 调用方**（文件 / 草稿 / 工作流三对 Hero 的**目标侧**在 `file_preview_page` /
`code_editor_page` / `workflow_dispatch_page`，需与源侧同批落地）：只落工厂是为了让后续
落地时两侧都用同一字符串源，避免又写出裸 `'ogl-` 字面量。

### 9.3 拒绝进门的候选（本轮基线未归零）

| 候选规则 | 本轮为何不启用 |
| --- | --- |
| 「区块标题多实现」计数（`repo_settings_tab` 6 处） | 已在本轮改为 `OgLSectionHeader`，但 `titleMedium` 仍有卡片/对话框等合法用法 ⇒ 只能计数基线，进不了 fatal |
| 卡片内边距越档（`EdgeInsets.all(xl\|xxl)` 13 处） | 圆角已归位（v29 B1），内边距越档仍待独立批次归一 |
| `AnimatedSize` 一律 `fast` | **裁决 T-1 选 B（v29 B8 定档）**：容器内客变 = `fast`，区块级展开/收起 = `medium`（`settings_*_part.dart` 5 处即后者）。语义已写进 §5.1，规则不再以"一律 fast"形式进门 |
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

## 十二、v29 B8 收尾登记（UI/动画 P2 批）

- **暗色层级分离**：`cardTheme` 仍 `surfaceContainerHighest`（MD3 filled card）；`dialogTheme`
  与暗色 `snackBarTheme` 退一档到 `surfaceContainerHigh`（elevation 3 + 色阶双分离），
  解决"卡片里的对话框/提示条与卡片同色"。浅色档 `snackBar` 仍 `inverseSurface`。
- **模糊入场上限的唯一事实源**：`ogLAllowBlurAt(index)`（`animations.dart`，`index < 6`）。
  长列表 `itemBuilder` 的 `allowBlur:` 一律调它，不再手抄 `index < 6`。
- **`OgLDivider.animate`**：`ListView.separated` 的 `separatorBuilder` 与被回收的列表行里必须
  `animate: false`（`TweenAnimationBuilder(begin: 0)` 会随 Element 回收重播）。
- **四态矩阵豁免（登记）**：
  - `download_manager`：任务列表来自本地快照（无远端加载态），失败信息走 `IxNoticeStrip` +
    行内失败态 + 行内重试按钮；
  - `release_detail` 附件区：`assets` 由调用方传入的 `GhRelease` 同步给出（无加载/错误态可言），
    空态为 `noAssets` 文案，单资源下载/校验失败经 `IxNoticeStrip` + 下载管理页行内重试；
  - `about` 检查更新、`notifications`（内存日志）：同上属"本地即时态"，不做 `OgLAsyncErrorPane`。
- **`OgLAnim.fast(context) * 0.5`**（`download_manager_page` 进度条）：进度事件 200ms 一跳，
  高档位 `fast` 240ms 会"永远追不上"→ 补间时长取半个 fast（恒 < 200ms）。
- **`AppBar` 标题长按 tooltip**：`OgLAppBar` / `OgLSliverAppBar` 在 `title` 是 `Text` 时自动包
  `Tooltip(message: 纯文本, excludeFromSemantics: true)`（长语言 / 3.2× 被截断后可回看）。

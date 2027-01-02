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

- **错误态（`OgLAsyncErrorPane`）与空态同档**：`empty`(48) + `lg`(20)、主文案 `titleMedium`(T2)、
  共用 `_OgLPaneFrame`（`maxWidth 320` + 四周 `xl`）。**V-37/V-38/V-40 之前是 64/30 + `bodyMedium` + 360 + `huge`**；
- **矮窗（高 < 400）只压缩留白，不缩图标、不换控件类型**（V-37 / V-07）；
- **内嵌空态变体 `compact: true`**：`xl`(24) 底块 + `xs`(14) 图标、主文案仍 `titleMedium`、留白 `md`、无 CTA ——
  用于区块内（Release 附件 / Action jobs / 议题标签 / 工作流输入）；区块里**不许**只放一句 `bodySmall` 灰字（V-41）。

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
| 启动屏（`boot_splash.dart`） | 主题编译前 | `OgLMotionScope` 尚未注入，读不到档位（**现状无动画**：只有静态图标 + 可选确定性进度条，M0 天然满足；v30 批8-B 改的只是布局与文字缩放夹紧 1.3×） |
| **`PopupMenuButton` 菜单进出场**（v30 批5-C 登记，AC-31） | 框架 `PopupMenuRoute`（仓库页 `…` 菜单、`OgLRepoMenuAction`、各卡片「更多操作」面板） | 走框架 `PopupMenuRoute`：时长写死在框架、`PopupMenuTheme` 没有动画字段，`showMenu` 同样无时长参数；M0 下菜单仍淡入 + 缩放。不引第三方、不自建第二套菜单 |
| **Android 14+ 预测性返回的手势预览**（v29 B8 登记） | `OgLMotion.pageTransitions`（`motion.dart`） | 该预览需要框架 `PredictiveBackPageTransitionsBuilder`，而本仓给 `TargetPlatform.values` 全平台装了自定义滑入淡入 builder（两者不能并存）。**系统返回语义不变**（返回仍触发、路由仍 pop），缺的只是手势过程中的"退后一屏"实时预览。此前 `motion.dart` 注释只说"不破坏返回手势语义"容易被读成预览也在，已在 v29 B8 更正注释 |

### 5.1 启动过渡（v30 批8-B 落地）

| 项 | 口径 |
| --- | --- |
| splash → 应用的首帧遮罩（`og_l_app.dart` 的 `_wrapBootFade`） | 一次性铺一层 `kBootBackground` 遮罩淡出；时长/曲线取 `OgLOAnimQuality.of(effectiveLevel)`（`medium` / `curve`），**档位 0 / 系统关闭动画 → 不铺遮罩（瞬时）**；淡出完成后置 `_bootFadeDone`，此后主题/设置变化不重播（`_bootFadeDone` 同时是抗重播闸门） |
| 启动屏布局（`boot_splash.dart`） | 顶部留白 = `(视口高 − 图标边长) / 2`（图标中心恒等于屏心，**不再有 `21.0` 硬编码**）；外层 `SingleChildScrollView` + `minHeight: 视口高`，横屏 320 高不溢出；品牌名与进度文本同夹 1.3× |
| 启动音量（`settings.dart` `startupSoundVolume`） | 0–1（10 档，=10%），`playAsset(volume:)` 唯一消费点；滑杆复用既有 i18n 键 `startupSound`（本批不新增键）；关闭开关时子项不显示 |
| 字号缩放下限（`OgLSettings.minFontScale`） | **唯一口径 0.85**：设置滑杆 min 0.85 / `divisions: 15`，`og_l_app` 的最终夹紧 `.clamp(OgLSettings.minFontScale, 3.2)` 引用同一常量（此前 0.80 与 0.85 两档等效） |
| 界面字体 id 白名单（`ogLAllowedUiFontId`） | 内置 id ∪ `customFonts` 清单；悬空 id 在 `fromJson` 与 `setUiFont` 都回落 `system`，设置行不再显示内部 id |
| 私有字体目录（`OgLFontLoader.configureStorageRoot`） | 由 `SurfaceLayerModule` 注入 `OgLStorage.plan().root`，落盘在 `<root>/.ohgithublost/fonts/`；注入不可用时才回落旧候选链 + 系统临时目录 |
| 本地字体导入校验 | 大小上限 16MB（`kOgLMaxLocalFontBytes`）+ 魔数 `looksLikeFont`（TTF / OTTO / true / ttcf；**拒收 wOFF / wOF2**）；不合格不写盘、不进清单 |
| 字体删除 / 重新导入 | 删除时 `OgLFontLoader.forget(id)` 并尽力删磁盘文件；导入落盘后先 `forget` 再 `ensureLoaded`（`_loaded` 不再是只增不减） |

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
| `OgLSkeletonWaterfall` | 双列瀑布 / 发现页（**v30 批6-C 已接入**：`search/discover_skeleton.dart`，左右 `lg`） |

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

- **暗色层级分离**：`dialogTheme` 与暗色 `snackBarTheme` 用 `surfaceContainerHigh`
  （elevation 3 + 色阶双分离），解决"卡片里的对话框/提示条与卡片同色"。
  浅色档 `snackBar` 仍 `inverseSurface`。
  > ★ v30 批6-B（V-18）更正：`cardTheme.color` 已由 `surfaceContainerHighest`
  > **改为 `surfaceContainerLow`** —— 卡片是"容器"，`Highest` 留给卡片**内的语义块**
  > （`OgLTonalIcon` 中性底 / `primaryContainer` / `errorContainer`），见 §14.1。
  > `cardTheme.margin` 同时归零（V-19）。
- **模糊入场上限的唯一事实源**：`ogLAllowBlurAt(index)`（`animations.dart`，`index < 6`）。
  长列表 `itemBuilder` 的 `allowBlur:` 一律调它，不再手抄 `index < 6`。
- **`OgLDivider.animate`**（v30 批6-B V-57 已补上形参，默认 `true`）：
  `ListView.separated` 的 `separatorBuilder` 与被回收的列表行里**必须**传
  `animate: false`（`TweenAnimationBuilder(begin: 0)` 会随 Element 回收重播）。
  分隔线一律走 `OgLDivider`（裸 `Divider(` 只允许出现在 `OgLDivider` 自身与
  `VerticalDivider`）；内缩分隔线只允许 `OgLDivider.inset()`，见 §14.2。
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

---

## 十三、控件族 A：按钮与输入（v30 批6-A · V-01…V-17）

> 角色 → 组件 → 变体 的**唯一选择表**（本批只覆盖「按下去的东西」；行/卡片/标题见后续批次）。
> 判据一律是「角色 + 判据」，不是「像不像某一页」。

### 13.1 按钮族

| 角色 | 组件 | 变体 / 参数 | 不许 |
| --- | --- | --- | --- |
| 表单主 CTA（每表单 ≤1） | `OgLFormSubmitButton`（`view/widgets/forms/og_l_form_submit_button.dart`） | 内部 = 通栏 `SizedBox(width: double.infinity)` + `FilledButton.icon` + busy `OgLInlineSpinner()`（`OgLIconSize.sm`）+ 两态淡入 | 各页自己拼 `SizedBox + FilledButton + AnimatedSwitcher`；**非通栏**（`new_issue` 曾是）；手写 `styleFrom` |
| busy 指示 | `OgLInlineSpinner(size: OgLIconSize.sm)` | 行内转圈唯一实现；`SizedBox.square(OgLIconSize.sm)` 包一层对齐 | 直呼 `OgLProgressRing(size: 16, strokeWidth: 2)`（16/2 是档位与线宽的重复字面值） |
| 顶栏「编辑态动词」（保存） | `FilledButton.tonalIcon` | **不写 `style:`**；脏态由页面自己的状态条（如编辑器「● 未保存」）表达 | 手写 `backgroundColor: primaryContainer / surfaceContainerHighest` 覆色（= 自造第三档 tonal） |
| 次级动作 | `FilledButton.tonal` | 与 `OutlinedButton` 二选一时：并列次级用 tonal | 与主 CTA 同权 |
| 轻动作（取消 / 行内文字） | `TextButton` | 对话框左侧位 | 用作空态 CTA |
| 危险确认 | `FilledButton` + `backgroundColor: error` | 只写 `backgroundColor`（M3 自动取 `onError`） | 多写 `foregroundColor: onError`（改色时漏改） |
| 空态 / 错误态 CTA | `FilledButton.tonal`（不带 icon） | 至多 1 个；矮窗只压间距，**不换控件** | `short ? tonalIcon : tonal` 按窗口高度切控件 |
| 对话框动作 | `[TextButton 取消] [FilledButton 确认]` | 危险确认走红底 | `FilledButton.tonal` 当 confirm（比别处低一级） |
| 页面内「关注 / 已关注」等状态切换 | 主题 `FilledButton` / `OutlinedButton` | 直接吃主题（`minButton` 64×48 + `shapePill`） | 手写 `minimumSize: Size(0, 48)`（抹掉最小宽度下限）+ `StadiumBorder()`（与 `shapePill` 重复） |

### 13.2 输入族

| 角色 | 组件 | 参数 | 不许 |
| --- | --- | --- | --- |
| 表单单行 / 多行 | `TextField` | 只写 `labelText` / `helperText` / `errorText` / `minLines` / `maxLines` / `keyboardType`；**继承主题**（filled + isDense + `cSm` 无描边） | 写 `border:` / `isDense:` / `filled:` / `fillColor:` / `contentPadding:`（= 第四份主题拷贝） |
| 多行字段的框外标签（`minLines ≥ 3`） | `OgLFieldLabel`（`view/widgets/forms/og_l_field_label.dart`） | 封 `Text(labelLarge)` + 下间距 `OgLSpace.sm` | 各页手写 `Text(style: labelLarge) + SizedBox(sm)` |
| 代码 / 长文可编辑框 | `TextField + mono style` | 不写 `border:`（继承主题） | **裸 `OutlineInputBorder()`**（MD3 默认 4dp 直角，与 `cSm` 填充框正面冲突） |
| 搜索 / 筛选框（列表页顶部） | `TextField` + `prefixIcon: Icon(OgLIcons.search, size: OgLIconSize.sm)` | 只写 `hintText` + `prefixIcon`，其余继承主题 | `cLg` 圆角、自写 4 条 `OutlineInputBorder` |
| 表单字段 `prefixIcon` | 默认**不配** | 唯一例外：表单的**唯一识别字段**（议题 `title`、Release `title`、仓库 `name`、Gist `filename`） | description / tag / body 等附庸字段配图标 |
| 表单字段标签（单行） | `InputDecoration.labelText` | 与 `OgLFieldLabel` 二选一，见上 | 用 `titleSmall`（T3）当字段标签 |
| 表单内嵌开关 | `SwitchListTile(contentPadding: EdgeInsets.zero)` | 与 `labelText` 左对齐 | 套 `OgLSettingsSwitchRow`（那是设置列表行） |
| 下拉（表单字段） | `DropdownButtonFormField` + `labelText` | — | 表单内用裸 `DropdownButton` |
| 下拉（页头 / 工具条密集选择器） | `MenuAnchor` + `MenuItemButton`（迁移目标） | 紧凑、无 48dp 外壳 | 用它当表单字段 |
| 分段筛选（≤4 档） | `SegmentedButton` | **列表顶部筛选** → `expandedInsets: EdgeInsets.zero`（满宽，像 tab 条）；**页面内视图切换** → 不传（内容宽居中） | 同角色一处满宽一处缩半；≥5 档仍用分段 |
| 多档 / 变长筛选（≥5 档） | `OgLIssuesFilterChips`（`FilterChip` 横滑行） | — | 用 `SegmentedButton` 塞 5 档 |

### 13.3 明确不统一（反例表 · 勿"顺手统一"）

| 编号 | 保留的差异 | 判据 |
| --- | --- | --- |
| I-03 | `SegmentedButton`（≤4 档）vs `FilterChip` 横滑行（≥5 档） | **档数**决定控件；同档数必须同控件（13.2 的 `expandedInsets` 规则） |
| I-05 | 顶栏允许文字按钮 | 仅「保存（编辑器）」一类；其余顶栏动作一律 `IconButton`（必须 `tooltip:`） |
| I-06 | 危险确认 = 红底实心，可与主 CTA 同屏 | 破坏性、不可撤销；普通确认走实心 primary |
| I-08 | 页头密集选择器可用裸 Dropdown | 「页头 / 工具条」→ 不占表单行；「表单字段」→ `DropdownButtonFormField` |
| I-09 | 表单内 `SwitchListTile` 零内距 | 「表单字段里的开关」→ 零内距；「设置页里的开关」→ `OgLSettingsSwitchRow` |
| — | 对话框内右对齐按钮组（`AlertDialog.actions`）vs 表单通栏 CTA | **角色**决定：对话框是「确认/取消」二选一（右对齐、低位）；表单是「提交」的唯一落点（通栏、末尾） |

## 十四、控件族 B：行 / 卡片 / 分隔线 / 标题（v30 批6-B · V-18…V-31、V-57）

> 「一列东西怎么排」的唯一选择表。与 §13 同一体例：只写**无意漂移**的统一口径，
> 「有意差异」在 14.5 的反例表里登记，**不许"顺手统一"**。

### 14.1 卡片容器（`Card` / 手写卡片等价物）

| 角色 | 实现 | 参数 | 不许 |
| --- | --- | --- | --- |
| 任意卡片（基线唯一） | `Card()` 吃主题 | 主题已给 `color: surfaceContainerLow` + `shape: cMd` + `elevation: 0` + `margin: zero` | 页面里再写 `color: surfaceContainerLow` / `shape: RoundedRectangleBorder(cMd)` / `margin: EdgeInsets.zero`（冗余覆写，改主题不跟随） |
| 卡片之间的间距 | 父 `Column` 的 `SizedBox` / `separatorBuilder` | `OgLSpace.lg`（同屏分节）/ `OgLSpace.sm`（同组多卡） | 靠 `Card.margin` 给间距（`margin` 是零：页面已有 lg 页边距时它叠成 32dp 双缩进，且卡左缘与分隔线对不齐） |
| 卡片内语义块 | `OgLTonalIcon`（中性底 `surfaceContainerHighest`）/ `primaryContainer` / `errorContainer` | 比卡片高一档 | 卡片底用 `surfaceContainerHighest`（块融进底，层级塌了 —— V-18 的事故现场） |
| 卡片内距 | `OgLSpace.cardInner`(12) | 长文卡变体：`fromLTRB(lg, md, lg, lg)` 并登记 | `EdgeInsets.all(lg)`（`lg` 只留给 hero 卡） |
| 手写卡片（无 `Card` 的 `Material` / `Container`） | `Material(color: surfaceContainerLow, shape: cMd, clipBehavior: antiAlias)` | 与 `Card` 同底同圆角 | 另一种底色 / 另一种半径 |

### 14.2 分隔线

| 角色 | 组件 | 参数 | 不许 |
| --- | --- | --- | --- |
| 分隔线（唯一入口） | `OgLDivider`（`view/motion/animations.dart`） | `height` 只有两档：`1`（行内 / 组内细线）与 `OgLSpace.xl`(24)（段间）；线宽独立 `thickness`（默认 1） | 裸 `Divider(`（不做入场、缩进各写各的；只允许出现在 `OgLDivider` 自身与 `VerticalDivider`）；`height: 32` 这类来路不明的高度 |
| 内缩分隔线（左右对齐内容起点） | `OgLDivider.inset()` | `indent = endIndent = OgLSpace.lg`；可带 `color:`（危险区 / 分组内装饰线） | 复制私有 `_XxxInsetDivider` 类；`Padding(start: lg) + OgLDivider()` 的单边缩进（右缘露到屏幕边） |
| 列表 / `separatorBuilder` 里的分隔线 | `OgLDivider(animate: false)` | **必须 `animate: false`**（Element 回收重播） | 省略 `animate:`（会每行重播一次展开动画） |

### 14.3 行尾巴（chevron）与行内距

| 角色 | 实现 | 参数 | 不许 |
| --- | --- | --- | --- |
| 行尾「进入」箭头 | `Icon(OgLIcons.chevronRight, …)` | **唯一档位 `OgLIconSize.lg`(20)**；颜色默认 `onSurfaceVariant`，当前打开态可 `primary` | `size: sm(16)` / `md(18)` / 省略（= 24）三档并存（V-24） |
| 自定义行（`_NotificationTile` 这类可展开行，I-02） | 自建 `InkWell + Padding + Row` | 内边距横向必须 `lg`/`lg`（与 `OgLListRow` 左右 16 一致） | 右内边距 `sm`（与另一个通知页并排像歪的 —— V-22） |
| 裸 `ListTile` | **只约束新增**：新代码一律 `OgLListRow`（`view/widgets/rows/og_l_list.dart`） | 存量不动；确实要用零内距必须显式写 `contentPadding: EdgeInsets.zero` 并注明"外层已有留白" | 以"行情需要"为由新增第二个行型；把 `OgLMd3Row`（legacy）当模板抄 |

### 14.4 区块标题

| 角色 | 组件 | 参数 | 不许 |
| --- | --- | --- | --- |
| 页内区块标题（T2） | `OgLSectionHeader(text)` | 组件自带"上 `xl` / 下 `sm`"节奏；外层已有左右 `lg` 留白时传 `inset: true`；危险区传 `color: error` | 手写 `Text(style: titleMedium)` 当区块标题；用 `titleSmall`(T3) 顶替区块标题；同页两套实现 |
| 表单区块 | `OgLFormSection` | 见 §13 | — |

### 14.5 明确不统一（反例表 · 勿"顺手统一"）

| 编号 | 保留的差异 | 判据 |
| --- | --- | --- |
| I-01 | 设置页紧凑行（56/72）vs 详情页正文行（`Card` + `bodyMedium`，行高 1.5） | **容器**决定行高，不决定行型：可扫读的一列 → 行组件；要读的正文 → 容器，别把正文塞进 `ListTile` |
| I-02 | 通知中心 `_NotificationTile` 不是 `OgLListRow` | 「行内可展开详情 + 未读底色」→ 自建行；「只跳转」→ `OgLListRow`。**但内边距横向必须 lg/lg**（14.3） |
| I-04 | 发现页瀑布卡片 vs 单列全宽行 | 「浏览」→ 瀑布；「逐条处理」→ 单列。圆角 / 底色 / 内距仍服从 14.1 |
| I-07 | 卡片 `Low` < 卡片内块 `Highest` | 层级必须是两步：容器低一档、语义块高一档 |
| I-14 | 详情页 hero 标题 T1 vs 列表行标题 `bodyLarge` | 详情主角 → 每屏仅 1 处 T1；列表行不升档 |
| I-17 | 菜单 / 弹层里的 `leading` 用裸 `Icon`(24) | 宿主是菜单 → 裸 `Icon`；宿主是列表页的行 → `OgLTonalIcon`(40/20) |

---

## 十五、控件族 C：页面壳 / 四态 / 状态 / 间距 / 图标 / 动效（v30 批6-C · V-32…V-56、V-58）

> 「一屏的外框与空隙」的唯一选择表。体例同 §13 / §14：只收**无意漂移**的统一口径，
> 有意差异在 15.7 反例表里登记，**不许"顺手统一"**。

### 15.1 页面壳（`OgLPageScaffold`）

| 角色 | 实现 | 参数 | 不许 |
| --- | --- | --- | --- |
| 普通页面（唯一壳） | `OgLPageScaffold`（`view/page_kit.dart`） | `title:` 或 `appBar:` + `onRefresh:` + `floatingActionButton:` + `body:`；壳统一给 **限宽 720**、`SafeArea`、下拉刷新、底部留白 | 手写 `Scaffold + OgLAppBar + SafeArea + OgLRefreshIndicator`（限宽 / 安全区 / 刷新 / 底栏四件事各页自行决定 —— V-32） |
| 首页 | `OgLSliverAppBar` + `CustomScrollView`（I-12） | 折叠头 | 其它页为了「有个性」改用 SliverAppBar |
| 顶栏动作数 | `actions:` | **≤ 3**；更多进 `PopupMenuButton`（V-34） | 4 个 `IconButton` 挤标题（320dp × 3.2× 截断） |
| 无 AppBar 的页（启动 / 引导） | `title: null, appBar: null` | 壳自动 `SafeArea(top: true)` | 自己再包一层 `SafeArea` |

**V-32 下沉进度（v30 批6-C）**：本轮已迁 `commit_page` / `gists_page` / `drafts_page`
（+ 既有 5 个 `new_*` / `workflow_dispatch`）。**待迁清单**（下一批）：
`about_page`、`action_log_page`、`action_run_page`、`code_editor_page`、`download_manager_page`、
`file_preview_page`、`gist_detail_page`、`github_notifications_page`、`issue_page`、
`legal_text_page`、`license_page`、`login_page`、`network_page`、`notifications_page`、
`onboarding_page`、`profile_page`、`pull_page`、`release_detail_page`、`repo_insights_page`、
`repo_page`、`search/search_discover`、`search/search_results`、`settings_page`、
`settings_section_page`、`user_page`。（`dashboard_page` 为 I-12，不迁。）

### 15.2 四态（加载 / 空 / 错 / 数据）

| 角色 | 组件 | 参数 | 不许 |
| --- | --- | --- | --- |
| 整页 / 区块四态 | `AsyncView` / `OgLAsyncSection` | 骨架 → 数据是单子层 `OgLReveal`；空 / 错 / 加载走 `OgLSurfaceSwitch` | 自己 `if (loading) … else …` 硬切 |
| Sliver 四态 | `OgLAsyncSliver` | 数据分支 `OgLSliverReveal`（单子层淡入）；软错条槽位恒在 + `AnimatedSize`（`OgLAnim.medium`） | 在 sliver 上放 `AnimatedSwitcher`（`Stack` 撑爆无界高）；软错用 `SizedBox.shrink ↔ bar` 硬跳 |
| 空态 | `OgLAsyncEmptyPane` | 图标 `empty`(48)/`lg`(20)、主文案 `titleMedium`、副标题 `bodyMedium + onSurfaceVariant`（走 `textTheme`） | 自建第二套空态尺寸 / 裸 `TextStyle` 副标题 |
| 内嵌空态 | `OgLAsyncEmptyPane(compact: true)` | 图标 `xl`(24)/`xs`(14)、主文案 `titleMedium`、无 CTA | 一句 `bodySmall` 灰字当空态（V-41） |
| 错误态 | `OgLAsyncErrorPane` | 与空态**同一几何**（`_OgLPaneFrame`：maxWidth 320 + 四周 `xl`）+ `titleMedium` + 重试 `FilledButton.tonal` | 第二套几何 / 用窗口高度切按钮类型（V-07/V-40） |
| 骨架 | `OgLAsyncSkeleton` / `OgLSkeleton*`（§7.1） | 发现页走 `OgLSkeletonWaterfall`，左右 **`lg`** | 页面私建骨架块（V-42） |

**空态垂直策略（V-43）**：**滚动列表页的空态一律 `topAligned: true`**（首屏上方锚定）；
只有「整页就只有这一个空态、无滚动」才居中（默认 `false`）。

### 15.3 状态胶囊与 tone 映射（`view/widgets/actions/og_l_run_status.dart`）

| GitHub 状态 / 结论 | tone | 胶囊文案 |
| --- | --- | --- |
| `status != completed`（进行中 / 排队） | `primary` | `ogLRunStatusLabel(status, '')` → 「进行中 / 排队中」 |
| `success` | `primary` | 「成功」(`repo.runSuccess`) |
| `failure` / `timed_out` / `startup_failure` | `error` | 「失败」(`repo.runFailed`) |
| `cancelled` | `neutral` | 「已取消」(`download_manager_page.statusCanceled`) |
| `skipped` / `neutral` / `stale` / 其它 | `neutral` | 去下划线 + 首字母大写（`timed_out` → `Timed out`） |
| 议题 / PR：`open` / `merged` | `primary` | 页内既有本地化文案 |
| 议题 / PR：`closed` / `draft` | `neutral` | 同上 |
| 预发布 / 草稿（Release） | `neutral` | 同上（**`primary` 不再兼任"预发布"**，V-46） |

- **唯一映射**：`ogLRunTone(status, conclusion)` / `ogLRunIcon` / `ogLRunColor` / `ogLStateTone(state, merged:)`；
  页面不许再写 `conclusion == 'success' ? primary : …` 分支（V-47 之前 4 份分头实现）。
- **胶囊文案必须本地化**（Title Case）：**禁止**把 GitHub 原始小写枚举直接上屏，**禁止**用 `—` 兜底（V-44）。
- `OgLTone` 目前只有 `neutral / primary / error` 三档；**v30 不加 `warning`**（需改 `theme.dart` 语义色，
  属另一批）；「预发布 / 进行中」这类"提醒但非成功"的语义一律 `neutral`，`primary` 只表示进行中 / 成功 / 公开。

### 15.4 间距与对齐（`OgLSpace`）

| 角色 | 令牌 | 不许 |
| --- | --- | --- |
| 页级横向留白 | **`OgLSpace.lg`(16)**（`OgLSpace.pageHorizontal`） | 页面横向 `md`(12) 与 `lg`(16) 混用（V-48：同页搜索框与条目两条竖线） |
| 卡片内距 | `OgLSpace.cardInner`(12)（见 §14.1） | 与页级留白混为一谈 |
| 纵向节奏 | 块内 `sm`(8) / 卡间 `md`–`lg` / 区块间 `lg` / 页尾 `xl`–`huge` | 区块底部留白随口给（V-51：`0/sm/md/lg/xl/xxl` 六种无角色） |
| `Wrap` 的 `spacing` / `runSpacing` | `OgLSpace.sm` / `md` | 裸数字 `8`（V-50） |

### 15.5 图标规则

| 角色 | 档位 / 着色 | 不许 |
| --- | --- | --- |
| `OgLTonalIcon` 的行内大图块（列表行 leading） | `avatar`(40) + `iconSize: lg`(20) | 裸 `52/26`、`56/28`、`28/14`（V-52：只取档位；`hero`(56) 仅用于页头主图标） |
| 内嵌空态底块 | `xl`(24) + `xs`(14) | — |
| 空态 / 错误态底块 | `empty`(48) + `lg`(20) | `64/30`（规范外裸值） |
| 顶栏 `IconButton` | 图标 **24**（主题给，不传 `iconSize`） | 页面里 `iconSize: lg`(20) 把顶栏图标改小（V-53） |
| 装饰 / 中性图标 | `onSurfaceVariant` | 随手用 `primary`（V-54） |
| 可点动作图标 | 继承（`IconButton` 主题给） | 手写 `color:` |
| 强调 / 成功 / 当前 | `primary`（或 `OgLSemanticColors.success`） | — |
| 危险 | `error` | — |
| outline vs filled（V-55） | **行内 leading（`OgLTonalIcon`）一律 Outlined**（`*Outlined`）；**状态 / 语义指示（成功 / 失败 / 取消）用 Filled**；**导航 / 动作（`chevronRight` / `arrowBack` / `search`…）用线性** | 同一列方块里 outline 与 filled 混排 |

### 15.6 动效判据（覆盖率与按压）

- **必须有入场**：首屏 ≥4 个子项的列表 / 详情 / 表单页首屏走 `OgLRevealList.of(context, children)`；
  列表项走逐项 `OgLReveal`（`OgLAnim.staggerOf(context, i)` + 前 6 项 `allowBlur`）。
  设置子页由 `settings_section_page.dart` 统一驱动，`_part` **不得自带**入场。
  v30 批6-C 已补：`pull_page` / `release_detail_page` / `commit_page`（`issue_page` 待下一批）。
- **按压反馈（V-58）**：**卡片级可点块**用 `OgLPressScale`（发现页卡片）；
  **列表行只用 `InkWell` 水波**（行内缩放会让文字抖动）。两者不是"统一对象"，别互相抹平。
- 不为入场牺牲懒加载：sliver 列表的数据态用 `OgLSliverReveal`（单子层），
  不把 `SliverList.builder` 包进会一次性构建的容器。

### 15.7 明确不统一（反例表 · 勿"顺手统一"）

| 编号 | 保留的差异 | 判据 |
| --- | --- | --- |
| I-12 | 首页 `OgLSliverAppBar`（唯一） | 折叠头需要 → Sliver；普通页 → `OgLAppBar` |
| I-13 | 四态豁免页（`download_manager` / `release_detail` 附件区 / `about` 检查更新 / `notifications` 内存日志） | **数据来源**决定要不要四态：本地快照 → 行内失败提示；远端 → 四态齐全 |
| I-14 | 详情页 hero 标题 T1 vs 列表行标题 `bodyLarge` | 详情主角 → 每屏 1 处；列表行不升档 |
| I-16 | 动效「克制预算」：切 tab 只位移 2%，不重播入场 | 入场是**首屏的身份**，不是每次出现的义务 |
| — | `OgLPressScale`（卡片）vs `InkWell`（列表行） | 卡片有"被拿起来"的语义；行内缩放=文字抖动 |
| — | 错误态有重试钮、空态可选 CTA | 面板几何相同（15.2），**差异只在"有没有按钮"** |

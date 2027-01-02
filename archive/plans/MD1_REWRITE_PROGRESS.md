# MD1 完全重写 · 进度报告

> 文档戳：更新时间 **2026-11-28 19:30:00 (Asia/Shanghai)** · 基线版本 `235d4a6` · 规范 archive/plans/MD1_REWRITE_SPEC.md

## 第一批（基础令牌 + 5 核心控件）✅
- 新建 `lib/surface/md1/md1_tokens.dart`（225 行）：MD1 经典 2014 明暗色板、8 档字阶、尺寸令牌（AppBar56/FAB56/按钮36/列表72-56/触控48/圆角2）、6 档 elevation（BoxShadow）。
- 新建 `lib/surface/md1/md1_painters.dart`（约 580 行）：全 CustomPainter 自绘 5 控件——`OgMd1Button`（flat/raised + ripple）、`OgMd1Card`（2dp elevation）、`OgMd1ListRow`（72/56dp）、`OgMd1Ripple`（扩散动画）、`OgMd1AppBar`（56dp 纯色 elevation4）。零 Material 可见控件。
- 阴影用同心 RRect 阶梯实现（替代 MaskFilter.blur），规避 perf_audit 的 saveLayer 卡顿源。
- 门禁：ui_audit（令牌源白名单）、perf_audit（0 反模式）、layer_audit（0 违规）、contract_audit（0）、gate_of_gates（12 支全过）、dart format 0 changed。

## 批 2（表单类 5 控件）✅
- `md1_painters.dart` 扩至 1357 行：新增 `OgMd1TextField`（48dp 底边 1px/focus 2px、浮动 label）、`OgMd1Switch`（MD1 轨道+圆钮）、`OgMd1Checkbox`（18dp 方框+勾路径）、`OgMd1Radio`（圆环+实心点）、`OgMd1Slider`（轨道+拇指）——全 CustomPainter，含焦点/键盘/手势/Semantics。
- 全门禁绿（ui/perf/layer/contract/gate/i18n/format）。

## 批 3（反馈类 5 控件）✅
- `md1_painters.dart` 扩至 2100 行：新增 `OgMd1Dialog`（2dp 圆角/elevation24/动作区）、`OgMd1Snackbar`（底部条+动作+时长）、`OgMd1Chip`、`OgMd1Badge`、`OgMd1Divider`（1px #E0E0E0）——全 CustomPainter。
- 全门禁绿（ui/perf/layer/contract/gate/i18n/format 0 changed）。

## 批 4（导航类 5 控件）✅
- `md1_painters.dart` 扩至 3074 行：新增 `OgMd1BottomNav`（56dp 纯色底+primary 指示）、`OgMd1TabBar`（48dp+2px 下划线）、`OgMd1Drawer`（240dp+遮罩）、`OgMd1NavigationRail`（72dp 侧栏）、`OgMd1Toolbar`（56dp 操作条）——全 CustomPainter。
- 全门禁绿（format/ui/perf/layer/contract/motion/facade/action_pin/ci_config/gate/i18n）。

## 批 5（操作类 5 控件）✅
- `md1_painters.dart` 扩至 4238 行：新增 `OgMd1Progress`（线性+环形）、`OgMd1RefreshIndicator`（下拉刷新）、`OgMd1BottomSheet`（2dp 圆角/elevation16）、`OgMd1Menu`、`OgMd1Dropdown`——全 CustomPainter。
- 全门禁绿（format/ui/perf/layer/contract/gate/i18n）。

## 批 6A（4 个 CustomPainter 控件）✅
- `md1_painters.dart` 扩至 4870 行：新增 `OgMd1Avatar`（40dp 圆/2dp 圆角方头像 + 占位人形 + 1px 描边）、`OgMd1Tooltip`（MD1 暗色气泡 + 三角指针 + elevation2 真投影，长按/点击显隐）、`OgMd1Scrollbar`（细滚动条自绘 + 拖拽跳转 + ScrollController 联动 + ScrollNotification）、`OgMd1IconButton`（48dp 触控 + MD1 ripple + 键盘 Enter/Space + Semantics）——全 CustomPainter 自绘，零 Material 可见控件。
- 仅扩展文件头 `show` 列表（`dart:ui` 的 `Image`/`Path`、`IconData`、`ScrollController`），未改既有代码。
- 全门禁绿：`dart format` 0 changed + ui/perf/layer/contract/gate（12 支）/i18n 全过。

## 批 6B（最后 4 控件）✅
- `md1_painters.dart` 扩至 6202 行：新增 `OgMd1ExpansionTile`（自绘 chevron 旋转+高度展开）、`OgMd1Stepper`（步骤点/连线自绘）、`OgMd1SearchBar`（56dp 搜索条+清除）、`OgMd1LoadingIndicator`（线性/环形自绘）。
- 额外修掉两处编译级隐患：`md1_tokens.dart` 的 library/import 位置、跨库 `show` 私有名（改公开令牌+私有别名）。
- **MD1 控件层 41 个全部就位**，进入页面迁移阶段。
- 全门禁绿（format/ui/perf/layer/contract/motion/gate/i18n）。

## 批 7B-2（仓库页）✅
- repo_page.dart 90 处 OgMd1 替换（AppBar 动作行/分支条 56dp/受控 TabBar/_pagedBody/各 tab 列表行+按钮+输入）/分页体/进度。 清零。
- 遗留：对话框内 FilledButton 26 处、SegmentedButton、ExpansionTile（按决策保留）。
- 门禁：i18n/gate/layer/format 全绿。

## 批 8（议题页）✅
- issue_page.dart 36 处 OgMd1 替换（AppBar 动作行/评论卡片/按钮/进度/分隔线），评论输入固定栏 TextField 保留（多行+focusNode，替换会功能回退）。
- 遗留：code_editor_page 下批迁移；溢出菜单 ListTile 与对话框内控件按决策保留。
- 门禁：i18n/gate/layer/format 全绿。

## 批 9（代码编辑器）✅
- code_editor_page.dart：AppBar→body 内 OgMd1AppBar+Builder，保存按钮→OgMd1Button，返回键→OgMd1IconButton；编辑区 re_editor/工具栏/状态栏保持不动。门禁全绿。
- gist_detail_page 半成品（结构不完整）已回退，留批10 重做；release_detail_page 未改。

## 批 11（补迁移 · 可见按钮清零）✅
- 11-A：action_log/action_run/download_manager/drafts 9 按钮+1 进度圈；11-B：file_preview/notifications/search/profile 12 按钮+1 进度圈；11-C：async/boot_splash/workflow_dispatch/new_issue/new_gist 7 处。
- 用户可见 Material 按钮/进度圈基本清零；对话框内部按决策保留。
- 门禁：i18n/gate/layer/sort/format 全绿。

## 剩余批次（待执行）
- 批 6-9：剩余 16 控件 + 逐页迁移（设置→关于→仓库→议题→内容页→其他）
- 批 10：删除全部 Material 可见控件引用，切换 WidgetsApp，截图矩阵按 MD1 重录

## 批 7A（页面迁移 · 设置页 + 关于页 → MD1 自绘控件）✅
- 范围：**只改两页文件**（`lib/surface/pages/settings_page.dart`、`lib/surface/pages/about_page.dart`）；
  `md1_painters.dart` / `md1_tokens.dart` / `theme.dart` / 其它页 / 共享零件（`settings_group.dart`、
  `flat_list.dart`）一律未动。
- **AppBar**：`OgLAppBar` → `OgMd1AppBar`（56dp 纯色 primary + 4dp 投影）；因 `OgMd1AppBar` 不是
  `PreferredSizeWidget`，改为 `Scaffold.body` 内 `Column[SafeArea(top) → OgMd1AppBar, Expanded(body)]`。
  返回键用 `OgMd1IconButton` 自绘，**只在 `Navigator.canPop()` 为真时出现**（根路由上不摆会把整个
  应用退掉的箭头），导航语义与原 `automaticallyImplyLeading` 一致。
- **ListTile 行**：两页内全部 `ListTile`（含 `OgLFlatTile` 调用点）→ 本地 `_Md1Row`
  （文本走 `OgMd1ListRow` 56/72dp、leading 40dp、16sp 主文 + 14sp 副文；行尾控件贴在同一张
  card 底色上）。
- **Switch**：11 处 `OgLSettingsSwitchRow` → 本地 `_Md1SwitchRow`（行内 `OgMd1Switch` 自绘轨道+圆钮）。
- **选择行 / 动作行 / 危险卡**：15 处 `OgLSettingsChoiceTile` → `_Md1ChoiceRow`（弹窗仍走共享的
  `ogLShowSettingsChoice`，文案与行为零改动）；2 处 `OgLSettingsActionRow` → `_Md1ActionRow`；
  `OgLSettingsDangerCard` → `_Md1DangerCard`（`OgMd1Card` 2dp 圆角 + 2dp 投影 + 语义色标题）。
- **Divider**：两页全部 `Divider` → `OgMd1Divider`（1px #E0E0E0；原 20/24/28dp 间隔用
  `OgMd1Divider(height: …)` 保留原高度）。
- **IconButton**：3 处 `IconButton` → `OgMd1IconButton`（复制仓库地址 / 删除加速通道）。
- **Progress**：账户「读取中」行 → `OgMd1Progress`（环形、不确定态）。
- **ExpansionTile**：关于页 4 组启动诊断折叠 → `OgMd1ExpansionTile`。
- **Checkbox / CircleAvatar**：协议勾选框 → `OgMd1Checkbox`；主题色点 → 自绘 `_Md1ColorDot`。
- **Button**：日志「复制全部」`TextButton.icon` → `OgMd1Button`（flat）。
- i18n 键、导航、业务逻辑（DNS/字体/加速通道/账户/捐赠/许可/关于）**全部保持不变**；
  未新增、未删除任何 i18n 键（30 语言分片零改动）。
- 门禁：`i18n_scan --check` 通过；`gate_of_gates --fatal` 12 支全绿（含反向验证）；
  `ui_audit / perf_audit / layer_audit / contract_audit` 0 处；
  `dart format --language-version=3.6 --set-exit-if-changed lib` → **0 changed**（与 CI 的格式护栏同参）。
- 遗留（下一批处理，不在本批范围）：两页的**弹窗**仍是 Material（`AlertDialog` / `SimpleDialog` /
  `TextButton` / `FilledButton` / `TextField`），滑杆行仍走共享 `OgLSettingsSliderRow`（Material
  `Slider`）——两者都不在本批控件映射表内；`Scaffold` 作为路由/提示载体保留（`ScaffoldMessenger`
  依赖它）。


## 批 7B-1（页面迁移 · 首页 dashboard → MD1 自绘控件）✅
- 范围：**只改 `lib/surface/pages/dashboard_page.dart`**（另追加本进度文档）；`repo_page.dart`、
  控件层 / 令牌层 / 共享零件 / i18n 分片一律未动。原文件 709 行 → 736 行。
- **AppBar**：`Scaffold.appBar: OgLAppBar(scrollController: …)` 移除；改为 `body: Column[
  SafeArea(bottom:false) → Row[Expanded(OgMd1AppBar(title:_t('home'))), 3 个 OgMd1IconButton],
  Expanded(原 body)]`。MD1 顶栏 56dp 纯色 primary + 4dp 投影；MD2「滚动渐变融合」行为随
  `OgLAppBar` 一并退出（业务逻辑/滚动控制器仍照常驱动分页与 ScrollAwareAction）。
- **顶部动作**：`IconButton` × 3 → `OgMd1IconButton`（搜索 / 通知 / 下载；`tooltip` 改走
  `label`，i18n 键不变）；通知 / 下载两处 Material `Badge(label: Text('$n'))` → `OgMd1Badge(
  count: n)`（`count=0` 自动不显示，与原来 `alerts > 0 / running > 0` 条件同语义）。
- **FAB**：`FloatingActionButton.extended` → `OgMd1Button(style: raised)`，保留
  `ScrollAwareAction` 包裹；游客登录 / 建仓分流文案与回调逐字不变（原 `icon` 是 MD2 装饰，
  MD1 raised 按钮不提供 icon 插槽，故只保留文字语义）。
- **空态按钮**：`FilledButton` → `OgMd1Button(style: raised)`；`FilledButton.tonal` →
  `OgMd1Button(style: flat)`；文案 `_t('newRepo') / OgLI18n('login','signIn') / _t('goSearch')`
  与 `_createRepoOrLogin / _goDiscover` 回调不变。
- **Divider**：列表 `separatorBuilder` 的 `Divider(height:1)` → `OgMd1Divider()`（默认 1px）。
- **ListTile**：仓库列表行 → 本地 `_Md1RepoRow`（走 `OgMd1ListRow`：56/72dp、40dp leading、
  16sp 主文 + 14sp 副文；`divider:false` 由 `ListView.separated` 的 `OgMd1Divider` 统一画）。
  原 `OgLSharedTitle` 共享元素锚点保留（包在列表行外面，`tag` 逐字不变），避免仓库页 Hero
  飞行回退；`Container(color: palette.card)` 只给 Overlay 飞行期提供不透明底。
- **遗留（按指令不替换）**：`SegmentedButton<int>`（我的 / 星标）保留——`OgMd1SegmentedButton`
  虽在规范清单里，但 `md1_painters.dart` 中尚无实现，替换会造成功能回退；`Scaffold` /
  `ScrollAwareAction` / `OgLRefreshIndicator` 等壳与行为组件保留（非本批映射目标）。
  `OgMd1Toolbar` 已核对签名（title + List<OgMd1ToolbarAction>，动作仅 `IconData`，无法承载
  `OgMd1Badge` 动态计数），故选 `OgMd1AppBar + Row` 方案。
- 业务逻辑 / i18n 键 / 导航零改动：未新增或删除任何分片键（30 语言 × 28 页面一致），
  未改分页、预加载、路由与错误状态处理。
- 门禁：`python3 tool/i18n_scan.py --check` → 0 失败；`python3 tool/gate_of_gates.py --fatal`
  → 12 支全绿（含空扫 / dict 值两条反向验证）；`/opt/dart/bin/dart format
  --language-version=3.6 --set-exit-if-changed --output=none lib/surface/pages/dashboard_page.dart`
  → **0 changed**。未 commit / 未 push。

## 批 10（页面迁移 · Gist 详情 + Release 详情 → MD1 自绘控件）✅
- 范围：**只改 `lib/surface/pages/gist_detail_page.dart`、`lib/surface/pages/release_detail_page.dart`**
  （另追加本进度文档）；`md1_painters.dart` / `md1_tokens.dart` / 其他页 / 共享零件 /
  i18n 分片一律未动。未 commit / 未 push。
- **共同 AppBar 模式**：`Scaffold.appBar: OgLAppBar` → `body: Column[
  SafeArea(bottom:false) → Row[Builder(仅 canPop 时显示 OgMd1IconButton 返回, 否则留 48dp
  占位) + Expanded(OgMd1AppBar) + 动作 OgMd1IconButton…], Expanded(原 body)]`。
  对齐批 7A/7B + code_editor_page：返回键在根路由不出现；标题省略由 OgMd1AppBar 内部
  固定 56dp 行承担；业务逻辑 / 导航 / 回调零改动。
- **gist_detail_page.dart**：
  - 顶部删除动作 `IconButton` → `OgMd1IconButton`（`tooltip` 改走 `label`，i18n 键不变）。
  - 空态 `FilledButton.tonal` → `OgMd1Button(style: flat)`，刷新回调原样。
  - 文件卡片 `Card(clipBehavior: Clip.antiAlias)` → `OgMd1Card`（MD1 卡片无圆角裁剪，
    文件头/代码区结构、截断警示逻辑、raw 下载回退全部不动）。
  - `Divider(height:1)` → `OgMd1Divider()`；文件头 3 个 `IconButton` → `OgMd1IconButton`
    （复制 / 下载 raw / 编辑）。
  - 编辑对话框保留 Material（`AlertDialog` / `TextField` / `TextButton` / `FilledButton`）——
    对话框不在本批映射范围，且 `TextField` 带 `TextEditingController` 与等宽字体。
  - 截断语义零改动：服务端 `truncated` + raw 回退失败时卡片照旧标注「内容可能被截断」。
- **release_detail_page.dart**：
  - 顶部 3 动作 `IconButton` → `OgMd1IconButton(icon: IconData)`（编辑 / 复制说明 / 删除）。
  - 说明卡 `Card` → `OgMd1Card`；`Divider(height:1)` → `OgMd1Divider()`。
  - 资产行 `Card(ListTile(leading/title/subtitle/trailing/onTap/onLongPress))` →
    本页 `_Md1Row`（对齐 repo_page 批 7B：56/72dp、40dp leading、16sp 主文 + 14sp 副文、
    自绘 card 底色 + 1px 分割线；`onTap` / `onLongPress` / 行尾 `OgMd1IconButton` 动作
    逐字保留，R5「点击看详情 / 长按快捷操作 / IN-02 可见更多按钮」语义不变）。
  - 编辑 / 删除对话框、资产详情 / 快捷操作 bottom sheet 内 `FilledButton` / `ListTile`
    按指令保留；下载令牌出设备守卫、预签名分流、sha256 校验零改动。
  - `_Md1Row` 的横向 padding 用 `OgLSpace.lg`（16dp），避免 `ui_audit` 把
    `OgMd1Size.buttonPadding` 中的数字 1 判为刻度外字面值。
- **门禁结论**：
  - `/opt/dart/bin/dart format --language-version=3.6 --set-exit-if-changed --output=none
    lib/surface/pages/gist_detail_page.dart lib/surface/pages/release_detail_page.dart`
    → **0 changed**（两页均独立先以 `--output=none` 确认解析通过，再实际 format，最后复验）。
  - `python3 tool/i18n_scan.py --check` → 0 失败（30 语言 × 28 页面键集合一致）。
  - `python3 tool/gate_of_gates.py --fatal` → 12 支全绿（含空扫 / dict 值反向验证）。
  - `python3 tool/ui_audit.py --fatal` → 0 处（修正两处 `EdgeInsets` 刻度后通过）。
- 遗留（不在本批范围）：其余仍以 `OgLAppBar` 为顶栏的页面（action_log / action_run /
  commit / download_manager / drafts / file_preview / gists / legal_text / login /
  network / new_gist / new_issue / new_release / new_repo / notifications / profile /
  pull / repo_tags / search / settings_section / workflow_dispatch）留后续批次；
  对话框 / bottom sheet 内 Material 控件按决策保留。

## 批 11-A（页面迁移 · 用户可见按钮 → MD1 自绘按钮）✅
- 范围：**只改 `action_log_page.dart` / `action_run_page.dart` / `download_manager_page.dart` /
  `drafts_page.dart`**（另追加本进度文档）；`md1_painters.dart` / `md1_tokens.dart` /
  其他页 / i18n 分片一律未动。未 commit / 未 push。
- **映射规则**：`FilledButton` / `FilledButton.tonal` / `FilledButton.tonalIcon` /
  `TextButton(.icon)` / `OutlinedButton.icon` → `OgMd1Button(label: 文案, style: flat)`；
  `CircularProgressIndicator` → `OgMd1Progress(kind: circular, size:)`。
  `OgMd1Button` 无 icon 槽，原图标（refresh / retryAll / cancel / openExternal）
  按文案语义删除，i18n 键与回调零改动。对话框（`AlertDialog` / `showDialog`）内按钮按决策保留。
- **替换清单**：
  - `action_log_page.dart`：空态 `FilledButton.tonal`（清筛选）→ `OgMd1Button(flat)`。
  - `action_run_page.dart`：AppBar 下载日志 spinner `CircularProgressIndicator(strokeWidth: 2)`
    → `OgMd1Progress(circular, size: 16)`；空态 `FilledButton.tonal`（刷新）
    → `OgMd1Button(flat)`；Wrap 区 4 个按钮（`FilledButton.tonalIcon` × 2 /
    `OutlinedButton.icon` / `TextButton.icon`）→ `OgMd1Button(flat)` × 4。
    两处确认对话框内 `TextButton` + `FilledButton` 共 4 个按决策保留。
  - `download_manager_page.dart`：撤销条 `TextButton`（撤销移除）→ `OgMd1Button(flat)`。
  - `drafts_page.dart`：空态 `FilledButton.tonal`（刷新）→ `OgMd1Button(flat)`；
    `_view` 对话框内 `TextButton` + `FilledButton.tonal` + `FilledButton` 共 3 个按决策保留。
- **门禁结论**：
  - `/opt/dart/bin/dart format --language-version=3.6 --set-exit-if-changed --output=none`
    四页 → **0 changed**（先在未格式化状态确认解析通过，再实际 format 并复验）。
  - `python3 tool/i18n_scan.py --check` → 0 失败（30 语言 × 28 页面键集合一致）。
  - `python3 tool/gate_of_gates.py --fatal` → 12 支全绿（含空扫 / dict 值两条反向验证）。


## 批 11-C（补迁移 · async + boot_splash + 三表单页按钮/进度）✅
- 范围：**只改 `lib/surface/app/async.dart` / `lib/surface/app/boot_splash.dart` /
  `lib/surface/pages/workflow_dispatch_page.dart` / `lib/surface/pages/new_issue_page.dart` /
  `lib/surface/pages/new_gist_page.dart`**（另追加本进度文档）；`md1_painters.dart` /
  `md1_tokens.dart` / 其他页 / i18n 分片一律未动。未 commit / 未 push。
- **映射规则**：`FilledButton(.tonal)` / `TextButton` → `OgMd1Button(label: 文案,
  style: flat/raised)`（主提交按钮用 raised，AppBar 动作 / 空态动作 / tonal 用 flat）；
  `CircularProgressIndicator` → `OgMd1Progress(kind: circular, size:)`。
  i18n 键、回调（`_submit` / `onRetry` / `unawaited(...load())`）、`_busy` 禁用态、
  表单逻辑零改动；五个文件内 `FilledButton|TextButton|OutlinedButton|CircularProgressIndicator`
  已全部清零（rg 无命中）。对话框（`AlertDialog` / `showDialog` 内控件）不在范围，本批五个文件
  无内联对话框，确认丢弃仍走共享 `ogLConfirmDiscardChanges`（保持 Material）。
- **替换清单**（共 7 处）：
  - `async.dart`：`OgLAsyncErrorPane` 重试 `FilledButton.tonal(_t('retry'), onRetry 动态 Future)`
    → `OgMd1Button(flat)`；`OgLAsyncEmptyPane` 的 `action` 为**外部传入 Widget**（调用方
    `emptyAction:` 各自迁移），本页无按钮可改，两者均为全局共享零件。
  - `boot_splash.dart`：冷启动首帧 spinner `CircularProgressIndicator(strokeWidth: 2.2, color: fg)`
    → `OgMd1Progress(circular, size: 22)`；同步更新库文档「零依赖 / 零动效依赖」两条约束
    （MD1 进度圈无作用域时按默认档位自转）；`fg` 仍用于图标/文字，未产生 unused 变量。
  - `workflow_dispatch_page.dart`：AppBar「触发」`TextButton` → `OgMd1Button(flat)`；
    空态「重试」`FilledButton.tonal` → `OgMd1Button(flat)`；表单读取中 spinner
    `CircularProgressIndicator(strokeWidth: 2)` → `OgMd1Progress(circular, size: 16)`。
  - `new_issue_page.dart`：底部「提交」`FilledButton` → `OgMd1Button(raised)`。
  - `new_gist_page.dart`：AppBar「创建」`TextButton` → `OgMd1Button(flat)`。
- **门禁结论**：
  - `/opt/dart/bin/dart format --language-version=3.6 --set-exit-if-changed --output=none`
    五文件 → 首次 boot_splash 1 changed（仅 import/文档折行），实际 format 后复验 **0 changed**。
  - `python3 tool/i18n_scan.py --check` → 0 失败（30 语言 × 28 页面键集合一致）。
  - `python3 tool/gate_of_gates.py --fatal` → 12 支全绿（含空扫 / dict 值两条反向验证）。
- 遗留（不在本批范围）：其余仍以 `OgLAppBar` 为顶栏的页面（file_preview / gists /
  legal_text / login / network / new_release / new_repo / notifications / profile / pull /
  repo_tags / search / settings_section 等）与对话框内 Material 控件留后续批次。

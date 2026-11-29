# MD1 完全重写 · 进度报告

> 文档戳：更新时间 **2026-11-28 19:30:00 (Asia/Shanghai)** · 基线版本 `235d4a6` · 规范 docs/MD1_REWRITE_SPEC.md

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

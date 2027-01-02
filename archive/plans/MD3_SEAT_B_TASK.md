# MD3 页面迁移席 B · 首页 dashboard_page.dart

你是 OGL（/root/OhGithubLost）MD3 页面迁移席 B。铁律：禁读 Flutter SDK（/root/flutter、/opt/flutter、pub 缓存源码）；层级 0 违规；代码没写完不提交；改完立即跑门禁。

基座已就绪：MD3 theme（v15 体系）、OgLGlassContainer（lib/surface/widgets/og_l_glass.dart：BackdropFilter blur20+半透明+1px 高光描边）、OgLRadius.cIos=16/iosSheet=20、玻璃色令牌 kOgLGlassDark/Light/Border、OgLSemanticColors.light/dark。

设计权威（先读）：docs/DESIGN_CONSTITUTION.md、archive/audits/HIG_AUDIT.md（GAP-01 大标题收缩/GAP-03 底栏玻璃）、archive/audits/DESIGN_DIRECTION.md（Dashboard 锚点=Large Title+玻璃摘要条）。

任务：dashboard_page.dart（25 处 OgMd1 残留）迁回 MD3+HIG：
1. AppBar：OgMd1AppBar → OgLAppBar + **Large Title 收缩**（HIG GAP-01：CustomScrollView+SliverAppBar.large 或等价实现；ScrollAware 靠边 FAB 保留——品牌交互）
2. 底部导航：包 OgLGlassContainer（磨砂玻璃底栏，HIG GAP-03，内容 peek through）
3. 列表行：_Md1RepoRow → MD3 ListTile/theme 组件（inset 分隔线）
4. FAB：OgMd1Button 自绘圆 → Material FloatingActionButton.extended（ScrollAwareAction 包裹保留）
5. Badge/IconButton/Divider/Button → MD3 对应（Badge 恢复 Material Badge）
6. Dynamic Type：文字全部 textTheme 派生，禁 OgMd1Type——GAP-13
7. 玻璃仅 AppBar+底栏两处，内容层保持不透明（宪法禁止玻璃扩散）
8. OgMd1 引用清零后删 md1 import；i18n 键/业务回调/导航零改动

每步完成立即跑：/opt/dart/bin/dart format --language-version 3.6 lib/surface/pages/dashboard_page.dart（0 changed）+ python3 tool/i18n_scan.py --check + python3 tool/layer_audit.py --fatal。全部完成：python3 tool/gate_of_gates.py --fatal 全绿 → git add dashboard_page.dart 与进度文档 → git commit -m "feat(md3): 首页迁移——Large Title+玻璃底栏+ScrollAware FAB"（不 push）。

绝不半成品——修不完只提交完成部分。报告：替换数、门禁结果、提交哈希。

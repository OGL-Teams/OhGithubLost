# MD3 Seat C Task — repo_page.dart 前段改造

## 范围
只改 `lib/surface/pages/repo_page.dart` 的**前段**：
1. AppBar 区：OgMd1AppBar/IconButton/Badge/_Md1MenuAction → OgLAppBar + MD3 组件
2. 分支条：_Md1Row → ListTile（56dp，surfaceContainerHighest 底色）
3. TabBar：Builder hack → DefaultTabController 原生 TabBar
4. _pagedBody：OgMd1Divider/Progress → MD3

## 铁律
- 不动各标签页内部的 _Md1Row（下一段任务）
- 禁读 Flutter SDK
- 只允许 `dart format` + `python3 tool/*` 门禁验证
- 改完立即 format + i18n_scan + layer_audit，全绿后 git commit（不 push）
- 不做半成品：前段完成即提交，标签页段留给下一棒

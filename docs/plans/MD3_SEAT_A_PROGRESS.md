L3 展示级 · 设置页迁移进度文档（MD3 席 A）。

## 状态
- settings_page.dart：已迁移完成（OgMd1 引用清零）。
- about_page.dart：已迁移完成（OgMd1 引用清零）。

## 落地内容
- AppBar：OgMd1AppBar → OgLAppBar（MD3 版），玻璃语义随基座。
- 分组：HIG inset grouped —— OgLSettingsInsetGroup（分组卡圆角 OgLRadius.cIos=16、组间留白 OgLSpace.lg、分隔线 inset 自 leading 后起）。
- 行型：_Md1Row/_Md1SwitchRow/_Md1ChoiceRow/_Md1ActionRow/_Md1DangerCard 全部替换为 MD3 组件（ListTile/SwitchListTile/Switch + OgLSemanticColors 语义色）。
- Dynamic Type：字号一律 textTheme 派生（GAP-13），不再引用 OgMd1Type。
- 玻璃仅 AppBar 一处；分组卡不透明（surfaceContainer），遵守宪法玻璃三处白名单。
- i18n 键 / 业务回调 / 导航零改动。

## 门禁
- dart format：0 changed。
- i18n_scan --check / layer_audit --fatal / gate_of_gates --fatal：全绿。

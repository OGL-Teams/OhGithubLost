/// L3 视觉层 · 窗口宽度断点（严格对齐 Material 3 Window Size Class）。
///
/// MD3 规范的五档窗口尺寸类：
/// | 档 | 宽度 (dp) | 典型设备 | 导航形态 |
/// |---|---|---|---|
/// | compact | < 600 | 手机竖屏 | NavigationBar（底部） |
/// | medium | 600–839 | 平板竖屏 / 折叠屏 | NavigationRail（底部图标） |
/// | expanded | 840–1199 | 平板横屏 / 小桌面 | NavigationRail（带标签） |
/// | large | 1200–1599 | 桌面 | NavigationRail（展开） |
/// | extra-large | ≥1600 | 超宽屏 | NavigationRail（展开 + 多栏） |
///
/// 本项目按需用 compact / medium / expanded / large 四档；1600 保留为
/// 「超宽屏多栏布局」的触发点。
abstract final class OgLWindowWidths {
  /// compact 上界：<600 为手机档（NavigationBar 底栏）。
  static const double compact = 600;

  /// medium 下界：≥600 进入平板档（导航轨）。
  static const double medium = 600;

  /// expanded 下界：≥840 进入展开档（导航轨带标签）。
  static const double expanded = 840;

  /// large 下界：≥1200 进入大屏档（导航轨展开标签）。
  static const double large = 1200;

  /// extra-large 下界：≥1600 进入超宽屏档（多栏布局）。
  static const double extraLarge = 1600;

  /// 内容限宽：宽屏一级页内容最大宽度（medium 档阅读宽度）。
  static const double contentMax = 720;

  /// 表单限宽：新建类表单在宽屏下的最大内容宽度（避免整行拉到 844dp）。
  static const double formMax = 560;
}

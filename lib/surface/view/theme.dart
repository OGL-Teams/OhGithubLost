/// L3 展示级 · 主题编译（Material 3 + **组件级设计令牌**）。
///
/// ## 为什么这里要写这么多
/// 此前本文件只有 73 行，`buildOgLTheme()` 只设置 `useMaterial3` / `colorScheme` /
/// `visualDensity` 三项 —— 所有组件（卡片、对话框、底部弹层、SnackBar、
/// 按钮、输入框、Chip、分割线、列表项）的**形状 / 内边距 / 高度 / 字号**
/// 全部沿用 Material 默认值。页面一旦偏离默认，就只能就地硬编码，
/// 于是演化出「卡片比弹层还方」「同一角色按钮两处圆角不同」这类问题。
///
/// 现在的原则：
/// 1. **组件级默认值集中在这里定义**，页面不再需要写 `shape` / `padding` / `fontSize`；
/// 2. 页面要偏离时，**改这里而不是改页面**（一处改动全站生效）；
/// 3. 颜色一律走 [ColorScheme] 或 [OgLSemanticColors]，页面不写字面色值。
///
/// ## 令牌来源
/// 圆角来自 [OgLRadius]（xs/sm/md/lg/xl/pill），间距来自 [OgLSpace]
/// （4/8/12/16/24/32/48/64）。两者是**唯二**的几何刻度来源。
library;

import 'package:flutter/material.dart';

import '../core/i18n/og_l_i18n.dart';
import './tokens/og_l_radius.dart';
import './tokens/og_l_space.dart';

/// 品牌种子色（GitHub 蓝）。
/// 等宽字体族（自包含打包 Ubuntu Mono；Linux 无默认等宽映射，
/// 三桌面平台观感一致）。全部代码 / 日志 / 文件名场景使用。
const String kOglMonoFamily = 'OgLMono';

const Color kOgLSeedColor = Color(0xFF0969DA);

/// 启动失败兜底主题的种子色（明确的"出错了"信号色）。
const Color kOgLErrorSeedColor = Color(0xFFB3261E);

/// 可选主题色（id → 颜色 + 展示名）。
///
/// 集中在此，设置页只按 id 取用；`settings.dart` 只存 id，
/// 不依赖 Flutter —— 保持数据层与展示层解耦。
const Map<String, Color> kOgLSeedColors = <String, Color>{
  'github': kOgLSeedColor,
  'ocean': Color(0xFF0B6E99),
  'forest': Color(0xFF2E7D32),
  'grape': Color(0xFF7B3FE4),
  'sunset': Color(0xFFE06C00),
  'rose': Color(0xFFC2185B),
  'slate': Color(0xFF546E7A),
};

/// 主题色展示名（id → `common` 分片键）。
const Map<String, String> kOgLSeedColorLabelKeys = <String, String>{
  'github': 'seedGithub',
  'ocean': 'seedOcean',
  'forest': 'seedForest',
  'grape': 'seedGrape',
  'sunset': 'seedSunset',
  'rose': 'seedRose',
  'slate': 'seedSlate',
};

/// 按 id 取主题色展示名（未知 id 回落品牌色名）。
String ogLSeedColorLabel(String id) => OgLI18n.instance.t(
      'common',
      kOgLSeedColorLabelKeys[id] ?? 'seedGithub',
    );

/// 按 id 取主题色（未知 id 回落品牌色）。
Color ogLSeedColorOf(String id) => kOgLSeedColors[id] ?? kOgLSeedColor;

/// 界面密度（`compact` → 更紧凑）。
VisualDensity ogLDensityOf(String id) =>
    id == 'compact' ? VisualDensity.compact : VisualDensity.standard;

/// 语义色（Material 3 的 [ColorScheme] 只有 error，没有成功 / 警告 / 信息）。
///
/// 通过 [ThemeExtension] 挂到主题上，页面用
/// `Theme.of(context).extension<OgLSemanticColors>()!` 取用，
/// **不再**写 `Colors.green` / `Colors.orange` 这类字面色。
@immutable
class OgLSemanticColors extends ThemeExtension<OgLSemanticColors> {
  /// 创建语义色集合。
  const OgLSemanticColors({
    required this.success,
    required this.onSuccess,
    required this.warning,
    required this.onWarning,
    required this.info,
    required this.onInfo,
    required this.outlineVariantStrong,
  });

  /// 亮色语义色：success/warning/info 与其 on* 前景逐对 ≥4.5:1。
  static const OgLSemanticColors light = OgLSemanticColors(
    // ★ v2 对比度双档：浅色档语义色需在 surfaceContainerHighest(#E2E2E9) 上
    //   仍达 4.5:1（此前 #1A7F37/#9A6700 只有 3.78–3.94，被对比度门禁漏掉）。
    success: Color(0xFF116329),
    onSuccess: Colors.white,
    warning: Color(0xFF7D4E00),
    // 配白字 4.87:1（≥AA）。原 #1F2328 只有 3.25:1，不达标。
    onWarning: Colors.white,
    info: Color(0xFF0550AE),
    onInfo: Colors.white,
    outlineVariantStrong: Color(0xFF6B6A71),
  );

  /// 暗色语义色：on* 用 #121212（深底白字在强调色上会掉到 4.5 以下）。
  static const OgLSemanticColors dark = OgLSemanticColors(
    success: Color(0xFF3FB950),
    onSuccess: Color(0xFF121212),
    warning: Color(0xFFD29922),
    onWarning: Color(0xFF121212),
    info: Color(0xFF58A6FF),
    onInfo: Color(0xFF121212),
    outlineVariantStrong: Color(0xFF7F7E85),
  );

  /// 成功。
  final Color success;

  /// 成功色的前景色。
  final Color onSuccess;

  /// 警告。
  final Color warning;

  /// 警告色的前景色。
  final Color onWarning;

  /// 信息。
  final Color info;

  /// 信息色的前景色。
  final Color onInfo;

  /// 强描边色：分割线 / 卡片 / Chip / 输入框 / 分段控件的可见边界。
  ///
  /// [ColorScheme.outlineVariant] 对各级 surface 仅 1.3–2.0:1，形同虚设；
  /// 本色按 WCAG 2.1 校准，对 surface → surfaceContainerHighest 明暗各级
  /// 均 ≥3:1；页面取用走
  /// `Theme.of(context).extension<OgLSemanticColors>()!.outlineVariantStrong`。
  final Color outlineVariantStrong;

  static const Color lightOutlineVariantStrong = Color(0xFF6B6A71);
  static const Color darkOutlineVariantStrong = Color(0xFF7F7E85);

  @override
  OgLSemanticColors copyWith({
    Color? success,
    Color? onSuccess,
    Color? warning,
    Color? onWarning,
    Color? info,
    Color? onInfo,
    Color? outlineVariantStrong,
  }) =>
      OgLSemanticColors(
        success: success ?? this.success,
        onSuccess: onSuccess ?? this.onSuccess,
        warning: warning ?? this.warning,
        onWarning: onWarning ?? this.onWarning,
        info: info ?? this.info,
        onInfo: onInfo ?? this.onInfo,
        outlineVariantStrong: outlineVariantStrong ?? this.outlineVariantStrong,
      );

  @override
  OgLSemanticColors lerp(ThemeExtension<OgLSemanticColors>? other, double t) {
    if (other is! OgLSemanticColors) {
      return this;
    }
    return OgLSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      info: Color.lerp(info, other.info, t)!,
      onInfo: Color.lerp(onInfo, other.onInfo, t)!,
      outlineVariantStrong:
          Color.lerp(outlineVariantStrong, other.outlineVariantStrong, t)!,
    );
  }
}

/// 按明暗 + 主题色 + 密度编译主题。
///
/// 除 `ColorScheme` 外，这里**显式定义**十四类组件的形状 / 内边距 / 高度：
/// 卡片、对话框、底部弹层、SnackBar、应用栏、导航栏、列表项、分割线、
/// Chip、输入框、FilledButton、TextButton、OutlinedButton、IconButton。
///
/// [overrideScheme] 传入系统动态配色（Android 12+ Material You）时，
/// 整个 [ColorScheme] 用它替换 `fromSeed` 结果——组件主题全部照常生效，
/// 只是配色来源换成系统壁纸动态取色（MD3 dynamic color）。
ThemeData buildOgLTheme(
  Brightness brightness, {
  Color seedColor = kOgLSeedColor,
  VisualDensity density = VisualDensity.standard,
  ColorScheme? overrideScheme,
}) {
  // ★ 动态配色（overrideScheme）的明暗必须与 [brightness] 一致：两者拼进
  //   同一个 ThemeData（textTheme/semantic 按 brightness，底色按 scheme），
  //   不一致会出现浅底 + 白字不可读。不一致时回落 fromSeed 并留痕。
  final bool schemeMatches =
      overrideScheme == null || overrideScheme.brightness == brightness;
  final ColorScheme scheme = (schemeMatches ? overrideScheme : null) ??
      ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: brightness,
      );

  // ★ MD3 形状档映射（严格对齐 m3 规范 · Component Shape Mapping）：
  //   Snackbar → extra-small(4) · Chips / Text fields / Menus → small(8)
  //   Cards → medium(12) · FAB / Extended FAB / Nav drawer → large(16)
  //   Dialogs / Bottom sheets / Side sheets → extra-large(28)
  //   Buttons / Icon button / Search bar / Badge → full（pill）
  final RoundedRectangleBorder shapeXs = RoundedRectangleBorder(
    borderRadius: OgLRadius.cXs,
  );
  final RoundedRectangleBorder shapeSm = RoundedRectangleBorder(
    borderRadius: OgLRadius.cSm,
  );
  // ★ v29 UI 分级：卡片 = `OgLRadius.cMd`(12)（见 `docs/UI_GRADING.md` §3、
  //   设计宪法 §三之二）。此前 Card 默认取 lg(16)，全站 54 处卡片与宪法
  //   冲突；本轮卡片已归位 cMd，主题默认值也同步到 md。
  //   （原 `shapeLg` 已无使用点，按「死代码不留」删除；需要 16 的地方直接
  //   写 `RoundedRectangleBorder(borderRadius: OgLRadius.cLg)`。）
  final RoundedRectangleBorder shapeMd = RoundedRectangleBorder(
    borderRadius: OgLRadius.cMd,
  );
  final RoundedRectangleBorder shapeDialog = RoundedRectangleBorder(
    borderRadius: OgLRadius.cXl,
  );
  final RoundedRectangleBorder shapePill = RoundedRectangleBorder(
    borderRadius: OgLRadius.cPill,
  );

  // ★ MD3 Typography：组件主题字号一律从 textTheme 派生（audit Fix #1），
  //   不写裸 fontSize —— 主题字体缩放调整时全站联动。
  //   映射：对话框标题=titleLarge、正文=bodyMedium；应用栏=titleLarge；
  //   SnackBar=bodyMedium；导航栏标签=labelMedium；Chip=labelSmall；
  //   按钮=labelLarge（M3 规范值）。
  final TextTheme baseTt = ThemeData(brightness: brightness).textTheme;
  // 国际通行字阶：标题收紧字距并加 600 字重；正文统一 1.45 行高；
  // label 轻微正字距（小字号可读性）。组件主题全部从这份 tt 派生。
  final TextTheme tt = baseTt.copyWith(
    titleLarge: baseTt.titleLarge?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      height: 1.25,
    ),
    titleMedium: baseTt.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
      height: 1.3,
    ),
    titleSmall: baseTt.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
      height: 1.3,
    ),
    bodyLarge: baseTt.bodyLarge?.copyWith(height: 1.45),
    bodyMedium: baseTt.bodyMedium?.copyWith(height: 1.45),
    bodySmall: baseTt.bodySmall?.copyWith(height: 1.35, letterSpacing: 0.1),
    labelLarge: baseTt.labelLarge?.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
    ),
    labelMedium: baseTt.labelMedium?.copyWith(
      fontWeight: FontWeight.w500,
      letterSpacing: 0.2,
    ),
    labelSmall: baseTt.labelSmall?.copyWith(
      fontWeight: FontWeight.w500,
      letterSpacing: 0.3,
    ),
  );

  // 触摸目标下限：48×48（MD3 / WCAG 2.1 推荐，audit Recommended Fix #3）。
  const Size minTouch = Size(48, 48);
  const Size minButton = Size(64, 48);

  // 强描边：outlineVariant 对任意底色仅 1.3–2.0:1，需按 WCAG 校准的
  // outlineVariantStrong（明/暗分档）承担所有边界角色；页面取用同一 token。
  final Color outlineStrong = brightness == Brightness.dark
      ? OgLSemanticColors.darkOutlineVariantStrong
      : OgLSemanticColors.lightOutlineVariantStrong;
  final Color shadow12 = scheme.shadow.withValues(alpha: 0.12);

  return ThemeData(
    textTheme: tt,
    useMaterial3: true,
    colorScheme: scheme.copyWith(shadow: shadow12),
    scaffoldBackgroundColor: scheme.surface,
    shadowColor: shadow12,
    visualDensity: density,
    extensions: <ThemeExtension<dynamic>>[
      // ★ 单一事实源：此前这里另写了一套 success/warning/info（warning
      //   #B26A00 配白字 4.24:1，不达 AA），与静态 light/dark（3.25:1）
      //   互相矛盾 —— 同一"警告"语义在两处颜色不同。统一引用静态常量。
      brightness == Brightness.dark
          ? OgLSemanticColors.dark
          : OgLSemanticColors.light,
    ],

    // ── 卡片 ────────────────────────────────────────────────────────────
    // Material 3 靠 tonal elevation 而非投影：色阶 + 描边 + 轻投影。
    // 卡片底色 surfaceContainer（对 scaffold surface 明确深一档）+ 强描边
    // + elevation 1，使卡片真正"接地"而非与页面同色漂浮。
    // ★ MD3 Card 变体：采用 **filled**（无边框、elevation 0）。层级由色调
    //   表达而非阴影——这是 MD3 的核心。
    // ★ v30 批6-B（V-18/V-19）：
    //   底色改用 surfaceContainerLow —— 卡片的**内块**（OgLTonalIcon 中性底
    //   / primaryContainer / errorContainer）才是 surfaceContainerHighest；
    //   层级必须是「卡片 < 块」两步，卡片用 Highest 会让图标方块融进卡片底。
    //   margin 归零 —— 间距由父 Column / separatorBuilder 给；主题自带
    //   水平 lg 会在已有 16 页边距的页面里叠成 32dp 双缩进，且卡左缘与
    //   同页分隔线左缘对不齐（V-19）。
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      shape: shapeMd,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
    ),

    // ── 对话框 ──────────────────────────────────────────────────────────
    dialogTheme: DialogThemeData(
      shape: shapeDialog,
      elevation: 3,
      backgroundColor: scheme.surfaceContainerHighest,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.xl,
        vertical: OgLSpace.xl,
      ),
      titleTextStyle: tt.titleLarge?.copyWith(
        // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
        height: 1.3,
      ),
      contentTextStyle: tt.bodyMedium?.copyWith(
        // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
        color: scheme.onSurfaceVariant,
        height: 1.5,
      ),
    ),

    // ── 底部弹层 ────────────────────────────────────────────────────────
    bottomSheetTheme: BottomSheetThemeData(
      shape: const RoundedRectangleBorder(
        borderRadius: OgLRadius.verticalTopSheet,
      ),
      elevation: 1,
      backgroundColor: scheme.surfaceContainerHigh,
      showDragHandle: true,
      dragHandleColor: outlineStrong,
      clipBehavior: Clip.antiAlias,
    ),

    // ── SnackBar ────────────────────────────────────────────────────────
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shapeXs,
      elevation: 3,
      backgroundColor: brightness == Brightness.dark
          ? scheme.surfaceContainerHighest
          : scheme.inverseSurface,
      contentTextStyle: tt.bodyMedium?.copyWith(
        // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
        color: brightness == Brightness.dark
            ? scheme.onSurface
            : scheme.onInverseSurface,
        height: 1.4,
      ),
      insetPadding: const EdgeInsets.all(OgLSpace.md),
      // 暗色底色为 surfaceContainerHighest（亮档），inversePrimary 仅 1.9:1；
      // 用 onSurface 达 9.5:1。浅色底色 inverseSurface 则沿用 inversePrimary。
      actionTextColor: brightness == Brightness.dark
          ? scheme.onSurface
          : scheme.inversePrimary,
    ),

    // ── 应用栏 ──────────────────────────────────────────────────────────
    // ★ AppBar 与内容分层：底色用 surfaceContainerLow，滚动时
    //   scrolledUnderElevation=2 由 MD3 原生接管色阶显形（OgLAppBar 的连续
    //   渐变叠加其上），任何页面滚动态都出现可感知顶栏边界。
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 2,
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: tt.titleLarge?.copyWith(
        // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
    ),

    // ── 导航栏 ──────────────────────────────────────────────────────────
    navigationBarTheme: NavigationBarThemeData(
      height: 80,
      elevation: 0,
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      // 选中态用品牌色（primaryContainer 药丸 + onPrimaryContainer 图标）：
      // 此前走默认 secondaryContainer 且底色同阶，选中项几乎看不出来。
      indicatorColor: scheme.primaryContainer,
      iconTheme: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
        return IconThemeData(
          color: states.contains(WidgetState.selected)
              ? scheme.onPrimaryContainer
              : scheme.onSurfaceVariant,
        );
      }),
      labelTextStyle:
          WidgetStateProperty.resolveWith((Set<WidgetState> states) {
        return TextStyle(
          // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
          fontSize: (tt.labelMedium?.fontSize ?? 12),
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? scheme.onPrimaryContainer
              : scheme.onSurfaceVariant,
        );
      }),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),

    // ── 导航栏（宽屏 Rail）───────────────────────────────────────────────
    // 与 navigationBarTheme 同语言：轨面用 surfaceContainerLow 与页面分层，
    // 选中态 primaryContainer 药丸 + onPrimaryContainer 图标/标签。
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.primaryContainer,
      elevation: 0,
      labelType: NavigationRailLabelType.all,
      selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      selectedLabelTextStyle: TextStyle(color: scheme.onPrimaryContainer),
      unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),

    // ── 列表项 ──────────────────────────────────────────────────────────
    // ★ MD3：列表项**不设圆角**（level 0 elevation，形状归容器）——
    //   行是连续的，容器才分节。
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.lg,
        vertical: OgLSpace.xxs,
      ),
      minVerticalPadding: OgLSpace.sm,
      horizontalTitleGap: OgLSpace.md,
      iconColor: scheme.onSurfaceVariant,
      // 选中行给主题色反馈（此前 selected 无任何视觉差异）。
      selectedColor: scheme.primary,
      selectedTileColor: scheme.primaryContainer,
    ),

    // ── 分割线 ──────────────────────────────────────────────────────────
    dividerTheme: DividerThemeData(
      thickness: 1,
      space: 1,
      color: outlineStrong,
    ),

    // ── Chip ────────────────────────────────────────────────────────────
    chipTheme: ChipThemeData(
      shape: shapeSm,
      backgroundColor: scheme.surfaceContainerHigh,
      selectedColor: scheme.secondaryContainer,
      showCheckmark: false,
      side: BorderSide(color: outlineStrong),
      padding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.sm,
        vertical: OgLSpace.xxs,
      ),
      labelStyle: tt.labelSmall?.copyWith(
        // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
        color: scheme.onSurfaceVariant,
        fontWeight: FontWeight.w500,
      ),
    ),

    // ── 浮动操作按钮（MD3：FAB / Extended FAB 形状为 large 16）──────
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      elevation: 3,
      focusElevation: 3,
      hoverElevation: 4,
      highlightElevation: 3,
      shape: RoundedRectangleBorder(borderRadius: OgLRadius.cLg),
    ),

    // ── 页面转场不在这里设 ──────────────────────────────────────────
    // 转场只由 `SurfaceBridge.themeFor` 里的 `OgLMotion.pageTransitions(level)`
    // 产出（按动效档位给时长/曲线/窗口，并遵守「减少动效」）。此前这里另写了
    // 一份静态 FadeForwards/Cupertino 配置，与档位化转场是两套语言——
    // 删掉，避免「改这份却没生效」的影子配置。

    // ── Tab（仓库页 9 个标签）：短下划线 + 无整条分隔线 ───────────────
    tabBarTheme: TabBarThemeData(
      indicatorSize: TabBarIndicatorSize.label,
      // ★ v29 B7：标签内边距走令牌（此前只有 `repo_page` 一处显式写了同值，
      //   其余 TabBar 吃框架默认 16 —— 数值相同但来源不一致，属令牌漂移）。
      labelPadding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
      dividerColor: Colors.transparent,
      labelStyle: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      unselectedLabelStyle: tt.titleSmall,
      labelColor: scheme.primary,
      unselectedLabelColor: scheme.onSurfaceVariant,
    ),

    // ── 菜单（MD3：Menus 形状为 small 8）────────────────────────────
    menuTheme: MenuThemeData(
      style: MenuStyle(
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(borderRadius: OgLRadius.cSm),
        ),
      ),
    ),

    // ── 搜索栏（MD3：Search bar 形状为 full）────────────────────────
    searchBarTheme: SearchBarThemeData(
      backgroundColor: WidgetStatePropertyAll<Color>(
        scheme.surfaceContainerHigh,
      ),
      elevation: const WidgetStatePropertyAll<double>(0),
      side: WidgetStatePropertyAll<BorderSide>(
        BorderSide(color: scheme.outlineVariant),
      ),
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(borderRadius: OgLRadius.cPill),
      ),
      padding: const WidgetStatePropertyAll<EdgeInsets>(
        EdgeInsets.symmetric(horizontal: OgLSpace.md),
      ),
    ),

    // ── 分段控件（MD3：按钮类一律 full 形状）──────────────────────
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        // 从 textTheme 派生（字阶 + 字体族一起继承）；裸 TextStyle 会在
        // 测试字体/自定义字体下丢字形（实测渲染成实心块）。
        textStyle: WidgetStatePropertyAll<TextStyle>(
          (tt.labelLarge ?? const TextStyle())
              .copyWith(fontWeight: FontWeight.w500),
        ),
        // ★ v29 B6：此处原先把密度设成 compact 档，把分段控件从 48 削到
        //   40dp（命中区实削，违反 MD3 48dp 触控目标）。现走标准密度，并用
        //   显式 minimumSize 兜底高度 —— 段宽仍由内容决定（0 宽）。
        minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 48)),
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(borderRadius: OgLRadius.cPill),
        ),
        side: WidgetStatePropertyAll<BorderSide>(
          BorderSide(color: outlineStrong),
        ),
      ),
    ),

    // ── 输入框 ──────────────────────────────────────────────────────────
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      isDense: true,
      labelStyle: tt.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      floatingLabelStyle: tt.labelMedium?.copyWith(
        color: scheme.primary,
        fontWeight: FontWeight.w600,
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.md,
        vertical: OgLSpace.md,
      ),
      // MD3 填充式输入：默认无描边，靠色阶与聚焦态表达边界
      // （强描边留给按钮/选择器等真正需要边界的控件）。
      border: OutlineInputBorder(
        borderRadius: OgLRadius.cSm,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: OgLRadius.cSm,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: OgLRadius.cSm,
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: OgLRadius.cSm,
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: OgLRadius.cSm,
        borderSide: BorderSide(color: scheme.error, width: 1.5),
      ),
      hintStyle: tt.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
    ),

    // ── 按钮 ────────────────────────────────────────────────────────────
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shapePill,
        minimumSize: minButton,
        padding: const EdgeInsets.symmetric(horizontal: OgLSpace.xl),
        disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.60),
        disabledBackgroundColor: scheme.surfaceContainerHigh,
        textStyle: tt.labelLarge?.copyWith(
          // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: shapePill,
        minimumSize: minTouch,
        padding: const EdgeInsets.symmetric(horizontal: OgLSpace.md),
        disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.60),
        textStyle: tt.labelLarge?.copyWith(
          // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shapePill,
        minimumSize: minButton,
        padding: const EdgeInsets.symmetric(horizontal: OgLSpace.xl),
        side: BorderSide(color: scheme.outline),
        disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.60),
        textStyle: tt.labelLarge?.copyWith(
          // fontFamily 不覆写：UI 控件保持平台字体（外观字体只管正文阅读）。
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: minTouch,
        iconSize: OgLIconSize.xl,
        disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.60),
        // MD3：Icon button 形状为 full（圆形）。
        shape: shapePill,
      ),
    ),
  );
}

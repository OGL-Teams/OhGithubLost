/// L3 展示级 · 加载占位（骨架）统一体系。
///
/// ## 为什么有它
/// 此前全站骨架只有一套「leading 块 + 两条灰条」，填充是 `onSurface` 14%、
/// 无圆角层次、行高 48 与真实 `OgLListRow`（72 / 56）对不上 —— 加载态与数据态
/// 之间"跳一下"，观感也停在几年前。本文件把骨架收敛为一套**与真实内容同形**的
/// 基础件：圆角块 [OgLSkeletonBox] + 四个变体（列表行 / 卡片 / 段落 / 瀑布流），
/// 页面只挑变体、不自己拼块。
///
/// ## 规格（唯一权威：`docs/UI_GRADING.md` §加载占位（骨架））
/// - **填充**：`ogLSkeletonFill` —— 亮色 `surfaceContainerHighest`；暗色在其上
///   叠 4% `onSurface` 略提亮一档（否则暗色里与底板几乎同色）。**不硬编码颜色**、
///   不描边、不发光（骨架是低对比占位，不是空输入框）。
/// - **圆角**：容器 / leading 方块 `OgLRadius.cMd`；文字条 `OgLRadius.cPill`；
///   头像位 `OgLRadius.cPill`；小图标位 `OgLRadius.cXs`。
/// - **行高**：对齐真实行型 —— 有副标题 72、无副标题 56、仓库行 76；左右 `lg`。
/// - **条长比例**：标题条 0.62、副标题条 0.38（正文段落见 [OgLSkeletonParagraph]）。
/// - **动效**：[OgLSkeletonPulse] 的「呼吸」（透明度 0.6 ↔ 1）。走 `OgLAnim`
///   档位（`enabled` 为假 / 系统减少动效时**完全静态**，不建控制器）；外包
///   `RepaintBoundary`，只在骨架子树内重合成；**只含块、不含文字**，3.2× 字号
///   下不溢出。
library;

import 'package:flutter/material.dart';

import '../../core/i18n/og_l_i18n.dart';
import '../motion/animations.dart';
import '../tokens/og_l_radius.dart';
import '../tokens/og_l_space.dart';

/// 取 `shell` 分片文案（骨架整块只播报一条「加载」）。
String _t(String key) => OgLI18n.instance.t('shell', key);

/// 骨架填充色（全站唯一来源）。
///
/// - 亮色：`surfaceContainerHighest`（比 surface 深一档的容器灰）；
/// - 暗色：在其上叠 4% `onSurface`（`withAlpha(10)`）略提亮 —— 暗色下
///   `surfaceContainerHighest` 与底板亮度差极小，骨架会"看不见"。
Color ogLSkeletonFill(BuildContext context) {
  final ColorScheme scheme = Theme.of(context).colorScheme;
  final Color base = scheme.surfaceContainerHighest;
  if (scheme.brightness != Brightness.dark) {
    return base;
  }
  return Color.alphaBlend(scheme.onSurface.withAlpha(10), base);
}

/// 骨架**呼吸**包裹：透明度 0.6 ↔ 1 的克制往返。
///
/// - `OgLAnim.enabled(context)` 为假（档位 0 / 系统「减少动效」）→ 直接返回
///   子件，**不创建控制器**，完全静态；
/// - 半周期 = `OgLAnim.slow(context) * 2`（往返 ≈ 0.6–1.6s）：呼吸是"等待感"
///   而不是"状态切换"，比 `OgLAnim.medium` 慢才不躁；
/// - 单一 `FadeTransition` + `RepaintBoundary`：每帧只重合成骨架这一层，不重绘
///   整页；骨架只在加载期间挂载，数据到达即随子树一起 dispose。
class OgLSkeletonPulse extends StatefulWidget {
  /// 创建。
  const OgLSkeletonPulse({required this.child, super.key});

  /// 被包裹的骨架内容。
  final Widget child;

  @override
  State<OgLSkeletonPulse> createState() => _OgLSkeletonPulseState();
}

/// 呼吸状态：用多 Ticker 版——运行中切「减少动效」会销毁控制器，再打开
/// 时要能新建（`SingleTickerProviderStateMixin` 一生只允许 createTicker 一次）。
class _OgLSkeletonPulseState extends State<OgLSkeletonPulse>
    with TickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _opacity;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool on = OgLAnim.enabled(context);
    if (on && _controller == null) {
      final AnimationController controller = AnimationController(
        vsync: this,
        duration: OgLAnim.slow(context) * 2,
      );
      _controller = controller;
      _opacity = Tween<double>(begin: 0.6, end: 1).animate(
        CurvedAnimation(parent: controller, curve: OgLAnim.curve(context)),
      );
      controller.repeat(reverse: true);
    } else if (!on && _controller != null) {
      // 运行中切到「减少动效」：停掉并释放，退回静态。
      _controller!.dispose();
      _controller = null;
      _opacity = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double>? opacity = _opacity;
    if (opacity == null) {
      return widget.child;
    }
    return RepaintBoundary(
      child: FadeTransition(opacity: opacity, child: widget.child),
    );
  }
}

/// 基础块：一个圆角骨架块（占位的最小单元）。
///
/// 填充一律取 [ogLSkeletonFill]；圆角按角色取 `OgLRadius.*`
/// （文字条 `cPill` / 方块 `cMd` / 小图标 `cXs`）。
class OgLSkeletonBox extends StatelessWidget {
  /// 创建。
  const OgLSkeletonBox({
    required this.height,
    this.width,
    this.radius = OgLRadius.cXs,
    super.key,
  });

  /// 宽（为空时由父级约束决定，通常配合 `FractionallySizedBox`）。
  final double? width;

  /// 高（文字条取 `OgLSpace.sm`/`md`/`lg`，大块取档位刻度）。
  final double height;

  /// 圆角。
  final BorderRadiusGeometry radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: ogLSkeletonFill(context),
          borderRadius: radius,
        ),
      );
}

/// 一行文字条（胶囊圆角、按父宽比例收缩、起始对齐）。
Widget _bar({required double height, required double factor}) =>
    FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: factor,
      child: OgLSkeletonBox(height: height, radius: OgLRadius.cPill),
    );

/// 列表行形骨架：与真实 `OgLListRow` **同规格**。
///
/// - 左右 `lg`（16）、有副标题最小高 72、无副标题 56；
/// - leading 块 `OgLIconSize.avatar`(40)：音调图标行用 `OgLRadius.cMd`
///   （对齐 `OgLTonalIcon`），头像行用 `OgLRadius.cPill`，裸图标行用
///   `OgLRadius.cXs` + `OgLIconSize.xl`(24)；
/// - 标题条 `OgLSpace.md`(12) 占 0.62，副标题条 `OgLSpace.sm`(8) 占 0.38，
///   条间距 `OgLSpace.sm`；可选行尾胶囊（对齐 `OgLStatusPill`）。
class OgLSkeletonListRow extends StatelessWidget {
  /// 创建。
  const OgLSkeletonListRow({
    this.height = 72,
    this.showLeading = false,
    this.leadingSize = OgLIconSize.avatar,
    this.leadingRadius = OgLRadius.cMd,
    this.showSubtitle = true,
    this.showTrailing = false,
    this.titleFactor = 0.62,
    this.subtitleFactor = 0.38,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
    super.key,
  });

  /// 行高（默认 72 = 带副标题的 `OgLListRow`）。
  final double height;

  /// 是否画 leading 块：只有真实行确有头像/图标时才开。
  final bool showLeading;

  /// leading 块边长。
  final double leadingSize;

  /// leading 块圆角。
  final BorderRadiusGeometry leadingRadius;

  /// 是否画副标题条。
  final bool showSubtitle;

  /// 是否画行尾胶囊（状态药丸 / 文字 trailing）。
  final bool showTrailing;

  /// 标题条占可用宽度比例。
  final double titleFactor;

  /// 副标题条占可用宽度比例。
  final double subtitleFactor;

  /// 行内左右留白（默认 `lg`，与 `OgLListRow` 一致）。
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Padding(
          padding: contentPadding,
          child: Row(
            children: <Widget>[
              if (showLeading) ...<Widget>[
                OgLSkeletonBox(
                  width: leadingSize,
                  height: leadingSize,
                  radius: leadingRadius,
                ),
                const SizedBox(width: OgLSpace.lg),
              ],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _bar(height: OgLSpace.md, factor: titleFactor),
                    if (showSubtitle) ...<Widget>[
                      const SizedBox(height: OgLSpace.sm),
                      _bar(height: OgLSpace.sm, factor: subtitleFactor),
                    ],
                  ],
                ),
              ),
              if (showTrailing) ...<Widget>[
                const SizedBox(width: OgLSpace.sm),
                const OgLSkeletonBox(
                  width: OgLSpace.huge,
                  height: OgLSpace.lg,
                  radius: OgLRadius.cPill,
                ),
              ],
            ],
          ),
        ),
      );
}

/// 骨架外框：读屏一条公告 + 呼吸 + 默认包一层不可滚动的 `SingleChildScrollView`。
///
/// 矮窗（横屏 320dp 高度）下固定行高会溢出：外包可滚容器，高窗内容小于约束
/// 不滚动，矮窗可看全（与旧骨架同一手法）。
class _OgLSkeletonFrame extends StatelessWidget {
  const _OgLSkeletonFrame({
    required this.child,
    this.padding,
    this.scrollable = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final Widget body =
        padding == null ? child : Padding(padding: padding!, child: child);
    return Semantics(
      container: true,
      liveRegion: true,
      label: _t('loading'),
      child: ExcludeSemantics(
        child: OgLSkeletonPulse(
          child: scrollable
              ? SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: body,
                )
              : body,
        ),
      ),
    );
  }
}

/// 列表形骨架的默认内边距（左右 `lg` 对齐 `OgLListRow`，顶 `md` 给页头留气口）。
const EdgeInsets _kListPadding = EdgeInsets.fromLTRB(
  OgLSpace.lg,
  OgLSpace.md,
  OgLSpace.lg,
  OgLSpace.lg,
);

/// 列表形骨架：N 行 [OgLSkeletonListRow] + 统一内边距。
///
/// 供 `OgLAsyncSkeleton`、`OgLAsyncSliver` 与列表页共用。
class OgLSkeletonList extends StatelessWidget {
  /// 创建。
  const OgLSkeletonList({
    this.rows = 4,
    this.rowHeight = 72,
    this.showLeading = false,
    this.leadingSize = OgLIconSize.avatar,
    this.leadingRadius = OgLRadius.cMd,
    this.showSubtitle = true,
    this.showTrailing = false,
    this.padding,
    this.scrollable = true,
    super.key,
  });

  /// 行数（钳制 1..8：再多也只是"假装一屏数据"）。
  final int rows;

  /// 单行高度。
  final double rowHeight;

  /// 是否画 leading 块。
  final bool showLeading;

  /// leading 块边长。
  final double leadingSize;

  /// leading 块圆角。
  final BorderRadiusGeometry leadingRadius;

  /// 是否画副标题条。
  final bool showSubtitle;

  /// 是否画行尾胶囊。
  final bool showTrailing;

  /// 整块内边距（空 = 默认 `lg / md / lg / lg`）。
  final EdgeInsetsGeometry? padding;

  /// 是否外包不可滚动容器（嵌在已滚动父级里时传 `false`）。
  final bool scrollable;

  @override
  Widget build(BuildContext context) => _OgLSkeletonFrame(
        padding: padding ?? _kListPadding,
        scrollable: scrollable,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (int i = 0; i < rows.clamp(1, 8); i++)
              OgLSkeletonListRow(
                height: rowHeight,
                showLeading: showLeading,
                leadingSize: leadingSize,
                leadingRadius: leadingRadius,
                showSubtitle: showSubtitle,
                showTrailing: showTrailing,
              ),
          ],
        ),
      );
}

/// 卡片形骨架：卡片容器（`surfaceContainerLow` + `cMd`）+ 页头 + 若干行条。
///
/// 对齐真实卡片：`_repoCard`（标题 + 描述行 + 元信息）、账号卡（头像 + 标题 +
/// 副标题）、权限卡（音调图标 + 标题 + 说明）。**不含呼吸**（由外层列表统一
/// 呼吸，避免每张卡各起一层 `FadeTransition`）。
class OgLSkeletonCard extends StatelessWidget {
  /// 创建。
  const OgLSkeletonCard({
    this.leading = false,
    this.leadingRadius = OgLRadius.cPill,
    this.headerHeight = 0,
    this.lines = 3,
    this.radius = OgLRadius.cMd,
    this.padding = OgLSpace.cardInner,
    super.key,
  });

  /// 是否画左侧头像/图标块（账号卡 / 权限卡）。
  final bool leading;

  /// leading 块圆角（头像 `cPill`、音调图标 `cMd`）。
  final BorderRadiusGeometry leadingRadius;

  /// 页头大块高度（>0 时画在标题条之上，用于 hero / 统计块）。
  final double headerHeight;

  /// 页头之下的正文行条数（0 = 只有标题）。
  final int lines;

  /// 卡片圆角。
  final BorderRadiusGeometry radius;

  /// 卡片内边距（默认 `OgLSpace.cardInner` = `md`）。
  final EdgeInsetsGeometry padding;

  /// 正文行条的长短节奏（循环取用，避免每行等长像表格）。
  static const List<double> _lineFactors = <double>[1, 0.94, 0.72, 0.86, 0.6];

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget title = leading
        ? Row(
            children: <Widget>[
              OgLSkeletonBox(
                width: OgLIconSize.avatar,
                height: OgLIconSize.avatar,
                radius: leadingRadius,
              ),
              const SizedBox(width: OgLSpace.md),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _bar(height: OgLSpace.lg, factor: 0.5),
                    const SizedBox(height: OgLSpace.sm),
                    _bar(height: OgLSpace.sm, factor: 0.34),
                  ],
                ),
              ),
            ],
          )
        : _bar(height: OgLSpace.lg, factor: 0.56);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: radius,
      ),
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (headerHeight > 0) ...<Widget>[
              OgLSkeletonBox(height: headerHeight, radius: OgLRadius.cMd),
              const SizedBox(height: OgLSpace.md),
            ],
            title,
            for (int i = 0; i < lines.clamp(0, 5); i++) ...<Widget>[
              const SizedBox(height: OgLSpace.sm),
              _bar(
                height: OgLSpace.md,
                factor: _lineFactors[i % _lineFactors.length],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 卡片列表骨架：N 张 [OgLSkeletonCard]（上下 `sm` 间隔）。
class OgLSkeletonCards extends StatelessWidget {
  /// 创建。
  const OgLSkeletonCards({
    this.cards = 3,
    this.leading = false,
    this.leadingRadius = OgLRadius.cPill,
    this.lines = 3,
    this.padding = OgLSpace.pageHorizontal,
    this.cardPadding = OgLSpace.cardInner,
    super.key,
  });

  /// 卡片数（钳制 1..8）。
  final int cards;

  /// 见 [OgLSkeletonCard.leading]。
  final bool leading;

  /// 见 [OgLSkeletonCard.leadingRadius]。
  final BorderRadiusGeometry leadingRadius;

  /// 见 [OgLSkeletonCard.lines]。
  final int lines;

  /// 整块内边距（默认页级左右留白）。
  final EdgeInsetsGeometry padding;

  /// 单张卡片的内边距（默认 `OgLSpace.cardInner`；仓库卡这类 padding `lg` 的
  /// 真实卡片可传 `EdgeInsets.all(OgLSpace.lg)`）。
  final EdgeInsetsGeometry cardPadding;

  @override
  Widget build(BuildContext context) => _OgLSkeletonFrame(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (int i = 0; i < cards.clamp(1, 8); i++) ...<Widget>[
              if (i > 0) const SizedBox(height: OgLSpace.sm),
              OgLSkeletonCard(
                leading: leading,
                leadingRadius: leadingRadius,
                lines: lines,
                padding: cardPadding,
              ),
            ],
          ],
        ),
      );
}

/// 详情 / 段落骨架：标题条 + 若干长短不一的正文条。
///
/// 对齐正文页（协议 / 许可证 / 文件预览）：标题条 `OgLSpace.lg`(16) 占 0.48，
/// 正文条 `OgLSpace.md`(12) 按 1 / 0.96 / 0.88 / 0.74 / 0.92 / 0.62 / 0.84 的
/// 节奏换行，行距 `OgLSpace.md`（≈ bodyMedium 行高）。
class OgLSkeletonParagraph extends StatelessWidget {
  /// 创建。
  const OgLSkeletonParagraph({
    this.lines = 6,
    this.showTitle = true,
    this.padding = const EdgeInsets.fromLTRB(
      OgLSpace.lg,
      OgLSpace.lg,
      OgLSpace.lg,
      OgLSpace.lg,
    ),
    super.key,
  });

  /// 正文条数（钳制 1..24）。
  final int lines;

  /// 是否画标题条。
  final bool showTitle;

  /// 整块内边距。
  final EdgeInsetsGeometry padding;

  /// 正文条长度节奏。
  static const List<double> _lineFactors = <double>[
    1,
    0.96,
    0.88,
    0.74,
    0.92,
    0.62,
    0.84,
  ];

  @override
  Widget build(BuildContext context) => _OgLSkeletonFrame(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (showTitle) ...<Widget>[
              _bar(height: OgLSpace.lg, factor: 0.48),
              const SizedBox(height: OgLSpace.xl),
            ],
            for (int i = 0; i < lines.clamp(1, 24); i++) ...<Widget>[
              if (i > 0) const SizedBox(height: OgLSpace.md),
              _bar(
                height: OgLSpace.md,
                factor: _lineFactors[i % _lineFactors.length],
              ),
            ],
          ],
        ),
      );
}

/// 双列瀑布骨架：宽高不等的卡片错落（发现页 / 瀑布流的同形占位）。
///
/// 单列（窄屏 / 大字号）时退化成单列堆叠；高度取固定节奏，**不含文字**，
/// 3.2× 字号下不溢出。发现页当前仍有自己的 `OgLDiscoverSkeleton`
/// （`pages/search/**` 不在本批改动范围），本件供后续统一接入。
class OgLSkeletonWaterfall extends StatelessWidget {
  /// 创建。
  const OgLSkeletonWaterfall({
    this.columns = 2,
    this.cards = 4,
    this.padding = const EdgeInsets.fromLTRB(
      OgLSpace.md,
      OgLSpace.md,
      OgLSpace.md,
      OgLSpace.lg,
    ),
    super.key,
  });

  /// 列数（钳制 1..3）。
  final int columns;

  /// 卡片数（钳制 1..8）。
  final int cards;

  /// 整块内边距。
  final EdgeInsetsGeometry padding;

  /// 卡片高度节奏（错落感的来源）。
  static const List<double> _heights = <double>[148, 116, 124, 140, 132, 108];

  Widget _card(double height) => Padding(
        padding: const EdgeInsets.only(bottom: OgLSpace.sm),
        child: OgLSkeletonBox(height: height, radius: OgLRadius.cMd),
      );

  @override
  Widget build(BuildContext context) {
    final int cols = columns.clamp(1, 3);
    final int count = cards.clamp(1, 8);
    final List<List<double>> buckets = List<List<double>>.generate(
      cols,
      (int index) => <double>[],
    );
    for (int i = 0; i < count; i++) {
      buckets[i % cols].add(_heights[i % _heights.length]);
    }
    return _OgLSkeletonFrame(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (int c = 0; c < cols; c++) ...<Widget>[
            if (c > 0) const SizedBox(width: OgLSpace.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final double h in buckets[c]) _card(h),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// L3 视觉层 · 异步数据四态渲染（加载 / 空 / 错 / 软错 + Sliver 形态）。
///
/// 状态机在 `controller/async_controller.dart`；本文件只负责「长什么样」。
library;

import 'package:flutter/material.dart';

import '../../core/i18n/og_l_i18n.dart';
import '../motion/animations.dart';
import '../tokens/og_l_icons.dart';
import '../tokens/og_l_radius.dart';
import '../tokens/og_l_space.dart';
import '../widgets/rows/og_l_list.dart';
import 'async_source.dart';
import 'progress_ring.dart';
import 'skeleton.dart';

/// 取 `shell` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'shell',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

class AsyncView<T> extends StatelessWidget {
  /// 创建视图。
  const AsyncView({
    required this.controller,
    required this.builder,
    this.emptyIcon = OgLIcons.inboxOutlined,
    this.emptyText,
    this.emptySubtitle,
    this.emptyAction,
    this.fill = true,
    super.key,
  });

  /// 控制器。
  final AsyncSource<T> controller;

  /// 有数据时的内容构造器。
  final Widget Function(BuildContext context, T data) builder;

  /// 空态图标。
  final IconData emptyIcon;

  /// 空态文案。
  final String? emptyText;

  /// 空态次要说明（U11：解释「下一步做什么」；可选，透传
  /// [OgLAsyncEmptyPane.subtitle]）。
  final String? emptySubtitle;

  /// 空态主 CTA（可选；U11 规定至多一个主按钮）。
  final Widget? emptyAction;

  /// 是否占满父级剩余空间（放在 `Expanded` 里时为 true；
  /// 嵌在 `ListView` 等无界高度场景时为 false）。
  final bool fill;

  /// 在「加载 / 空 / 错误」之间做淡入淡出；档位 0 时直接返回子控件。
  ///
  /// 只包这三种以 `Center` 为根的状态，避免把可能含 `Expanded` 的数据态
  /// 放进 `AnimatedSwitcher` 的 `Stack` 里造成无界高度问题。
  Widget _animatedState(BuildContext context, String state, Widget child) {
    if (!OgLAnim.enabled(context)) {
      return child;
    }
    // 整页 / 半页的状态切换属于**大体积动画**：走统一的「快速淡入 + 极轻缩放」，
    // 时长与曲线都由档位质量表给（低档不缩放、只淡入）。
    return OgLSurfaceSwitch(
      child: KeyedSubtree(key: ValueKey<String>(state), child: child),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? _) {
          final T? data = controller.data;
          // ★ 3批A P1-1：先判「已加载」——T 可空时 data==null 也可能是
          //   合法数据（如 404→null 的许可证），否则会永远停在骨架。
          if (controller.hasLoaded) {
            if (controller.isEmptyResult) {
              // ★ 空列表刷新失败也必须可见：此前直接 return 空态，
              //   softError（刷新失败且旧空结果保留）永远不显示。
              final Widget empty = OgLAsyncEmptyPane(
                icon: emptyIcon,
                text: emptyText ?? _t('noContent'),
                subtitle: emptySubtitle,
                action: emptyAction,
              );
              final String? emptySoft = controller.softError;
              return _animatedState(
                context,
                'empty',
                emptySoft == null
                    ? empty
                    : Column(
                        children: <Widget>[
                          OgLAsyncSoftErrorBar(
                            message: emptySoft,
                            onDismiss: controller.dismissError,
                          ),
                          if (fill) Expanded(child: empty) else empty,
                        ],
                      ),
              );
            }
            final T value = data as T;
            final String? soft = controller.softError;
            final Widget content = builder(context, value);
            if (soft == null) {
              return _enterData(content);
            }
            // ★ B6 · 动画专项 P1（报告 §2.3a-1 / §2.6 S-1）：软错误条**放进
            //   数据区内部**，外层恒为同一个 `_enterData(...)`（同一个
            //   `OgLReveal` 实例）。此前有软错时返回 `Column[条, Expanded(数据)]`
            //   —— 数据区的 Element 从顶层挪到 Column 第二个子节点 → 重建 →
            //   **整片数据重播入场**；点掉软错条又重播一次（每次刷新失败都闪）。
            //   现在只换 reveal 的 child，State（`_shown`）保留 → 不重播。
            return _enterData(
              Column(
                mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
                children: <Widget>[
                  OgLAsyncSoftErrorBar(
                    message: soft,
                    onDismiss: controller.dismissError,
                  ),
                  if (fill) Expanded(child: content) else content,
                ],
              ),
            );
          }
          final String? failure = controller.error;
          if (failure != null && !controller.isLoading) {
            return _animatedState(
              context,
              'error',
              OgLAsyncErrorPane(message: failure, onRetry: controller.load),
            );
          }
          return _animatedState(
            context,
            'loading',
            // 顶部对齐：加载占位不该在整屏里垂直居中（会留下大片空白）。
            const Align(
              alignment: Alignment.topCenter,
              child: OgLAsyncSkeleton(rows: 4),
            ),
          );
        },
      );

  /// 数据态**入场**：整片内容淡入（档位 0 / 系统"减少动效"时直接返回）。
  ///
  /// 用 [OgLReveal] 而不是 `AnimatedSwitcher`：前者是单子层
  ///（`Opacity` + 位移），放进 `Expanded` 也不会无界；后者内部是 `Stack`，
  /// 会把 `Expanded` 撑爆。这样「加载态 → 数据态」也有动画。
  Widget _enterData(Widget child) =>
      OgLReveal(delay: Duration.zero, child: child);
}

/// **列表行形**骨架：与最终列表布局同形（可选 leading 块 + 标题/副标题条），
/// 用主题色阶代替裸转圈。让"加载中 → 数据"的形变最小，感知等待更短。
///
/// ★ v29 B8：视觉实现已收敛到 `skeleton.dart`（[OgLSkeletonList] +
///   [OgLSkeletonBox]）——填充取 `surfaceContainerHighest`（暗色略提亮一档）、
///   文字条胶囊圆角、行高对齐真实 [OgLListRow]（72 / 56）、带克制的呼吸
///   （档位 0 / 系统「减少动效」时完全静态）。本件只做**既有参数的兼容转发**：
///   `rows` / `rowHeight` / `leadingSize` / `showLeading` 语义不变
///   （默认行高 48→72、leading 32→40 对齐真实行型），另加 `leadingRadius`
///   （音调图标 `OgLRadius.cMd` / 头像 `OgLRadius.cPill`）、`showSubtitle`、
///   `showTrailing`。
class OgLAsyncSkeleton extends StatelessWidget {
  /// 创建。
  ///
  /// [rows] 控制骨架行数（默认 4 行：足够表达"有内容在路上"，不假装一屏数据）；
  /// [rowHeight] / [leadingSize] 默认 72 / 40，贴近真实 `OgLListRow`。
  const OgLAsyncSkeleton({
    super.key,
    this.rows = 4,
    this.rowHeight = 72,
    this.leadingSize = OgLIconSize.avatar,
    this.showLeading = false,
    this.leadingRadius = OgLRadius.cMd,
    this.showSubtitle = true,
    this.showTrailing = false,
    this.padding,
    this.scrollable = true,
  });

  /// 骨架行数（默认 4 行）。
  final int rows;

  /// 单行高度（默认 72dp = 带副标题的 `OgLListRow`）。
  final double rowHeight;

  /// leading 方块尺寸（仅 [showLeading] 为真时使用；默认 `OgLIconSize.avatar`）。
  final double leadingSize;

  /// 是否画 leading 块：只有真实列表确实带头像/图标时才开。
  final bool showLeading;

  /// leading 块圆角：音调图标行 `OgLRadius.cMd`、头像行 `OgLRadius.cPill`、
  /// 裸图标行 `OgLRadius.cXs`（配 `leadingSize: OgLIconSize.xl`）。
  final BorderRadiusGeometry leadingRadius;

  /// 是否画副标题条（无副标题的真实行传 `false`，行高相应给 56）。
  final bool showSubtitle;

  /// 是否画行尾胶囊（状态药丸 / 文字 trailing）。
  final bool showTrailing;

  /// 整块内边距（空 = 默认 `lg / md / lg / lg`；父级已给左右留白时传窄的）。
  final EdgeInsetsGeometry? padding;

  /// 是否外包不可滚动容器（嵌在已滚动父级里时传 `false`）。
  final bool scrollable;

  @override
  Widget build(BuildContext context) => OgLSkeletonList(
        rows: rows,
        rowHeight: rowHeight,
        showLeading: showLeading,
        leadingSize: leadingSize,
        leadingRadius: leadingRadius,
        showSubtitle: showSubtitle,
        showTrailing: showTrailing,
        padding: padding,
        scrollable: scrollable,
      );
}

/// 顶部对齐的局部骨架：首屏加载时仍保留页头 / 锚点，骨架只替换内容区。
///
/// 批 1 · A 席：`Center` 骨架在 `Scaffold.body` 的无界高度里会塌成"整屏全白"，
/// 这是 profile / network 首屏 0 条可见信息的根因。列表类页面统一用本件，
/// 顶边距 AppBar 只有一档 `lg`，视觉上"内容正在这里出现"。
class OgLAsyncTopSkeleton extends StatelessWidget {
  /// 创建。
  const OgLAsyncTopSkeleton({
    required this.rows,
    this.rowHeight = 72,
    this.leadingSize = OgLIconSize.avatar,
    this.showLeading = false,
    this.leadingRadius = OgLRadius.cMd,
    this.label,
    super.key,
  });

  /// 骨架行数。
  final int rows;

  /// 单行高度（默认 72 = 带副标题的 `OgLListRow`；仓库行是 76）。
  final double rowHeight;

  /// leading 尺寸（默认 `OgLIconSize.avatar` 40；裸图标行给 `OgLIconSize.xl`）。
  final double leadingSize;

  /// 是否画 leading 块。
  final bool showLeading;

  /// leading 块圆角。
  final BorderRadiusGeometry leadingRadius;

  /// 可选分组标题（加载时仍给出"这里是什么"）。
  final String? label;

  @override
  Widget build(BuildContext context) {
    // 非滚动、按内容收缩：放进 SliverToBoxAdapter（首页）时主轴高度无界，
    // ListView 会直接抛 unbounded height。行内左右留白由外层给（页面已有
    // 页级左右 / 骨架自带的顶边距），这里只保留顶边距一档。
    return Padding(
      padding: const EdgeInsets.only(top: OgLSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (label != null)
            Padding(
              padding: OgLSpace.pageHorizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(label!, style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: OgLSpace.sm),
                ],
              ),
            ),
          OgLAsyncSkeleton(
            rows: rows,
            rowHeight: rowHeight,
            leadingSize: leadingSize,
            leadingRadius: leadingRadius,
            showLeading: showLeading,
            // 顶边距已由外层 Padding 给一档 `lg`，这里不再叠 `md`。
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              0,
              OgLSpace.lg,
              OgLSpace.lg,
            ),
          ),
        ],
      ),
    );
  }
}

/// 失败面板：原因 + 重试（错误不许无声消失）。
///
/// 公开是为了让 [OgLAsyncSliver] 复用同一套视觉与文案。
class OgLAsyncErrorPane extends StatelessWidget {
  /// 创建。
  const OgLAsyncErrorPane({
    required this.message,
    required this.onRetry,
    super.key,
  });

  /// 面向用户的错误原因（**已本地化的完整句子**，U11 契约）。
  ///
  /// 由 `ogLUserError` / `AsyncSource.error` 产出；面板不做二次拼接，
  /// 也不再把异常栈或英文原始信息透出。
  final String message;

  /// 重试回调。
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool short = MediaQuery.sizeOf(context).height < 400;
    // 矮窗（横屏）下图标+文案+按钮竖排会溢出：外包可滚（与骨架同手法），
    // 只压缩间距（图标档位不随窗口高度变化，见 V-37）。
    return Center(
      child: SingleChildScrollView(
        child: _OgLPaneFrame(
          short: short,
          // 读屏播报（v28 · U5）：错误面板出现即整块朗读一次原因；
          // label 承载 `message`，内部同文案 Text 走 ExcludeSemantics
          // 避免「原因念两遍」；重试按钮不排除，仍可单独聚焦触发。
          child: Semantics(
            container: true,
            liveRegion: true,
            label: message,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ExcludeSemantics(
                  // ★ v30 批6-C（V-37）：错误态图标档位与空态同档
                  //   （`OgLIconSize.empty` 48 / `OgLIconSize.lg` 20）；
                  //   此前的 `64 / 30` 是规范外裸值。
                  child: OgLTonalIcon(
                    OgLIcons.errorOutline,
                    tone: OgLTone.error,
                    size: OgLIconSize.empty,
                    iconSize: OgLIconSize.lg,
                  ),
                ),
                SizedBox(height: short ? OgLSpace.sm : OgLSpace.lg),
                ExcludeSemantics(
                  // ★ v30 批6-C（V-38）：错误主文案与空态同档 T2
                  //   （`titleMedium`）—— 此前用 `bodyMedium` 让错误「不重要」。
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                SizedBox(height: short ? OgLSpace.sm : OgLSpace.lg),
                // 48dp 命中下限（U5）：按钮自身约 40dp 高，外包最小尺寸约束，
                // 视觉不变、命中区达到 48dp 无障碍要求。
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: OgLSpace.huge,
                    minHeight: OgLSpace.huge,
                  ),
                  // ★ v30 批6-C（V-07 落点）：矮窗只压缩间距，不换按钮形态 ——
                  //   此前 `short` 会在 `tonal` / `tonalIcon` 之间切换控件类型。
                  child: FilledButton.tonal(
                    onPressed: onRetry,
                    child: Text(_t('retry')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 空 / 错面板的**共用几何**（★ v30 批6-C · V-40）。
///
/// 此前错误态（`maxWidth: 360` + `fromLTRB(xl, md|xl, xl, huge)`）与空态
/// （`maxWidth: 320` + `all(xl)`）各写一套：两者常同页切换（加载 → 错 → 空），
/// 留白与行宽会跳一下。现在唯一几何：最大宽 320 + 四周 `xl`；
/// 矮窗（横屏）只收紧留白，不缩图标、不换控件。差异只允许「有没有重试钮」。
class _OgLPaneFrame extends StatelessWidget {
  const _OgLPaneFrame({required this.short, required this.child});

  /// 矮窗（横屏）——只压缩留白。
  final bool short;

  /// 面板内容。
  final Widget child;

  /// 面板最大行宽（宽屏下长句难读）。
  static const double _maxWidth = 320;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: Padding(
          padding: EdgeInsets.all(short ? OgLSpace.md : OgLSpace.xl),
          child: child,
        ),
      );
}

/// 空态面板：图标 + 一句话（可选副标题）+ 可选动作。
class OgLAsyncEmptyPane extends StatelessWidget {
  /// 创建。
  const OgLAsyncEmptyPane({
    required this.icon,
    required this.text,
    this.subtitle,
    this.action,
    this.topAligned = false,
    this.compact = false,
    super.key,
  });

  final IconData icon;
  final String text;

  /// 可选副标题：给"下一步做什么"留一行解释（可选，兼容既有调用方）。
  final String? subtitle;

  /// 可选主 CTA（U11 空态规范：至多一个主按钮，通常是刷新/新建/前往）。
  ///
  /// 保持可选，避免大面积调用方编译错；缺省时只呈现图标 + 文案 + 副标题。
  final Widget? action;

  /// 列表类页面置顶（默认居中，兼容既有页面；详见 P1-3）。
  ///
  /// ★ v30 批6-C（V-43）：**滚动列表页的空态一律 `true`**（首屏上方锚定，
  /// 居中会把空态推到下方让人以为「没内容」）；只有「整页只有空态」才居中。
  final bool topAligned;

  /// 内嵌空态变体（★ v30 批6-C · V-41）：区块内（附件区 / jobs 区…）的
  /// 「一句灰字空态」统一升级为本变体 —— 图标 `OgLIconSize.xl`(24) 底块 +
  /// `OgLIconSize.xs`(14) 图标、主文案仍 `titleMedium`、留白 `md`、无 CTA；
  /// 纯 `Text` 空态一律不留（`bodySmall` 不许当标题）。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool short = MediaQuery.sizeOf(context).height < 400;
    // 读屏播报（v28 · U5）：空态出现即把「一句话 + 可选副标题」读成一条；
    // 内部同文案 Text 走 ExcludeSemantics 防重复朗读，动作按钮保留可聚焦。
    final String semanticLabel = subtitle == null ? text : '$text\n$subtitle';
    final double iconBlock = compact ? OgLIconSize.xl : OgLIconSize.empty;
    final double iconGlyph = compact ? OgLIconSize.xs : OgLIconSize.lg;
    final Widget column = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ExcludeSemantics(
          // ★ 空态图标档唯一：整页 `empty`(48) 底块 + `lg`(20) 图标；
          //   内嵌 `compact` 用 `xl`(24) + `xs`(14)。
          child: OgLTonalIcon(icon, size: iconBlock, iconSize: iconGlyph),
        ),
        SizedBox(height: compact ? OgLSpace.sm : OgLSpace.lg),
        ExcludeSemantics(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
        ),
        if (subtitle != null) ...<Widget>[
          const SizedBox(height: OgLSpace.sm),
          ExcludeSemantics(
            child: Text(
              subtitle!,
              textAlign: TextAlign.center,
              // ★ v30 批6-C（V-39）：走 `textTheme`（此前裸 `TextStyle`，
              //   主题字族/字号改动时不跟随）。
              style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ) ??
                  TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
        if (!compact && action != null) ...<Widget>[
          const SizedBox(height: OgLSpace.lg),
          action!,
        ],
      ],
    );
    if (compact) {
      // 内嵌变体：不占整屏、不滚动、不居中（父级区块自己决定位置）。
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: OgLSpace.md),
        child: Center(
          child: Semantics(
            container: true,
            liveRegion: true,
            label: semanticLabel,
            child: column,
          ),
        ),
      );
    }
    final Widget pane = _OgLPaneFrame(
      short: short,
      child: Semantics(
        container: true,
        liveRegion: true,
        label: semanticLabel,
        child: column,
      ),
    );
    // 矮窗/横屏 + 长文案 + 动作按钮可能超出视口：统一加滚动兜底，
    // 与 OgLAsyncErrorPane 的矮窗防护一致（此前只有 topAligned 分支有）。
    if (!topAligned) {
      return Center(child: SingleChildScrollView(child: pane));
    }
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(child: pane),
    );
  }
}

/// 软错误条：刷新失败时保留旧数据，只在上方提示。
class OgLAsyncSoftErrorBar extends StatelessWidget {
  /// 创建。
  const OgLAsyncSoftErrorBar({
    required this.message,
    required this.onDismiss,
    super.key,
  });

  /// 面向用户的刷新失败原因（已本地化）。
  final String message;

  /// 关闭回调。
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      // 读屏播报（v28 · U5）：刷新失败条出现即朗读原因（label 承载），
      // 内部同文案 Text 排除，避免念两遍；关闭按钮 48dp 命中（IconButton 默认）。
      child: Semantics(
        container: true,
        liveRegion: true,
        label: message,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            OgLSpace.lg,
            OgLSpace.sm,
            OgLSpace.xxs,
            OgLSpace.sm,
          ),
          child: Row(
            children: <Widget>[
              ExcludeSemantics(
                child: Icon(OgLIcons.warningAmberRounded,
                    color: scheme.onErrorContainer),
              ),
              const SizedBox(width: OgLSpace.sm),
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    message,
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ),
              IconButton(
                icon: Icon(OgLIcons.close, color: scheme.onErrorContainer),
                tooltip: _t('ignore'),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 异步数据的 **Sliver 形态**：与 [AsyncView] 同语义（加载 / 空 / 错 / 软错），
/// 但以 **sliver** 输出，于是"静态头部 + 长数据行"可以共用一个 `CustomScrollView`：
///
/// ```dart
/// body: CustomScrollView(slivers: <Widget>[
///   SliverToBoxAdapter(child: Column(children: header)),
///   OgLAsyncSliver<List<Map<String, dynamic>>>(
///     controller: _filesC(),
///     itemCountOf: (List<Map<String, dynamic>> files) => files.length,
///     itemBuilder: (BuildContext c, List<Map<String, dynamic>> files, int i) =>
///         _fileTile(files[i]),
///     emptyIcon: OgLIcons.descriptionOutlined,
///     emptyText: _t('noChangedFiles'),
///   ),
/// ]),
/// ```
///
/// ## 为什么需要它（性能）
/// 之前这些页面是 `ListView(children: [...])` 里塞一个
/// `AsyncView(builder: (c, data) => Column(children: [for …]))`：
/// **一次 PR 改 300 个文件就一次性构建 300 个 ExpansionTile**，首帧与滚动都被拖住。
/// 换成 sliver 后交给 `SliverList.builder` **按需构建** —— 只构建视口附近的几行，
/// 行数再多也不影响首帧。这是"简单、稳定、不特判"的通用做法（Flutter 原生机制）。
class OgLAsyncSliver<T> extends StatelessWidget {
  /// 创建。
  const OgLAsyncSliver({
    required this.controller,
    required this.itemCountOf,
    required this.itemBuilder,
    required this.emptyIcon,
    this.emptyText,
    this.emptySubtitle,
    this.emptyAction,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  /// 数据控制器（与 [AsyncView] 共用）。
  final AsyncSource<T> controller;

  /// 数据 → 行数。
  final int Function(T data) itemCountOf;

  /// 行构建器（index 由 sliver 按需回调）。
  final Widget Function(BuildContext context, T data, int index) itemBuilder;

  /// 空态图标。
  final IconData emptyIcon;

  /// 空态文案（缺省用 `noContent`）。
  final String? emptyText;

  /// 空态次要说明（可选，透传给 [OgLAsyncEmptyPane.subtitle]）。
  final String? emptySubtitle;

  /// 空态主 CTA（可选，透传给 [OgLAsyncEmptyPane]）。
  final Widget? emptyAction;

  /// 行内边距。
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? _) {
          final T? data = controller.data;
          if (controller.hasLoaded && !controller.isEmptyResult) {
            final T value = data as T;
            // ★ 数据态保持 SliverList.builder 的懒加载语义，
            //   不套动画容器（否则 300 行会一次性构建，性能倒退）。
            final Widget list = SliverPadding(
              padding: padding,
              sliver: SliverList.builder(
                itemCount: itemCountOf(value),
                itemBuilder: (BuildContext context, int index) =>
                    itemBuilder(context, value, index),
              ),
            );
            // ★ 软错误（刷新失败但旧数据还在）也必须可见：此前 sliver 形态
            //   页（PR/议题/提交/文件列表）刷新失败后**零提示**，与 AsyncView
            //   的行为不一致。SliverMainAxisGroup 把提示条与列表并列，
            //   不破坏 SliverList 的懒加载。
            final String? soft = controller.softError;
            // ★ B6 · 动画专项 P1：软错条所在的外层 sliver 结构**恒为同一个**
            //   （无软错时放一条零高占位），避免软错出现/消失时把 `SliverList`
            //   从"顶层"挪到 `SliverMainAxisGroup` 的子节点里 —— 那会让可见行的
            //   Element 重建，行内的 `OgLReveal` 状态丢失、整屏重播入场。
            // ★ v30 批6-C（AB-16）：数据态此前是**裸 return** —— 骨架 → 数据
            //   是硬切（与 AsyncView 的 `OgLReveal`/`OgLSurfaceSwitch` 不同权）。
            //   sliver 上不能放 `AnimatedSwitcher`（`Stack` 会撑爆无界高），
            //   改用单子层的 [OgLSliverReveal]（整块淡入，档位 0 直接返回）。
            //   外层结构恒定（`OgLSliverReveal` 的 State 不换）→ 软错出现/消失
            //   不会重播入场。
            return OgLSliverReveal(
              sliver: SliverMainAxisGroup(
                slivers: <Widget>[
                  SliverToBoxAdapter(
                    // ★ AB-16：软错条槽位恒在（无软错时零高），出现/消失靠
                    //   `AnimatedSize` 让位（时长/曲线取档位表，档位 0 瞬时）——
                    //   此前 `SizedBox.shrink ↔ bar` 是硬跳，列表整体瞬移。
                    child: AnimatedSize(
                      duration: OgLAnim.medium(context),
                      curve: OgLAnim.curve(context),
                      alignment: Alignment.topCenter,
                      child: soft == null
                          ? const SizedBox.shrink()
                          : OgLAsyncSoftErrorBar(
                              message: soft,
                              onDismiss: controller.dismissError,
                            ),
                    ),
                  ),
                  list,
                ],
              ),
            );
          }
          // ★ 批 9 · B1：空 / 错误 / 加载三态此前是裸 return，
          //   与 AsyncView 的 OgLSurfaceSwitch 不同权 —— PR、议题、提交
          //   等页面的状态切换是硬切。这里统一走档位质量表控制的过渡，
          //   档位 0 / 系统减少动效时 OgLSurfaceSwitch 自动退化为瞬时切换。
          //   三态各带 ValueKey，AnimatedSwitcher 才能识别状态变化。
          Widget stateChild;
          String state;
          if (controller.isEmptyResult) {
            state = 'empty';
            final Widget empty = OgLAsyncEmptyPane(
              icon: emptyIcon,
              text: emptyText ?? _t('noContent'),
              subtitle: emptySubtitle,
              action: emptyAction,
            );
            final String? emptySoft = controller.softError;
            stateChild = emptySoft == null
                ? empty
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      OgLAsyncSoftErrorBar(
                        message: emptySoft,
                        onDismiss: controller.dismissError,
                      ),
                      empty,
                    ],
                  );
          } else {
            final String? failure = controller.error;
            if (failure != null && !controller.isLoading) {
              state = 'error';
              stateChild = OgLAsyncErrorPane(
                message: failure,
                onRetry: controller.load,
              );
            } else {
              state = 'loading';
              // 仓库内列表（PR / 议题 / 提交 / 文件）的真实行带 leading 图标块：
              // 骨架同样带 leading，形变才最小。
              stateChild = const Align(
                alignment: Alignment.topCenter,
                child: OgLAsyncSkeleton(rows: 4, showLeading: true),
              );
            }
          }
          return SliverToBoxAdapter(
            child: OgLSurfaceSwitch(
              child:
                  KeyedSubtree(key: ValueKey<String>(state), child: stateChild),
            ),
          );
        },
      );
}

/// 统一的小型进度环（行内 / 按钮旁的"正在做"指示）。
///
/// 此前 15 处各写各的：`strokeWidth` 2 / 2.5 / 默认、尺寸有的 24 有的不写，
/// 观感不齐；默认尺寸的 `CircularProgressIndicator` 是 36dp，放进列表行
/// 会把行高撑开。这里固定为 20dp / 2.4dp 描边（视觉重量与 16dp 图标相当）。
/// 减少动效时由 [OgLProgressRing] 自动退化为静态弧（不再无限旋转）。
class OgLInlineSpinner extends StatelessWidget {
  /// 创建。
  const OgLInlineSpinner({
    this.size = 20,
    this.strokeWidth = 2.4,
    this.semanticLabel,
    super.key,
  });

  /// 直径。
  final double size;

  /// 描边宽度。
  final double strokeWidth;

  /// 读屏文案（缺省取 `shell.loading`；调用方有更具体语境时可覆盖）。
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        liveRegion: true,
        label: semanticLabel ?? _t('loading'),
        // 进度条自身的百分比语义对小尺寸行内环没有意义，整块收敛成
        // 一条「加载」公告（v28 · U5）。
        child: ExcludeSemantics(
          child: OgLProgressRing(size: size, strokeWidth: strokeWidth),
        ),
      );
}

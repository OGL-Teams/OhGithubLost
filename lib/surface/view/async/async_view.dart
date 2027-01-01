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

/// **列表行形**骨架：与最终列表布局同形（左leading块 + 两行文字条），
/// 用主题色阶代替裸转圈。让"加载中 → 数据"的形变最小，感知等待更短。
///
/// 来自 `search_page.dart` 的 `_SkeletonBox`/`_SkeletonRow` 模式，提到统一出口，
/// 供 [AsyncView]、[OgLAsyncSliver] 与页面共用（D-06）。色阶按第一批主题 token 取
/// `onSurface` 14% 低对比填充（不描边），
/// 与列表底色同调、不发亮。
class OgLAsyncSkeleton extends StatelessWidget {
  /// 创建。
  ///
  /// [rows] 控制骨架行数（默认 6 行，约一屏的量感）；
  /// [rowHeight] / [leadingSize] 可覆盖默认 60 / 36，贴近真实行型。
  const OgLAsyncSkeleton({
    super.key,
    this.rows = 4,
    this.rowHeight = 48,
    this.leadingSize = 32,
    this.showLeading = false,
  });

  /// 骨架行数（默认 4 行：足够表达"有内容在路上"，不假装一屏数据）。
  final int rows;

  /// 单行高度（默认 48dp）。
  final double rowHeight;

  /// leading 方块尺寸（仅 [showLeading] 为真时使用）。
  final double leadingSize;

  /// 是否画 leading 圆块：只有真实列表确实带头像/图标时才开。
  final bool showLeading;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 矮窗（横屏）下 8 行固定高度会溢出：外包 SingleChildScrollView，
    // 高窗不滚动（内容小于约束），矮窗可滚（加载占位也应可看全）。
    // 读屏播报（v28 · U5）：骨架是纯装饰块，整块收敛成一条「加载」公告，
    // 内部色块不暴露语义。
    return Semantics(
      container: true,
      liveRegion: true,
      label: _t('loading'),
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.md, OgLSpace.lg, OgLSpace.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int i = 0; i < rows.clamp(1, 6); i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: OgLSpace.lg),
                  _row(scheme),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 单行：左侧圆形块（leading）+ 右侧两行文字条（标题 / 副标题）。
  Widget _row(ColorScheme scheme) {
    return SizedBox(
      height: rowHeight,
      child: Row(
        children: <Widget>[
          if (showLeading) ...<Widget>[
            _block(
              scheme,
              width: leadingSize,
              height: leadingSize,
              circular: true,
            ),
            const SizedBox(width: OgLSpace.md),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                FractionallySizedBox(
                  widthFactor: 0.62,
                  child: _block(scheme, height: OgLSpace.md),
                ),
                const SizedBox(height: OgLSpace.sm),
                FractionallySizedBox(
                  widthFactor: 0.38,
                  child: _block(scheme, height: OgLSpace.sm),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 单个圆角骨架块（色阶来自主题 token）。
  Widget _block(
    ColorScheme scheme, {
    required double height,
    double? width,
    bool circular = false,
  }) {
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        // 国际通行做法：骨架是**低对比填充**，不描边、不发光。
        // 之前每块加 outlineStrong 边框，观感像一排空输入框。
        color: scheme.onSurface.withAlpha(14),
        borderRadius:
            circular ? BorderRadius.circular(height / 2) : OgLRadius.cSm,
      ),
    );
  }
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
    this.rowHeight = 60,
    this.leadingSize = 36,
    this.label,
    super.key,
  });

  /// 骨架行数。
  final int rows;

  /// 单行高度。
  final double rowHeight;

  /// leading 尺寸。
  final double leadingSize;

  /// 可选分组标题（加载时仍给出"这里是什么"）。
  final String? label;

  @override
  Widget build(BuildContext context) {
    final Widget skeleton = OgLAsyncSkeleton(
      rows: rows,
      rowHeight: rowHeight,
      leadingSize: leadingSize,
    );
    // 非滚动、按内容收缩：放进 SliverToBoxAdapter（首页）时主轴高度无界，
    // ListView 会直接抛 unbounded height。
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: OgLSpace.pageHorizontalTop,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (label != null) ...<Widget>[
                Text(label!, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: OgLSpace.sm),
              ],
              skeleton,
            ],
          ),
        ),
      ],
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
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool short = MediaQuery.sizeOf(context).height < 400;
    // 矮窗（横屏）下图标+文案+按钮竖排会溢出：外包可滚（与骨架同手法），
    // 并压缩图标与间距，让「重试」在首屏内完整可见。
    return Center(
      child: SingleChildScrollView(
        child: Padding(
          // 矮窗（横屏）压缩留白，保证 64px 图标 + 文案 + 重试按钮同屏可见。
          padding: EdgeInsets.fromLTRB(
            OgLSpace.xl,
            MediaQuery.sizeOf(context).height < 500 ? OgLSpace.md : OgLSpace.xl,
            OgLSpace.xl,
            MediaQuery.sizeOf(context).height < 500
                ? OgLSpace.xl
                : OgLSpace.huge,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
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
                    child: OgLTonalIcon(
                      OgLIcons.errorOutline,
                      tone: OgLTone.error,
                      size: short ? 48 : 64,
                      iconSize: short ? 24 : 30,
                    ),
                  ),
                  SizedBox(height: short ? OgLSpace.sm : OgLSpace.lg),
                  ExcludeSemantics(
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurface,
                          ),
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
                    child: short
                        ? FilledButton.tonal(
                            onPressed: onRetry,
                            child: Text(_t('retry')),
                          )
                        : FilledButton.tonalIcon(
                            onPressed: onRetry,
                            icon: const Icon(OgLIcons.refresh),
                            label: Text(_t('retry')),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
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
  final bool topAligned;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 读屏播报（v28 · U5）：空态出现即把「一句话 + 可选副标题」读成一条；
    // 内部同文案 Text 走 ExcludeSemantics 防重复朗读，动作按钮保留可聚焦。
    final String semanticLabel = subtitle == null ? text : '$text\n$subtitle';
    final Widget pane = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Padding(
        padding: const EdgeInsets.all(OgLSpace.xl),
        child: Semantics(
          container: true,
          liveRegion: true,
          label: semanticLabel,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ExcludeSemantics(
                // ★ 空态图标档唯一：`OgLIconSize.empty`(48) 底块 +
                //   `OgLIconSize.lg`(20) 图标（`docs/UI_GRADING.md` §空态）。
                child: OgLTonalIcon(
                  icon,
                  size: OgLIconSize.empty,
                  iconSize: OgLIconSize.lg,
                ),
              ),
              const SizedBox(height: OgLSpace.lg),
              ExcludeSemantics(
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: OgLSpace.sm),
                ExcludeSemantics(
                  child: Text(
                    subtitle!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
              if (action != null) ...<Widget>[
                const SizedBox(height: OgLSpace.lg),
                action!,
              ],
            ],
          ),
        ),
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
            return SliverMainAxisGroup(
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: soft == null
                      ? const SizedBox.shrink()
                      : OgLAsyncSoftErrorBar(
                          message: soft,
                          onDismiss: controller.dismissError,
                        ),
                ),
                list,
              ],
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
              stateChild = const Align(
                  alignment: Alignment.topCenter,
                  child: OgLAsyncSkeleton(rows: 4));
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

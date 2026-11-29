/// L3 展示级 · 异步加载收敛（控制器 + 视图）。
///
/// ## 为什么需要它
/// 每个页面都要面对同一组问题：**加载中、空、出错、有数据、刷新失败**。
/// 若每页各写 `isLoading` + `error` + `data` 三个变量，就会出现：
/// - 有的页面空列表和加载中长得一样（用户以为坏了）；
/// - 有的页面刷新失败后把旧数据也丢了（明明还有内容可看）；
/// - 有的页面错了不显示原因（"点了没反应"）。
///
/// 所以把状态收敛到一个 [AsyncController]，把四态渲染收敛到 [AsyncView]：
/// ```
/// 首次加载中 → 转圈
/// 失败（无数据）→ 原因 + 重试（错误必须可见）
/// 空结果 → 明确的空态文案（与"加载中"严格区分）
/// 有数据 → 内容；若带"刷新失败"，顶部提示但**保留旧数据**
/// ```
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../i18n/og_l_i18n.dart';
import '../md1/md1_painters.dart' show OgMd1Button, OgMd1ButtonStyle;
import '../theme.dart';
import '../util/og_l_radius.dart';
import '../util/og_l_space.dart';
import 'animations.dart';
import 'error_surface.dart';

/// 取 `shell` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'shell',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 通用异步控制器：加载 / 刷新 / 重试，并发抑制、失败保留旧数据。
class AsyncController<T> extends ChangeNotifier {
  /// 创建控制器。
  AsyncController({
    required this.label,
    required this.loader,
    required this.isEmpty,
  });

  /// 中文名（进日志与错误文案）。
  final String label;

  /// 加载函数。
  final Future<T> Function() loader;

  /// 判定"空结果"的规则。
  final bool Function(T value) isEmpty;

  /// 批 1a：防抖收窄。此延迟只抑制连点/输入抖动带来的无意义请求，
  /// 不再作为"稳定加载起点"——那个职责已交给 [minLoadingDuration]
  /// （加载指示器出现后的最小显示时长）。原先 300ms 前置延迟会让每次
  /// 切页/刷新都强制空等 300ms（明明数据 50ms 就回来）。
  /// ui-allow: debounce；motion-allow: 等待/防抖时长（非动画）。
  static const Duration loadDebounce = Duration(milliseconds: 100);

  /// 加载态最小显示时长：快速返回时也让骨架展示足够时间，
  /// 避免"闪一下就没"的视觉抖动。
  /// ui-allow: debounce；motion-allow: 等待时长（非动画）。
  static const Duration minLoadingDuration = Duration(milliseconds: 300);

  T? _data;
  String? _error;
  bool _empty = false;
  bool _loading = false;
  bool _everLoaded = false;

  /// 已释放标记：`dispose()` 之后**不再通知**。
  ///
  /// 消费方常在切换上下文时 `dispose()` 旧控制器（如搜索页换模式），
  /// 而在途请求回来仍会走到 `notifyListeners()` —— debug 下直接断言崩溃。
  /// 释放后静默丢弃即可：界面已经不认识这个控制器了。
  bool _disposed = false;

  /// 世代计数：`reset()` 换数据维度时自增；旧世代的在途回写一律丢弃。
  ///
  /// 没有它：切目录时旧请求返回会覆盖新目录的数据（撕裂），
  /// 且旧请求的 `finally` 会把 `_everLoaded` 重新置位，抑制新加载，
  /// 页面在「数据被旧数据覆盖」或「永久转圈」之间随机。
  int _generation = 0;

  /// 数据（可能为 `null`）。
  T? get data => _data;

  /// 最近一次错误（**不吞**）。
  String? get error => _error;

  /// 是否正在请求。
  bool get isLoading => _loading;

  /// 首次加载中（尚无任何可展示内容）。
  bool get isFirstLoading => _data == null && _error == null && !_empty;

  /// 加载成功但结果为空（与"加载中"严格区分）。
  bool get isEmptyResult => _data != null && _empty;

  /// 失败原因（无数据可展示时；**不允许只显示"出错了"**）。
  String? get failureMessage =>
      (!_loading && _data == null && _error != null) ? _error : null;

  /// 刷新失败（此时旧数据仍然可看）。
  String? get softError => _data != null ? _error : null;

  /// 释放：置位后所有在途回写不再通知（避免"dispose 后 notifyListeners"断言）。
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// 释放后不再通知。
  void _notify() {
    if (_disposed) {
      return;
    }
    notifyListeners();
  }

  /// 首次进入时触发一次加载（已加载过则不重复）。
  Future<void> loadIfNeeded() async {
    if (_disposed || _everLoaded || _loading) {
      return;
    }
    await load();
  }

  /// 加载 / 刷新（**并发抑制**：上一次没回来之前不再发第二次）。
  ///
  /// 100ms 前置防抖（仅抑制连点抖动）+ 300ms 最小显示时长：快速返回时
  /// 骨架/转圈不会一闪而过，连续触发也不会发出无意义请求，但切页不再强制空等。
  Future<void> load() async {
    if (_disposed || _loading) {
      return;
    }
    _loading = true;
    _notify();

    final int gen = _generation;
    final DateTime started = DateTime.now();
    T? value;
    Object? loadError;
    try {
      await Future<void>.delayed(loadDebounce);
      if (_disposed || gen != _generation) {
        return;
      }
      value = await loader();
    } catch (error) {
      loadError = error;
    } finally {
      // 保证加载态至少显示 minLoadingDuration：与请求是否快速返回无关。
      final Duration shown = DateTime.now().difference(started);
      if (shown < minLoadingDuration) {
        await Future<void>.delayed(minLoadingDuration - shown);
      }
    }
    if (_disposed || gen != _generation) {
      // 释放或已换数据维度：在途结果一律丢弃（连日志也不写）。
      return;
    }
    try {
      if (loadError == null) {
        final T result = value as T;
        _data = result;
        _empty = isEmpty(result);
        _error = null;
        OgLAppLog.instance.result(
          _t('loading'),
          _t('done', {'label': label}),
          _summarize(result),
        );
      } else {
        _error = ogLDescribeError(label, loadError);
        OgLAppLog.instance.add(
          _t('loading'),
          _error!,
          severity: OgLNoticeSeverity.critical,
        );
      }
    } finally {
      _loading = false;
      _everLoaded = true;
      _notify();
    }
  }

  /// 清掉错误提示（用户已读）。
  void dismissError() {
    if (_error == null) {
      return;
    }
    _error = null;
    _notify();
  }

  /// 清空已加载数据与错误（**切换数据维度**时使用）。
  ///
  /// 典型场景：仓库浏览器切换目录。若不清空，网络还没返回时界面会继续展示
  /// **上一个目录**的文件——挂在新路径下看就是"撕裂"。清空后进入明确的
  /// 加载态，宁可转圈也不展示错误数据。
  void reset() {
    _generation++; // 作废所有在途请求的回写
    _data = null;
    _error = null;
    _empty = false;
    _loading = false;
    _everLoaded = false;
    _notify();
  }

  /// 把加载结果压成一句人话（列表给条数、文本给长度、其它给类型）。
  String _summarize(Object? value) {
    if (value == null) {
      return _t('empty');
    }
    if (value is List<Object?>) {
      return _t('countItems', {'count': value.length});
    }
    if (value is String) {
      return _t('countChars', {'count': value.length});
    }
    if (value is Map<Object?, Object?>) {
      return _t('countKeys', {'count': value.length});
    }
    return value.runtimeType.toString();
  }
}

/// 用户提示只保留可理解的原因，原始异常与堆栈由日志负责。
///
/// 顶层版供页面直接复用（`_describe` 原为 [AsyncController] 私有方法，
/// 页面拿到原始异常后只能裸显示；调用方替换留给后续任务）。
/// 分类依据**同时看中文与英文**：既有系统级英文（SocketException / timeout），
/// 也有本地中文提示。
String ogLDescribeError(String label, Object error) {
  final String text = error.toString().replaceFirst('Exception: ', '');
  final String lower = text.toLowerCase();
  // i18n-allow: 这些是**匹配用的关键词**，不是界面文案。
  const String mentionsNetwork = '网络';
  const String mentionsAuth = '权限';
  const String mentionsMissing = '不存在';
  final bool network = lower.contains('socket') ||
      lower.contains('network') ||
      lower.contains('timeout') ||
      text.contains(mentionsNetwork);
  final bool auth = lower.contains('401') ||
      lower.contains('403') ||
      lower.contains('auth') ||
      lower.contains('permission') ||
      text.contains(mentionsAuth);
  final bool missing = lower.contains('404') || text.contains(mentionsMissing);
  final String reason = network
      ? _t('errorNetwork')
      : auth
          ? _t('errorAuth')
          : missing
              ? _t('errorNotFound')
              : _t('errorUnknown');
  return _t('failedWith', {'label': label, 'text': reason});
}

/// 把 [AsyncController] 的四态渲染成 Material 组件（页面不再自己判状态）。
class AsyncView<T> extends StatelessWidget {
  /// 创建视图。
  const AsyncView({
    required this.controller,
    required this.builder,
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyText,
    this.emptyAction,
    this.fill = true,
    super.key,
  });

  /// 控制器。
  final AsyncController<T> controller;

  /// 有数据时的内容构造器。
  final Widget Function(BuildContext context, T data) builder;

  /// 空态图标。
  final IconData emptyIcon;

  /// 空态文案。
  final String? emptyText;

  /// 空态动作（可选）。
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
          if (data == null) {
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
              const Center(child: OgLAsyncSkeleton()),
            );
          }
          if (controller.isEmptyResult) {
            return _animatedState(
              context,
              'empty',
              OgLAsyncEmptyPane(
                icon: emptyIcon,
                text: emptyText ?? _t('noContent'),
                action: emptyAction,
              ),
            );
          }
          final String? soft = controller.softError;
          if (soft == null) {
            return _enterData(builder(context, data));
          }
          return Column(
            children: <Widget>[
              OgLAsyncSoftErrorBar(
                message: soft,
                onDismiss: controller.dismissError,
              ),
              if (fill)
                Expanded(child: _enterData(builder(context, data)))
              else
                _enterData(builder(context, data)),
            ],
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
/// `surfaceContainerHighest` / `OgLSemanticColors.outlineStrong`，
/// 与列表底色同调、不发亮。
class OgLAsyncSkeleton extends StatelessWidget {
  /// 创建。
  ///
  /// [rows] 控制骨架行数（默认 6 行，约一屏的量感）；
  /// [rowHeight] / [leadingSize] 可覆盖默认 60 / 36，贴近真实行型。
  const OgLAsyncSkeleton({
    super.key,
    this.rows = 6,
    this.rowHeight = 60,
    this.leadingSize = 36,
  });

  /// 骨架行数（5-8 行最接近一屏列表）。
  final int rows;

  /// 单行高度（默认 60dp；传入时按真实行型给值，如设置 56 / 通知 72）。
  final double rowHeight;

  /// leading 方块尺寸（默认 36dp）。
  final double leadingSize;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 测试用的裸 MaterialApp 可能未挂 OgLSemanticColors 扩展——容错回落，
    // 生产主题（buildOgLTheme）始终注册该扩展。
    final OgLSemanticColors semantic =
        Theme.of(context).extension<OgLSemanticColors>() ??
            (scheme.brightness == Brightness.dark
                    ? OgLSemanticColors.dark
                    : OgLSemanticColors.light)
                .copyWith(
              success: scheme.primary,
              onSuccess: scheme.onPrimary,
              warning: scheme.secondary,
              onWarning: scheme.onSecondary,
              info: scheme.primary,
              onInfo: scheme.onPrimary,
              outlineStrong: scheme.outline,
            );
    // 矮窗（横屏）下 8 行固定高度会溢出：外包 SingleChildScrollView，
    // 高窗不滚动（内容小于约束），矮窗可滚（加载占位也应可看全）。
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(OgLSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (int i = 0; i < rows.clamp(1, 8); i++) ...<Widget>[
              if (i > 0) const SizedBox(height: OgLSpace.md),
              _row(scheme, semantic),
            ],
          ],
        ),
      ),
    );
  }

  /// 单行：左侧圆形块（leading）+ 右侧两行文字条（标题 / 副标题）。
  Widget _row(ColorScheme scheme, OgLSemanticColors semantic) {
    return SizedBox(
      height: rowHeight,
      child: Row(
        children: <Widget>[
          _block(
            scheme,
            semantic,
            width: leadingSize,
            height: leadingSize,
            circular: true,
          ),
          const SizedBox(width: OgLSpace.lg),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 标题条：约 70% 宽度（余量由 Expanded 吃掉）。
                FractionallySizedBox(
                  widthFactor: 0.7,
                  child: _block(scheme, semantic, height: OgLSpace.md),
                ),
                const SizedBox(height: OgLSpace.sm),
                // 副标题条：约 45% 宽度，短一截更像真实列表行。
                FractionallySizedBox(
                  widthFactor: 0.45,
                  child: _block(scheme, semantic, height: OgLSpace.sm),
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
    ColorScheme scheme,
    OgLSemanticColors semantic, {
    required double height,
    double? width,
    bool circular = false,
  }) {
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        // 底色用 surfaceContainerHighest（与列表底色同调），描边用
        // outlineStrong —— 骨架块既不发光也不糊成一片。
        color: scheme.surfaceContainerHighest,
        border: Border.all(color: semantic.outlineStrong),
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
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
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

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 矮窗（横屏）下图标+文案+按钮竖排会溢出：外包可滚（与骨架同手法）。
    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(OgLSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.error_outline,
                size: OgLIconSize.avatar,
                color: scheme.error,
              ),
              const SizedBox(height: OgLSpace.md),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.error),
              ),
              const SizedBox(height: OgLSpace.lg),
              OgMd1Button(
                label: _t('retry'),
                onPressed: onRetry,
                style: OgMd1ButtonStyle.flat,
              ),
            ],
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

  /// 可选动作（保持可选，避免大面积调用方编译错）。
  final Widget? action;

  /// 列表类页面置顶（默认居中，兼容既有页面；详见 P1-3）。
  final bool topAligned;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget pane = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Padding(
        padding: const EdgeInsets.all(OgLSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: OgLIconSize.xl, color: scheme.outline),
            const SizedBox(height: OgLSpace.md),
            Text(text, textAlign: TextAlign.center),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: OgLSpace.sm),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ],
            if (action != null) ...<Widget>[
              const SizedBox(height: OgLSpace.lg),
              action!,
            ],
          ],
        ),
      ),
    );
    if (!topAligned) {
      return Center(child: pane);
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

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.lg,
          OgLSpace.sm,
          OgLSpace.xxs,
          OgLSpace.sm,
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.warning_amber_rounded, color: scheme.onErrorContainer),
            const SizedBox(width: OgLSpace.sm),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
            IconButton(
              icon: Icon(Icons.close, color: scheme.onErrorContainer),
              tooltip: _t('ignore'),
              onPressed: onDismiss,
            ),
          ],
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
///     emptyIcon: Icons.description_outlined,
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
    this.emptyAction,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  /// 数据控制器（与 [AsyncView] 共用）。
  final AsyncController<T> controller;

  /// 数据 → 行数。
  final int Function(T data) itemCountOf;

  /// 行构建器（index 由 sliver 按需回调）。
  final Widget Function(BuildContext context, T data, int index) itemBuilder;

  /// 空态图标。
  final IconData emptyIcon;

  /// 空态文案（缺省用 `noContent`）。
  final String? emptyText;

  /// 空态动作（可选，透传给 [OgLAsyncEmptyPane]）。
  final Widget? emptyAction;

  /// 行内边距。
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? _) {
          final T? data = controller.data;
          if (data != null && !controller.isEmptyResult) {
            // ★ 数据态保持 SliverList.builder 的懒加载语义，
            //   不套动画容器（否则 300 行会一次性构建，性能倒退）。
            return SliverPadding(
              padding: padding,
              sliver: SliverList.builder(
                itemCount: itemCountOf(data),
                itemBuilder: (BuildContext context, int index) =>
                    itemBuilder(context, data, index),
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
            stateChild = OgLAsyncEmptyPane(
              icon: emptyIcon,
              text: emptyText ?? _t('noContent'),
              action: emptyAction,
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
              stateChild = const Center(child: OgLAsyncSkeleton());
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

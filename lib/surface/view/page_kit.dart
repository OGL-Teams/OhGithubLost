/// L3 展示级 · **PageKit**（页面骨架标准件，架构升级 v2 · 总纲 §5 / §6.2）。
///
/// 三件：
/// - [OgLPageScaffold]：页面壳——AppBar（可选）+ 720 限宽内容 + 刷新 + 安全区 + 底部留白；
/// - [OgLAsyncSection]：区块级四态（加载/空/错/数据），复用 [AsyncView] 的视觉，但
///   不要求整页只有一个控制器（页面可放多个区块）；
/// - [OgLFormSection]：表单分组 + [FormController] 绑定（字段错误/提交错误/提交按钮/busy）。
///
/// 约定：页面不再自己写 `Scaffold + SafeArea + ConstrainedBox(720) + RefreshIndicator` 的重复组合。
library;

import 'package:flutter/material.dart';

import '../core/i18n/og_l_i18n.dart';
import './widgets/forms/og_l_form_error.dart';
import './widgets/rows/flat_list.dart';
import 'async/async_source.dart';
import 'async/async_view.dart';
import 'forms/form_source.dart';
import 'og_l_app_bar.dart';
import 'refresh_indicator.dart';
import 'tokens/og_l_icons.dart';
import 'tokens/og_l_space.dart';
import 'tokens/og_l_window_widths.dart';

/// 取 `common` 分片文案（PageKit 内部默认文案）。
String _tc(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'common',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 页面骨架：统一 AppBar / 内容限宽 / 下拉刷新 / 安全区 / 底部留白。
///
/// ```dart
/// OgLPageScaffold(
///   title: Text(_t('title')),
///   onRefresh: () => controller.load(),
///   body: Column(children: [...]),
/// );
/// ```
class OgLPageScaffold extends StatelessWidget {
  /// 创建页面壳。
  const OgLPageScaffold({
    required this.body,
    this.title,
    this.appBar,
    this.actions,
    this.leading,
    this.onRefresh,
    this.bottomBar,
    this.floatingActionButton,
    this.contentMax = OgLWindowWidths.contentMax,
    this.padding,
    this.adaptivePadding = false,
    this.resizeToAvoidBottomInset = true,
    this.scrollable = false,
    super.key,
  });

  /// 内容。
  final Widget body;

  /// AppBar 标题（null 且 [appBar] 为 null 时表示不显示 AppBar）。
  final Widget? title;

  /// 自定义顶栏（需要 `bottom`/`scrollController` 等时传入；优先于 [title]）。
  final PreferredSizeWidget? appBar;

  /// AppBar 右侧动作。
  final List<Widget>? actions;

  /// AppBar 左侧（默认返回箭头）。
  final Widget? leading;

  /// 下拉刷新回调（提供时包 [OgLRefreshIndicator]；若 body 自己不是
  /// 滚动视图，请同时把 [scrollable] 置 true，否则下拉刷新触发不了）。
  final Future<void> Function()? onRefresh;

  /// 底部固定栏（可选）。
  final Widget? bottomBar;

  /// 悬浮按钮（可选）。
  final Widget? floatingActionButton;

  /// 内容最大宽度（默认 720）。
  final double contentMax;

  /// 内容内边距（默认 0；表单页自身用 `ogLFormPadding(context)` 传入）。
  final EdgeInsetsGeometry? padding;

  /// 三档自适应内边距（v28 · U6）：为 true 且 [padding] 为 null 时，
  /// 按 [OgLBreakpoints] 给横向留白（compact 16 / medium 24 / expanded 32）。
  ///
  /// 默认 false：既有页面保持 0 边距不变，避免一次性改掉所有页面的视觉。
  final bool adaptivePadding;

  /// 键盘弹出时是否调整视口。
  final bool resizeToAvoidBottomInset;

  /// 是否把 body 包进 `SingleChildScrollView`（body 本身是 ListView 时保持 false）。
  ///
  /// 与 [onRefresh] 同时给出时也生效（★ 审计 b3b #29：此前两者同时给出
  /// 就不包滚动视图，下拉刷新永远触发不了）；滚动视图带
  /// `AlwaysScrollableScrollPhysics`，内容不满一屏也能下拉。
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    // 三档自适应留白（v28 · U6）：仅在未显式给 padding 且开启开关时生效。
    final EdgeInsetsGeometry? resolvedPadding = padding ??
        (adaptivePadding ? OgLBreakpoints.horizontalPadding(context) : null);
    Widget content = resolvedPadding == null
        ? body
        : Padding(padding: resolvedPadding, child: body);
    if (scrollable) {
      // ★ 审计 b3b #29：不再只在 `onRefresh == null` 时包滚动视图 ——
      //   `scrollable: true` + `onRefresh` 同时给出时下拉刷新此前触发不了。
      content = SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: content,
      );
    }
    // 限宽居中：宽屏下长行难读（协议 §3 的宽屏限宽）。
    content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: contentMax),
        child: content,
      ),
    );
    if (onRefresh != null) {
      content = OgLRefreshIndicator(
        onRefresh: onRefresh!,
        child: content,
      );
    }
    final PreferredSizeWidget? resolvedAppBar = appBar ??
        (title != null
            ? OgLAppBar(title: title!, actions: actions, leading: leading)
            : null);
    final bool hasAppBar = resolvedAppBar != null;
    return Scaffold(
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      appBar: resolvedAppBar,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomBar,
      body: SafeArea(top: !hasAppBar, bottom: false, child: content),
    );
  }
}

/// 区块级四态容器：加载 / 空 / 错 / 数据。
///
/// 与 [AsyncView] 的区别：不占满整屏（不 `fill`），可供页面内多个区块并列使用；
/// 复用 [AsyncSource] 契约（`loading/error/errorMessage` 等字段由 `AsyncController` 提供）。
class OgLAsyncSection<T> extends StatelessWidget {
  /// 创建区块。
  const OgLAsyncSection({
    required this.controller,
    required this.builder,
    this.emptyIcon = OgLIcons.inboxOutlined,
    this.emptyText,
    this.emptySubtitle,
    this.emptyAction,
    this.skeleton,
    this.padding,
    super.key,
  });

  /// 异步数据源（通常为 `AsyncController<T>`）。
  final AsyncSource<T> controller;

  /// 数据构造器。
  final Widget Function(BuildContext context, T data) builder;

  /// 空态图标。
  final IconData emptyIcon;

  /// 空态文案。
  final String? emptyText;

  /// 空态次要说明（可选，透传给 [OgLAsyncEmptyPane.subtitle]）。
  final String? emptySubtitle;

  /// 空态主 CTA。
  final Widget? emptyAction;

  /// 自定义加载态（默认骨架）。
  final Widget? skeleton;

  /// 内边距。
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final Widget child = ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        if (controller.hasLoaded) {
          if (controller.isEmptyResult) {
            final Widget empty = OgLAsyncEmptyPane(
              icon: emptyIcon,
              text: emptyText ?? _tc('empty'),
              action: emptyAction,
            );
            final String? soft = controller.softError;
            if (soft == null) {
              return empty;
            }
            return Column(
              children: <Widget>[
                OgLAsyncSoftErrorBar(
                    message: soft, onDismiss: controller.dismissError),
                empty,
              ],
            );
          }
          final T value = controller.data as T;
          final String? soft = controller.softError;
          if (soft == null) {
            return builder(context, value);
          }
          return Column(
            children: <Widget>[
              OgLAsyncSoftErrorBar(
                  message: soft, onDismiss: controller.dismissError),
              builder(context, value),
            ],
          );
        }
        final String? failure = controller.error;
        if (failure != null && !controller.isLoading) {
          return OgLAsyncErrorPane(message: failure, onRetry: controller.load);
        }
        return skeleton ??
            const Align(
              alignment: Alignment.topCenter,
              child: OgLAsyncSkeleton(rows: 4),
            );
      },
    );
    return padding == null ? child : Padding(padding: padding!, child: child);
  }
}

/// 表单分组：标题 + 内容 + 提交错误卡 + 提交按钮（绑定 [FormController]）。
class OgLFormSection extends StatelessWidget {
  /// 创建表单分组。
  const OgLFormSection({
    required this.controller,
    required this.children,
    this.title,
    this.submitLabel,
    this.submitIcon,
    this.onSubmit,
    this.showSubmit = true,
    this.submittingLabel,
    super.key,
  });

  /// 表单控制器。
  final FormSource controller;

  /// 字段控件。
  final List<Widget> children;

  /// 分组标题（可选）。
  final String? title;

  /// 提交按钮文案。
  final String? submitLabel;

  /// 提交按钮图标。
  final IconData? submitIcon;

  /// 提交动作（默认调用 [FormController.submit]）。
  final Future<void> Function()? onSubmit;

  /// 是否显示提交按钮。
  final bool showSubmit;

  /// 提交中的按钮文案（可选）。
  final String? submittingLabel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // ★ 区块标题走唯一实现（[OgLSectionHeader]）+ 唯一 T2 样式
            //   （`titleMedium`）。表单页的外层已是 ogLFormPadding（左右 lg），
            //   故用 inset 版本：纵向节奏（上 xl / 下 sm）与别处一致，
            //   水平留白只由外层容器给一次。
            if (title != null) OgLSectionHeader(title!, inset: true),
            ...children,
            if (controller.submitError != null) ...<Widget>[
              const SizedBox(height: OgLSpace.sm),
              OgLFormErrorCard(controller.submitError!),
            ],
            if (showSubmit) ...<Widget>[
              const SizedBox(height: OgLSpace.lg),
              FilledButton.icon(
                onPressed: controller.busy
                    ? null
                    : () async {
                        if (onSubmit != null) {
                          await onSubmit!();
                        } else {
                          await controller.submit();
                        }
                      },
                icon: controller.busy
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(submitIcon ?? OgLIcons.check),
                label: Text(
                  controller.busy
                      ? (submittingLabel ?? _tc('loading'))
                      : (submitLabel ?? _tc('save')),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

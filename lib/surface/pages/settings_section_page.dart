/// L3 展示级 · 设置子页（单层进入式的第二层）。
///
/// 根页只放分类入口；进入本页后才展开各个可折叠分组。
/// 本页不持有任何设置状态：分组控件由 `settings_page.dart` 的状态构造后
/// 传入，避免把控制器复制一份导致两边不同步。
library;

import 'package:flutter/material.dart';

import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_space.dart';
import '../view/tokens/og_l_window_widths.dart';
import '../view/widgets/rows/og_l_list.dart';

/// 设置子页。
///
/// ## 为什么传「构建回调」而不是「Widget 列表」
/// 此前本页接收的是**推送那一刻构建好的 sections 快照**：在子页里拨开关时
/// 根页虽然重建了，但本页是独立路由、手里仍是旧实例——开关视觉状态因此
/// 永远停在进入时的值（用户反馈「按钮不刷新」）。
///
/// 现在只传 [listenable]（设置控制器）+ [buildSections]（回调）：
/// 控制器一变，本页自己重建，开关立即反映新状态。
class SettingsSectionPage extends StatefulWidget {
  /// 创建。
  const SettingsSectionPage({
    required this.title,
    required this.listenable,
    required this.buildSections,
    this.sharedTag,
    this.sharedIcon,
    this.sharedTone = OgLTone.neutral,
    super.key,
  });

  /// 与根页入口行共享的 tag（图标 + 标题接力）；为空则不参与。
  final String? sharedTag;

  /// 共享元素用的图标（与根页入口行同一个 [IconData]）。
  final IconData? sharedIcon;

  /// 图标色调（危险区用 error）。
  final OgLTone sharedTone;

  /// 标题（简短）。
  final String title;

  /// 需要监听的设置控制器（变化即重建本页）。
  final Listenable listenable;

  /// 构建本分类下的分组（每次重建都重新执行，拿到最新设置）。
  final List<Widget> Function(BuildContext context) buildSections;

  @override
  State<SettingsSectionPage> createState() => _SettingsSectionPageState();
}

class _SettingsSectionPageState extends State<SettingsSectionPage> {
  /// 入场动画只在**首帧**播放；之后因拨开关/切值触发的重建不再重播
  /// （此前每次重建都传 animate=true，整页条目重新淡入 → 「一卡一顿」）。
  bool _animateIn = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _animateIn) {
        setState(() => _animateIn = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        // ★ 入口行 ↔ 子页应用栏共享元素（根页的 Hero 源在此闭合）：图标 +
        //   标题从设置分类行生长到应用栏，与仓库页（repo_page）同一套机制。
        appBar: OgLAppBar(
          title: widget.sharedTag == null
              ? Text(widget.title)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    OgLSharedElement(
                      tag: ogLSharedTagSettingsIcon(widget.sharedTag!),
                      material: false,
                      child: OgLTonalIcon(
                        widget.sharedIcon ?? OgLIcons.settingsOutlined,
                        tone: widget.sharedTone,
                      ),
                    ),
                    const SizedBox(width: OgLSpace.sm),
                    Flexible(
                      child: OgLSharedTitle(
                        tag: ogLSharedTagSettingsTitle(widget.sharedTag!),
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        body: ListenableBuilder(
          listenable: widget.listenable,
          builder: (BuildContext context, Widget? _) {
            // 宽屏限宽居中：设置子页在 844dp 横屏不再把开关行拉到整屏。
            final double width = MediaQuery.sizeOf(context).width;
            final double side = width > OgLWindowWidths.compact
                ? ((width - OgLWindowWidths.formMax) / 2)
                    .clamp(OgLSpace.lg, double.infinity)
                : OgLSpace.lg;
            final List<Widget> wrapped = <Widget>[
              for (final Widget section in widget.buildSections(context))
                Padding(
                  padding: const EdgeInsets.only(bottom: OgLSpace.lg),
                  child: section,
                ),
            ];
            // ★ 始终用 OgLRevealList 包装（结构恒定，不切 widget 类型）。
            //   入场动画由每个 OgLReveal 自己的 State 记忆（_shown/_settled）：
            //   首次挂载播一次、拨开关重建时同位置同类型的 State 被复用，
            //   不会重播 —— 不需要也不应该用 `_revealed` 标志去翻 animate
            //   （此前在首帧 postFrame 翻标志，反而把动画掐掉了）。
            final List<Widget> children =
                OgLRevealList.of(context, wrapped, animate: _animateIn);
            return ListView(
              padding: EdgeInsets.fromLTRB(
                side,
                OgLSpace.md,
                side,
                OgLSpace.xl,
              ),
              children: children,
            );
          },
        ),
      );
}

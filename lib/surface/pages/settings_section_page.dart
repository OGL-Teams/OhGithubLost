/// L3 展示级 · 设置子页（单层进入式的第二层）。
///
/// 根页只放分类入口；进入本页后才展开各个可折叠分组。
/// 本页不持有任何设置状态：分组控件由 `settings_page.dart` 的状态构造后
/// 传入，避免把控制器复制一份导致两边不同步。
library;

import 'package:flutter/material.dart';

import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_space.dart';
import '../view/tokens/og_l_window_widths.dart';
import '../view/widgets/og_l_list.dart';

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
  /// 入场动画只在**首次**挂载时播放：之后每次重建（拨开关）直接落位，
  /// 否则每拨一次都会重放整页错峰动画，变成刺眼的闪烁。
  ///
  /// ★ 关键：首帧后用 `setState` 翻转本标志，但**始终使用 OgLRevealList**
  ///   包装（只是 animate 从 true 变 false）——widget 树结构完全不变，
  ///   不会因「OgLReveal → Padding」的类型切换整棵卸载重挂（那是卡顿根因）。
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_revealed) {
        setState(() => _revealed = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: OgLAppBar(title: Text(widget.title)),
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
            // ★ 结构恒定：始终用 OgLRevealList 包装， animate 首帧后置 false。
            //   此前用 `_revealed ? wrapped : OgLRevealList.of(...)` 切换类型，
            //   第一次拨开关就把整棵子树卸载重挂 → 一卡一顿。
            final List<Widget> children = OgLRevealList.of(
              context,
              wrapped,
              animate: !_revealed,
            );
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

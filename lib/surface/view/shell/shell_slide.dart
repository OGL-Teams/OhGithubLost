/// L3 视觉层 · 外壳切页的滑入转场（弹簧驱动，纯视觉）。
///
/// 物理参数取自动效档位质量表；**无业务、无状态**——只按 [index] 变化播放一次。
library;

import 'package:flutter/material.dart';

import '../motion/animations.dart';

class OgLShellSlide extends StatefulWidget {
  const OgLShellSlide({required this.index, required this.child, super.key});

  /// 当前索引（变化即触发一次入场）。
  final int index;

  /// 页面内容。
  final Widget child;

  @override
  State<OgLShellSlide> createState() => OgLShellSlideState();
}

class OgLShellSlideState extends State<OgLShellSlide>
    with SingleTickerProviderStateMixin {
  /// 弹簧驱动的进度控制器。
  ///
  /// ★ G-09：上下界收回 `[0, 1]`——此前放开到 `[-1, 2]` 让欠阻尼弹簧过冲，
  ///   切 tab 时内容会越界冲出，破坏顶边锚点。位移与透明度在 build 里再做
  ///   一次 `[0,1]` 夹紧，保证即使 SpringSimulation 越界也不产生过冲/鬼影。
  ///
  /// ★ 7.4.1：改成在 `initState` 里**提前建好**（而不是 `late final` 首次
  /// 访问才建）——这就是切 tab 这条**全屏动画**的"预加载"：`Ticker` 的创建 /
  /// 注册（以及控制器上的一整套监听列表初始化）成本被挪到页面挂载时，
  /// 而不是挪到你按下 tab 的那一帧里去付。语义不变（初值仍是 1 = 已落位）。
  late AnimationController _controller;

  /// 起始水平位移（正=从右进入，负=从左进入）。
  double _from = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration.zero,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant OgLShellSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) {
      return;
    }
    final bool animate = OgLAnim.enabled(context);
    if (!animate) {
      _from = 0;
      _controller.value = 1;
      return;
    }
    // 上一次切换尚未落位：让它跑完，避免位置跳变（弹簧本身就是"可中断"的，
    // 这里只是不把同一段位移硬生生打断成两段相反方向）。
    if (_controller.isAnimating) {
      return;
    }
    // 位移距离由档位表给出，表内已封顶在屏宽 2%（G-09：切 tab 不"整页横飞"、
    // 顶边锚点稳定）。此处**不再 clamp** —— 曾经的 `.clamp(0.0, 0.02)` 把
    // 2–6 档全压成 0.02，导致 1 档调到 6 档位移毫无变化（假分级）。
    final double distance = OgLAnim.shellOffset(context);
    _from = widget.index > oldWidget.index ? distance : -distance;
    // **物理弹簧**驱动（不是固定时长）：更"跟手 / 丝滑"，
    // 档位越高、回弹越明显（档位 1 临界阻尼，不振荡）。
    OgLSpring.run(_controller, context, from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 切 tab 也是"大体积动画"，且**基于物理**：进度由弹簧给出。
    //
    // ★ 只做位移，**不做整页透明度**：`Opacity` 只要不是 1.0 就要为整页开一次
    //   `saveLayer`（全屏离屏合成），而这里透明度只在 0.94→1.0 之间变化——
    //   6% 的差异几乎看不出来，却要在整段动画的每一帧付全屏合成的成本。
    //   位移（≤2% 屏宽）+ `RepaintBoundary` 是纯图层变换，代价低一个量级。
    //   t 与位移仍夹紧到 [0,1]：禁止弹簧过冲破坏顶边锚点（G-09）。
    return AnimatedBuilder(
      animation: _controller,
      // RepaintBoundary：切 tab 时只做图层位移、不重绘整页。
      builder: (BuildContext context, Widget? child) {
        final double t = _controller.value.clamp(0.0, 1.0);
        return RepaintBoundary(
          child: FractionalTranslation(
            translation: Offset(_from * (1 - t), 0),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// L3 展示级 · 动效工具箱（**只从档位质量表取值**）。
///
/// ## 两条纪律（5.2）
/// 1. **不硬编码**：时长 / 位移 / 缩放 / 缓动一律经 [OgLAnim] 读
///    [OgLOAnimQuality]（`motion.dart` 的档位表）。CI 的 `tool/motion_audit.py`
///    会拦下 `lib/surface/**` 里私造的 `Duration(milliseconds: …)`。
/// 2. **降档 = 降质量，不是砍功能**：
///    - 档位 `0` 静默（时长 0、无位移缩放）；
///    - 档位 `1` 最保守（只淡入、最短时长、错峰只覆盖前几项）；
///    - 档位 `2` 标准（淡入 + 小位移）；
///    - 档位 `3` 拉满（淡入 + 较大位移 + 轻微缩放 + 最广错峰）。
///
/// 另外：**入场动画按档位限项**。长列表里给每一项都挂动画，代价随行数线性增长，
/// 这正是"列表滑动发涩"的常见来源；[OgLAnim.staggerOf] 对超出档位上限的序号
/// 返回 `null`（保守档 = **该项不参与动画**）或**钳制到本档最大错峰时长**
/// （全覆盖档，保证"每个控件都动"且**顺序单调**），[OgLReveal] 见到 `null`
/// 就直接静态渲染（不进入动画）。
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../tokens/og_l_space.dart';
import './motion.dart';

/// 动效时长 / 位移 / 开关（全部来自档位质量表）。
abstract final class OgLAnim {
  /// 当前档位（未挂载作用域时按 1）。
  static int level(BuildContext context) => OgLMotionScope.levelOf(context);

  /// 当前是否允许动画（档位 0 或系统「减少动效」时为否）。
  ///
  /// **窄选择器**：只订阅 `disableAnimations`，不再因为键盘 insets / 旋转等
  /// 与自己无关的 MediaQuery 变化而重建（列表项里调用尤其重要）。
  static bool enabled(BuildContext context) =>
      level(context) > 0 && !MediaQuery.disableAnimationsOf(context);

  /// 当前档位的质量表。
  static OgLOAnimQuality quality(BuildContext context) {
    final int lv = enabled(context) ? level(context) : 0;
    return OgLOAnimQuality.of(lv);
  }

  /// 快（短反馈）。
  static Duration fast(BuildContext context) => quality(context).fast;

  /// 中（入场 / 状态变化）。
  static Duration medium(BuildContext context) => quality(context).medium;

  /// 慢（较大范围的变化，如整主题切换）。
  static Duration slow(BuildContext context) => quality(context).slow;

  /// 统一缓动。
  static Curve curve(BuildContext context) => quality(context).curve;

  /// 入场位移（占自身高度比例；0 = 只淡入）。
  static double revealOffset(BuildContext context) =>
      quality(context).revealOffset;

  /// 入场缩放起点（1 = 不缩放）。
  static double revealScale(BuildContext context) =>
      quality(context).revealScaleFrom;

  /// 大体积动画（整页 / 半页）统一曲线：起步快、收尾柔。
  static Curve largeCurve(BuildContext context) => quality(context).largeCurve;

  /// 收尾曲线（"Q弹"）：只有拉满档带轻微回弹，其余档位纯减速。
  ///
  /// **只用于位移 / 缩放**，不要用在透明度上（透明度插值不能超过 1）。
  static Curve settleCurve(BuildContext context) =>
      quality(context).settleCurve;

  /// 物理弹簧；档位 `0`（无动画）为 `null`。
  static SpringDescription? spring(BuildContext context) =>
      quality(context).spring;

  /// 允许的最大模糊半径（0 = 不模糊）。模糊是最贵的效果：一次
  /// `ImageFiltered` 就是一次 `saveLayer`，必须由调用方按"项数上限"再收一次
  /// （见 `OgLReveal.allowBlur`）。
  static double blurSigma(BuildContext context) => quality(context).blurSigma;

  /// 是否启用**共享元素**（容器变换 · 基础版）：只在标准档及以上。
  ///
  /// 低档位直接退回普通的页面过渡——"降档 = 降质量"，而不是砍掉导航本身。
  /// 是否启用共享元素（跨页变形）。
  ///
  /// 必须同时满足「档位 ≥ 2」与 [enabled]（后者含系统/设置的「减少动效」）：
  /// Flutter 的 Hero 飞行不读 App 自己 copyWith 的 `MediaQuery.disableAnimations`，
  /// 若这里不拦，开了「减少动效」后 Hero 会是整条链上唯一还在飞的动画。
  static bool sharedElement(BuildContext context) =>
      enabled(context) && level(context) >= 2;

  /// 大体积内容切换（loading → data）时长。
  static Duration stateSwapDuration(BuildContext context) =>
      quality(context).stateSwapDuration;

  /// 大体积内容切换的起始缩放（1 = 不缩放）。
  static double stateSwapScale(BuildContext context) {
    // 复用全页过渡的缩放量级：低档不缩放，中/高档各给一点点。
    final double from = quality(context).transitionScaleFrom;
    return from >= 1 ? 1 : from;
  }

  /// 切 tab 的滑动时长。
  static Duration shellDuration(BuildContext context) =>
      quality(context).shellDuration;

  /// 切 tab 的位移比例。
  static double shellOffset(BuildContext context) =>
      quality(context).shellOffset;

  /// 整页翻页（引导页）时长。
  static Duration pageViewDuration(BuildContext context) =>
      quality(context).pageViewDuration;

  /// 半页弹层（底部面板）时长。
  static Duration sheetDuration(BuildContext context) =>
      quality(context).sheetDuration;

  /// 列表错峰延迟（**单调不减**）；超出本档错峰上限的项钳制到上限时长。
  ///
  /// - 静默档 / `index < 0` → `null`（该项不参与入场动画）；
  /// - 保守档位（`revealAll == false`，1 档）超限 → `null`（尾部直接静态渲染）；
  /// - 全覆盖档位（`revealAll == true`）超限 → **钳制到 `step × maxIndex`**。
  ///
  /// ★ B6 · 动画专项 P1（报告 §2.3b / 清单 3）：超限项此前返回 [Duration.zero]，
  ///   于是它们 t=0 就起播，而紧邻的第 `staggerMaxIndex` 项要到
  ///   `step × maxIndex` 才起播（3 档 576ms、6 档 1920ms）——**第 17 / 33 项
  ///   比它前一项先出现**，长列表看起来"倒序乱跳"。钳制后 `staggerOf` 随
  ///   `index` 单调不减：尾部一批项同时出现，不会抢跑到前面去。
  static Duration? staggerOf(BuildContext context, int index) {
    final OgLOAnimQuality q = quality(context);
    if (!q.animates || index < 0) {
      return null;
    }
    if (index <= q.staggerMaxIndex) {
      return q.staggerStep * index;
    }
    // 超出"错峰"范围：全覆盖档位仍参与动画，但**延迟取本档上限**（不再回 0）；
    // 保守档位让尾部直接静态渲染，避免长列表尾部一堆项同时起动画。
    return q.revealAll ? q.staggerStep * q.staggerMaxIndex : null;
  }

  /// **覆盖面**：是否每个控件都参与入场动画。
  static bool revealAll(BuildContext context) => quality(context).revealAll;

  /// 列表交错方向：奇数项从右、偶数项从左淡入。
  ///
  /// 只在 `max` / `ultra`（level ≥ 5）启用——交错是有"编排感"的表达，
  /// 在中低档位会显得花哨，也会让长列表的视觉噪音变大。
  static bool alternateSlide(BuildContext context) =>
      quality(context).level >= 5;
}

/// 物理弹簧驱动器（"厂商级"动效 · 基础版）。
///
/// 现代系统动效的共同点是**基于物理**：不是"固定时长 + 曲线"，而是由
/// 刚度 / 阻尼决定运动；因此它能被**随时打断**——再次触发时从当前位置与
/// 当前速度继续，而不是从头重播。这就是"跟手 / 丝滑"的来源。
///
/// 档位分级：`0` 无动画（直接落位）；`1` 过阻尼（不振荡、最快、最保守）；
/// `2` / `3` 欠阻尼（轻微回弹），档位越高回弹越明显。
abstract final class OgLSpring {
  /// 用当前档位的弹簧把 [controller] 从 [from] 驱动到 [to]。
  ///
  /// [velocity] 传中断时的当前速度即可**无缝续跑**。
  static void run(
    AnimationController controller,
    BuildContext context, {
    required double from,
    double to = 1,
    double velocity = 0,
  }) {
    final SpringDescription? spec = OgLAnim.spring(context);
    if (spec == null) {
      controller.value = to;
      return;
    }
    controller.animateWith(SpringSimulation(spec, from, to, velocity));
  }
}

/// 入场动画：淡入（+ 档位允许时叠加位移 / 缩放）。
///
/// - [delay] 传 `null`（或 [OgLAnim.staggerOf] 超出上限时的返回值）→ **不做动画**；
/// - 档位 `0` / 系统减少动效 → 直接显示；
/// - 动画期间子控件包在 `RepaintBoundary` 里：每帧只重合成，不重绘列表项内容。
class OgLReveal extends StatefulWidget {
  /// 创建入场包装。
  const OgLReveal({
    required this.child,
    this.delay,
    this.horizontal = false,
    this.slideDirection = 1,
    this.allowBlur = false,
    super.key,
  });

  /// 子控件。
  final Widget child;

  /// 延迟（用于列表错峰）；`null` = 不播放动画。
  final Duration? delay;

  /// 是否从**侧方**滑入（默认纵向）。
  final bool horizontal;

  /// 侧滑方向：1 = 从右/下进入，-1 = 从左/上进入。
  final int slideDirection;

  /// 是否允许模糊入场。默认 `false`；只有前几项（`index < _kBlurItemLimit`）才开。
  ///
  /// 为什么需要：模糊是 `ImageFiltered` → 一次 `saveLayer`。一个长列表在
  /// `high` 以上档位会同时出现十几到几十层离屏合成，滚动直接掉帧——这正是
  /// "动画越用越卡"的典型来源。只有前几项（用户真正会看到"入场"的那几项）
  /// 才值得付这笔钱，见 [OgLRevealList.of] 的 [_kBlurItemLimit]。
  final bool allowBlur;

  @override
  State<OgLReveal> createState() => _OgLRevealState();
}

class _OgLRevealState extends State<OgLReveal> {
  bool _shown = false;

  /// 动画是否已彻底落位。
  ///
  /// 落位后直接返回 [child]，卸掉 4 个 `Animated*`（每个都持有独立的
  /// `AnimationController` 并每帧 setState）与一层 `RepaintBoundary`。
  /// 长列表里每项都挂 `OgLReveal`，常驻对象会随可见项线性增长。
  bool _settled = false;

  /// 待触发的**错峰延时**（可取消）。
  ///
  /// ★ 为什么不用 `Future<void>.delayed`（7.4.1 资源修复）：
  /// `Future.delayed` **无法取消**，它的回调闭包会一直捕获本 `State`（以及它
  /// 背后整棵 Element 子树）直到延时耗尽。而 [OgLReveal] 大量出现在**列表项
  /// 构建器**里（`dashboard_page` / `search_page` / `repo_page` /
  /// `notifications_page`）与**每个页面的根级子项**里（`OgLRevealList`）：
  /// - 快速滚动时，项在不停地创建 / 卸载，每次卸载都会留下一个仍然挂着
  ///   `this` 的延时闭包（档位 3 下最长 16 × 36ms ≈ 576ms）；
  /// - 反复翻页时，同一时刻可以同时挂着成百上千个这样的闭包——它们既拖住
  ///   GC（已卸载的 State 与子树迟迟回收不掉），又会在 State 早已 `dispose`
  ///   之后照旧被唤醒（只是靠 `mounted` 兜住，不报错但纯属白做功）。
  ///
  /// 这正是"反复翻页后动画越来越卡"的一类**持有型 / 分配型**来源。
  /// 改成持有 [Timer] 并在 [dispose] 里 `cancel`，State 在卸载当帧即可回收。
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void didUpdateWidget(covariant OgLReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 档位从低切到高（或反之）时重新判定一次：档位变化不该让已显示的项回弹。
    if (oldWidget.delay != widget.delay && widget.delay == null) {
      _delayTimer?.cancel();
      _delayTimer = null;
      _shown = true;
    }
  }

  @override
  void dispose() {
    // ★ 取消未完成的入场延时：不取消 = 回调闭包继续持有本 State（资源泄漏）。
    _delayTimer?.cancel();
    _delayTimer = null;
    super.dispose();
  }

  void _start() {
    if (!mounted || _shown) {
      return;
    }
    final Duration? delay = widget.delay;
    if (!OgLAnim.enabled(context) || delay == null) {
      // build 在这两种情况下都会直接返回 child，_shown 无人读取，
      // 不需要 setState（否则每个静态项首帧后都白重建一次）。
      _shown = true;
      return;
    }
    if (delay == Duration.zero) {
      setState(() => _shown = true);
      return;
    }
    _delayTimer = Timer(delay, () {
      _delayTimer = null;
      if (mounted) {
        setState(() => _shown = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!OgLAnim.enabled(context) || widget.delay == null) {
      return widget.child;
    }
    // 已落位：卸掉全部隐式动画与绘制边界，只留内容本身。
    if (_settled) {
      return widget.child;
    }
    final Duration duration = OgLAnim.medium(context);
    final Curve curve = OgLAnim.curve(context);
    // 位移 / 缩放走"收尾曲线"：拉满档带**轻微回弹**（"Q弹"基础版）；
    // 淡入仍用纯减速曲线——透明度插值绝不能超过 1。
    final Curve settle = OgLAnim.settleCurve(context);
    final double offset = OgLAnim.revealOffset(context);
    final double scaleFrom = OgLAnim.revealScale(context);

    // 由内到外叠：模糊 → 淡入 → （可选）位移 → （可选）缩放。
    // ★ 模糊只在 xhigh 及以上档位启用（blurSigma > 0）：`ImageFiltered` 是
    //   一次额外 saveLayer，低档位开它反而掉帧，因此按档位严格门控。
    final double blur = widget.allowBlur ? OgLAnim.blurSigma(context) : 0;
    Widget result = widget.child;
    if (blur > 0) {
      result = AnimatedBlur(
        sigma: _shown ? 0 : blur,
        duration: duration,
        curve: curve,
        child: result,
      );
    }
    if (scaleFrom < 1) {
      result = AnimatedScale(
        scale: _shown ? 1 : scaleFrom,
        duration: duration,
        curve: settle,
        child: result,
      );
    }
    if (offset > 0) {
      final Offset from = widget.horizontal
          ? Offset(offset * (widget.slideDirection >= 0 ? 1 : -1), 0)
          : Offset(0, offset);
      result = AnimatedSlide(
        offset: _shown ? Offset.zero : from,
        duration: duration,
        curve: settle,
        child: result,
      );
    }
    result = AnimatedOpacity(
      opacity: _shown ? 1 : 0,
      duration: duration,
      curve: curve,
      // 落位后把子树换成纯内容，释放 4 个 controller 与 RepaintBoundary。
      onEnd: () {
        if (mounted && _shown) {
          setState(() => _settled = true);
        }
      },
      child: result,
    );
    // 每项独立绘制边界：动画期间不牵连整列表重绘。
    return RepaintBoundary(child: result);
  }
}

/// **大体积内容切换**：整页 / 半页内容（loading → data、页面级状态）换用
/// 「快速淡入 + 极轻缩放」。
///
/// 为什么单独做成一个组件：
/// - 大体积内容用纯淡入会"发闷"，用位移又容易和页面过渡打架——
///   **淡入 + 极轻缩放**是最稳的"灵动"组合，且几乎不增加绘制成本
///   （缩放幅度 ≤ 1%、外层仍有 `RepaintBoundary`）；
/// - 缩放属于"会被低档位关掉的效果"，因此它的取值、曲线、时长都从
///   `OgLOAnimQuality` 来；门禁（`tool/motion_audit.py`）只允许在**本文件**
///   与 `motion.dart` 里出现 `ScaleTransition`，避免各处私自造效果。
class OgLSurfaceSwitch extends StatelessWidget {
  /// 创建。
  const OgLSurfaceSwitch({required this.child, super.key});

  /// 当前内容（用 `Key` 区分不同状态即可触发切换）。
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Duration duration = OgLAnim.stateSwapDuration(context);
    final Curve curve = OgLAnim.largeCurve(context);
    // 缩放另用"收尾曲线"（拉满档轻微回弹）；**透明度不参与回弹**。
    final Curve settle = OgLAnim.settleCurve(context);
    final double from = OgLAnim.stateSwapScale(context);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: curve,
      switchOutCurve: Curves.easeOut,
      transitionBuilder: (Widget current, Animation<double> animation) {
        if (from >= 1) {
          // 低档：只淡入（不缩放）——最保守但仍"有反应"。
          return FadeTransition(opacity: animation, child: current);
        }
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            // CurveTween.animate 不注册监听（CurvedAnimation 会给 parent
            // 挂 statusListener 且只有 dispose 才摘 —— 每次切换都造一个）。
            scale: Tween<double>(begin: from, end: 1)
                .animate(CurveTween(curve: settle).animate(animation)),
            child: current,
          ),
        );
      },
      child: child,
    );
  }
}

/// 把一串子控件逐个包上 [OgLReveal]（**自动错峰**），做"整栏 / 整页全覆盖"。
///
/// 它**不改布局、不改滚动**，只是把 `children` 里每个控件包一层入场动画；
/// 是否真的动、错峰多少，完全由档位决定（见 [OgLAnim.staggerOf] 与
/// [OgLOAnimQuality.revealAll]）。
///
/// 用法：`children: OgLRevealList.of(context, <Widget>[a, b, c])`。
/// 列表里允许"模糊入场"的最大序号（含）。超过的项只做淡入 / 位移 / 缩放。
const int _kBlurItemLimit = 6;

abstract final class OgLRevealList {
  /// 返回包好入场动画的子控件列表。
  ///
  /// ★ `Expanded` / `Flexible` 必须保持 **Flex 的直接子节点**，否则
  ///   `ParentData` 会套到错误的 RenderObject 上（线上实测：
  ///   "Incorrect use of ParentDataWidget"）。检测到这类子项时把整个
  ///   Reveal 结果交回给外层 Flex（用 `Expanded` 包 Reveal，flex 透传），
  ///   而不是简单再包一层。
  /// [animate] 为 false 时所有项 `delay: null` = 直接渲染、不播入场。
  ///
  /// ★ 用途：页面首帧后需要重建（如拨设置开关）时传 false。此时 widget
  ///   结构与首帧完全一致（仍是 `OgLReveal`），只是不动画——不会因 widget
  ///   类型变化触发整棵子树卸载重挂（那正是设置页「一卡一顿」的根因）。
  static List<Widget> of(BuildContext context, List<Widget> children,
      {bool animate = true}) {
    final List<Widget> out = <Widget>[];
    // 高阶档位：相邻项左右交错淡入（偶数 → 左，奇数 → 右）。
    final bool alternate = OgLAnim.alternateSlide(context);
    for (int i = 0; i < children.length; i++) {
      final Widget child = children[i];
      // 参数只算一次：此前 Expanded/Flexible 分支另造一个 OgLReveal，
      // 把 allowBlur / horizontal / slideDirection 全丢了（allowBlur 回落
      // 默认值），第 7 项以后仍会开 ImageFiltered。
      final Duration? delay = animate ? OgLAnim.staggerOf(context, i) : null;
      final bool blur = i < _kBlurItemLimit;
      final int slideDir = i.isEven ? -1 : 1;
      Widget wrap(Widget inner) => OgLReveal(
            delay: delay,
            horizontal: alternate,
            slideDirection: slideDir,
            allowBlur: blur,
            child: inner,
          );
      if (child is Expanded) {
        // Expanded 保持在 Flex 直接子节点位置，Reveal 下沉到它的 child。
        out.add(Expanded(flex: child.flex, child: wrap(child.child)));
      } else if (child is Flexible) {
        out.add(Flexible(
          flex: child.flex,
          fit: child.fit,
          child: wrap(child.child),
        ));
      } else {
        out.add(wrap(child));
      }
    }
    return out;
  }
}

/// **共享元素**（容器变换 · 基础版）：把列表里的"名称"与详情页的标题
/// 连成一次飞行（`Hero`），做出厂商常演示的"空间连续感"。
///
/// 为什么只包"名称"而不是整张卡：
/// - `Hero` 需要源 / 目标各有一个**同 tag** 的挂点，名称是最稳、
///   最不容易引起布局跳动的锚点；
/// - 名称天然唯一（仓库 `fullName`），tag 不会撞车。
///
/// 档位分级：标准档及以上才启用；低档位 / 系统"减少动效"直接返回 child
/// （退回普通页面过渡）——"降档 = 降质量"，而不是砍掉导航。
/// **共享元素**（组件跨页变形）。
///
/// 两侧（来源页 / 目标页）用**同一个 [tag]** 包住要"接力"的控件：跳转时该控件
/// 从来源位置生长到目标位置，用一次连续的位形变化替代"整页切走再切来"。
///
/// ## 为什么必须成对
/// `Hero` 只有在**当前路由**与**目标路由**上同时存在同 tag 的实例时才会飞。
/// 只在单侧包一层是**死代码**——不报错、也永远不动。本项目曾只在首页包了、
/// 仓库页没包，于是"共享元素"看起来"没实现"。新增用法时务必两边一起加，
/// 成对性守卫是 `test/surface/shared_element_test.dart`（源码断言两侧都有调用方）——
/// `tool/motion_coverage_audit.py` **没有**这项检查（v29 B8 已更正旧说法）。
///
/// ## 降档语义
/// 低档位直接返回原控件（无 Hero）——"降档 = 降质量"，导航本身不受影响。
class OgLSharedElement extends StatelessWidget {
  /// 创建。
  const OgLSharedElement({
    required this.tag,
    required this.child,
    this.material = true,
    super.key,
  });

  /// 两侧必须一致的标识（约定见 [ogLSharedTagRepoIcon] 等常量）。
  final Object tag;

  /// 参与接力的内容。
  final Widget child;

  /// 是否套一层透明 `Material`。
  ///
  /// 飞行期间子控件被搬进 Overlay：文字需要 `Material` 提供文本样式上下文，
  /// 否则会掉到默认样式（字号/颜色突变）。纯图形（图标）可关掉省一层。
  final bool material;

  @override
  Widget build(BuildContext context) {
    if (!OgLAnim.sharedElement(context)) {
      return child;
    }
    final Widget content = material
        ? Material(type: MaterialType.transparency, child: child)
        : child;
    return Hero(
      tag: tag,
      // 手势返回（iOS 侧滑 / Android 预测性返回）也要参与接力。
      transitionOnUserGestures: true,
      // ★ 默认 flight shuttle 会把**目标**子控件塞进被动画驱动的 Positioned
      //   （约束随矩形每帧变化）：文字会重新排版而不是缩放。这里只做淡入，
      //   几何仍由 Hero 的矩形插值负责——短标题（owner/name、图标）观感干净，
      //   也不会出现"字被拉宽"的畸变。
      flightShuttleBuilder: _ogLSharedFlight,
      child: content,
    );
  }
}

/// 共享元素的飞行外壳：纯淡入（几何由 Hero 负责）。
Widget _ogLSharedFlight(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final Hero toHero = toHeroContext.widget as Hero;
  return FadeTransition(
    // 用前置一点的曲线：飞行前段就基本不透明，避免"半透明字迹飘过"。
    // CurveTween 不注册监听（shuttle 每次重建都 new CurvedAnimation 会累积监听）。
    opacity: CurveTween(curve: Curves.easeOut).animate(animation),
    child: toHero.child,
  );
}

/// 仓库列表行 → 仓库页应用栏：文字接力用 tag。
///
/// `scope` 区分**来源页**：底栏用 `IndexedStack`，首页与发现页同路由同时存活，
/// 若两页用同一 tag 会触发「multiple heroes share the same tag」。
/// 约定：首页 `home`、搜索/发现 `search`；仓库页按来源传入相同 scope 才能接力。
String ogLSharedTagRepoTitle(String fullName, {String scope = 'home'}) =>
    'ogl-repo-title:$scope:$fullName';

/// 仓库列表行 → 仓库页应用栏左侧图标：图形接力用 tag。
String ogLSharedTagRepoIcon(String fullName, {String scope = 'home'}) =>
    'ogl-repo-icon:$scope:$fullName';

/// Gist 列表行 → Gist 详情页应用栏：标题接力用 tag。
String ogLSharedTagGistTitle(String gistId) => 'ogl-gist-title:$gistId';

/// Gist 列表行 → Gist 详情页应用栏：图标接力用 tag。
String ogLSharedTagGistIcon(String gistId) => 'ogl-gist-icon:$gistId';

/// 设置根页入口行 → 设置子页应用栏：标题接力用 tag。
String ogLSharedTagSettingsTitle(String sectionId) =>
    'ogl-settings-title:$sectionId';

/// 仓库议题列表行 → 议题详情应用栏：标题接力用 tag。
String ogLSharedTagIssueTitle(String repoFullName, int number) =>
    'ogl-issue-title:$repoFullName#$number';

/// 仓库 PR 列表行 → PR 详情页应用栏：标题接力用 tag。
String ogLSharedTagPullTitle(String repoFullName, int number) =>
    'ogl-pull-title:$repoFullName#$number';

/// 仓库发布列表行 → 发布详情页应用栏：标题接力用 tag。
String ogLSharedTagReleaseTitle(String repoFullName, String tagName) =>
    'ogl-release-title:$repoFullName:$tagName';

/// 仓库提交列表行 → 提交详情页应用栏：标题接力用 tag。
String ogLSharedTagCommitTitle(String repoFullName, String sha) =>
    'ogl-commit-title:$repoFullName:$sha';

/// 仓库运行列表行 → 运行详情页应用栏：标题接力用 tag。
String ogLSharedTagRunTitle(String repoFullName, int runId) =>
    'ogl-run-title:$repoFullName#$runId';

/// 设置根页入口行 → 设置子页应用栏：图标接力用 tag。
String ogLSharedTagSettingsIcon(String sectionId) =>
    'ogl-settings-icon:$sectionId';

/// 仓库代码页文件行 → 文件预览 / 代码编辑器应用栏：标题接力用 tag。
///
/// ★ v30 批3-B（P1-9）：本批**只落工厂**，不要在单侧先挂 [OgLSharedElement]
///   ——`Hero` 只在当前路由与目标路由同时存在同 tag 实例时才飞，单侧包一层是
///   死代码（见上方"为什么必须成对"）。配对落点：源侧
///   `repo/code/repo_code_tab.dart` 的文件行，目标侧 `file_preview_page.dart`
///   / `code_editor_page.dart` 的 `OgLAppBar.title`；两侧的共享子控件都写
///   `tag: ogLSharedTagFilePath(...)`，文案统一用文件路径本身。
String ogLSharedTagFilePath(String repoFullName, String path) =>
    'ogl-file-title:$repoFullName:$path';

/// 草稿列表行 → 代码编辑器应用栏：标题接力用 tag。
///
/// 配对落点：`drafts_page.dart` 行标题 ↔ `code_editor_page.dart` 应用栏
/// （两侧同批落地、文案取草稿标题）。
String ogLSharedTagDraft(String draftId) => 'ogl-draft-title:$draftId';

/// 工作流入口 → 手动触发页应用栏：标题接力用 tag。
///
/// 配对落点：actions tab 的工作流入口 ↔ `workflow_dispatch_page.dart` 应用栏
/// （该页当前 AppBar 是静态「手动触发」，正式挂载前需先补源侧行标题）。
String ogLSharedTagWorkflow(String repoFullName, String workflowName) =>
    'ogl-workflow-title:$repoFullName:$workflowName';

// ─────────────────── 共享标题**文案**（两侧必须同一表达式） ──────────────────
//
// ★ v30 批3-B（P1-1）：飞行外壳只淡入 `toHero.child`（[_ogLSharedFlight]），
//   所以两侧文案必须**逐字符相同**，否则起飞瞬间文字就被换成目标侧内容。
//   这里把文案收敛成函数：两侧调用同一个函数 = 结构上不可能再写歪。
//   语义优先：不为了对齐裁掉标题——编号 / 状态等挪到**非共享**的独立元素里。

/// 议题 / PR 共享标题文案：`#N 标题`（列表行与详情页应用栏共用）。
String ogLSharedNumberedTitle(int number, String title) => '#$number $title';

/// 发布共享标题文案：`tagName`，带 name 时补 ` · name`（两侧共用）。
String ogLSharedReleaseTitle(String tagName, String? name) =>
    name == null || name.isEmpty ? tagName : '$tagName · $name';

/// 提交共享标题文案：提交信息首行；首行为空时回落短 SHA（两侧共用）。
String ogLSharedCommitTitle(String subject, String shortSha) =>
    subject.isEmpty ? shortSha : subject;

/// 运行共享标题文案：优先 `display_title`，缺失回落工作流 `name`（两侧共用）。
String ogLSharedRunTitle(String displayTitle, String name) =>
    displayTitle.isEmpty ? name : displayTitle;

/// 兼容旧名（仅文字接力）。新代码请直接用 [OgLSharedElement]。
class OgLSharedTitle extends StatelessWidget {
  /// 创建。
  const OgLSharedTitle({required this.tag, required this.child, super.key});

  /// 两侧必须一致的标识。
  final Object tag;

  /// 标题内容。
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      OgLSharedElement(tag: tag, child: child);
}

/// 动画分隔线：从左向右展开 + 淡入（列表/分组统一使用）。
///
/// 放在动效工具箱内，时长为 0 时直接返回静态分隔线；不使用 Shader，
/// 只是单层 Opacity + Transform，列表重绘成本可控。
class OgLDivider extends StatelessWidget {
  /// 创建。
  const OgLDivider({
    this.height = 1,
    this.indent = 0,
    this.endIndent = 0,
    this.color,
    this.thickness = 1,
    this.animate = true,
    super.key,
  });

  /// inset 分隔线：左右都缩进到内容起点（HIG inset separator）。
  ///
  /// ★ v30 批6-B（V-23）：这是全站**唯一**的"内缩分隔线"实现 —— 设置页
  /// 分组（原 `_SettingsInsetDivider`）、关于页行组（原 `_GroupDivider`）
  /// 与任何"行内容左右留白 = `OgLSpace.lg`"的列表都直接用它，
  /// 不再另写私有 `_XxxInsetDivider` 类。
  const OgLDivider.inset({
    this.height = 1,
    this.color,
    this.thickness = 1,
    this.animate = true,
    super.key,
  })  : indent = OgLSpace.lg,
        endIndent = OgLSpace.lg;

  /// 高度。
  final double height;

  /// 左缩进。
  final double indent;

  /// 右缩进。
  final double endIndent;

  /// 颜色（默认主题 outlineVariant）。
  final Color? color;

  /// 线宽（默认 1；`height` 只管占位高度，不再兼任线宽）。
  ///
  /// ★ v30 批6-B（V-23）：此前 `thickness: height` 把"占位高度"当线宽用 ——
  ///   `height: 24` 的段间分隔线会画成 24px 的实心色块（设置页加速段）。
  final double thickness;

  /// 是否播展开动画（默认 `true`）。
  ///
  /// ★ v30 批6-B（V-57）：`docs/UI_GRADING.md` §12 早已要求
  /// `ListView.separated` 的 `separatorBuilder` 与被回收的列表行传
  /// `animate: false`，但本组件此前**没有这个形参**（规范不可执行）。
  /// 现在补上：这些位置必须显式传 `false`，否则
  /// `TweenAnimationBuilder(begin: 0)` 会随 Element 回收重播。
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final Widget line = Divider(
      height: height,
      thickness: thickness,
      indent: indent,
      endIndent: endIndent,
      color: color,
    );
    if (!animate || !OgLAnim.enabled(context)) {
      return line;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: OgLAnim.medium(context),
      curve: OgLAnim.curve(context),
      builder: (BuildContext context, double value, Widget? child) => Opacity(
        opacity: value.clamp(0.0, 1.0),
        child: Transform.scale(
          scaleX: value.clamp(0.0, 1.0),
          alignment: AlignmentDirectional.centerStart,
          child: child,
        ),
      ),
      child: line,
    );
  }
}

/// 按压缩放反馈：点下去轻微收缩、松手回弹。
///
/// 为什么需要它：列表行 / 卡片此前只有 Material 的涟漪（水波），在
/// 触屏上"按住了"的确认感很弱；iOS / 现代 Android 都用 0.97 级别的
/// 缩放给出即时反馈。档位 0（静默）完全不缩放。
class OgLPressScale extends StatefulWidget {
  /// 创建。
  const OgLPressScale({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.97,
    super.key,
  });

  /// 子控件。
  final Widget child;

  /// 点击回调（可为空，仅要视觉反馈时传 null）。
  final VoidCallback? onTap;

  /// 长按回调。
  final VoidCallback? onLongPress;

  /// 按下时的缩放比例。
  final double scale;

  @override
  State<OgLPressScale> createState() => _OgLPressScaleState();
}

class _OgLPressScaleState extends State<OgLPressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final double target = _down ? widget.scale : 1.0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (TapDownDetails details) {
        if (OgLAnim.enabled(context)) {
          setState(() => _down = true);
        }
      },
      onTapUp: (TapUpDetails details) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: target,
        duration: OgLAnim.fast(context),
        curve: OgLAnim.curve(context),
        child: widget.child,
      ),
    );
  }
}

/// Sliver 版入场：整块淡入 + 轻微位移。
///
/// 为什么需要：列表型详情的条目嵌在 `SliverList` 里，深层嵌套处再包一层
/// `OgLReveal` 容易破坏括号结构（且每条都要 new 一个隐式动画）。整块入场
/// 是这类页面的合适粒度——用户感知到的是"内容到了"，而不是逐条蹦。
class OgLSliverReveal extends StatefulWidget {
  /// 创建。
  const OgLSliverReveal({required this.sliver, super.key});

  /// 被包裹的 sliver。
  final Widget sliver;

  @override
  State<OgLSliverReveal> createState() => _OgLSliverRevealState();
}

class _OgLSliverRevealState extends State<OgLSliverReveal>
    with SingleTickerProviderStateMixin {
  // 构造期读不到 context：用档位表的**标准档**取值作默认，
  // didChangeDependencies 再按用户实际档位校正。
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: OgLOAnimQuality.of(2).medium,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c.duration = OgLAnim.medium(context);
  }

  @override
  void initState() {
    super.initState();
    // 首帧后再播，避免与路由过渡叠成双重动画。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _c.forward();
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!OgLAnim.enabled(context)) {
      return widget.sliver;
    }
    final Curve curve = OgLAnim.curve(context);
    return SliverFadeTransition(
      // ★ 不能用 CurvedAnimation：build 每次重建都给它挂一个永不摘除的
      //   statusListener（只有 dispose 才摘）。CurveTween 不注册监听。
      opacity: CurveTween(curve: curve).animate(_c),
      sliver: widget.sliver,
    );
  }
}

/// 入场模糊：`sigma` 从大收敛到 0（"对焦"感）。
///
/// 为什么自建而不是 `AnimatedOpacity + ImageFiltered`：`ImageFiltered` 的
/// filter 变化不会插值，必须自己用 `Tween<double>` 驱动每帧重建，
/// 且**必须**在 sigma≈0 时彻底移除 filter（残留 saveLayer 会一直拖慢绘制）。
class AnimatedBlur extends ImplicitlyAnimatedWidget {
  /// 创建。
  const AnimatedBlur({
    required this.child,
    required this.sigma,
    required super.duration,
    super.curve,
    super.onEnd,
    super.key,
  });

  /// 被模糊的内容。
  final Widget child;

  /// 目标模糊半径（0 = 无模糊）。
  final double sigma;

  @override
  AnimatedWidgetBaseState<AnimatedBlur> createState() => _AnimatedBlurState();
}

class _AnimatedBlurState extends AnimatedWidgetBaseState<AnimatedBlur> {
  Tween<double>? _sigma;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _sigma = visitor(
      _sigma,
      widget.sigma,
      (dynamic value) => Tween<double>(begin: value as double),
    ) as Tween<double>?;
  }

  @override
  Widget build(BuildContext context) {
    final double sigma = _sigma?.evaluate(animation) ?? widget.sigma;
    // sigma 收敛到极小值时去掉 filter：即便 0.01 也会持续触发 saveLayer。
    if (sigma < 0.05) {
      return widget.child;
    }
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.decal,
      ),
      child: widget.child,
    );
  }
}

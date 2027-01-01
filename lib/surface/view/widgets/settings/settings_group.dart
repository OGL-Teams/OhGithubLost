/// L3 展示级 · 设置页通用零件（分组卡片 / 条目行 / 选择弹窗）。
///
/// ## 为什么单独抽出来
/// 设置页原先「一张卡片一个分组、且全部常展开」：一屏里能看到的**可点条目**
/// 不到 3 个（其余位置被分组标题、长说明与平铺的色板占满）。重做后统一为
/// 三种固定行型 + 一种分组卡片：
///
/// - [OgLSettingsGroup]：单层平铺的设置分组（不再可折叠），
///   本组件只管"长什么样"与展开动画（时长 / 曲线跟动效档位）；
///   选择项不再平铺成色板 / 分段按钮 —— 那是把一屏挤成两屏的主因；
/// - [OgLSettingsSwitchRow]：开关行；
/// - [OgLSettingsSliderRow]：滑杆行（草稿值在自己 State 里，拖动不重建整页）；
///
/// ## 依赖纪律
/// 本文件只依赖 Flutter 框架与展示层的动效档位（[OgLAnim]），
/// 不认识任何业务对象 —— 页面把值传进来、把回调带回去。
library;

import 'package:flutter/material.dart';

import '../../motion/animations.dart';
import '../../tokens/og_l_icons.dart';
import '../../tokens/og_l_radius.dart';
import '../../tokens/og_l_space.dart';

/// 行内统一内边距：左右**相等**（此前 start 16 / end 12 不对称，
/// 同页看起来像歪的）。设置 / 关于 / 用户页共用这一个值。
const EdgeInsetsDirectional kOgLSettingsRowPadding =
    EdgeInsetsDirectional.symmetric(
        horizontal: OgLSpace.lg, vertical: OgLSpace.md);

/// 子项缩进台阶（"依赖某开关才出现"的条目用）。
abstract final class OgLSettingsIndent {
  /// 一级子项缩进量（= 令牌 `OgLSpace.lg`，不另立数字）。
  static const double step = OgLSpace.lg;
}

/// 打开"选择一个值"弹窗；返回选中值（取消 / 点外部返回 `null`）。
///
/// 弹窗动效与设置页其它弹窗同源（[OgLAnim.fast] + 档位曲线；档位 0 为零时长）。

/// 设置项分组：**平铺的条目列表**。
///
/// ★ 单层平铺（批 12）：本类不再提供卡片气泡，也不再有可折叠的头部。
/// 子页的 AppBar 标题即分类名，组内条目自带分隔线；根页只列分类入口。
class OgLSettingsGroup extends StatelessWidget {
  /// 创建。
  const OgLSettingsGroup({
    required this.children,
    super.key,
  });

  /// 组内条目（自带分隔线）。
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // 与设置根页同一套"扁平卡片"：子页分组不再是一排裸行。
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: OgLRadius.cLg),
      clipBehavior: Clip.antiAlias,
      // ★ 增删动画：子页里「字体管理」「自定义配色」这类可展开区段会让
      //   行数变化，直接换 children 是"啪"地跳一下；AnimatedSize 给出
      //   高度过渡。行级入场由外层（settings_section_page 的 OgLRevealList）
      //   统一驱动——这里再逐项 OgLReveal 就是两层动画、且每组 stagger 都从
      //   0 重算（动效一致性审查 A6）。
      child: AnimatedSize(
        // ★ 尺寸变化走 fast 档（`docs/UI_GRADING.md` §动效分级：尺寸/状态切换）。
        duration: OgLAnim.fast(context),
        curve: OgLAnim.curve(context),
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

@immutable
class OgLSettingsActionRow extends StatelessWidget {
  /// 创建。
  const OgLSettingsActionRow({
    required this.title,
    required this.onTap,
    this.icon,
    this.indent = 0,
    this.dense = false,
    super.key,
  });

  /// 标题。
  final String title;

  /// 点击回调。
  final VoidCallback onTap;

  /// 前置图标（可空）。
  final IconData? icon;

  /// 左侧缩进（层级）。
  final double indent;

  /// 紧凑模式。
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: ListTile(
        dense: dense,
        // 与开关行 / 选择行同一内边距常量：同一组内不再出现 16/12 与 16/16
        // 两种视觉；缩进由外层 Padding 承担，内层保持标准起始边。
        contentPadding: kOgLSettingsRowPadding,
        leading: icon == null ? null : Icon(icon),
        title: Text(title, style: theme.textTheme.bodyLarge),
        trailing: const Icon(OgLIcons.chevronRight, size: OgLIconSize.lg),
        onTap: onTap,
      ),
    );
  }
}

class OgLSettingsSwitchRow extends StatelessWidget {
  /// 创建。
  const OgLSettingsSwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.indent = 0,
    this.dense = false,
    super.key,
  });

  /// 标题。
  final String title;

  /// 说明（一行；超长省略）。
  final String? subtitle;

  /// 前置图标。
  final Widget? leading;

  /// 当前值。
  final bool value;

  /// 变更回调。
  final ValueChanged<bool> onChanged;

  /// 缩进台阶（子项用）。
  final double indent;

  /// 紧凑行（同一分节里成组的子开关用）。
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SwitchListTile(
      dense: dense,
      contentPadding: kOgLSettingsRowPadding.copyWith(
        start: kOgLSettingsRowPadding.start + indent,
      ),
      secondary: leading,
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: theme.textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// HIG inset grouped 分组容器（GAP-06）。
///
/// 结构：不透明分组卡（`surfaceContainer`，宪法禁止玻璃扩散到内容层）+
/// iOS 连续圆角 [OgLRadius.cLg]（16）+ 1px 强描边；组间留白由页面以
/// `SizedBox` 给出（HIG「additional space to separate groups」）。
/// [danger] 为真时描边与内部语义改走 `colorScheme.error`（危险区）。
class OgLSettingsInsetGroup extends StatelessWidget {
  /// 创建。
  const OgLSettingsInsetGroup({
    required this.children,
    this.danger = false,
    super.key,
  });

  /// 组内条目（分隔线由组内统一插入，缩进到文字起点）。
  final List<Widget> children;

  /// 危险分组（描边换语义色）。
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // MD3 填充卡片：靠色阶表达层级，不画整圈描边（outlineVariantStrong 是
    // 对比度校准的强描边，用在这里会变成一圈黑框）。分隔线用装饰性的
    // outlineVariant。
    final Color divider = theme.colorScheme.outlineVariant;
    final List<Widget> stacked = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      stacked.add(children[i]);
      if (i != children.length - 1) {
        stacked.add(_GroupDivider(outline: divider));
      }
    }
    return Material(
      color: danger
          ? theme.colorScheme.errorContainer.withAlpha(28)
          : theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: OgLRadius.cLg),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: stacked,
      ),
    );
  }
}

/// 组内分隔线：缩进到文字起点（HIG inset separator —— 16pt 页边距 +
/// leading 图标位），不再全宽。
class _GroupDivider extends StatelessWidget {
  const _GroupDivider({required this.outline});

  final Color outline;

  @override
  Widget build(BuildContext context) => OgLDivider(
        height: 1,
        color: outline,
        indent: OgLSpace.lg,
        endIndent: OgLSpace.lg,
      );
}

///
/// ## 为什么要单独抽出来
/// 拖动中的"草稿值"原本放在**整页** State 上：每动一帧整页 `setState` ——
/// 设置页很长，拖动一次要重建几十个卡片。草稿值放进本组件自己的 State 后，
/// 拖动只重建这一行；松手才 `onCommit`（落盘一次，不写盘风暴）。
class OgLSettingsSliderRow extends StatefulWidget {
  /// 创建。
  const OgLSettingsSliderRow({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onCommit,
    this.divisions,
    this.indent = 0,
    super.key,
  });

  /// 行标题。
  final String title;

  /// 外部真值（未拖动时展示）。
  final double value;

  /// 最小值。
  final double min;

  /// 最大值。
  final double max;

  /// 当前值 → 展示文本（跟随草稿值实时变化）。
  final String Function(double value) display;

  /// 松手后落盘（只调一次）。
  final ValueChanged<double> onCommit;

  /// 分档数（可选）。
  final int? divisions;

  /// 缩进台阶（子项用）。
  final double indent;

  @override
  State<OgLSettingsSliderRow> createState() => _OgLSettingsSliderRowState();
}

class _OgLSettingsSliderRowState extends State<OgLSettingsSliderRow> {
  /// 拖动中的草稿值（松手清空）。
  double? _draft;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double current =
        (_draft ?? widget.value).clamp(widget.min, widget.max).toDouble();
    // 标题 / 当前值 / 滑块合成**一个**无障碍节点：屏幕阅读器读一次
    // "标题 + 当前值"，滑动时也不用在三个节点之间跳（MergeSemantics）。
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: kOgLSettingsRowPadding.start + widget.indent,
          end: OgLSpace.lg,
          // ★ 上下留白：此前标题紧贴上下分隔线（垂直 0），观感拥挤。
          top: OgLSpace.xxs,
          bottom: OgLSpace.xxs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(widget.title, style: theme.textTheme.labelLarge),
                ),
                // 当前值常驻显示（此前只在拖动气泡里，松手就看不到，
                // 用户无法确认"现在到底是多少"）。
                Text(
                  widget.display(current),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
            Slider(
              value: current,
              min: widget.min,
              max: widget.max,
              divisions: widget.divisions,
              // ★ 值并入滑块语义；不再显示右侧 bodySmall 小字
              //   （用户反馈"不要那个小字"——拖动时的读数交给
              //   Semantics/liveRegion，视觉上只留标题与滑块）。
              label: widget.display(current),
              semanticFormatterCallback: widget.display,
              onChanged: (double v) => setState(() => _draft = v),
              onChangeEnd: (double v) {
                setState(() => _draft = null);
                widget.onCommit(v);
              },
            ),
          ],
        ),
      ),
    );
  }
}

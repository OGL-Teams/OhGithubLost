/// L3-view · 表单主 CTA（**唯一实现**）。
///
/// 此前「提交表单」这个动作在 5 个地方有 5 种长相（v30 批6-A · V-01/V-02/V-03）：
/// `new_issue` 非通栏 + 手写 `Row(转圈 + 文案)`；`new_gist`/`new_repo`/
/// `new_release` 通栏但无进度指示；`OgLFormSection` 通栏 `FilledButton.icon`
/// + 手写尺寸的 `OgLProgressRing(16, 2)`。差异是无意的：同一动作、同一角色。
///
/// 唯一形态（`docs/UI_GRADING.md` §13.1）：
/// - `SizedBox(width: double.infinity)` 通栏；
/// - `FilledButton.icon`（主题给胶囊 + `minButton` 64×48）；
/// - 干净态图标取调用方的 `icon`（缺省勾）；
/// - busy 态图标换成 [OgLInlineSpinner]（**统一行内转圈**，16dp 档位，
///   不再直呼 `OgLProgressRing(16, 2)`），文案淡入切到 `submittingLabel`，
///   同时 `onPressed` 置 null（防连点）。
library;

import 'package:flutter/material.dart';

import '../../async/async_view.dart';
import '../../motion/animations.dart';
import '../../tokens/og_l_icons.dart';
import '../../tokens/og_l_radius.dart';

/// 表单主提交按钮（通栏 · 带 busy 指示）。
class OgLFormSubmitButton extends StatelessWidget {
  /// 创建。
  const OgLFormSubmitButton({
    required this.label,
    required this.onPressed,
    this.submittingLabel,
    this.icon,
    this.busy = false,
    super.key,
  });

  /// 干净态文案（已本地化）。
  final String label;

  /// 提交中文案（缺省沿用 [label]）。
  final String? submittingLabel;

  /// 干净态图标（缺省 [OgLIcons.check]）。
  final IconData? icon;

  /// 是否提交中（渲染转圈 + 文案切换 + 禁用点击）。
  final bool busy;

  /// 点击回调（[busy] 为 true 时自动忽略）。
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: busy ? null : onPressed,
        icon: busy
            ? const SizedBox.square(
                dimension: OgLIconSize.sm,
                child: OgLInlineSpinner(size: OgLIconSize.sm),
              )
            : Icon(icon ?? OgLIcons.check),
        // 两态淡入切换（档位 0 / 减少动效 → 瞬时）；`Stack` 叠放避免
        // 文案长度变化把按钮宽度顶得左右抽动。
        label: AnimatedSwitcher(
          duration: OgLAnim.fast(context),
          switchInCurve: OgLAnim.curve(context),
          switchOutCurve: OgLAnim.curve(context),
          layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
            alignment: Alignment.center,
            children: <Widget>[
              ...previous,
              if (current != null) current,
            ],
          ),
          child: Text(
            busy ? (submittingLabel ?? label) : label,
            key: ValueKey<bool>(busy),
          ),
        ),
      ),
    );
  }
}

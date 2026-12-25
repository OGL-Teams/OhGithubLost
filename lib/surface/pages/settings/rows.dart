/// L3 展示级 · 设置页的 MD3 本地行型与零件（`rows.dart`）。
///
/// 从 `settings_page.dart` 拆出：设置页与各分组子页共享的行/卡片/分隔符构件，
/// 行为与文案零变化；跨文件私有名统一升为 `OgL` 前缀。
library;

import 'package:flutter/material.dart';

import '../../controller/feedback/choice_dialog.dart';
import '../../controller/feedback/overlays.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/flat_list.dart';
import '../../view/widgets/settings/settings_group.dart';

/// 当前值 + 箭头 / 删除按钮）由 ListTile 的 trailing 槽承载，不再自绘
/// "同一张 card 底色" 的拼接结构。`titleColor` 非空时（危险区）主文换
/// 语义色，其余版式与普通行一致。
class OgLSettingsRow extends StatelessWidget {
  /// 创建。
  const OgLSettingsRow({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.titleColor,
    this.indent = 0,
  });

  /// 主文。
  final String title;

  /// 副文（可空）。
  final String? subtitle;

  /// 前置图标（可空）。
  final Widget? leading;

  /// 行尾控件（可空）。
  final Widget? trailing;

  /// 整行点击（可空）。
  final VoidCallback? onTap;

  /// 主文语义色（可空；给危险区用）。
  final Color? titleColor;

  /// 缩进台阶（子项用）。
  final double indent;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: ListTile(
        contentPadding: kOgLFlatRowPadding,
        leading: leading,
        title: Text(
          title,
          style: theme.textTheme.bodyLarge?.copyWith(color: titleColor),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle!,
                style: theme.textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }
}

/// MD3 选择行：标题 + 当前值 + 箭头；点开仍走共享的选择弹窗
/// [ogLShowSettingsChoice]（弹窗文案与行为不变，只换行的外观）。
class OgLSettingsChoiceRow<T> extends StatelessWidget {
  /// 创建。
  const OgLSettingsChoiceRow({
    required this.title,
    required this.options,
    required this.current,
    required this.onSelected,
    this.subtitle,
    this.leading,
    this.valueLabel,
    this.indent = 0,
    this.dialogTitle,
    this.onTap,
  });

  /// 行标题（同时作为弹窗标题）。
  final String title;

  /// 说明（可空）。
  final String? subtitle;

  /// 前置图标（可空）。
  final Widget? leading;

  /// 可选值。
  final List<OgLSettingsChoice<T>> options;

  /// 当前值。
  final T current;

  /// 当前值的展示文本（右对齐）。
  final String? valueLabel;

  /// 选中回调（值未变化时不触发）。
  final ValueChanged<T> onSelected;

  /// 缩进台阶（子项用）。
  final double indent;

  /// 选择弹窗的标题（默认与 [title] 相同）。
  final String? dialogTitle;

  /// 覆盖默认的点开行为（默认：弹出选择列表）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return OgLSettingsRow(
      title: title,
      subtitle: subtitle,
      leading: leading,
      indent: indent,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (valueLabel != null)
            Text(
              valueLabel!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(width: OgLSpace.xxs),
          const Icon(OgLIcons.chevronRight, size: OgLIconSize.md),
        ],
      ),
      onTap: onTap ??
          () async {
            final T? picked = await ogLShowSettingsChoice<T>(
              showChoice: ogLShowDialog<T>,
              context: context,
              title: dialogTitle ?? title,
              options: options,
              current: current,
            );
            if (!context.mounted || picked == null || picked == current) {
              return;
            }
            onSelected(picked);
          },
    );
  }
}

/// MD3 开关行：标题 + 说明 + Material Switch（MD3 形态，主题接管色与形状）。
class OgLSettingsSwitchRow extends StatelessWidget {
  /// 创建。
  const OgLSettingsSwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.indent = 0,
  });

  /// 行标题。
  final String title;

  /// 说明（可空）。
  final String? subtitle;

  /// 前置图标（可空）。
  final Widget? leading;

  /// 当前值。
  final bool value;

  /// 变更回调。
  final ValueChanged<bool> onChanged;

  /// 缩进台阶（子项用）。
  final double indent;

  @override
  Widget build(BuildContext context) => OgLSettingsRow(
        title: title,
        subtitle: subtitle,
        leading: leading,
        indent: indent,
        trailing: Switch(value: value, onChanged: onChanged),
        // 整行可点：与 iOS / Material 分组列表一致。此前只有尾部开关可点，
        // 用户点标题文字毫无反应，被普遍反馈为"条目失去交互能力"。
        onTap: () => onChanged(!value),
      );
}

/// MD3 动作行：图标 + 标题 + 箭头（点一下做一件事）。
class OgLSettingsActionRow extends StatelessWidget {
  /// 创建。
  const OgLSettingsActionRow({
    required this.title,
    required this.onTap,
    this.icon,
    this.indent = 0,
  });

  /// 标题。
  final String title;

  /// 点击回调。
  final VoidCallback onTap;

  /// 前置图标（可空）。
  final IconData? icon;

  /// 缩进台阶（子项用）。
  final double indent;

  @override
  Widget build(BuildContext context) => OgLSettingsRow(
        title: title,
        leading: icon == null ? null : Icon(icon),
        indent: indent,
        trailing: const Icon(OgLIcons.chevronRight, size: OgLIconSize.lg),
        onTap: onTap,
      );
}

/// inset grouped 列表内缩分割线：左缘对齐行内容（与 iOS 分组列表一致），
/// 颜色走语义强描边，不自绘阴影。
class OgLSettingsInsetDivider extends StatelessWidget {
  const OgLSettingsInsetDivider({this.height = 1});

  /// 含上下留白的总高度（>1 时承担段间分隔职责）。
  final double height;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: OgLSpace.lg),
        child: OgLDivider(
          height: height,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      );
}

/// 危险区卡片：不透明分组卡（[OgLSettingsInsetGroup] 语义色变体）+
/// 语义色标题与动作行 —— 颜色走 `colorScheme.error`，不自绘投影。
class OgLSettingsDangerBlock extends StatelessWidget {
  /// 创建。
  const OgLSettingsDangerBlock({
    required this.title,
    required this.actionTitle,
    required this.actionSubtitle,
    required this.onTap,
  });

  /// 卡片内标题（"危险区"）。
  final String title;

  /// 危险条目标题。
  final String actionTitle;

  /// 危险条目说明。
  final String actionSubtitle;

  /// 点击回调（二次确认由调用方负责）。
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return OgLSettingsInsetGroup(
      danger: true,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OgLSpace.lg,
            OgLSpace.md,
            OgLSpace.lg,
            OgLSpace.xxs,
          ),
          child: Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
        ListTile(
          contentPadding: kOgLFlatRowPadding,
          leading: Icon(
            OgLIcons.settingsBackupRestore,
            color: theme.colorScheme.error,
          ),
          title: Text(
            actionTitle,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          subtitle: Text(
            actionSubtitle,
            style: theme.textTheme.bodySmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: onTap,
        ),
      ],
    );
  }
}

/// 主题色色点（自绘圆点，替代 Material 的 CircleAvatar）。
class OgLSettingsColorDot extends StatelessWidget {
  /// 创建。
  const OgLSettingsColorDot({required this.color});

  /// 色点颜色。
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: OgLSpace.lg,
        height: OgLSpace.lg,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

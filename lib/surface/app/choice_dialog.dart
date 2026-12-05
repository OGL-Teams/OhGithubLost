/// L3 交互层 · 设置项选择弹窗（行为：打开对话框 + 返回所选值）。
///
/// 视觉件（选项行 / 分组）在 `view/widgets/settings/settings_group.dart`；
/// 「打开弹窗」是**行为**，故归交互层——view 层不得引用弹窗 API。
library;

import 'package:flutter/material.dart';

import '../core/i18n/og_l_i18n.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';

/// 一行选择项（[ogLShowSettingsChoice] 的入参）。
@immutable
class OgLSettingsChoice<T> {
  /// 创建。
  const OgLSettingsChoice({
    required this.value,
    required this.label,
    this.hint,
    this.leading,
  });

  /// 该选项代表的值。
  final T value;

  /// 主标签。
  final String label;

  /// 补充说明（可选，如动效档位的语义解释）。
  final String? hint;

  /// 前置图形（可选，如主题色的色点）。
  final Widget? leading;
}

Future<T?> ogLShowSettingsChoice<T>({
  required Future<T?> Function({
    required BuildContext context,
    required WidgetBuilder builder,
  }) showChoice,
  required BuildContext context,
  required String title,
  required List<OgLSettingsChoice<T>> options,
  required T current,
}) =>
    showChoice(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(title),
        children: <Widget>[
          for (final OgLSettingsChoice<T> option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(option.value),
              padding: const EdgeInsets.symmetric(
                  horizontal: OgLSpace.lg, vertical: OgLSpace.md),
              child: Row(
                children: <Widget>[
                  if (option.leading != null) ...<Widget>[
                    option.leading!,
                    const SizedBox(width: OgLSpace.md),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(option.label),
                        if (option.hint != null)
                          Padding(
                            padding: const EdgeInsets.only(top: OgLSpace.xxs),
                            child: Text(
                              option.hint!,
                              style:
                                  Theme.of(dialogContext).textTheme.bodySmall,
                            ),
                          ),
                      ],
                    ),
                  ),
                  // 当前项打勾：弹窗与行内显示的是同一个值，选了之后行内立刻跟上。
                  if (option.value == current)
                    const Icon(Icons.check, size: OgLIconSize.md),
                ],
              ),
            ),
        ],
      ),
    );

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
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
}

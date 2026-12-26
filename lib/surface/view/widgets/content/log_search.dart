/// L3 视觉层 · 日志内查找条（MD3 `SearchBar` + 原生按钮）。
///
/// 纯 MD3：查找输入用 MD3 [SearchBar]，上下跳转用 MD3 [IconButton]，
/// 命中计数用 `bodySmall` 文本。不自绘任何控件。
library;

import 'package:flutter/material.dart';

import '../../tokens/og_l_icons.dart';
import '../../tokens/og_l_radius.dart';
import '../../tokens/og_l_space.dart';

/// 日志查找条。
class OgLLogSearchBar extends StatefulWidget {
  /// 创建。
  const OgLLogSearchBar({
    required this.onSubmit,
    required this.onJump,
    required this.total,
    required this.current,
    this.hintText = '',
    super.key,
  });

  /// 关键词变化（调用方自行防抖后回报 [total] / [current]）。
  final ValueChanged<String> onSubmit;

  /// 跳转（`delta` 为 +1 下一处 / -1 上一处）。
  final ValueChanged<int> onJump;

  /// 命中总数。
  final int total;

  /// 当前第几处（1 起；0 表示无命中）。
  final int current;

  /// 输入框提示。
  final String hintText;

  @override
  State<OgLLogSearchBar> createState() => _OgLLogSearchBarState();
}

class _OgLLogSearchBarState extends State<OgLLogSearchBar> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: SearchBar(
            controller: _controller,
            hintText: widget.hintText,
            elevation: const WidgetStatePropertyAll<double>(0),
            backgroundColor: WidgetStatePropertyAll<Color>(
              theme.colorScheme.surfaceContainerHigh,
            ),
            side: WidgetStatePropertyAll<BorderSide>(
              BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            padding: const WidgetStatePropertyAll<EdgeInsets>(
              EdgeInsets.symmetric(horizontal: OgLSpace.md),
            ),
            leading: Icon(
              OgLIcons.search,
              size: OgLIconSize.lg,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textStyle: WidgetStatePropertyAll<TextStyle?>(
              theme.textTheme.bodySmall,
            ),
            onChanged: (String value) {
              // MD3 SearchBar 不暴露 `inputFormatters`；长度限制在此就地做。
              final String clipped =
                  value.length > 200 ? value.substring(0, 200) : value;
              if (clipped != value) {
                _controller.text = clipped;
                _controller.selection = TextSelection.collapsed(
                  offset: clipped.length,
                );
              }
              widget.onSubmit(clipped);
            },
          ),
        ),
        const SizedBox(width: OgLSpace.sm),
        Text(
          widget.total <= 0 ? '0' : '${widget.current} / ${widget.total}',
          style: theme.textTheme.bodySmall,
        ),
        IconButton(
          // a11y：连续操作的高频按钮锁 48dp 命中区（与 code_editor_toolbar 同规）
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          tooltip: '↑',
          icon: const Icon(OgLIcons.keyboardArrowUp),
          onPressed: widget.total <= 0 ? null : () => widget.onJump(-1),
        ),
        IconButton(
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          tooltip: '↓',
          icon: const Icon(OgLIcons.keyboardArrowDown),
          onPressed: widget.total <= 0 ? null : () => widget.onJump(1),
        ),
      ],
    );
  }
}

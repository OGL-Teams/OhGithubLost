/// L3-view · 表单字段的「框外标签」（`labelLarge` + 下间距 `sm`）。
///
/// 字段标签**只有两种合法形态**（v30 批6-A · V-13）：
/// - （a）单行字段 → `InputDecoration.labelText`（浮动标签，主题给样式）；
/// - （b）`minLines ≥ 3` 的多行框 → 本组件（框外静态标签）。
///
/// 多行框用 `labelText` 时标签会被 `alignLabelWithHint` 顶到首行、且浮动后
/// 压住正文首行，所以多行框一律用框外标签；但此前各页手写
/// `Text(style: labelLarge) + SizedBox(sm)`，间距与字style 分散在各页。
/// 收敛到本组件后，标签间距只改一处。
library;

import 'package:flutter/material.dart';

import '../../tokens/og_l_space.dart';

/// 多行表单字段的框外标签（`labelLarge`，自带下间距 `OgLSpace.sm`）。
///
/// ```dart
/// OgLFieldLabel(_t('content')),
/// TextField(minLines: 6, decoration: InputDecoration(hintText: ...)),
/// ```
class OgLFieldLabel extends StatelessWidget {
  /// 创建。
  const OgLFieldLabel(this.text, {super.key});

  /// 已本地化的字段名。
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: OgLSpace.sm),
      child: Text(text, style: Theme.of(context).textTheme.labelLarge),
    );
  }
}

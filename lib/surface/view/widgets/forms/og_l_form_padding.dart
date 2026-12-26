/// L3-view · 表单页统一内边距（窄屏 16dp；宽屏限宽居中，避免行宽过长）。
library;

import 'package:flutter/widgets.dart';

import '../../tokens/og_l_space.dart';
import '../../tokens/og_l_window_widths.dart';

/// 表单内容内边距：
/// - 宽度 ≤ 600dp：左右各 [OgLSpace.lg]；
/// - 更宽：内容最大 [OgLWindowWidths.formMax]，两侧留白居中。
/// 底部固定 [OgLSpace.huge]，保证横屏滚到底时提交按钮不被裁切。
EdgeInsets ogLFormPadding(BuildContext context) {
  final double width = MediaQuery.sizeOf(context).width;
  final double side = width > OgLWindowWidths.compact
      ? ((width - OgLWindowWidths.formMax) / 2).clamp(
          OgLSpace.lg,
          double.infinity,
        )
      : OgLSpace.lg;
  return EdgeInsets.fromLTRB(side, OgLSpace.lg, side, OgLSpace.huge);
}

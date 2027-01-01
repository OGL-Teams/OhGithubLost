/// v29 B6 · UI 细节回归：触控目标 ≥48dp（MD3）与 RTL 方向性。
///
/// 锁住三件容易悄悄回归的事：
/// 1. 行尾 chevron 必须随文字方向镜像（`ar` / `he` 是活路径）；
/// 2. 主题里不得再用 `VisualDensity.compact` 削按钮 / 分段控件；
/// 3. 四类按钮主题的 `minimumSize` 高度都 ≥ 48（MD3 触控目标）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/view/theme.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_icons.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_space.dart';

void main() {
  test('行尾 chevron 随文字方向镜像（RTL）', () {
    expect(OgLIcons.chevronRight.matchTextDirection, isTrue);
    // 只加镜像开关、不换字形：LTR 下与 Material 原字完全一致。
    expect(OgLIcons.chevronRight.codePoint, Icons.chevron_right.codePoint);
    expect(OgLIcons.chevronRight.fontFamily, Icons.chevron_right.fontFamily);
  });

  test('主题不再用 compact 密度削按钮 / 分段控件（MD3 48dp）', () {
    final ThemeData theme = buildOgLTheme(Brightness.light);
    final ButtonStyle? segmented = theme.segmentedButtonTheme.style;
    expect(segmented?.visualDensity, isNull);
    final Size? segmentedMin = segmented?.minimumSize?.resolve(<WidgetState>{});
    expect(segmentedMin?.height, greaterThanOrEqualTo(OgLSpace.huge));

    for (final ButtonStyle? style in <ButtonStyle?>[
      theme.filledButtonTheme.style,
      theme.outlinedButtonTheme.style,
      theme.textButtonTheme.style,
      theme.iconButtonTheme.style,
    ]) {
      final Size? min = style?.minimumSize?.resolve(<WidgetState>{});
      expect(min?.height, greaterThanOrEqualTo(OgLSpace.huge));
      expect(style?.visualDensity, isNull);
    }
  });
}

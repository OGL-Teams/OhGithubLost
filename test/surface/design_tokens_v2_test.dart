/// L3 · Design Tokens v2 门面一致性测试（U1）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/view/motion/motion.dart';
import 'package:ohgithublost/surface/view/theme.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_font.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_radius.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_space.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_tokens.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_window_widths.dart';

void main() {
  test('七类令牌门面与原令牌恒等（单一事实来源）', () {
    expect(OgLColorTokens.light, same(OgLSemanticColors.light));
    expect(OgLColorTokens.dark, same(OgLSemanticColors.dark));
    expect(OgLTypeTokens.monoSm, OgLFont.monoSm);
    expect(OgLTypeTokens.monoMd, OgLFont.monoMd);
    expect(OgLSpacingTokens.xxs, OgLSpace.xxs);
    expect(OgLSpacingTokens.sm, OgLSpace.sm);
    expect(OgLSpacingTokens.md, OgLSpace.md);
    expect(OgLSpacingTokens.lg, OgLSpace.lg);
    expect(OgLSpacingTokens.xl, OgLSpace.xl);
    expect(OgLSpacingTokens.xxl, OgLSpace.xxl);
    expect(OgLShapeTokens.sm, OgLRadius.sm);
    expect(OgLShapeTokens.md, OgLRadius.md);
    expect(OgLShapeTokens.lg, OgLRadius.lg);
    expect(OgLShapeTokens.xl, OgLRadius.xl);
    expect(OgLShapeTokens.pill, OgLRadius.pill);
    expect(OgLSizeTokens.iconSm, OgLIconSize.sm);
    expect(OgLSizeTokens.iconMd, OgLIconSize.md);
    expect(OgLSizeTokens.iconLg, OgLIconSize.lg);
    expect(OgLSizeTokens.contentMax, OgLWindowWidths.contentMax);
    expect(OgLSizeTokens.formMax, OgLWindowWidths.formMax);
    expect(OgLMotionTokens.clampLevel(9), OgLOAnimQuality.clampLevel(9));
  });

  test('海拔令牌（M3 elevation levels 0–5）与越界夹紧', () {
    expect(OgLElevationTokens.level0, 0);
    expect(OgLElevationTokens.level1, 1);
    expect(OgLElevationTokens.level2, 3);
    expect(OgLElevationTokens.level3, 6);
    expect(OgLElevationTokens.level4, 8);
    expect(OgLElevationTokens.level5, 12);
    expect(OgLElevationTokens.of(-3), 0);
    expect(OgLElevationTokens.of(3), 6);
    expect(OgLElevationTokens.of(99), 12);
  });
}

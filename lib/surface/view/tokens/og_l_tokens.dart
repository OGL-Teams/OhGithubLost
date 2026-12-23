/// L3 展示级 · **Design Tokens v2 索引**（架构升级 v2 · §16 U1）。
///
/// 现有令牌散落在 7 个文件里（色彩见 `theme.dart` 的 `OgLSemanticColors`、
/// 字体 `og_l_font.dart`、间距 `og_l_space.dart`、形状 `og_l_radius.dart`、
/// 图标 `og_l_icons.dart`、动效 `motion/motion.dart`、断点 `og_l_window_widths.dart`）。
/// 本文件**不复制值**——只把七类令牌收拢成统一入口，并补上缺失的一类
/// （海拔 / `OgLElevationTokens`，M3 elevation levels）。
///
/// 约定：
/// - 业务代码优先直接使用原令牌（`OgLSpace.md`、`OgLRadius.cMd` …）；
/// - 需要"按类别遍历/文档化/测试"时用这里的统一门面；
/// - 所有别名与原令牌**恒等**（由 `test/surface/design_tokens_v2_test.dart` 断言）。
library;

import 'package:flutter/widgets.dart';

import '../motion/motion.dart';
import '../theme.dart';
import 'og_l_font.dart';
import 'og_l_icons.dart';
import 'og_l_radius.dart';
import 'og_l_space.dart';
import 'og_l_window_widths.dart';

/// 1 · 色彩令牌（语义色；明/暗两档）。
abstract final class OgLColorTokens {
  /// 浅色语义色。
  static const OgLSemanticColors light = OgLSemanticColors.light;

  /// 深色语义色。
  static const OgLSemanticColors dark = OgLSemanticColors.dark;
}

/// 2 · 字体 / 排版令牌（代码等宽字号；正文走 `Theme.of(context).textTheme`）。
abstract final class OgLTypeTokens {
  /// 等宽小号。
  static const double monoSm = OgLFont.monoSm;

  /// 等宽中号。
  static const double monoMd = OgLFont.monoMd;
}

/// 3 · 间距令牌（8 点节奏；原值见 [OgLSpace]）。
abstract final class OgLSpacingTokens {
  /// 极小。
  static const double xxs = OgLSpace.xxs;

  /// 小。
  static const double sm = OgLSpace.sm;

  /// 默认。
  static const double md = OgLSpace.md;

  /// 大。
  static const double lg = OgLSpace.lg;

  /// 特大。
  static const double xl = OgLSpace.xl;

  /// 超大。
  static const double xxl = OgLSpace.xxl;
}

/// 4 · 形状令牌（圆角；原值见 [OgLRadius]）。
abstract final class OgLShapeTokens {
  /// 小。
  static const double sm = OgLRadius.sm;

  /// 默认。
  static const double md = OgLRadius.md;

  /// 大。
  static const double lg = OgLRadius.lg;

  /// 浮层。
  static const double xl = OgLRadius.xl;

  /// 胶囊。
  static const double pill = OgLRadius.pill;
}

/// 5 · 图标与尺寸令牌（原值见 [OgLIconSize] / [OgLWindowWidths]）。
abstract final class OgLSizeTokens {
  /// 图标 · 小。
  static const double iconSm = OgLIconSize.sm;

  /// 图标 · 中。
  static const double iconMd = OgLIconSize.md;

  /// 图标 · 大。
  static const double iconLg = OgLIconSize.lg;

  /// 内容最大宽度（宽屏限宽）。
  static const double contentMax = OgLWindowWidths.contentMax;

  /// 表单最大宽度。
  static const double formMax = OgLWindowWidths.formMax;

  /// 语义图标层（统一动作图标；取常量用 `OgLIcons.xxx`）。
  static const Type icons = OgLIcons;
}

/// 6 · 动效令牌（时长 / 曲线 / 档位；原值见 `motion.dart` 的 `OgLAnim`）。
abstract final class OgLMotionTokens {
  /// 档位归一化（0–3）。
  static int clampLevel(int level) => OgLOAnimQuality.clampLevel(level);

  /// 按档位取质量表。
  static OgLOAnimQuality qualityOf(int level) => OgLOAnimQuality.of(level);

  /// 按 context 取档位（0–3）。
  static int levelOf(BuildContext context) => OgLMotionScope.levelOf(context);
}

/// 7 · 海拔令牌（M3 elevation levels 0–5；单位 dp）。
///
/// 这是 tokens v2 唯一**新增**的一类：此前海拔数值散落在 `Card` /
/// `Material(elevation:)` 调用点，没有档位对照。M3 规范：
/// 0=0、1=1、2=3、3=6、4=8、5=12。
abstract final class OgLElevationTokens {
  /// 档位 0。
  static const double level0 = 0;

  /// 档位 1。
  static const double level1 = 1;

  /// 档位 2。
  static const double level2 = 3;

  /// 档位 3。
  static const double level3 = 6;

  /// 档位 4。
  static const double level4 = 8;

  /// 档位 5。
  static const double level5 = 12;

  /// 按档位取海拔（越界夹紧）。
  static double of(int level) => switch (level.clamp(0, 5)) {
        0 => level0,
        1 => level1,
        2 => level2,
        3 => level3,
        4 => level4,
        _ => level5,
      };
}

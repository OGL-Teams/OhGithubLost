/// L3 展示级 · 形状与图标尺度令牌（**全栈唯一圆角 / 图标尺寸常量**）。
///
/// ## 为什么需要它
/// 圆角此前完全散落在页面里（裸值 2 / 6 / 8 / 12 / 24 五种并存），
/// 没有任何体系。视觉上"卡片比弹层还方"这种问题，根源就是没有令牌。
///
/// ## 刻度（与 [OgLSpace] 的 8 点节奏对齐，但**不强制相同**）
/// - `xs`(4)  ：极小元素 —— chip、徽标、进度条；
/// - `sm`(8)  ：小控件 —— 输入框、次级按钮、缩略图；
/// - `md`(12) ：默认 —— 卡片、列表项、对话框内块；
/// - `lg`(16) ：大块 —— 底部弹层上沿、FAB、抽屉（**不再给卡片**）；
/// - `xl`(28) ：浮层 —— 对话框、大圆角面板（对齐 M3 extra-large 28dp）；
/// - `pill`   ：胶囊 —— 全圆按钮、标签、头像。
///
/// ## 替换原则
/// 业务代码**不写** `BorderRadius.circular(8)`，一律用 `OgLRadius.cSm`；
/// 需要单边圆角时用 `OgLRadius.verticalTop(lg)` 这类工厂。
///
/// ## 分级（唯一权威：`docs/UI_GRADING.md` §圆角）
/// chip / 徽标 `cXs`(4) → 输入框 / 缩略图 `cSm`(8) → 卡片 / 内块 `cMd`(12)
/// → 弹层上沿 / 大块 `cLg`(16) → 对话框 `cXl`(28) → 胶囊 `cPill`。
/// ★ v29 B1 裁决：卡片圆角 16→12 **已归位**——卡片 / 列表容器 / 内块统一
///   `cMd`(12)（与宪法 §三之二 Card = `medium` 一致）。`cLg` 只留给弹层
///   上沿 / FAB / 抽屉等非卡片件；新代码按上表选档。
///
/// ## v29 C1：保留但**当前未使用**的成员
/// 裸 `xs/md/lg/xl/pill` 与 `verticalTopLg/verticalTopXl` 业务 0 处引用
/// （业务只用 `c*` 系列）；本轮不删，留待 v30 清理。
library;

import 'package:flutter/widgets.dart';

/// 圆角令牌。
abstract final class OgLRadius {
  /// 极小（chip / 徽标 / 进度条）。
  static const double xs = 4;

  /// 小（输入框 / 次级按钮 / 缩略图）。
  static const double sm = 8;

  /// 默认（卡片 / 列表项）。
  static const double md = 12;

  /// 大（底部弹层上沿 / FAB / 抽屉；卡片用 [md]）。
  static const double lg = 16;

  /// 浮层（对话框 / 大圆角面板，对齐 M3 extra-large 28dp）。
  static const double xl = 28;

  /// 胶囊（全圆）。
  static const double pill = 999;

  // ── 常用 BorderRadius ────────────────────────────────────────────────
  static const BorderRadius cXs = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius cSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius cMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius cLg = BorderRadius.all(Radius.circular(lg));

  static const BorderRadius cXl = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius cPill = BorderRadius.all(Radius.circular(pill));

  /// 仅上沿圆角（底部弹层最常用）。
  static const BorderRadius verticalTopLg =
      BorderRadius.vertical(top: Radius.circular(lg));

  /// 仅上沿圆角 · 对话框尺寸。
  static const BorderRadius verticalTopXl =
      BorderRadius.vertical(top: Radius.circular(xl));

  /// 仅上沿圆角 · 底部弹层（MD3 extra-large 28）。
  static const BorderRadius verticalTopSheet =
      BorderRadius.vertical(top: Radius.circular(xl));
}

/// 图标尺度令牌。
///
/// 此前尺寸散布在 16 / 18 / 20 / 24 之间（18 为主），没有语义。
/// 这里按**用途**固定为四档，业务代码只按用途选：
/// - [sm] 行内小图标（列表 trailing、状态点）；
/// - [md] 默认（按钮内图标、列表 leading）；
/// - [lg] 强调（导航、页头）；
/// - [xl] 特大（空态、引导页）。
abstract final class OgLIconSize {
  /// 状态点 / 微型指示（12）。此前以裸值散落（action_log 圆点）。
  static const double mini = 12;

  /// 行内极小图标（14，徽标 / 速率箭头）。此前以裸值散落。
  static const double xs = 14;

  /// 行内小图标。
  static const double sm = 16;

  /// 默认图标（Material 默认 24，我们略微收紧到 18 以提高信息密度）。
  static const double md = 18;

  /// 强调图标（导航 / 页头）。
  static const double lg = 20;

  /// 特大图标（空态 / 引导）。
  static const double xl = 24;

  /// 大图块（40）：头像、列表行的大图标块（原 36 野档位归此档）、
  /// 装饰性大字符。v29 F2：**不再新增 36 档**。
  static const double avatar = 40;

  /// 空态图标底块（48）。空态唯一档：`OgLTonalIcon(size: empty,
  /// iconSize: lg)`（见 `docs/UI_GRADING.md` §空态；v29 D1）。
  static const double empty = 48;

  /// 页头主图标（56）。
  static const double hero = 56;
}

/// 头像解码尺寸（`Image.network(cacheWidth:)` 的唯一取值来源）。
///
/// 头像地址来自第三方（GitHub 头像常是 460px 原图），不设 `cacheWidth`
/// 会按原图全尺寸解码：一屏 20 行头像 ≈ 数十 MB 位图。按**显示尺寸 × 3 倍屏**
/// 取整解码即可（`docs/UI_GRADING.md` §7 性能纪律）。
/// 此前只有 `profile_page.dart` 一处手写 `120`，其余 5 处头像页各写各的
/// （v29 B7 · 报告 §3 P2）。
abstract final class OgLAvatarDecode {
  /// 40dp 头像（`OgLIconSize.avatar` × 3 倍屏 = 120px）。
  static const int avatar = 120;

  /// 24dp 小头像（`OgLIconSize.xl` × 3 倍屏 = 72px）。
  static const int sm = 72;

  /// 按显示直径换算解码宽度（倍率 3，向上取整）。
  static int of(double logicalSize) => (logicalSize * 3).ceil();
}

/// L3 展示级 · 间距系统（**全栈唯一间距常量**）。
///
/// ## 8 点节奏 + 整数倍
/// - 8/16/24/32 对应「小 / 中 / 大 / 巨」四档；
/// - 4 仅用于**极紧凑**（如 chip 内 padding）；
/// - 12 是 8 与 16 之间的过渡档（卡片内分组间距）；
/// - 48/64 留给「页面级留白」（标题与正文之间）。
///
/// ## 6 语同款 + 不递增 / 不递减
/// 设计语言中**没有**「字大一点所以间距也大一点」——间距与字体大小解耦，
/// 屏幕缩放（系统字号 1.3×）时**只变字号、不变间距**。这一点与 Figma
/// 「按比例缩放」习惯不同，**不要改动**：
/// 改字号的代价是用户自愿的；改间距的代价是用户被强加的。
///
/// ## 角色表（唯一权威：`docs/UI_GRADING.md` §间距）
/// 卡片内 `md`(12) / 卡片间与区块起始 `lg`(16) / 页级左右 `lg`、
/// 页级纵向 `xl`(24) / 区块标题上 `xl`、下 `sm` / hero 留白 `huge`(48)。
///
/// ## v29 C1：保留但**当前未使用**的成员
/// `gapSm/gapMd/gapLg/gapXl`、`vXs…vXxl`、`hXs…hLg`、`pageAll`、`pageTop`、
/// `cardInner`、`sectionVertical`、`pageHorizontalBottom`、`mega`
/// 业务 0 处引用；**本轮不删**（裁决 C1），留待 v30 清理批次。
/// 其中 [cardInner] / [pageHorizontal] 仍是规范里的角色名，新代码优先用它们。
///
/// ## 替换原则
/// - 业务代码用 `OgLSpace.gapSm` / `.gapMd` 等**语义名**，**不要**写 `8`/`12`/`16`；
/// - `xxs/gapSm`（4/8）→ chip / list-item 内部；
/// - `gapMd`（12）→ 卡片内分组、字段与字段之间；
/// - `gapLg`（16）→ 卡片之间、section 起始；
/// - `gapXl`（24）/ `gapXxl`（32）→ 页面级；
/// - `gapHuge`（48）/ `gapMega`（64）→ 顶部大留白（页面 hero、首次引导）。
library;

import 'package:flutter/material.dart';

/// 间距系统：8 点节奏 + 整数倍。
abstract final class OgLSpace {
  // 极小 / 小 / 中 / 大 / 巨 / 极大 / 超大 / 巨型
  static const double xxs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double huge = 48;

  /// 保留 / 当前未使用（页面 hero 留白；业务 0 处引用）。
  static const double mega = 64;

  // ── 常用别名（**短名**版，方便使用）────────────────────────────────
  // ★ v29 C1 裁决：**保留 / 当前未使用**（业务 0 处引用；不删，留作 v30
  //   清理批次）。新代码请直接用 `xxs/sm/md/lg/xl/xxl` 而非 `gap*` 别名，
  //   避免同一刻度出现两个名字。

  /// 保留 / 当前未使用（= [sm]）。
  static const double gapSm = sm; // 8

  /// 保留 / 当前未使用（= [md]）。
  static const double gapMd = md; // 12

  /// 保留 / 当前未使用（= [lg]）。
  static const double gapLg = lg; // 16

  /// 保留 / 当前未使用（= [xl]）。
  static const double gapXl = xl; // 24

  /// SizedBox 工厂：垂直间距（最常用）。
  /// ★ v29 C1：本组 `v*` / `h*` 工厂**保留 / 当前未使用**（业务 0 处引用），
  ///   新代码写 `SizedBox(height: OgLSpace.md)` 即可，不要新增用法。
  static const SizedBox vXs = SizedBox(height: xxs);
  static const SizedBox vSm = SizedBox(height: sm);
  static const SizedBox vMd = SizedBox(height: md);
  static const SizedBox vLg = SizedBox(height: lg);
  static const SizedBox vXl = SizedBox(height: xl);
  static const SizedBox vXxl = SizedBox(height: xxl);

  /// SizedBox 工厂：水平间距（保留 / 当前未使用）。
  static const SizedBox hXs = SizedBox(width: xxs);
  static const SizedBox hSm = SizedBox(width: sm);
  static const SizedBox hMd = SizedBox(width: md);
  static const SizedBox hLg = SizedBox(width: lg);

  /// EdgeInsets 工厂：常用页面边距（页级左右留白，业务已广泛手写等价式）。
  static const EdgeInsets pageHorizontal = EdgeInsets.symmetric(horizontal: lg);

  /// 保留 / 当前未使用（= `EdgeInsets.all(lg)`）。
  static const EdgeInsets pageAll = EdgeInsets.all(lg);

  /// 保留 / 当前未使用（= `EdgeInsets.only(top: lg)`）。
  static const EdgeInsets pageTop = EdgeInsets.only(top: lg);

  /// 卡片内边距角色（`docs/UI_GRADING.md` §间距角色表：卡片内 = `md` 12）。
  /// ★ v29 P0-4：**业务 0 处引用**，仍是规范里「卡片内边距」的唯一角色名；
  ///   新代码请用 `padding: OgLSpace.cardInner`，不要手写
  ///   `EdgeInsets.all(OgLSpace.md)`（两者数值相同，但前者带角色）。
  static const EdgeInsets cardInner = EdgeInsets.all(md);

  /// 保留 / 当前未使用（= `EdgeInsets.symmetric(vertical: md)`）。
  static const EdgeInsets sectionVertical = EdgeInsets.symmetric(vertical: md);

  /// 单边带间距（最常用组合）。
  static const EdgeInsets pageHorizontalTop =
      EdgeInsets.fromLTRB(lg, lg, lg, 0);

  /// 保留 / 当前未使用（= `EdgeInsets.fromLTRB(lg, 0, lg, lg)`）。
  static const EdgeInsets pageHorizontalBottom =
      EdgeInsets.fromLTRB(lg, 0, lg, lg);
}

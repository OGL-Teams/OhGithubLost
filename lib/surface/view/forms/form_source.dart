/// L3 视觉层 · 表单数据源契约（与 `async_source.dart` 同款依赖倒置）。
///
/// 视觉子层不得依赖 controller（`SURFACE_LAYERING.md` R1）；表单分组（[OgLFormSection]）
/// 只需要知道「忙不忙、服务端错误、怎么提交」，所以把这三点抽成契约放在 view 一侧，
/// 由 `FormController`（controller 层）实现。
library;

import 'package:flutter/foundation.dart';

/// 表单数据源契约（视图渲染表单所需的最小信息面）。
abstract interface class FormSource implements Listenable {
  /// 是否正在提交。
  bool get busy;

  /// 最近一次服务端提交错误文案（无则 null）。
  String? get submitError;

  /// 触发提交（由视图的提交按钮调用）。
  Future<void> submit();
}

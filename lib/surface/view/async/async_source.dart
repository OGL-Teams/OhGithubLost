/// L3 视觉层 · 异步数据源契约（视图只认这份契约，不认控制器实现）。
///
/// ## 为什么要有它
/// 视觉子层（view）**不得依赖交互子层（controller）**——这是
/// [`docs/SURFACE_LAYERING.md`](../../../docs/SURFACE_LAYERING.md) 的硬规则。
/// 但「加载 / 空 / 错 / 软错」四态渲染天然需要知道数据与状态。
///
/// 解法不是让 view import controller，而是**把契约放在 view 一侧**：
/// 视图依赖契约（自己这一层的接口），控制器**实现**契约（controller → view
/// 是允许的方向）。这样：
/// - 换一个控制器实现，视图一行不改；
/// - 视图可以被纯 UI 测试用假实现驱动，不需要真实网络。
///
/// 使用方：[AsyncView] 与 [OgLAsyncSliver]。
library;

import 'package:flutter/foundation.dart';

/// 异步数据源契约：视图渲染四态所需的**最小**信息面。
abstract interface class AsyncSource<T> implements Listenable {
  /// 当前数据（未就绪时为 `null`）。
  T? get data;

  /// 致命错误文案（首次加载失败时非空）。
  String? get error;

  /// 是否正在加载。
  bool get isLoading;

  /// 是否已经成功加载过至少一次（T 可空时用来区分「已加载且为 null」与「还没加载」）。
  bool get hasLoaded;

  /// 数据已就绪但结果为空。
  bool get isEmptyResult;

  /// 软错误文案（已有数据、仅本次刷新失败）。
  String? get softError;

  /// 关闭软错误提示。
  void dismissError();

  /// 重新加载。
  Future<void> load();
}

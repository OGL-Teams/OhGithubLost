/// 平台实现层 · Linux 窗口能力（**纯 Dart**）。
///
/// ## 与 Windows 的差别
/// Linux 走 GTK，去掉 CSD 由 `setAsFrameless()` 整体接管；回退则用
/// `setTitleBarStyle(normal)`。
///
/// 注：`setAsFrameless()` 在 window_manager 0.5.x **不接受参数**，所以回退
/// 只能靠 `setTitleBarStyle(normal)`（它才是跨平台可控的开关）。
library;

import 'dart:ui' show Size;

import 'package:window_manager/window_manager.dart';

import 'window_capability.dart';

/// Linux 窗口能力实现。
class OgLLinuxWindow implements OgLWindowCapability {
  /// 创建实现。
  const OgLLinuxWindow();

  @override
  bool get isDesktop => true;

  @override
  String get platformLabel => 'Linux';

  /// 原生窗口标题（GTK 读它显示在任务栏）。
  static const String appTitle = kOgLAppTitle;

  @override
  Future<void> init({required OgLWindowDecoration decoration}) async {
    await windowManager.ensureInitialized();
    // ★ 6 P3-2：契约声明的最小尺寸，不设可被拖到无法操作。
    await windowManager.setMinimumSize(const Size(960, 640));
    await windowManager.setTitle(appTitle);
    await applyDecoration(decoration);
  }

  @override
  Future<void> applyDecoration(OgLWindowDecoration decoration) async {
    if (decoration == OgLWindowDecoration.custom) {
      // 整体去掉 GTK 的 CSD，由我们完全自绘。
      await windowManager.setAsFrameless();
    } else {
      await windowManager.setTitleBarStyle(
        TitleBarStyle.normal,
        windowButtonVisibility: true,
      );
    }
    await windowManager.setTitle(appTitle);
  }

  @override
  Future<bool> isMaximized() => windowManager.isMaximized();

  @override
  Future<void> setMaximized(bool value) =>
      value ? windowManager.maximize() : windowManager.unmaximize();

  @override
  Future<void> minimize() => windowManager.minimize();

  @override
  Future<void> close() => windowManager.close();

  @override
  Future<void> startDragging() => windowManager.startDragging();
}

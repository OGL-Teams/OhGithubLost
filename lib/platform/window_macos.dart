/// 平台实现层 · macOS 窗口能力（**纯 Dart**）。
///
/// macOS 的隐藏标题栏策略与 Windows 同源（`TitleBarStyle.hidden` +
/// 隐藏窗口按钮），保留系统阴影与全屏手势。
library;

import 'dart:ui' show Size;

import 'package:window_manager/window_manager.dart';

import 'window_capability.dart';

/// macOS 窗口能力实现。
class OgLMacosWindow implements OgLWindowCapability {
  /// 创建实现。
  const OgLMacosWindow();

  @override
  bool get isDesktop => true;

  @override
  String get platformLabel => 'macOS';

  /// 原生窗口标题（Dock / 窗口菜单读它）。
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
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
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

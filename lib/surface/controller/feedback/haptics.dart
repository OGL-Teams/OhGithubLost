/// L3 展示级 · 轻触觉反馈（唯一入口）。
///
/// 页面不得直接用 `HapticFeedback`（`tool/surface_audit.py` R8 会拦）：
/// 交互通道属 controller。桌面/无触感设备上 `HapticFeedback` 是空操作，
/// 这里包一层 `try/catch` 保证平台通道异常不会冒到交互回调里。
library;

import 'package:flutter/services.dart';

/// 选择反馈（切 tab / 点选）。调用方 `unawaited` 掉即可。
Future<void> ogLSelectionHaptic() async {
  try {
    await HapticFeedback.selectionClick();
  } on Object {
    // 平台通道不可用：忽略（无触感的设备本来就没有反馈）。
  }
}

/// 退出应用（Android 返回键双击退出）：`SystemNavigator.pop`。
///
/// 页面不得直接 import `flutter/services`（R8）；交互通道全部收在 controller。
Future<void> ogLExitApp() async {
  try {
    await SystemNavigator.pop();
  } on Object {
    // 平台通道不可用：忽略。
  }
}

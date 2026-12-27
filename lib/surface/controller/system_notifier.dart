/// L3 展示级 · 系统级通知（Android / Windows / Linux / macOS / iOS）。
///
/// ## 用途
/// 应用在**后台**时，应用内弹窗/横幅无法呈现，必须改成系统通知：
/// 下载完成、长时间任务结束、严重错误等。
///
/// ## 设计
/// - **懒初始化**：第一次真的要发通知时才初始化插件，不拖慢启动；
/// - **不静默**：任何平台异常都写进应用日志（关于页/通知中心可见）；
/// - **平台守卫**：不支持的平台直接跳过并留痕，绝不外抛。
///
/// 平台识别全程只用 `defaultTargetPlatform`，**不 import `dart:io`**
/// （见 `lib/platform/platform.dart` 的说明）。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../kernel/log/og_l_log_file.dart';
import '../core/i18n/og_l_i18n.dart';
import './notice_center.dart';
import 'feedback/error_presenter.dart';

/// 取 `shell` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'shell', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 系统通知发送器（单例）。
class OgLSystemNotifier {
  OgLSystemNotifier._();

  /// 单例。
  static final OgLSystemNotifier instance = OgLSystemNotifier._();

  /// 原生平台的插件（**懒创建**：第一次真的要发通知时才构造）。
  late final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _unavailable = false;
  String? _unavailableReason;
  int _nextId = 1;

  /// 是否可用（初始化成功且平台支持）。
  bool get available => _initialized && !_unavailable;

  /// 不可用原因（可用时为 `null`）。
  String? get unavailableReason => _unavailableReason;

  /// Windows 用的是 AppUserModelID + GUID（固定值即可，需全局唯一）。
  static const String _kWindowsAppUserModelId = 'com.ohgithublost.ogl';
  static const String _kWindowsGuid = 'b6e7c1a2-3f45-4a9b-8c21-9d5e6f7a8b90';

  /// 系统通知初始化参数（按平台分派）。
  InitializationSettings _initializationSettings() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        );
      case TargetPlatform.iOS:
        return const InitializationSettings(
          iOS: DarwinInitializationSettings(),
        );
      case TargetPlatform.macOS:
        return const InitializationSettings(
          macOS: DarwinInitializationSettings(),
        );
      case TargetPlatform.linux:
        return InitializationSettings(
          linux: LinuxInitializationSettings(defaultActionName: _t('open')),
        );
      case TargetPlatform.windows:
        return const InitializationSettings(
          windows: WindowsInitializationSettings(
            appName: 'OhGithubLost',
            appUserModelId: _kWindowsAppUserModelId,
            guid: _kWindowsGuid,
          ),
        );
      case TargetPlatform.fuchsia:
        throw UnsupportedError(
          '平台不支持系统通知：${defaultTargetPlatform.name}',
        );
    }
  }

  /// 按当前平台构造通知明细（与 [_initializationSettings] 一一对应）。
  NotificationDetails _notificationDetails() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return NotificationDetails(
          android: AndroidNotificationDetails(
            'ogl_events',
            _t('appNotifications'),
            channelDescription: _t('appNotifDesc'),
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        );
      case TargetPlatform.iOS:
        return const NotificationDetails(
          iOS: DarwinNotificationDetails(),
        );
      case TargetPlatform.macOS:
        return const NotificationDetails(
          macOS: DarwinNotificationDetails(),
        );
      case TargetPlatform.linux:
        return const NotificationDetails(
          linux: LinuxNotificationDetails(),
        );
      case TargetPlatform.windows:
        return const NotificationDetails(
          windows: WindowsNotificationDetails(),
        );
      case TargetPlatform.fuchsia:
        return const NotificationDetails();
    }
  }

  /// 初始化 in-flight Future（单飞；审计 b4b #9）。
  Future<bool>? _initFuture;

  /// 初始化（幂等、单飞）。返回是否可用。
  Future<bool> _ensureInit() {
    if (_initialized) {
      return Future<bool>.value(!_unavailable);
    }
    return _initFuture ??= _doInit();
  }

  Future<bool> _doInit() async {
    _unavailable = false;
    try {
      final InitializationSettings settings = _initializationSettings();
      final bool? ok = await _plugin.initialize(settings: settings);
      if (ok == false) {
        _unavailable = true;
        _unavailableReason = '插件初始化返回 false';
        OgLAppLog.instance.add(
          _t('notification'),
          '系统通知初始化失败：插件返回 false',
          severity: OgLNoticeSeverity.warning,
        );
        return false;
      }
      _initialized = true;
      return true;
    } catch (error) {
      _unavailable = true;
      _unavailableReason = ogLUserError(error);
      OgLAppLog.instance.add(
        _t('notification'),
        _t('systemNotifUnavailable', {'error': _unavailableReason}),
        severity: OgLNoticeSeverity.warning,
      );
      return false;
    } finally {
      // 只清单飞栅栏；失败时 `_initialized` 保持 false → 下次调用可重试
      //（旧实现失败一次即 `_unavailable` 永久不可用）。
      _initFuture = null;
    }
  }

  /// 是否已确认「通知权限已授予」（只确认一次，不再打扰用户）。
  bool _permissionChecked = false;

  /// 已尝试请求通知权限的次数（有界：被拒绝时不无限重弹）。
  int _permissionAttempts = 0;

  /// 最多尝试请求几次通知权限。
  static const int _maxPermissionAttempts = 3;

  /// ★ 审计 b4b #10（v28.14）：Android 13+ 默认拒绝 POST_NOTIFICATIONS，
  ///   `flutter_local_notifications` 的 show 会静默 no-op（不抛），导致
  ///   「后台下载完成 / 严重错误」的通知在默认安装上永远不显示，而
  ///   `available` 仍是 true。首次展示前按平台请求一次通知权限。
  ///
  /// ★ 审计 b3a #16：标志必须**在确认已授权之后**才置位。此前在请求前就
  ///   钉死 `_permissionChecked = true`：Android 13 上首次系统通知恰好发生在
  ///   后台时 `requestNotificationsPermission()` 弹不了窗、直接返回 false，
  ///   标志却已钉死 → 此后整个进程生命周期再也不会请求通知权限，后台系统
  ///   通知全部静默 no-op。现在未授权不置位（下次展开展示时再试一次，最多
  ///   [_maxPermissionAttempts] 次）并留痕。
  Future<void> _ensureNotificationPermission() async {
    if (_permissionChecked) {
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      _permissionChecked = true;
      return;
    }
    if (_permissionAttempts >= _maxPermissionAttempts) {
      return;
    }
    _permissionAttempts++;
    try {
      final AndroidFlutterLocalNotificationsPlugin? android =
          _plugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) {
        _permissionChecked = true;
        return;
      }
      final bool? enabled = await android.areNotificationsEnabled();
      if (enabled == true) {
        _permissionChecked = true;
        return;
      }
      await android.requestNotificationsPermission();
      // 再查一次真实状态：只有确实授权了才把标志钉死（后台弹不出窗时
      // 这里仍是 false，下次展示还能再试）。
      final bool? now = await android.areNotificationsEnabled();
      if (now == true) {
        _permissionChecked = true;
        return;
      }
      OgLLogFile.line(
        'UI',
        '通知权限未授予（第 $_permissionAttempts 次尝试）：后台通知暂不可见',
        level: 'WARN',
      );
    } catch (error) {
      OgLLogFile.line('UI', '请求通知权限失败：$error', level: 'WARN');
    }
  }

  /// 发送一条系统通知。失败只留痕，不抛。
  Future<void> show({required String title, String? body}) async {
    try {
      if (!await _ensureInit()) {
        return;
      }
      await _ensureNotificationPermission();
      // ★ 按平台给 NotificationDetails：此前无条件只填 `android:`，
      //   iOS/macOS/Linux/Windows 上插件会因缺少对应平台配置而抛错 →
      //   被 catch 吞成一条日志，用户后台收不到通知（与文件头的
      //   「Android / Windows / Linux / macOS / iOS」承诺不符）。
      final NotificationDetails details = _notificationDetails();
      await _plugin.show(
        id: _nextId++,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (error) {
      OgLAppLog.instance.add(
        _t('notification'),
        '发送系统通知失败：$error',
        severity: OgLNoticeSeverity.warning,
      );
    }
  }
}

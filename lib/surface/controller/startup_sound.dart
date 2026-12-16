/// L3 展示层 · 启动音效（Android / Windows / Linux 三端统一）。
///
/// ## 行为
/// 冷启动时播放 `assets/audio/startup.ogg`，效果接近 Ubuntu 启动音
/// （原创合成，未使用 Canonical 的版权音频）。
///
/// ## 为什么用 SoLoud 而不是 audioplayers
/// `audioplayers_linux` 的 CMake 在**编译期**用 `pkg_check_modules` 找
/// gstreamer 开发包，CI runner 上会因 `libunwind-dev` 依赖冲突装不上；
/// 即便装上，发行给用户的机器也要有整条 GStreamer 运行时。
/// SoLoud 自带 miniaudio 引擎，运行时才 `dlopen` 系统音频后端
/// （ALSA / PulseAudio / WASAPI / AAudio），编译期零系统依赖。
///
/// ## 纪律
/// - 绝不影响启动：播放失败只回调上报，不抛异常、不阻塞首帧；
/// - 可关闭：设置项 `startupSoundEnabled` 为 false 时不播放；
/// - 引擎只初始化一次，失败后不再重试（避免每次启动重复踩坑）。
library;

import 'package:flutter_soloud/flutter_soloud.dart';

/// 启动音效播放。
abstract final class OgLStartupSound {
  static const String assetPath = 'assets/audio/startup.ogg';

  /// 引擎是否已成功初始化（失败后不再重试）。
  static bool _engineReady = false;

  /// 引擎初始化失败过（用于跳过后续尝试）。
  static bool _engineFailed = false;

  /// 播放一次（静默失败）。
  ///
  /// [enabled] 为 false 时直接返回；音频设备缺失、解码失败等均只回调
  /// [onError]（由调用方写入日志），不影响任何功能。
  static Future<void> play({
    required bool enabled,
    void Function(Object error)? onError,
  }) async {
    if (!enabled || _engineFailed) {
      return;
    }
    try {
      final SoLoud soloud = SoLoud.instance;
      if (!_engineReady) {
        await soloud.init();
        _engineReady = true;
      }
      // autoDispose：播放结束后自动释放音源，无需手写延时清理。
      final AudioSource source =
          await soloud.loadAsset(assetPath, autoDispose: true);
      await soloud.play(source);
    } catch (error) {
      // 首次失败即标记，避免每次启动都重试同一个失败路径。
      _engineFailed = true;
      onError?.call(error);
    }
  }
}

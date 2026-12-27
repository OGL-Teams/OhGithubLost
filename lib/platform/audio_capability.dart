/// 平台实现层 · **音频输出能力**（契约 + 门面）。
///
/// ## 这一层存在的理由
/// 音频播放是**平台能力**（扬声器 / 音频会话 / 系统播放器），不属于展示层
/// 的交互逻辑。放在 `surface/controller/` 会让展示层直接绑死某个音频引擎，
/// 将来接入媒体解析（视频 / 音频 / 文档预览）时，能力会全堆在展示层里，
/// 变成上帝代码。
///
/// 与 [OgLWindowCapability] 的差别：窗口**必须**按平台各写一份实现
/// （`window_windows.dart` / `window_linux.dart` …），因为每个平台的窗口 API
/// 完全不同；音频则交给底层引擎（SoLoud 自带 miniaudio）在运行时 `dlopen`
/// 系统后端（ALSA / PulseAudio / WASAPI / AAudio），**Dart 侧只有一份实现**。
/// 因此本文件只有契约 + 单一实现，不按平台拆空壳文件。
///
/// ## 为什么用 SoLoud 而不是 audioplayers
/// `audioplayers_linux` 在**编译期**用 `pkg_check_modules` 找 gstreamer 开发包，
/// CI 上 `libgstreamer1.0-dev` 依赖 `libunwind-dev` 冲突装不上；即便装上，
/// 发行给用户的机器也要有整条 GStreamer 运行时。SoLoud 编译期零系统依赖。
///
/// ## 未来音视频解析的落点
/// 解析（读元数据 / 转码 / 抽帧）与**播放**是两种能力。解析将走 FFmpeg 的
/// C ABI（`dart:ffi`，LGPL 变体以免传染本项目的 Apache-2.0），届时在本层
/// 新增 `media_capability.dart`，不要把解析代码塞进本文件。
///
/// ## 纪律
/// - 播放失败只上抛给调用方记日志，**绝不影响启动或功能**；
/// - 引擎只初始化一次；初始化失败后不再重试（避免每次启动重复踩坑）；
/// - 平台判定不写在本层（`Platform.isXxx` 的分流归 `platform.dart` 门面）。
library;

import 'package:flutter_soloud/flutter_soloud.dart';

/// 音频输出能力契约。
///
/// 上层（组合根 / 展示层）只经此接口播放，不直接 import 音频引擎 ——
/// 将来换引擎或加解析能力时，调用方不需要改动。
abstract interface class OgLAudioCapability {
  /// 播放一个随包资产（如 `assets/audio/startup.ogg`）。
  ///
  /// [assetPath] 用 Flutter 资产路径（含 `assets/` 前缀）。
  /// 失败返回 false 并给出原因，调用方据此写日志；不抛异常。
  Future<bool> playAsset(
    String assetPath, {
    double volume = 1.0,
    void Function(Object error)? onError,
  });

  /// 释放引擎（应用退出或长期不用时调用）。
  ///
  /// 注意：当前组合根未在退出路径显式调用（进程结束时由系统回收）；
  /// 接口保留给将来 `AppLifecycleListener.onExitRequested` 接线。
  Future<void> dispose();
}

/// 基于 SoLoud 的默认实现（三端统一）。
final class OgLSoLoudAudio implements OgLAudioCapability {
  bool _ready = false;
  bool _failed = false;

  /// 在途的引擎初始化（并发 playAsset 合并成一次 init）。
  Future<void>? _initializing;

  /// 已 dispose：在途 init 完成后不得再置 `_ready`。
  bool _disposed = false;

  /// 回调抛错不得逃出本方法（契约：不抛异常）。
  static void _safeReport(void Function(Object error)? onError, Object error) {
    if (onError == null) {
      return;
    }
    try {
      onError(error);
    } catch (_) {/* 错误回调自身失败不再上抛 */}
  }

  @override
  Future<bool> playAsset(
    String assetPath, {
    double volume = 1.0,
    void Function(Object error)? onError,
  }) async {
    // ★ 批2B #9：已 dispose 的引擎不再走 init→deinit 的空转（此前只判
    //   `_failed`，每次 dispose 后调用都要白做一轮引擎重建）。
    if (_failed || _disposed) {
      return false;
    }
    final SoLoud soloud = SoLoud.instance;
    // ★ 引擎初始化失败才置 `_failed`（此后所有播放都无意义）；
    //   某个资产加载失败只回报本次，不封掉其它资产的播放。
    //   并发调用合并到同一次 init（重复 init 会让 SoLoud 重建引擎）。
    if (!_ready) {
      try {
        final Future<void>? pending = _initializing;
        if (pending != null) {
          await pending;
        } else {
          final Future<void> fut = soloud.init();
          _initializing = fut;
          try {
            await fut;
          } finally {
            _initializing = null;
          }
          if (_disposed) {
            // ★ 6 P3-13：初始化期间已 dispose → 立即释放，不置 _ready。
            try {
              soloud.deinit();
            } catch (_) {/* deinit 失败无补救 */}
            return false;
          }
          _ready = true;
        }
      } catch (error) {
        _failed = true;
        _safeReport(onError, error);
        return false;
      }
      if (!_ready) {
        return false;
      }
    }
    try {
      // autoDispose：播放结束后自动释放音源，无需手写延时清理。
      final AudioSource source =
          await soloud.loadAsset(assetPath, autoDispose: true);
      // play() 同步返回 SoundHandle（不是 Future）。
      soloud.play(source, volume: volume);
      return true;
    } catch (error) {
      _safeReport(onError, error);
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    // ★ 6 P3-13：等待在途 init 落地后再释放，避免与 init 竞态。
    final Future<void>? pending = _initializing;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {/* 初始化失败已由调用方记录 */}
    }
    if (!_ready) {
      return;
    }
    try {
      SoLoud.instance.deinit();
    } catch (_) {
      // 释放失败无需上报：进程即将退出。
    }
    _ready = false;
  }
}

/// 当前平台的音频能力实现（唯一选型在 `platform.dart` 的 `ogLAudio` getter）。
///
/// 与 `ogLWindow` 同形：本文件只提供「平台实现 + 选型入口」的素材，
/// 具体选型由 platform 门面那一处完成。目前三端共用这一个实现。

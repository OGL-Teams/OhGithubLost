/// L3 展示层 · 启动音效（Android / Windows / Linux 三端统一）。
///
/// ## 行为
/// 冷启动时播放 `assets/audio/startup.ogg`，效果接近 Ubuntu 启动音
/// （原创合成，未使用 Canonical 的版权音频）。
///
/// ## 纪律
/// - 绝不影响启动：播放失败只回调上报，不抛异常、不阻塞首帧；
/// - 不阻塞：不等待播放完成，只等待"发出播放动作"；
/// - 可关闭：设置项 `startupSoundEnabled` 为 false 时不播放。
library;

import 'package:audioplayers/audioplayers.dart';

/// 启动音效播放。
abstract final class OgLStartupSound {
  /// 资产路径（audioplayers 的 `AssetSource` 以 `assets/` 为根）。
  static const String assetPath = 'audio/startup.ogg';

  /// 播放一次（静默失败）。
  ///
  /// [enabled] 为 false 时直接返回；音频解码、无音频设备等失败均只回调
  /// [onError]（由调用方写入日志），不影响任何功能。
  static Future<void> play({
    required bool enabled,
    void Function(Object error)? onError,
  }) async {
    if (!enabled) {
      return;
    }
    AudioPlayer? player;
    try {
      player = AudioPlayer();
      final AudioPlayer p = player;
      // 播放结束后释放；无论成败都释放，避免句柄泄漏。
      p.onPlayerComplete.first.then((_) => p.dispose()).catchError((_) {});
      await p.play(AssetSource(assetPath));
    } catch (error) {
      onError?.call(error);
      try {
        await player?.dispose();
      } catch (_) {}
    }
  }
}

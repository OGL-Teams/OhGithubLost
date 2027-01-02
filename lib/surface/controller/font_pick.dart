/// L3 展示级 · 字体文件来源辅助（设置页「私有字体」的取件入口）。
///
/// ## 为什么不引 file_picker
/// 依赖裁剪纪律：`file_picker` 曾被移除（见 pubspec 注释）。这里的取件
/// 以**手输路径**（桌面端直接可用）为主，Android 用户可经由系统文件
/// 管理器把字体放进「所有文件访问」可见的 ogl 目录后填路径。
/// 链接来源走 [OgLFontLoader.bytesOf] 的下载通道，不在此处。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/i18n/og_l_i18n.dart';
import 'feedback/overlays.dart';
import 'font_loader.dart';

/// 选中的字体：字节 + 来源路径（id 用路径哈希，避免多个本地字体同 id 相互覆盖）。
class OgLPickedFont {
  const OgLPickedFont({required this.bytes, required this.path});
  final Uint8List bytes;
  final String path;
}

/// 本地字体导入的体积上限（16MB；见 [OgLFontPickers.pickFont]）。
const int kOgLMaxLocalFontBytes = 16 * 1024 * 1024;

/// 字体文件取件辅助（设置页私有字体）。
abstract final class OgLFontPickers {
  /// 让用户输入本机字体文件路径（.ttf / .otf），读出字节。
  ///
  /// 返回 `null` = 用户取消；文件不存在或非字体扩展名抛异常（调用方提示）。
  static Future<OgLPickedFont?> pickFont(State state) async {
    final BuildContext context = state.context;
    if (!context.mounted) {
      return null;
    }
    final TextEditingController controller = TextEditingController();
    final String? ok;
    final String path;
    try {
      // ★ v29 B7（M0-5）：走 `ogLShowDialog`（档位统一，档位 0 / 减少动效
      //   时无过渡帧），不再用裸 `showDialog` 吃 Material 默认 150ms 淡入。
      ok = await ogLShowDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(OgLI18n.instance.t('settings', 'uiFontPickTitle')),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              hintText: '/storage/emulated/0/ogl/fonts/MyFont.ttf',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(OgLI18n.instance.t('common', 'cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop('ok'),
              child: Text(OgLI18n.instance.t('common', 'ok')),
            ),
          ],
        ),
      );
      path = controller.text.trim();
    } finally {
      // 所有返回路径都要释放：此前取消 / 空输入两条提前 return 会泄漏
      // controller（连同 TextField 的焦点节点与选择区）。
      controller.dispose();
    }
    if (ok != 'ok') {
      return null;
    }
    if (path.isEmpty) {
      return null;
    }
    final String lower = path.toLowerCase();
    if (!lower.endsWith('.ttf') && !lower.endsWith('.otf')) {
      throw StateError('仅支持 .ttf / .otf 字体文件');
    }
    final File file = File(path);
    if (!file.existsSync()) {
      throw StateError('文件不存在：$path');
    }
    // ★ 审计 v30 FT-04：先看大小再读字节 —— 此前 `readAsBytes()` 无上限，
    //   误选一个几 GB 的「.ttf」（视频 / 归档）会直接把内存吃光（Android 上
    //   大概率被系统 OOM 杀掉）。上限与下载通道同量级（16MB，覆盖常见
    //   单字重 CJK 字库；更大的请用链接下载通道的 64MB 上限）。
    final int length = await file.length();
    if (length <= 0) {
      throw StateError('字体文件为空：$path');
    }
    if (length > kOgLMaxLocalFontBytes) {
      throw StateError(
        '字体文件过大（${(length / 1024 / 1024).toStringAsFixed(1)}MB，'
        '上限 ${kOgLMaxLocalFontBytes ~/ (1024 * 1024)}MB）',
      );
    }
    final Uint8List bytes = await file.readAsBytes();
    // ★ 扩展名对但内容不是字体（HTML / 截断 / woff2）→ 拒收，不写盘、
    //   不进清单（否则 FontLoader 静默失败，之后选它永远没变化）。
    if (!OgLFontLoader.looksLikeFont(bytes)) {
      throw StateError('不是有效的 TTF / OTF 字体文件（不支持 woff / woff2）');
    }
    return OgLPickedFont(bytes: bytes, path: path);
  }

  /// 兼容旧调用：只取字节。
  static Future<Uint8List?> pickFontBytes(State state) async =>
      (await pickFont(state))?.bytes;
}

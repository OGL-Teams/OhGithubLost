/// L3 展示级 · 运行时字体管理（外观设置的字体子系统的加载端）。
///
/// ## 职责
/// - 内置字体（打包于 pubspec：`OgLMono`）无需加载；
/// - **私有字体**（用户添加的本地 / 链接字体）：首次使用前把字体文件
///   经 [FontLoader] 注册进引擎（`addFont` + family 名 `custom:<id>`）；
/// - 加载结果缓存（同一 id 只加载一次）；失败如实上抛，由设置页提示。
///
/// ## 为什么不用 `File` 直接 `loadFromPath`
/// Flutter 的 `FontLoader` 只吃字节；本地文件与下载的字节流在这里统一
/// 成 `Uint8List` 后注册，路径差异收敛在 [bytesOf]。
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../kernel/log/og_l_log_file.dart';
import '../core/i18n/og_l_i18n.dart';
import '../settings.dart';

/// 内置字体 id（与外观设置的选择行枚举一致）。
abstract final class OgLBuiltinFonts {
  /// 平台默认系统字体。
  static const String system = 'system';

  /// Ubuntu Mono（打包，代码 / 等宽场景）。
  static const String ubuntuMono = 'ubuntu-mono';

  /// 思源宋体（链接加载，正文衬线）。
  static const String notoSerifSc = 'noto-serif-sc';

  /// 混合字体：英文与数字用等宽（Ubuntu Mono），中文回落系统/宋体。
  ///
  /// 不依赖任何下载——等宽字体随包内置，中文走平台字体（已注册思源宋体
  /// 时优先用它）。这是唯一"选完立刻生效、离线可用"的非系统方案。
  static const String mixed = 'mixed';

  /// 思源黑体（链接加载，正文无衬线；与宋体互补）。
  static const String notoSansSc = 'noto-sans-sc';

  /// 霞鹜文楷（链接加载，手写感中文）。
  static const String lxgwWenkai = 'lxgw-wenkai';

  /// JetBrains Mono（链接加载，英文等宽）。
  static const String jetbrainsMono = 'jetbrains-mono';

  /// 思源宋体的获取地址（官方源）：**不预置任何第三方代理**（NETWORK.md 约定）；
  /// 全部失败时由设置页提示"可从本地导入字体文件"（不假装能下载）。
  static const List<String> notoSerifScUrls = <String>[
    'https://raw.githubusercontent.com/googlefonts/noto-cjk/main/Serif/OTF/'
        'SimplifiedChinese/NotoSerifCJKsc-Regular.otf',
  ];

  /// 兼容旧字段（单地址）。
  static String get notoSerifScUrl => notoSerifScUrls.first;

  /// 思源黑体（官方源）。
  static const List<String> notoSansScUrls = <String>[
    'https://raw.githubusercontent.com/googlefonts/noto-cjk/main/Sans/OTF/'
        'SimplifiedChinese/NotoSansCJKsc-Regular.otf',
  ];

  /// 霞鹜文楷（LXGW WenKai，约 20MB，官方源）。
  static const List<String> lxgwWenkaiUrls = <String>[
    'https://raw.githubusercontent.com/lxgw/LxgwWenKai/main/fonts/TTF/'
        'LXGWWenKai-Regular.ttf',
  ];

  /// JetBrains Mono（官方源）。
  static const List<String> jetbrainsMonoUrls = <String>[
    'https://raw.githubusercontent.com/JetBrains/JetBrainsMono/master/fonts/'
        'ttf/JetBrainsMono-Regular.ttf',
  ];

  /// id → 下载候选地址（按顺序尝试）。
  static List<String> urlsOf(String id) => switch (id) {
        notoSerifSc => notoSerifScUrls,
        notoSansSc => notoSansScUrls,
        lxgwWenkai => lxgwWenkaiUrls,
        jetbrainsMono => jetbrainsMonoUrls,
        _ => const <String>[],
      };

  /// 判断是否内置 id。
  static bool isBuiltin(String id) =>
      id == system ||
      id == ubuntuMono ||
      id == notoSerifSc ||
      id == notoSansSc ||
      id == lxgwWenkai ||
      id == jetbrainsMono ||
      id == mixed;
}

/// 私有字体的运行时 family 名（与内置 id 区分）。
String ogLCustomFontFamily(String id) => 'custom:$id';

/// 运行时字体加载器。
class OgLFontLoader {
  OgLFontLoader._();

  static final OgLFontLoader instance = OgLFontLoader._();

  final Set<String> _loaded = <String>{};
  final Map<String, Future<String>> _inFlight = <String, Future<String>>{};

  /// 是否已加载过（避免重复注册抛错）。
  bool isLoaded(String id) => _loaded.contains(id);

  /// 落盘缓存键：内置字体按 id（候选 URL 固定），自定义链接按 source 哈希。
  static String _cacheKeyOf(OgLCustomFont font) {
    if (OgLBuiltinFonts.urlsOf(font.id).isNotEmpty) {
      return font.id;
    }
    int h = 0x811c9dc5;
    for (final int c in font.source.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    return 'src_${h.toRadixString(16)}';
  }

  /// 取字体字节：私有字体按 filePath 读本地；内置「思源宋体」按需下载。
  Future<Uint8List> bytesOf(OgLCustomFont font) async {
    if (font.filePath.isNotEmpty && File(font.filePath).existsSync()) {
      return File(font.filePath).readAsBytes();
    }
    if (font.source.startsWith('http')) {
      // ★ B7-A-03/04：下载前先查私有字体目录的落盘缓存——思源宋体 ~30MB，
      //   此前每次冷启动都整只重新下载，落盘文件只写不读。
      // ★ 缓存键不能只认 `font.id`：链接添加时调用方用固定 id 'pending' 做
      //   探测 → 第二个链接字体会命中第一个的 pending 缓存（静默错字体）。
      //   内置字体用它自己的 id；其余一律按 source 哈希（稳定 FNV-1a）。
      final File cached = File(
        '${(await privateFontsDirectory()).path}'
        '${Platform.pathSeparator}'
        '${_cacheKeyOf(font)}${_extOf(font.source)}',
      );
      if (cached.existsSync()) {
        final Uint8List bytes = await cached.readAsBytes();
        if (_looksLikeFont(bytes)) {
          return bytes;
        }
        OgLLogFile.line('UI', '字体缓存损坏，已丢弃：${cached.path}', level: 'ERR');
        await cached.delete();
      }
      // 多镜像顺序尝试：单一下载源在国内常不可达（实测 raw 超时、
      // jsDelivr 403）。任一成功即落盘缓存并返回；全部失败如实留痕并抛出，
      // 由设置页提示「可从本地导入字体文件」，绝不假装成功。
      final List<String> candidates = OgLBuiltinFonts.urlsOf(font.id);
      final List<String> sources =
          candidates.isEmpty ? <String>[font.source] : candidates;
      // ★ 审计 b4b #4：connectionTimeout 只管建连，发完请求头后若服务端
      //   挂起，getUrl / close / 读体三处都不设限时 → Future 永不完成，
      //   `_inFlight[font.id]` 永久占位，之后所有重试都复用这个挂起的
      //   Future（字体加载永久卡在加载中）。统一加读超时，失败自动试下一镜像。
      // ui-allow: timeout —— 网络字体下载读超时，非动画时长
      // motion-allow: 网络字体下载读超时上限，非动画时长
      const Duration kFontReadTimeout = Duration(seconds: 30);
      Object? lastError;
      for (final String source in sources) {
        final HttpClient client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 20);
        try {
          final HttpClientRequest request =
              await client.getUrl(Uri.parse(source)).timeout(kFontReadTimeout);
          final HttpClientResponse response =
              await request.close().timeout(kFontReadTimeout);
          if (response.statusCode != 200) {
            await response.drain<void>().catchError((Object _) {});
            throw StateError('字体下载失败：HTTP ${response.statusCode}');
          }
          const int maxBytes = 64 * 1024 * 1024;
          final BytesBuilder builder = BytesBuilder(copy: false);
          int total = 0;
          await for (final List<int> chunk
              in response.timeout(kFontReadTimeout)) {
            total += chunk.length;
            if (total > maxBytes) {
              throw StateError('字体下载超出大小上限');
            }
            builder.add(chunk);
          }
          final Uint8List bytes = builder.takeBytes();
          if (!_looksLikeFont(bytes)) {
            throw StateError('下载内容不是有效字体文件（HTML / 截断？）');
          }
          try {
            final File part = File('${cached.path}.part');
            await part.writeAsBytes(bytes, flush: true);
            await part.rename(cached.path);
          } on Object catch (error) {
            OgLLogFile.line('UI', '字体缓存落盘失败：$error', level: 'ERR');
          }
          return bytes;
        } on Object catch (error) {
          lastError = error;
          OgLLogFile.line('UI', '字体下载失败：$source · $error', level: 'WARN');
        } finally {
          client.close(force: true);
        }
      }
      throw StateError('字体下载失败（全部镜像不可用）：$lastError');
    }
    throw StateError('字体文件不可读：${font.filePath}');
  }

  /// 注册一个字体进引擎（幂等：同 id 只注册一次）。
  ///
  /// 返回注册后的 family 名（供 `TextTheme` 使用）；失败抛异常由设置页提示。
  Future<String> ensureLoaded(OgLCustomFont font) {
    final String family = ogLCustomFontFamily(font.id);
    if (_loaded.contains(font.id)) {
      return Future<String>.value(family);
    }
    final Future<String>? running = _inFlight[font.id];
    if (running != null) {
      return running;
    }
    final Future<String> task = _load(font, family);
    _inFlight[font.id] = task;
    return task.whenComplete(() => _inFlight.remove(font.id));
  }

  Future<String> _load(OgLCustomFont font, String family) async {
    final Uint8List bytes = await bytesOf(font);
    // sublistView 尊重 offsetInBytes（ByteData.view(bytes.buffer) 不尊重）。
    final FontLoader loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    _loaded.add(font.id);
    OgLLogFile.line(
      'UI',
      '私有字体已加载：${font.name}（${bytes.length}B）',
      level: 'INFO',
    );
    return family;
  }

  /// 下载内置「思源宋体」到私有字体目录并注册（幂等）。
  Future<String> ensureNotoSerifSc() => ensureLoaded(OgLCustomFont(
        id: OgLBuiltinFonts.notoSerifSc,
        name: OgLI18n.instance.t('settings', 'uiFontNotoSerif'),
        source: OgLBuiltinFonts.notoSerifScUrl,
      ));

  /// 按内置字体 id 下载并注册（多镜像依次尝试，全失败抛出便于上层提示）。
  Future<void> ensureBuiltinFont(String id) async {
    final List<String> urls = OgLBuiltinFonts.urlsOf(id);
    if (urls.isEmpty) {
      throw StateError('无下载地址：$id');
    }
    Object? lastError;
    for (final String url in urls) {
      try {
        await ensureLoaded(OgLCustomFont(id: id, name: id, source: url));
        return;
      } on Object catch (error) {
        lastError = error;
        OgLLogFile.line('UI', '字体镜像失败，尝试下一个：$url · $error', level: 'ERR');
      }
    }
    throw StateError('全部镜像不可用：$lastError');
  }

  /// OTF/TTF 魔数粗校验：拦下 HTML 错误页 / 空文件 / 截断文件。
  static bool _looksLikeFont(Uint8List bytes) {
    if (bytes.length < 4) {
      return false;
    }
    final int tag =
        (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
    return tag == 0x00010000 || // TTF
        tag == 0x4F54544F || // OTTO
        tag == 0x74727565 || // true
        tag == 0x74746366 || // ttcf
        tag == 0x774F4646 || // wOFF
        tag == 0x774F4632; // wOF2
  }

  /// 从 URL 推断字体扩展名（缺省 .ttf；.otf/.ttf 之外如实取尾段）。
  static String _extOf(String source) {
    final String path = source.split('?').first;
    if (path.toLowerCase().endsWith('.otf')) {
      return '.otf';
    }
    return '.ttf';
  }

  /// 私有字体落盘目录（用户主目录下 `.ohgithublost/fonts/`）。
  /// 供设置页写入私有字体（[ensureLoaded] 与此处共用同一目录规则）。
  Future<Directory> privateFontsDirectory() => _privateFontsDir();

  Future<Directory>? _fontsDirCache;

  Future<Directory> _privateFontsDir() async {
    final Future<Directory>? cached = _fontsDirCache;
    if (cached != null) {
      return cached;
    }
    final Future<Directory> f = _resolvePrivateFontsDir();
    _fontsDirCache = f;
    try {
      return await f;
    } catch (_) {
      // 解析失败（如只读目录）：不缓存失败结果，下次重试。
      if (identical(_fontsDirCache, f)) {
        _fontsDirCache = null;
      }
      rethrow;
    }
  }

  Future<Directory> _resolvePrivateFontsDir() async {
    // ★ 审计 b4b #15（v28.14）：此前只取 HOME/USERPROFILE/当前目录 ——
    //   Android 上 HOME 通常未设置、当前目录为 `/`（只读）→ 建目录抛
    //   FileSystemException，私有字体（本地导入 / 链接字体 / 内置宋体）全部
    //   失败。改为候选链：HOME → /data/local/tmp → 应用私有目录 → 当前目录，
    //   取**第一个能真实建目录并写入探针**的。
    //   （surface 不得 import base/disk，故这里自带路径解析；读写双方共用。）
    final List<String> candidates = <String>[];
    final String? home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      candidates.add(home);
    }
    // Android 上应用可写的私有位置（不需要额外权限；字体缓存不应放
    // 临时目录）。不判平台：路径不存在/不可写时探针会直接跳过它。
    candidates.add('/data/local/tmp');
    candidates.add(Directory.current.path);
    for (final String base in candidates) {
      final Directory dir = Directory(
        '$base${Platform.pathSeparator}.ohgithublost'
        '${Platform.pathSeparator}fonts',
      );
      try {
        await dir.create(recursive: true);
        final File probe =
            File('${dir.path}${Platform.pathSeparator}.ogl_probe');
        await probe.writeAsString('ok', flush: true);
        await probe.delete();
        return dir;
      } catch (_) {
        // 这个候选不可写：试下一个。
      }
    }
    throw FileSystemException('没有可写的私有字体目录（已尝试 ${candidates.length} 个候选）');
  }
}

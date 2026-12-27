/// L1 底座级 · **落盘去处**（公共目录 / SAF 文件夹 / 应用内部）。
///
/// ## 为什么需要这一层
/// Android 11+ 上，普通应用**拿不到「所有文件访问」时无法**往
/// `/storage/emulated/0/` 写文件——这是系统限制，不是本项目的 bug。
/// 系统给出的合规出口只有 **SAF**：让用户自己选一个文件夹，系统发一个
/// **可长期持有**的授权 URI。
///
/// 于是"文件放哪"不再是一条路径，而是**三档**（按优先级）：
///
/// | 档 | 条件 | 实际写入位置 | 用户可见 | 自检 |
/// |---|---|---|---|---|
/// | ① `publicDir` | 有「所有文件访问」 | `/storage/emulated/0/ogl` | ✅ | **过** |
/// | ② `safDir` | 无权限但用户授权了文件夹 | 应用私有目录 → **导出粘贴**到该文件夹 | ✅ | **过** |
/// | ③ `internal` | 两者都没有 | 应用私有目录 | ❌ | **不过**（不阻断） |
///
/// ## 为什么不必重写下载引擎
/// ② 档下下载**照旧**写应用私有目录（现有分片 / 断点 / 后台通知全部不动），
/// 完成后再用 `SafStream.pasteLocalFile` 把成品**粘贴**进用户选的文件夹。
/// 这样"用户可见"这件事与下载实现解耦。
library;

import 'package:flutter/foundation.dart';

import '../app_dirs.dart';
import 'og_l_storage_saf_io.dart';

/// 落盘模式（三档，按优先级）。
enum OgLStorageMode {
  /// ① 公共目录：拿到「所有文件访问」，直接写系统可见的 `ogl`。
  publicDir,

  /// ② SAF 文件夹：用户授权了某个文件夹，成品**导出粘贴**过去。
  safDir,

  /// ③ 应用内部目录：功能完整，但用户**看不到**（不算通过，但可用）。
  internal,
}

/// 当前落盘方案。
@immutable
class OgLStoragePlan {
  /// 创建。
  const OgLStoragePlan({
    required this.mode,
    required this.root,
    this.safTreeUri,
  });

  /// 当前档位。
  final OgLStorageMode mode;

  /// **实际写入位置**（下载 / 日志落盘的地方）。
  final String root;

  /// ② 档下的导出目标（SAF 目录 URI）。
  final String? safTreeUri;

  /// 用户是否拿得到文件（①② 为真，③ 为假）。
  /// 是否**用户可见**（用户能靠文件管理器 / 电脑找到）。
  ///
  /// 判定**统一走 [OgLAppDirs.isUserVisible]**（按实际路径分级），不在这里
  /// 另写一套「档位 != internal」。两套定义会在「桌面文档目录不可写、最终落到
  /// 应用支持目录」时给出**相反结论**：按档位说不可见，按路径分级又判成桌面可见。
  /// 今天没露馅只是因为界面还没接后者 —— 一旦接上就会对用户撒谎。
  ///
  /// ② 档（SAF）是例外：那里的 `root` 是应用内回退路径，真正可见的是用户
  /// 授权的那个文件夹，所以只要用户授权过就算可见。
  bool get userVisible =>
      mode == OgLStorageMode.safDir || OgLAppDirs.isUserVisible(root);

  /// 诊断用短串。
  String get label => switch (mode) {
        OgLStorageMode.publicDir => 'public',
        OgLStorageMode.safDir => 'saf',
        OgLStorageMode.internal => 'internal',
      };

  @override
  String toString() => 'OgLStoragePlan($label, root=$root)';
}

/// SAF（Storage Access Framework）操作封装。
///
/// **只在 Android 上会真正生效**；其余平台一律返回失败/`null`。
/// 实现细节（`dart:io` / `path_provider` / `saf_*` 插件）收敛到实现文件
/// `og_l_storage_saf_io.dart`，本文件自身不依赖它们。
abstract final class OgLSaf {
  /// 选一个文件夹并获得**可持久化**的读写授权；取消 / 失败 / 非 Android 返回 `null`。
  static Future<String?> pickDirectory() => OgLSafBridge.pickDirectory();

  /// 把本地文件**粘贴**进 SAF 目录；成功返回 `true`（失败绝不抛）。
  static Future<bool> pasteLocalFile({
    required String srcPath,
    required String treeUri,
    required String fileName,
    String mime = 'application/octet-stream',
  }) =>
      OgLSafBridge.pasteLocalFile(
        srcPath: srcPath,
        treeUri: treeUri,
        fileName: fileName,
        mime: mime,
      );
}

/// 落盘方案的**唯一裁决处**。
abstract final class OgLStorage {
  /// 已授权的 SAF 目录 URI（进程缓存）。
  static String? _safUri;

  /// 是否已从磁盘读过 SAF 配置。
  static bool _safLoaded = false;

  /// 连续导出失败次数（≥2 判定 SAF 授权已被回收 → 清掉授权）。
  static int _safExportFailures = 0;

  /// 已知的 SAF 目录 URI（未授权 = `null`）。
  static String? get safTreeUri => _safUri;

  /// 从（平台配置）加载 SAF 授权（只读一次）。
  ///
  /// Web 端无配置落盘，恒读到 `null`（未授权）——因此 `plan()` 在浏览器下
  /// 只会裁决到 `internal`。
  static Future<void> ensureLoaded() async {
    if (_safLoaded) {
      return;
    }
    // ★ 审计 b2a #17（v28.13）：此前先置 `_safLoaded = true` 再 await，
    //   并发的第二次调用立刻返回但 `_safUri` 仍是 null → `plan()` 误判
    //   internal。改为 single-flight：共享同一个 in-flight Future。
    await (_loadFuture ??= _loadSafConfig());
  }

  static Future<void>? _loadFuture;

  static Future<void> _loadSafConfig() async {
    try {
      final String? loaded = await OgLSafBridge.loadConfig();
      // ★ 批2A #8：加载期间用户可能已经选了新目录（setSafTreeUri 写了盘
      //   并置 _safExplicit）——旧配置不得覆盖它。
      if (!_safExplicit) {
        _safUri = loaded;
      }
      _safLoaded = true;
    } finally {
      _loadFuture = null;
    }
  }

  /// 本进程内是否已被显式设置过（`setSafTreeUri`）。为 true 时，
  /// 仍在途的旧配置加载结果一律丢弃（★ 批2A #8）。
  static bool _safExplicit = false;

  /// 记录 / 清除 SAF 授权（`null` = 清除）。返回是否成功持久化。
  ///
  /// ★ 6 P2-6：写盘失败时内存仍生效（本会话可用），但返回 false 让调用方
  ///   如实告知「重启后需重新授权」。
  static Future<bool> setSafTreeUri(String? uri) async {
    _safLoaded = true;
    _safExplicit = true;
    // 作废在途加载：它的结果已过时，完成后也不会再覆盖 _safUri。
    _loadFuture = null;
    _safUri = (uri == null || uri.isEmpty) ? null : uri;
    return OgLSafBridge.saveConfig(_safUri);
  }

  /// **裁决当前落盘方案**（每次都会重新探测公共目录可写性）。
  ///
  /// 顺序即优先级：① 公共目录 → ② SAF → ③ 内部。
  static Future<OgLStoragePlan> plan() async {
    await ensureLoaded();
    if (await OgLAppDirs.publicWritable()) {
      final String? root = await OgLAppDirs.publicRoot();
      if (root != null) {
        return OgLStoragePlan(mode: OgLStorageMode.publicDir, root: root);
      }
    }
    final String fallback = await OgLAppDirs.root();
    if (_safUri != null) {
      return OgLStoragePlan(
        mode: OgLStorageMode.safDir,
        root: fallback,
        safTreeUri: _safUri,
      );
    }
    return OgLStoragePlan(mode: OgLStorageMode.internal, root: fallback);
  }

  /// 把刚落盘的成品**导出**到 SAF 文件夹（② 档专用）。
  ///
  /// 未授权 / 非 Android / 失败 → 返回 `false`（**绝不抛**，也不阻断下载）。
  static Future<bool> exportToSaf({
    required String localPath,
    required String fileName,
  }) async {
    final String? uri = _safUri;
    if (uri == null) {
      return false;
    }
    if (!await OgLSafBridge.localFileExists(localPath)) {
      return false;
    }
    final bool ok = await OgLSaf.pasteLocalFile(
      srcPath: localPath,
      treeUri: uri,
      fileName: fileName,
    );
    if (!ok) {
      // ★ 审计 b2a #17（v28.13）：导出失败常见于系统回收了 SAF 授权；
      //   此前不清状态，plan() 继续宣称 safDir / 用户可见 → 每次都静默失败。
      //   保守处理：连续失败即清授权（下次 plan() 回落 internal 并让用户重选）。
      _safExportFailures++;
      if (_safExportFailures >= 2) {
        _safExportFailures = 0;
        await setSafTreeUri(null);
      }
    } else {
      _safExportFailures = 0;
    }
    return ok;
  }
}

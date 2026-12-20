/// L3 展示级 · **存储门面**（`SurfaceBridge` 的子门面之一）。
///
/// 管「落盘位置 / SAF 授权 / 存储可用性」这一组，从 `SurfaceBridge` 里拆出来。
/// 子门面不得 import base（分层门禁）：底座能力全部以**函数**注入——
/// 由装配根 `SurfaceBridge`（layer_audit ALLOW）提供闭包。
library;

import '../core/i18n/og_l_i18n.dart';

/// 存储子门面。
class StorageFacade {
  /// 创建。
  const StorageFacade({
    required this.storageProbe,
    required this.storageRoot,
    required this.appRootOf,
    required this.storageInfoOf,
    required this.storageModeOf,
    required this.safTreeUriOf,
    required this.pickSafOf,
    required this.clearSafOf,
  });

  /// 存储可用性探针（由装配层注入；返回是否可写）。
  final Future<bool> Function()? storageProbe;

  /// 落盘根目录（由装配层注入）。
  final Future<String> Function()? storageRoot;

  /// 应用根目录（装配层注入 `OgLAppDirs.root`）。
  final Future<String> Function() appRootOf;

  /// 落盘位置摘要（装配层注入 `OgLStorage.plan()`）。
  final Future<({String path, bool visible})> Function() storageInfoOf;

  /// 落盘档位 label。
  final Future<String> Function() storageModeOf;

  /// 已授权 SAF URI（未授权 null）。
  final Future<String?> Function() safTreeUriOf;

  /// 选文件夹并持久化授权。
  final Future<bool> Function() pickSafOf;

  /// 取消 SAF 授权。
  final Future<void> Function() clearSafOf;

  /// 探测存储是否可用（无探针时按可用处理）。
  Future<bool> ensure() async {
    final probe = storageProbe;
    if (probe == null) {
      return true;
    }
    try {
      return await probe();
    } catch (_) {
      return false;
    }
  }

  /// 应用根目录展示串（供「关于」等处展示实际落盘位置）。
  Future<String> appRoot() async {
    try {
      final root = storageRoot;
      if (root != null) {
        return await root();
      }
      return await appRootOf();
    } catch (_) {
      return OgLI18n.instance.t('common', 'unknown');
    }
  }

  /// 当前落盘位置（路径串）。
  Future<String> appPath() async => (await appInfo()).path;

  /// 当前落盘位置摘要：路径 + **是否用户可见**。
  Future<({String path, bool visible})> appInfo() async {
    try {
      return await storageInfoOf();
    } catch (_) {
      return (path: OgLI18n.instance.t('common', 'unknown'), visible: false);
    }
  }

  /// 当前落盘档位（`public` / `saf` / `internal`）。
  Future<String> mode() async {
    try {
      return await storageModeOf();
    } catch (_) {
      return 'internal';
    }
  }

  /// 已授权的 SAF 文件夹 URI（未授权 = `null`；失败同样返回 null）。
  Future<String?> safTreeUri() async {
    try {
      return await safTreeUriOf();
    } catch (_) {
      return null;
    }
  }

  /// 让用户选一个文件夹（SAF）并持久化授权；返回是否成功。
  Future<bool> pickSafDirectory() async {
    try {
      return await pickSafOf();
    } catch (_) {
      return false;
    }
  }

  /// 取消 SAF 授权（回到「内部存储」档）；返回是否成功写盘。
  Future<bool> clearSafDirectory() async {
    try {
      return await clearSafOf();
    } catch (_) {
      return false;
    }
  }
}

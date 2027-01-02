/// L2 领域级 · 本地 Mod 包导入与校验（`ModLoader`）。
///
/// ## 为什么需要它
/// 宿主此前只有「清单解析（`ModManifest`）+ 权限网关 + 宿主生命周期」，
/// 没有任何把**本地目录里的 Mod 包**读进来的代码路径（见
/// `archive/plans/ARCHITECTURE_UPGRADE_V3_OPERATIONAL_PLAN.md` §5.4 / P5-01）。
///
/// ## 不可信输入下的六道闸（顺序固定，可读错误码 `OGL-MOD-5xx`）
/// ```
/// ① 目录可读           → OGL-MOD-501
/// ② 条目数 ≤ maxEntries → OGL-MOD-502
/// ③ 单文件大小 / 总大小 → OGL-MOD-507 / OGL-MOD-503
/// ④ 路径白名单          → OGL-MOD-504（`..` / 绝对路径 / 反斜杠 / 空段）
///    符号链接           → OGL-MOD-506（一律拒绝，不跟随）
///    扩展名白名单       → OGL-MOD-505
/// ⑤ 清单存在 + 解析     → OGL-MOD-510 / OGL-MOD-511（`ModManifest.tryParse`）
/// ⑥ 入口路径安全        → OGL-MOD-512
/// ```
///
/// ## 契约
/// - **永不抛出**：所有异常都收敛为 `errors`（fail-closed：`ok == false` 时 `package`
///   必为 `null`）；
/// - **纯 `dart:io`**：不依赖 Flutter，`mod` 层（L2.5）允许 `dart:*`
///   （`tool/arch_audit.py` 只对 `contract` 层单列第三方包限制）；
/// - 本文件不判定「能力是否授予 / 平台是否可用」——那是 `ModPermGateway` 与
///   `PlatformCapabilityRegistry` 的职责（鉴权与解析分离）。
library;

import 'dart:convert';
import 'dart:io';

import 'mod_manifest.dart';

/// 包内一个文件的条目（相对包根的 POSIX 路径 + 字节数）。
class ModPackageEntry {
  /// 创建条目。
  const ModPackageEntry({required this.path, required this.bytes});

  /// 相对包根的 POSIX 风格路径（不含盘符 / 不以 `/` 开头 / 不含 `..`）。
  final String path;

  /// 文件字节数。
  final int bytes;

  @override
  String toString() => 'ModPackageEntry($path, $bytes B)';
}

/// 已通过校验的 Mod 包（不可变视图）。
class ModPackage {
  /// 创建包视图（防御性复制 [entries]）。
  ModPackage({
    required this.manifest,
    required this.rootDir,
    required List<ModPackageEntry> entries,
  }) : entries = List<ModPackageEntry>.unmodifiable(entries);

  /// 已校验的清单。
  final ModManifest manifest;

  /// 包根目录（绝对路径，规范化后不含尾斜杠）。
  final String rootDir;

  /// 包内文件条目（按路径字典序）。
  final List<ModPackageEntry> entries;

  /// 包内文件数（含 `mod.json`）。
  int get files => entries.length;

  /// 序列回 JSON 安全值（诊断 / 测试断言用）。
  Map<String, Object?> toJson() => <String, Object?>{
        'manifest': manifest.toJson(),
        'rootDir': rootDir,
        'files': files,
      };

  @override
  String toString() => 'ModPackage(${manifest.id}@${manifest.version}, '
      'files=$files)';
}

/// 一次导入的结果（`ok == false` 时 [errors] 非空且 [package] 为 `null`）。
class ModLoadResult {
  /// 创建结果（防御性复制列表）。
  ModLoadResult({
    required this.ok,
    List<ModPackageEntry> entries = const <ModPackageEntry>[],
    List<String> errors = const <String>[],
    this.package,
  })  : entries = List<ModPackageEntry>.unmodifiable(entries),
        errors = List<String>.unmodifiable(errors);

  /// 是否导入成功（且全部校验通过）。
  final bool ok;

  /// 已扫描到的文件条目（失败时也尽量返回，便于诊断）。
  final List<ModPackageEntry> entries;

  /// 可读错误列表（每条以 `OGL-MOD-5xx` 开头）。
  final List<String> errors;

  /// 成功时的包视图；失败恒为 `null`。
  final ModPackage? package;
}

/// 本地 Mod 目录导入器（无状态，可复用）。
class ModLoader {
  /// 创建导入器。
  const ModLoader();

  /// 清单文件名（必须在包根）。
  static const String manifestFileName = 'mod.json';

  /// 清单上限：64 KiB。
  static const int maxManifestBytes = 64 * 1024;

  /// 整个包目录上限：5 MiB。
  static const int maxTotalBytes = 5 * 1024 * 1024;

  /// 条目上限（防止海量小文件耗尽目录扫描）。
  static const int maxEntries = 128;

  /// 允许的扩展名白名单（小写比较；`.ui.json` 是 Mod 页面描述）。
  static const List<String> allowedExtensions = <String>[
    '.ui.json',
    '.json',
    '.txt',
    '.md',
    '.png',
    '.jpg',
    '.svg',
  ];

  /// 导入本地目录 [path]；**永不抛出**。
  Future<ModLoadResult> loadDirectory(String path) async {
    try {
      return await _load(path);
    } catch (error) {
      // 兜底：任何未预料异常都转为可读错误（fail-closed）。
      return _fail(<String>[
        'OGL-MOD-501 目录导入异常：${error.runtimeType}',
      ]);
    }
  }

  Future<ModLoadResult> _load(String path) async {
    final String rootPath = _normalizeRoot(path);
    if (rootPath.isEmpty) {
      return _fail(<String>['OGL-MOD-501 目录路径为空']);
    }
    final FileSystemEntityType rootType =
        await FileSystemEntity.type(rootPath, followLinks: false);
    if (rootType != FileSystemEntityType.directory) {
      return _fail(<String>['OGL-MOD-501 目录不存在或不可读：$path']);
    }

    final List<String> errors = <String>[];
    final List<ModPackageEntry> entries = <ModPackageEntry>[];
    int totalBytes = 0;
    bool tooMany = false;

    await for (final FileSystemEntity entity
        in Directory(rootPath).list(recursive: true, followLinks: false)) {
      final String rel = _relativeTo(rootPath, entity.path);
      if (rel.isEmpty) {
        continue;
      }
      if (entity is Link) {
        errors.add('OGL-MOD-506 拒绝符号链接：$rel');
        continue;
      }
      if (entity is Directory) {
        if (!isSafeRelativePath(rel)) {
          errors.add('OGL-MOD-504 非法目录路径：$rel');
        }
        continue;
      }
      if (entity is! File) {
        continue;
      }
      if (!isSafeRelativePath(rel)) {
        errors.add('OGL-MOD-504 拒绝路径逃逸或非法路径：$rel');
        continue;
      }
      if (!hasAllowedExtension(rel)) {
        errors.add('OGL-MOD-505 扩展名不在白名单：$rel');
        continue;
      }
      if (entries.length >= maxEntries) {
        tooMany = true;
        break;
      }
      final int size = await entity.length();
      entries.add(ModPackageEntry(path: rel, bytes: size));
      totalBytes += size;
    }

    entries.sort(
        (ModPackageEntry a, ModPackageEntry b) => a.path.compareTo(b.path));
    if (tooMany) {
      errors.add('OGL-MOD-502 条目数超过上限 $maxEntries');
    }
    if (totalBytes > maxTotalBytes) {
      errors.add('OGL-MOD-503 包总大小超限：$totalBytes 字节 > $maxTotalBytes');
    }

    ModPackageEntry? manifestEntry;
    for (final ModPackageEntry entry in entries) {
      if (entry.path == manifestFileName) {
        manifestEntry = entry;
      }
    }
    if (manifestEntry == null) {
      errors.add('OGL-MOD-510 缺少 $manifestFileName 清单');
    } else if (manifestEntry.bytes > maxManifestBytes) {
      errors.add('OGL-MOD-507 $manifestFileName 超过上限 $maxManifestBytes 字节');
    }
    if (errors.isNotEmpty) {
      return _fail(errors, entries);
    }

    Object? decoded;
    try {
      final String raw =
          await File('$rootPath/$manifestFileName').readAsString();
      decoded = jsonDecode(raw);
    } catch (_) {
      return _fail(
        <String>['OGL-MOD-511 $manifestFileName 不是合法的 UTF-8 JSON'],
        entries,
      );
    }
    final ModManifest? manifest = ModManifest.tryParse(decoded);
    if (manifest == null) {
      return _fail(
        <String>['OGL-MOD-511 $manifestFileName 清单字段不合法'],
        entries,
      );
    }

    final String? entryPath = manifest.entry;
    if (entryPath != null) {
      if (!isSafeRelativePath(entryPath)) {
        errors.add('OGL-MOD-512 清单 entry 路径非法：$entryPath');
      } else if (!entries.any((ModPackageEntry e) => e.path == entryPath)) {
        // ★ 审计 A#16：存在性校验必须无条件（此前仅对白名单扩展名校验，
        //   导致 entry 指向不存在的 .js/.dart 等仍被放过）。
        errors.add('OGL-MOD-512 清单 entry 指向的文件不在包内：$entryPath');
      }
    }
    if (errors.isNotEmpty) {
      return _fail(errors, entries);
    }

    return ModLoadResult(
      ok: true,
      entries: entries,
      package: ModPackage(
        manifest: manifest,
        rootDir: rootPath,
        entries: entries,
      ),
    );
  }

  /// 判断 [rel] 是否为安全的包内相对路径（POSIX 风格）。
  ///
  /// 拒绝：空串、绝对路径（`/` 开头）、反斜杠、盘符（`C:`）、
  /// 空段（`a//b`）、`.` 段、`..` 段。
  static bool isSafeRelativePath(String rel) {
    if (rel.isEmpty) {
      return false;
    }
    if (rel.startsWith('/') || rel.startsWith('\\')) {
      return false;
    }
    if (rel.contains('\\')) {
      return false;
    }
    if (_windowsDrive.hasMatch(rel)) {
      return false;
    }
    final List<String> parts = rel.split('/');
    for (final String part in parts) {
      if (part.isEmpty || part == '.' || part == '..') {
        return false;
      }
    }
    return true;
  }

  /// 判断 [rel] 的扩展名是否在白名单内（大小写不敏感）。
  static bool hasAllowedExtension(String rel) {
    final String lower = rel.toLowerCase();
    for (final String ext in allowedExtensions) {
      if (lower.endsWith(ext)) {
        return true;
      }
    }
    return false;
  }

  static final RegExp _windowsDrive = RegExp(r'^[A-Za-z]:');

  static String _normalizeRoot(String path) {
    // ★ 批2B #7：统一成 `/`。Windows 上 `Directory.list` 回的是 `C:\...` 形式，
    //   此前 _relativeTo 用写死的 `/` 做前缀匹配永远失败，每条文件都被判
    //   「路径逃逸」（OGL-MOD-504）→ 整个包加载失败。
    String root = _posix(path.trim());
    if (root.isEmpty) {
      return '';
    }
    while (root.length > 1 && root.endsWith('/')) {
      root = root.substring(0, root.length - 1);
    }
    return root;
  }

  static String _posix(String path) => path.replaceAll(r'\', '/');

  static String _relativeTo(String rootPath, String entityPath) {
    final String entity = _posix(entityPath);
    if (entity == rootPath) {
      return '';
    }
    final String prefix = '$rootPath/';
    if (!entity.startsWith(prefix)) {
      // 越界（理论上不会发生）：返回原路径，由 isSafeRelativePath 拒绝。
      return entityPath;
    }
    return entity.substring(prefix.length);
  }

  static ModLoadResult _fail(
    List<String> errors, [
    List<ModPackageEntry> entries = const <ModPackageEntry>[],
  ]) =>
      ModLoadResult(ok: false, entries: entries, errors: errors);
}

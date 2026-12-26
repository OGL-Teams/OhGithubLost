/// L2 领域级 · Mod 包安装驱动（`ModPackageInstaller`）：本地包 → 宿主登记 + slot 贡献注册。
///
/// 补上 [ModLoader]（读包）/ [ModHost]（生命周期）/ [ModSlotRegistry]（slot 贡献）之间
/// 缺失的「安装」装配线：包内 `slots/<slotId>.json` 自动注册为 slot 贡献。
///
/// ## 包内约定（`slots/<slotId>.json`）
/// - 文件名主干即 slotId（必须在 [ModSlotId.all] 内，如 `slots/settings.section.json`）；
/// - 文件内容即描述树根节点（**不含** `modId` / `id`，由安装器补齐；贡献 id = 主干）；
/// - `slots/` 不存在 = 不贡献 slot（纯逻辑 Mod 同样可安装）。
///
/// ## 生命周期
/// - 安装：`registerManifest` → 注册 slot 贡献 → `enable`；
/// - 停用 / 移除：由宿主撤销该 Mod 的贡献（`enable` **不回填**，重新启用需重新安装）；
/// - [uninstall]：`host.remove` + `registry.unregisterMod`（幂等）。
///
/// ## 契约
/// - **永不抛出**：异常收敛为 [ModInstallResult.errors]（`OGL-MOD-52x`）；
/// - 纯 Dart（`dart:convert` / `dart:io`），不依赖 Flutter / UI，不新增 i18n 键；
/// - `ok == installed && errors.isEmpty`：slot 文件坏了不阻止 Mod 启用（`installed`
///   仍为 `true`、`slotCount` 只计成功项），但 `ok == false` 且 `errors` 给原因。
library;

import 'dart:convert';
import 'dart:io';

import '../contract/api_version.dart';
import 'mod_host.dart';
import 'mod_loader.dart';
import 'mod_manifest.dart';
import 'mod_slot.dart';

/// 一次包安装的结果（不可变值对象）。
class ModInstallResult {
  /// 创建结果（防御性复制 [errors]；缺省即「失败且未启用」）。
  ModInstallResult({
    this.ok = false,
    this.modId,
    this.installed = false,
    this.slotCount = 0,
    List<String> errors = const <String>[],
  }) : errors = List<String>.unmodifiable(errors);

  /// 是否整体成功（Mod 已启用且**无任何**错误，含 slot 错误）。
  final bool ok;

  /// 包清单的 Mod 标识；包导入失败时为 `null`。
  final String? modId;

  /// 是否已登记并成功启用（`host.enable` 返回 `true`）。
  final bool installed;

  /// 成功注册进 [ModSlotRegistry] 的贡献条数。
  final int slotCount;

  /// 可读错误列表（每条以 `OGL-MOD-5xx` 开头；空表示全部成功）。
  final List<String> errors;

  @override
  String toString() => 'ModInstallResult(modId=$modId, ok=$ok, '
      'installed=$installed, slots=$slotCount, errors=${errors.length})';
}

/// 本地 Mod 包安装器（无状态，可复用）。
class ModPackageInstaller {
  /// 创建安装器。
  const ModPackageInstaller();

  /// 包内 slot 描述文件所在目录名。
  static const String slotsDirName = 'slots';

  /// slot 描述文件名：`<slotId>.json`（主干只允许清单 id 字符集）。
  static final RegExp _slotFileName = RegExp(r'^([a-z0-9._-]+)\.json$');

  /// 安装本地目录 [path] 里的 Mod 包进 [host]；**永不抛出**。
  ///
  /// [slots] 缺省为 `host.slots`（即 `ModSlotRegistry.instance`，与展示层
  /// `surface_bridge.modSlotNodes` 同源）；自定义时应与 `host.slots` 同一实例。
  Future<ModInstallResult> installDirectory(
    String path,
    ModHost host, {
    ModSlotRegistry? slots,
  }) async {
    try {
      return await _install(path, host, slots ?? host.slots);
    } catch (error) {
      // 兜底：任何未预料异常都转为可读错误（fail-closed）。
      return ModInstallResult(
          errors: <String>['OGL-MOD-520 安装异常：${error.runtimeType}']);
    }
  }

  Future<ModInstallResult> _install(
    String path,
    ModHost host,
    ModSlotRegistry registry,
  ) async {
    final ModLoadResult loaded = await ModLoader().loadDirectory(path);
    final ModPackage? pkg = loaded.package;
    if (!loaded.ok || pkg == null) {
      return ModInstallResult(
        errors: loaded.errors.isEmpty
            ? <String>['OGL-MOD-520 包导入失败']
            : loaded.errors,
      );
    }
    final ModManifest manifest = pkg.manifest;
    // ★ 审计 A#10：契约版本下限（清单 minContract vs 宿主 OgLModApi.version）。
    if (manifest.minContract > OgLModApi.version) {
      return ModInstallResult(modId: manifest.id, errors: <String>[
        'OGL-MOD-525 需要更高的契约版本：${manifest.id} '
            '要求 ≥${manifest.minContract}，宿主为 ${OgLModApi.version}',
      ]);
    }
    if (!host.registerManifest(manifest)) {
      return ModInstallResult(modId: manifest.id, errors: <String>[
        'OGL-MOD-520 清单登记被拒绝（id 重复或宿主已销毁）：${manifest.id}',
      ]);
    }
    final List<String> errors = <String>[];
    int slotCount = 0;
    final List<ModSlotContribution> accepted = <ModSlotContribution>[];
    for (final ModSlotContribution c in _readContributions(pkg, errors)) {
      if (registry.register(c)) {
        slotCount++;
        accepted.add(c);
      } else {
        errors.add('OGL-MOD-524 slot 贡献被注册表拒绝（描述树非法或重复键）：'
            '$slotsDirName/${c.slotId}.json');
      }
    }
    // ★ 审计 A#9：记忆已接受贡献，宿主 disable→enable 时自动回填。
    host.rememberSlots(manifest.id, accepted);
    // ★ v28.13：清单声明 entry 时先读取入口源码，交由宿主在隔离沙箱中执行；
    //   失败/超时/权限拒绝由宿主 fail-closed 拒绝启用（此处仅读文件）。
    bool enabled;
    final String? entryPath = manifest.entry;
    String? entrySource;
    if (entryPath == null) {
      enabled = host.enable(manifest.id);
    } else {
      try {
        entrySource = await File('${pkg.rootDir}/$entryPath').readAsString();
      } catch (_) {
        entrySource = null;
      }
      if (entrySource == null) {
        errors.add('OGL-MOD-521 入口文件不可读：$entryPath');
      }
      enabled = await host.enableWithSandbox(
        manifest.id,
        entrySource: entrySource,
      );
    }
    if (!enabled) {
      // 启用失败（宿主已销毁 / 入口沙箱失败等）：回滚登记与已注册贡献，不留半装状态。
      if (entryPath == null) {
        errors.add('OGL-MOD-520 宿主启用失败：${manifest.id}');
      } else if (entrySource != null) {
        errors.add('OGL-MOD-526 入口沙箱执行失败、超时或被拒绝：${manifest.id}');
      }
      host.remove(manifest.id);
      registry.unregisterMod(manifest.id);
    }
    return ModInstallResult(
      ok: enabled && errors.isEmpty,
      modId: manifest.id,
      installed: enabled,
      slotCount: enabled ? slotCount : 0,
      errors: errors,
    );
  }

  /// 卸载 [modId]：移除宿主登记（含撤销授权）并撤销全部 slot 贡献（幂等）。
  /// 返回是否确实移除了什么（宿主登记或 slot 贡献任一被移除）；永不抛出。
  Future<bool> uninstall(String modId, ModHost host) {
    try {
      final bool removedEntry = host.remove(modId);
      final bool removedSlots = host.slots.unregisterMod(modId);
      return Future<bool>.value(removedEntry || removedSlots);
    } catch (_) {
      return Future<bool>.value(false);
    }
  }

  /// 读取包内 `slots/*.json` 并转成贡献对象；非法项记入 [errors] 并跳过。
  /// 只读 `slots/` 第一层的 `.json` 文件（不递归、不跟随符号链接）；其它扩展名忽略。
  List<ModSlotContribution> _readContributions(
    ModPackage pkg,
    List<String> errors,
  ) {
    final List<ModSlotContribution> out = <ModSlotContribution>[];
    final Directory dir = Directory('${pkg.rootDir}/$slotsDirName');
    List<FileSystemEntity> items = const <FileSystemEntity>[];
    try {
      if (!dir.existsSync()) {
        return out;
      }
      items = dir.listSync(followLinks: false);
    } catch (_) {
      errors.add('OGL-MOD-521 无法读取 $slotsDirName 目录');
      return out;
    }
    items.sort(
        (FileSystemEntity a, FileSystemEntity b) => a.path.compareTo(b.path));
    for (final FileSystemEntity entity in items) {
      if (entity is! File) {
        continue;
      }
      final String name = entity.path.split(Platform.pathSeparator).last;
      if (!name.toLowerCase().endsWith('.json')) {
        continue;
      }
      final String where = '$slotsDirName/$name';
      final String stem = _slotFileName.firstMatch(name)?.group(1) ?? '';
      if (!ModManifest.isValidId(stem)) {
        errors.add('OGL-MOD-522 slot 描述文件名非法：$where');
        continue;
      }
      if (!ModSlotId.isKnown(stem)) {
        errors.add('OGL-MOD-523 未知 slot id：$stem（$where）');
        continue;
      }
      final Map<String, Object?>? node = _decodeNode(entity, where, errors);
      if (node != null) {
        out.add(ModSlotContribution(
          modId: pkg.manifest.id,
          slotId: stem,
          id: stem,
          node: node,
        ));
      }
    }
    return out;
  }

  /// 解析 slot 描述文件为描述树根节点；失败记入 [errors] 并返回 `null`。
  Map<String, Object?>? _decodeNode(
      File file, String where, List<String> errors) {
    try {
      final Object? decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<Object?, Object?>) {
        errors.add('OGL-MOD-521 slot 描述树根节点必须是 JSON 对象：$where');
        return null;
      }
      if (decoded.containsKey('modId') || decoded.containsKey('id')) {
        errors.add('OGL-MOD-521 slot 描述树不得含 modId / id（由安装器补齐）：$where');
        return null;
      }
      return Map<String, Object?>.from(decoded);
    } catch (_) {
      errors.add('OGL-MOD-521 slot 描述文件不是合法 JSON 或含非字符串键：$where');
      return null;
    }
  }
}

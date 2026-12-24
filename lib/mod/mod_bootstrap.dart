/// L2 领域级 · Mod 自动安装引导：应用根下 `mods/` 目录扫描安装。
///
/// ## 为什么需要它（审计 A#1）
/// `ModPackageInstaller` 已完整实现，但全应用零调用 → 用户没有任何途径安装 Mod。
/// 在不新增 38 语种 UI 文案的前提下，这里提供**目录放置即安装**：
/// 用户把 Mod 包目录放到 `<应用根>/mods/<包目录>/`，启动空闲期自动扫描并安装，
/// 装上的界面贡献随 `ModSlotRegistry` 在设置页 Mod 分组显现。
///
/// 约束：
/// - 永不抛出（逐目录 try/catch，失败记 `OgLLogFile` 告警并继续下一个）；
/// - 只扫描一层子目录（包本身即子目录），忽略隐藏目录与符号链接（防逃逸）；
/// - 幂等：重复启动时已登记的包会被 `registerManifest` 拒绝，计入 `skipped`。
library;

import 'dart:io';

import '../base/disk/app_dirs.dart';
import '../kernel/log/og_l_log_file.dart';
import 'mod_host.dart';
import 'mod_package_installer.dart';

/// 一次启动扫描的结果（不可变）。
class ModBootstrapReport {
  /// 创建报告。
  const ModBootstrapReport({
    required this.scanned,
    required this.installed,
    required this.failed,
    required this.errors,
  });

  /// 扫描到的包目录数。
  final int scanned;

  /// 安装成功数。
  final int installed;

  /// 失败数（含清单非法/版本不符/重复 id）。
  final int failed;

  /// 各失败项的可读原因（≤200 字/条，最多 32 条）。
  final List<String> errors;

  @override
  String toString() =>
      'ModBootstrap(scanned=$scanned, installed=$installed, failed=$failed)';
}

/// 目录扫描自动安装引导。
abstract final class ModBootstrap {
  /// 应用根下的 Mod 目录名。
  static const String modsFolderName = 'mods';

  /// 扫描 `<应用根>/mods/` 自动安装（启动空闲期调用；永不抛出）。
  static Future<ModBootstrapReport> installFromAppDir(
    ModHost host, {
    ModPackageInstaller installer = const ModPackageInstaller(),
  }) async {
    try {
      final String root = await OgLAppDirs.root();
      return await installFromDirectory(
        '$root/$modsFolderName',
        host,
        installer: installer,
      );
    } catch (error) {
      OgLLogFile.line('MOD', '自动安装目录解析失败：$error', level: 'WARN');
      return const ModBootstrapReport(
        scanned: 0,
        installed: 0,
        failed: 1,
        errors: <String>['OGL-MOD-530 无法定位应用 Mod 目录'],
      );
    }
  }

  /// 扫描指定目录下的包目录并安装（测试可直接传临时目录；永不抛出）。
  static Future<ModBootstrapReport> installFromDirectory(
    String modsDir,
    ModHost host, {
    ModPackageInstaller installer = const ModPackageInstaller(),
  }) async {
    final List<String> errors = <String>[];
    int scanned = 0;
    int installed = 0;
    int failed = 0;
    try {
      final Directory dir = Directory(modsDir);
      if (!dir.existsSync()) {
        return const ModBootstrapReport(
            scanned: 0, installed: 0, failed: 0, errors: <String>[]);
      }
      final List<FileSystemEntity> children = dir.listSync(followLinks: false)
        ..sort((FileSystemEntity a, FileSystemEntity b) =>
            a.path.compareTo(b.path));
      for (final FileSystemEntity entity in children) {
        if (entity is! Directory) {
          continue;
        }
        final String name = entity.path.split(Platform.pathSeparator).last;
        if (name.startsWith('.')) {
          continue; // 隐藏目录不装
        }
        scanned++;
        try {
          final ModInstallResult r =
              await installer.installDirectory(entity.path, host);
          if (r.ok) {
            installed++;
            OgLLogFile.line(
              'MOD',
              '自动安装成功：${r.modId}（slots=${r.slotCount}）',
            );
          } else {
            failed++;
            if (errors.length < 32) {
              final String reason =
                  r.errors.isEmpty ? '未知错误' : r.errors.join('；');
              errors.add(
                  '$name: ${reason.length > 200 ? reason.substring(0, 200) : reason}');
            }
          }
        } catch (error) {
          failed++;
          if (errors.length < 32) {
            errors.add('$name: 安装异常 ${error.runtimeType}');
          }
        }
      }
    } catch (error) {
      failed++;
      if (errors.length < 32) {
        errors.add('扫描目录失败：${error.runtimeType}');
      }
      OgLLogFile.line('MOD', '自动安装扫描异常：$error', level: 'WARN');
    }
    return ModBootstrapReport(
      scanned: scanned,
      installed: installed,
      failed: failed,
      errors: errors,
    );
  }
}

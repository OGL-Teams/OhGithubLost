/// L2 · 重名裁决测试（真实文件系统 + 真实 IoDownloadBackend）。
///
/// 数据无价：任何情况下不得覆盖用户既有文件。
/// 注意：`IoDownloadBackend` 构造时订阅 `FileDownloader().updates`，
/// 库的该流**不可二次 listen** —— 全文件共用一个实例（`setUpAll`）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/ix/download/ix_download_backend_io.dart';
import 'package:ohgithublost/domain/ix/ix_download.dart';

late IoDownloadBackend backend;
late Directory tmp;

const IxDownloadSpec _spec = IxDownloadSpec(
  id: 'other:a.zip#u',
  url: 'https://example.com/a.zip',
  fileName: 'a.zip',
  folder: 'other',
);

void main() {
  setUpAll(() {
    // ★ 6批C P1-1：单测不订阅下载库更新流（避免 connectivity 平台通道依赖）。
    backend = IoDownloadBackend(subscribeEvents: false);
    tmp = Directory.systemTemp.createTempSync('ogl_dedup_test');
  });

  tearDownAll(() {
    backend.dispose();
    tmp.deleteSync(recursive: true);
  });

  group('IoDownloadBackend.resolveUniqueSavePath', () {
    test('目标不存在 → 原样返回', () async {
      final String path = '${tmp.path}${Platform.pathSeparator}a.zip';
      expect(
        await backend.resolveUniqueSavePath(_spec, intendedPath: path),
        path,
      );
    });

    test('目标已存在 → 改名 a (1).zip（绝不覆盖）', () async {
      final String path = '${tmp.path}${Platform.pathSeparator}b.zip';
      File(path).writeAsStringSync('user-data');
      final String resolved = await backend.resolveUniqueSavePath(
        _spec,
        intendedPath: path,
      );
      expect(resolved, '${tmp.path}${Platform.pathSeparator}b (1).zip');
      expect(File(path).readAsStringSync(), 'user-data');
    });

    test('a (1).zip 也被占用 → 顺延 a (2).zip', () async {
      final String path = '${tmp.path}${Platform.pathSeparator}c.zip';
      final String one = '${tmp.path}${Platform.pathSeparator}c (1).zip';
      File(path).writeAsStringSync('user-data');
      File(one).writeAsStringSync('user-data-2');
      final String resolved = await backend.resolveUniqueSavePath(
        _spec,
        intendedPath: path,
      );
      expect(resolved, '${tmp.path}${Platform.pathSeparator}c (2).zip');
      expect(File(path).readAsStringSync(), 'user-data');
      expect(File(one).readAsStringSync(), 'user-data-2');
    });

    test('探测异常 → 失败闭合（绝不返回可覆盖路径）', () async {
      // ★ 6批C P0-2：父路径是普通文件 → 建目录必然失败（目录已可自动创建）。
      final String blocker = '${tmp.path}${Platform.pathSeparator}blocker';
      File(blocker).writeAsStringSync('x');
      final String bad = '$blocker${Platform.pathSeparator}d.zip';
      expect(
        () => backend.resolveUniqueSavePath(_spec, intendedPath: bad),
        throwsA(isA<FileSystemException>()),
        reason: 'C-03：无法创建占位时必须抛错，不得回退到原路径',
      );
    });
  });

  group('IxDownloadManager 状态机契约（源码断言）', () {
    test('裁决失败/await 窗口/retry 兜底/辅助表/速率', () {
      // v28.8：按段 part 拆到 lib/domain/ix/ix/（源码断言读全部）。
      final String source = <String>[
        'lib/domain/ix/ix_download.dart',
        'lib/domain/ix/ix/ix_download_ranged_part.dart',
        'lib/domain/ix/ix/ix_download_finish_part.dart',
        'lib/domain/ix/ix/ix_download_export_part.dart',
      ].map((String f) => File(f).readAsStringSync()).join('\n');
      expect(source, contains("'重名裁决失败，拒绝覆盖既有文件"),
          reason: 'C-03 裁决异常必须置 failed + 留痕');
      expect(source,
          contains('if (_disposed || !identical(_snapshots[id], queued))'),
          reason: 'C-07 await 窗口后必须二次守卫');
      expect(source, contains("'重试入队失败"), reason: 'C-15 retry 入队异常必须置 failed');
      expect(source, contains('_retrySavePaths.remove(id);'),
          reason: 'C-16 clearFinished 必须清豁免表');
      expect(source, contains('speed < 0'), reason: 'C-09 速率不得为负');
    });
  });
}

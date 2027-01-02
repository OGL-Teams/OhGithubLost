/// L2 · 下载任务快照**持久化**与**账号隔离**测试（v30 批8-A · D-1 / D-2 / D-12）。
///
/// 注入内存假后端 + 内存假存储（**不碰真实网络 / 磁盘 / path_provider**），
/// 专测编排逻辑：
/// - D-1：重启（新建管理器）后任务表能恢复；上次在跑的任务被收敛成 paused；
/// - D-2：任务带 accountId，切号后只显示当前账号的任务；
/// - D-12：任务 id 不含 URL（预签名 URL 里的令牌不得进通知中心 / 日志）。
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/ix/ix_download.dart';
import 'package:ohgithublost/kernel/contract/event_bus.dart';

/// 内存假存储（整表 JSON 文本）。
class _MemStore implements IxDownloadTaskStore {
  String? data;
  int writes = 0;

  @override
  Future<String?> read() async => data;

  @override
  Future<void> write(String value) async {
    writes++;
    data = value;
  }
}

/// 内存假后端：不发事件（测试按需手动 `emitState`），只记录入队。
class _FakeBackend implements IxDownloadBackend {
  final StreamController<IxDownloadEvent> _controller =
      StreamController<IxDownloadEvent>.broadcast(sync: true);

  final List<IxDownloadSpec> specs = <IxDownloadSpec>[];
  final Map<String, int> _rounds = <String, int>{};

  @override
  Stream<IxDownloadEvent> get events => _controller.stream;

  @override
  bool get canReadLocalFile => false;

  @override
  bool get supportsRanged => false;

  @override
  bool get supportsPauseResume => true;

  @override
  Future<String> pathFor(IxDownloadSpec spec) async =>
      '/tmp/ogl/${spec.folder}/${spec.fileName}';

  @override
  Future<String> resolveUniqueSavePath(IxDownloadSpec spec,
          {String? intendedPath}) async =>
      intendedPath ?? await pathFor(spec);

  @override
  Future<void> enqueue(IxDownloadSpec spec) async {
    specs.add(spec);
    _rounds[spec.id] = (_rounds[spec.id] ?? 0) + 1;
  }

  @override
  bool hasLiveTask(String id) => specs.any((IxDownloadSpec s) => s.id == id);

  @override
  int roundOf(String id) => _rounds[id] ?? 0;

  @override
  Future<bool> openFile(String path) async => false;

  @override
  Future<void> pause(String id) async {}

  @override
  Future<void> resume(String id) async {}

  @override
  Future<void> cancel(String id) async {}

  @override
  Future<int?> completedSize(String id, {String? path}) async => null;

  @override
  Future<String?> fileSha256(String id, {String? path}) async => null;

  @override
  Future<void> deleteFile(String id, {String? path}) async {}

  @override
  void dispose() {
    _controller.close();
  }

  @override
  set downloadDirProvider(Future<String?> Function()? provider) {}

  /// 手动派发一个状态事件（`sync: true`，同步送达监听者）。
  void emitState(String id, IxDownloadStatus status, {String? error}) {
    _controller.add(IxDownloadEvent.state(id, status, error: error));
  }
}

/// 让出事件循环（落盘是异步的 fire-and-forget 链）。
Future<void> settle([int rounds = 8]) async {
  for (int i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  const String url = 'https://github.com/o/r/releases/download/v1.0.0/a.zip';

  test('D-12：任务 id 不含 URL（预签名令牌不进 id / 通知 / 日志）', () async {
    final _FakeBackend backend = _FakeBackend();
    final IxDownloadManager manager =
        IxDownloadManager(backend: backend, taskStore: _MemStore());
    addTearDown(manager.dispose);

    final IxDownloadTask task = await manager.enqueue(
      url: 'https://example.com/a.zip?X-Amz-Signature=SECRET123&token=tok',
      fileName: 'a.zip',
    );
    expect(task.id, isNot(contains('SECRET123')));
    expect(task.id, isNot(contains('token')));
    expect(task.id, isNot(contains('http')));
    // 同 (分类, 文件名, 地址) 仍派生同一个 id —— 幂等入队语义不变。
    final IxDownloadTask again = await manager.enqueue(
      url: 'https://example.com/a.zip?X-Amz-Signature=SECRET123&token=tok',
      fileName: 'a.zip',
    );
    expect(again.id, task.id);
  });

  test('D-1：落盘 → 重启（新建管理器）能恢复任务，在跑的被收敛为 paused', () async {
    final _MemStore store = _MemStore();
    final _FakeBackend backend = _FakeBackend();
    final IxDownloadManager first =
        IxDownloadManager(backend: backend, taskStore: store);
    final IxDownloadTask task =
        await first.enqueue(url: url, fileName: 'a.zip');
    backend.emitState(task.id, IxDownloadStatus.running);
    // 让出足够时间给节流落盘（窗口 1200ms）。
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    await settle();
    expect(store.data, isNotNull, reason: '节流窗口到点后必须落盘一次');
    first.dispose();

    final IxDownloadManager second =
        IxDownloadManager(backend: _FakeBackend(), taskStore: store);
    addTearDown(second.dispose);
    await settle();
    expect(second.tasks.length, 1, reason: '重启后任务表必须恢复（此前是全丢）');
    final IxDownloadTask restored = second.tasks.single;
    expect(restored.id, task.id);
    expect(restored.fileName, 'a.zip');
    expect(restored.savePath, task.savePath);
    expect(
      restored.status,
      IxDownloadStatus.paused,
      reason: '上次在跑的任务不得假装仍在下载，必须收敛成可继续的 paused',
    );
  });

  test('D-2：切号后只显示当前账号的任务（记录仍在，只是不可见）', () async {
    final _MemStore store = _MemStore();
    final IxDownloadManager manager =
        IxDownloadManager(backend: _FakeBackend(), taskStore: store);
    addTearDown(manager.dispose);
    // 以「账号 A」身份发一次切号事件，再入队。
    OgLDomainBus.emit(
      OgLDomainEvents.accountSwitched,
      <String, Object?>{'accountId': 'acct-A'},
    );
    final IxDownloadTask a = await manager.enqueue(url: url, fileName: 'a.zip');
    expect(a.accountId, 'acct-A');
    expect(manager.tasks.length, 1);

    // 切到账号 B：A 的任务不再可见。
    OgLDomainBus.emit(
      OgLDomainEvents.accountSwitched,
      <String, Object?>{'accountId': 'acct-B'},
    );
    expect(manager.tasks, isEmpty, reason: 'B 账号不得看到 A 的任务（越权信息残留）');

    // 切回 A：任务回来（磁盘与记录都没删）。
    OgLDomainBus.emit(
      OgLDomainEvents.accountSwitched,
      <String, Object?>{'accountId': 'acct-A'},
    );
    expect(manager.tasks.single.id, a.id);
  });
}

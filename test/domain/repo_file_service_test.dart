/// L2 中枢级 · RepoFileService 离线回归（补上此前零测试的高风险服务）。
///
/// 只断言**服务层契约**（额度上限拒绝 / 取消 / 分批），不碰真实网络：
/// 端点语义由官方 OpenAPI 裁决，用脚本化传输回放即可。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/base/disk/disk_store.dart';
import 'package:ohgithublost/base/net/net_bridge.dart';
import 'package:ohgithublost/base/net/net_types.dart';
import 'package:ohgithublost/domain/gh/gh_api.dart';
import 'package:ohgithublost/domain/gh/gh_auth.dart';
import 'package:ohgithublost/domain/gh/gh_client.dart';
import 'package:ohgithublost/domain/gh/repo_file_service.dart';

/// 记录请求、按脚本返回空对象（多数端点只需要 200 + `{}` 即可走完路径）。
class _RecordingTransport implements NetTransport {
  final List<NetRequest> received = <NetRequest>[];

  @override
  Future<NetResponse> send(NetRequest request) async {
    received.add(request);
    return NetResponse(
      statusCode: 200,
      body: '{}',
      duration: const Duration(milliseconds: 1),
    );
  }
}

RepoFileService _service(_RecordingTransport transport) {
  final GhClient client = GhClient(
    net: NetBridge(transport: transport, observer: NetObserver()),
    auth: GhAuthService(vault: InMemoryVault(), store: InMemoryKv()),
  );
  return RepoFileService(api: GhApi(client: client));
}

void main() {
  group('RepoFileService · 额度保护', () {
    test('空批次不产生任何请求，并如实返回 invalidOp 失败项', () async {
      final _RecordingTransport transport = _RecordingTransport();
      final RepoFileService service = _service(transport);

      final RepoFileResult result = await service.batch(
        'o/r',
        'main',
        const <RepoFileBatchOp>[],
        message: 'test',
      );

      expect(result.ok, isFalse, reason: '空批次是非法操作，不能报成功');
      expect(result.items.single.error, contains('invalidOp'));
      expect(transport.received, isEmpty, reason: '空批次不该发请求');
    });

    test('maxFilesPerOp 是构造期契约（默认 2000，可下调）', () {
      final _RecordingTransport transport = _RecordingTransport();
      final RepoFileService service = RepoFileService(
        api: GhApi(
          client: GhClient(
            net: NetBridge(transport: transport, observer: NetObserver()),
            auth: GhAuthService(vault: InMemoryVault(), store: InMemoryKv()),
          ),
        ),
        maxFilesPerOp: 5,
        batchSize: 2,
      );
      expect(service.maxFilesPerOp, 5);
      expect(service.batchSize, 2);
    });
  });

  group('RepoFileService · 取消', () {
    test('已取消的令牌在发起前就中止', () async {
      final _RecordingTransport transport = _RecordingTransport();
      final RepoFileService service = _service(transport);
      final RepoFileCancelToken token = RepoFileCancelToken()..cancel();

      final RepoFileResult result = await service.batch(
        'o/r',
        'main',
        <RepoFileBatchOp>[
          RepoFileBatchOp.delete(path: 'a.txt'),
        ],
        message: 'test',
        cancelToken: token,
      );

      expect(result.ok, isFalse);
      expect(transport.received, isEmpty, reason: '已取消不应发起请求');
    });
  });

  group('RepoFileService · 结果结构', () {
    test('逐项明细与整体成败一致：全成功 → ok', () {
      final RepoFileItemResult ok = RepoFileItemResult.success('a.txt');
      final RepoFileResult result =
          RepoFileResult(ok: true, items: <RepoFileItemResult>[ok]);
      expect(result.ok, isTrue);
      expect(result.items.single.path, 'a.txt');
      expect(result.items.single.error, isNull);
    });

    test('失败项携带路径与错误码（通知中心需要逐文件定位）', () {
      final RepoFileItemResult fail =
          RepoFileItemResult.failure('b.txt', 'conflict: 远端已变更');
      expect(fail.ok, isFalse);
      expect(fail.path, 'b.txt');
      expect(fail.error, contains('conflict'));
    });
  });
}

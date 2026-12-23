/// L2 中枢级 · 仓库 stargazers 信封拍平回归（第 9 批 · 9B）。
///
/// GitHub 在 `Accept: application/vnd.github.star+json` 下返回的是**信封**：
/// `[{ "starred_at": "...", "user": { "login": "...", "avatar_url": "..." } }]`。
/// 此前直接把信封逐条交给调用方，界面读 `login` / `avatar_url` 全是空，
/// 星标列表显示成一片空白。`GhApi.repoStargazers` 现将其拍平为
/// `{login, avatar_url, starred_at}`，同时兼容旧式（无 user 包裹）条目。
///
/// 全部离线：脚本化回放传输层，不发网络。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/base/disk/disk_store.dart';
import 'package:ohgithublost/base/net/net_bridge.dart';
import 'package:ohgithublost/base/net/net_types.dart';
import 'package:ohgithublost/domain/gh/gh_api.dart';
import 'package:ohgithublost/domain/gh/gh_auth.dart';
import 'package:ohgithublost/domain/gh/gh_client.dart';

class _RecordingTransport implements NetTransport {
  final List<NetRequest> received = <NetRequest>[];
  final Map<String, String> bodies = <String, String>{};

  @override
  Future<NetResponse> send(NetRequest request) async {
    received.add(request);
    String body = '[]';
    for (final MapEntry<String, String> e in bodies.entries) {
      if (request.url.contains(e.key)) {
        body = e.value;
        break;
      }
    }
    return NetResponse(
      statusCode: 200,
      body: body,
      duration: const Duration(milliseconds: 1),
    );
  }
}

GhApi _api(_RecordingTransport net) => GhApi(
      client: GhClient(
        net: NetBridge(transport: net, observer: NetObserver()),
        auth: GhAuthService(vault: InMemoryVault(), store: InMemoryKv()),
      ),
    );

void main() {
  group('GhApi.repoStargazers · star+json 拍平', () {
    test('信封 {starred_at, user:{...}} 被拍平成顶层 login / avatar_url / starred_at',
        () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/repos/a/b/stargazers'] = jsonEncode(<Object?>[
        <String, Object?>{
          'starred_at': '2024-05-01T12:00:00Z',
          'user': <String, Object?>{
            'login': 'alice',
            'id': 1,
            'avatar_url': 'https://avatars.example/alice.png',
            'html_url': 'https://github.com/alice',
          },
        },
        <String, Object?>{
          'starred_at': '2024-06-02T08:30:00Z',
          'user': <String, Object?>{
            'login': 'bob',
            'id': 2,
            'avatar_url': 'https://avatars.example/bob.png',
          },
        },
      ]);

      final List<Map<String, dynamic>> list =
          await _api(net).repoStargazers('a/b');

      expect(list.length, 2);

      final Map<String, dynamic> first = list[0];
      expect(first['login'], 'alice', reason: 'user.login 必须提到顶层');
      expect(first['avatar_url'], 'https://avatars.example/alice.png');
      expect(first['id'], 1, reason: 'user 的其余字段一并保留');
      expect(first['starred_at'], '2024-05-01T12:00:00Z');
      expect(first.containsKey('user'), isFalse, reason: '拍平后不应残留 user 信封');

      final Map<String, dynamic> second = list[1];
      expect(second['login'], 'bob');
      expect(second['avatar_url'], 'https://avatars.example/bob.png');
      expect(second['starred_at'], '2024-06-02T08:30:00Z');
      expect(second.containsKey('user'), isFalse);
    });

    test('请求形状：路径 / 分页参数 / Accept star+json', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/repos/a/b/stargazers'] = '[]';
      await _api(net).repoStargazers('a/b', perPage: 50, page: 3);

      final NetRequest req = net.received.last;
      expect(req.method, NetMethod.get);
      expect(req.url, contains('/repos/a/b/stargazers'));
      expect(req.url, contains('per_page=50'));
      expect(req.url, contains('page=3'));
      expect(req.headers['accept'], contains('star+json'));
    });

    test('无 user 的旧式扁平条目原样保留', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/repos/a/b/stargazers'] = jsonEncode(<Object?>[
        <String, Object?>{
          'login': 'legacy',
          'avatar_url': 'https://avatars.example/legacy.png',
        },
      ]);

      final List<Map<String, dynamic>> list =
          await _api(net).repoStargazers('a/b');

      expect(list.length, 1);
      expect(list.single['login'], 'legacy');
      expect(list.single['avatar_url'], 'https://avatars.example/legacy.png');
    });

    test('user 存在但 starred_at 为 null：拍平后不写 starred_at 键', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/repos/a/b/stargazers'] = jsonEncode(<Object?>[
        <String, Object?>{
          'starred_at': null,
          'user': <String, Object?>{'login': 'carol'},
        },
      ]);

      final List<Map<String, dynamic>> list =
          await _api(net).repoStargazers('a/b');

      expect(list.single['login'], 'carol');
      expect(list.single.containsKey('starred_at'), isFalse);
    });

    test('混合条目（信封 + 扁平）同批返回时都可用 login 读取', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/repos/a/b/stargazers'] = jsonEncode(<Object?>[
        <String, Object?>{
          'starred_at': '2024-01-01T00:00:00Z',
          'user': <String, Object?>{'login': 'wrapped'},
        },
        <String, Object?>{'login': 'plain'},
      ]);

      final List<Map<String, dynamic>> list =
          await _api(net).repoStargazers('a/b');

      expect(
        list.map((Map<String, dynamic> e) => e['login']).toList(),
        <String>['wrapped', 'plain'],
      );
      expect(list[0]['starred_at'], '2024-01-01T00:00:00Z');
      expect(list[1].containsKey('starred_at'), isFalse);
    });
  });
}

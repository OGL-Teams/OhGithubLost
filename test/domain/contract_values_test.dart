/// 领域契约值对象测试（P1-01 / P1-02 / P1-06）：RepoRef / IssueRef / PageResult /
/// OgLCommand / OgLQuery / 事件负载映射。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/contract/command.dart';
import 'package:ohgithublost/domain/contract/domain_events.dart';
import 'package:ohgithublost/domain/contract/page_result.dart';
import 'package:ohgithublost/domain/contract/repo_refs.dart';

class _WriteCmd extends OgLCommand<String> {
  const _WriteCmd({super.traceId, required this.secret, this.count = 1});

  final String secret;
  final int count;

  @override
  Map<String, Object?> auditData() =>
      <String, Object?>{'secret': secret, 'count': count};
}

class _ReadQuery extends OgLQuery<int> {
  const _ReadQuery({super.page, super.perPage, this.filter});

  final String? filter;

  @override
  int get fingerprint => Object.hash(super.fingerprint, filter);
}

void main() {
  group('RepoRef', () {
    test('规范化：去首尾空白 / URL 前缀 / .git 后缀', () {
      final RepoRef ref = RepoRef.parse('  OGL-Teams/OhGithubLost  ');
      expect(ref.owner, 'OGL-Teams');
      expect(ref.name, 'OhGithubLost');
      expect(ref.full, 'OGL-Teams/OhGithubLost');
      expect(ref.slug, 'ogl-teams/ohgithublost');

      final RepoRef? fromUrl =
          RepoRef.tryParse('https://github.com/owner/name.git');
      expect(fromUrl, isNotNull);
      expect(fromUrl!.full, 'owner/name');
    });

    test('相等与哈希忽略大小写', () {
      final RepoRef a = RepoRef('Owner', 'Repo');
      final RepoRef b = RepoRef.parse('owner/REPO');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == RepoRef('owner', 'other'), isFalse);
    });

    test('fromSlug 永不抛：非法输入返回 null', () {
      expect(RepoRef.fromSlug(''), isNull);
      expect(RepoRef.fromSlug('noslash'), isNull);
      expect(RepoRef.fromSlug('owner/'), isNull);
      expect(RepoRef.fromSlug('owner/na me'), isNull);
      expect(RepoRef.fromSlug('owner/name'), isNotNull);
    });

    test('parse 非法输入抛 FormatException', () {
      expect(() => RepoRef.parse('broken'), throwsA(isA<FormatException>()));
    });
  });

  group('IssueRef', () {
    test('编号必须为正整数', () {
      final RepoRef repo = RepoRef('owner', 'name');
      expect(() => IssueRef(repo, 0), throwsA(isA<ArgumentError>()));
      expect(() => IssueRef(repo, -3), throwsA(isA<ArgumentError>()));
      final IssueRef issue = IssueRef(repo, 12);
      expect(issue.number, 12);
      expect(issue.slug, 'owner/name#12');
      expect(issue, IssueRef(RepoRef('Owner', 'Name'), 12));
      expect(issue.hashCode, IssueRef(repo, 12).hashCode);
    });

    test('tryParse：slug 与 URL 两种写法，非法返回 null', () {
      final IssueRef? fromSlug = IssueRef.tryParse('owner/name#12');
      expect(fromSlug, isNotNull);
      expect(fromSlug!.number, 12);
      expect(fromSlug.repo.full, 'owner/name');

      final IssueRef? fromUrl =
          IssueRef.tryParse('https://github.com/owner/name/issues/7');
      expect(fromUrl, isNotNull);
      expect(fromUrl!.number, 7);

      expect(IssueRef.tryParse('owner/name#0'), isNull);
      expect(IssueRef.tryParse('owner/name#abc'), isNull);
      expect(IssueRef.tryParse('owner#1'), isNull);
      expect(IssueRef.tryParse(''), isNull);
    });
  });

  group('PageResult', () {
    test('empty / fromList / map', () {
      const PageResult<String> empty = PageResult<String>.empty();
      expect(empty.items, isEmpty);
      expect(empty.hasMore, isFalse);
      expect(empty.nextPage, isNull);
      expect(empty.total, isNull);
      expect(empty.isEmpty, isTrue);

      final PageResult<int> page =
          PageResult<int>.fromList(<int>[1, 2, 3], nextPage: 2, total: 9);
      expect(page.length, 3);
      expect(page.hasMore, isTrue);
      expect(page.nextPage, 2);
      expect(page.total, 9);

      final PageResult<String> mapped = page.map((int v) => 'v$v');
      expect(mapped.items, <String>['v1', 'v2', 'v3']);
      expect(mapped.nextPage, 2);
      expect(mapped.hasMore, isTrue);
      expect(mapped.total, 9);

      final PageResult<int> last = PageResult<int>.fromList(<int>[4]);
      expect(last.hasMore, isFalse);
    });
  });

  group('OgLCommand / OgLQuery', () {
    test('auditData 默认空；toString 不含字段值（脱敏）', () {
      const _WriteCmd plain = _WriteCmd(secret: 'super-secret-token');
      expect(plain.auditData()['secret'], 'super-secret-token');
      expect(plain.toString(), contains('_WriteCmd'));
      expect(plain.toString(), contains('traceId=-'));
      expect(plain.toString(), isNot(contains('super-secret-token')));
      expect(plain.traceId, isNull);

      const _WriteCmd traced =
          _WriteCmd(secret: 'x', traceId: '0123456789abcdef');
      expect(traced.traceId, '0123456789abcdef');
      expect(traced.toString(), contains('0123456789abcdef'));
    });

    test('idempotencyKey：同字段相等、异字段不等', () {
      const _WriteCmd a = _WriteCmd(secret: 's', count: 1);
      const _WriteCmd b = _WriteCmd(secret: 's', count: 1);
      const _WriteCmd c = _WriteCmd(secret: 's', count: 2);
      expect(a.idempotencyKey, b.idempotencyKey);
      expect(a.idempotencyKey, isNot(c.idempotencyKey));
      expect(a.commandName, '_WriteCmd');
    });

    test('OgLQuery：fingerprint 随分页参数与筛选条件变化', () {
      const _ReadQuery a = _ReadQuery(page: 1, perPage: 30, filter: 'x');
      const _ReadQuery b = _ReadQuery(page: 1, perPage: 30, filter: 'x');
      const _ReadQuery c = _ReadQuery(page: 2, perPage: 30, filter: 'x');
      const _ReadQuery d = _ReadQuery(page: 1, perPage: 30, filter: 'y');
      expect(a.fingerprint, b.fingerprint);
      expect(a.fingerprint, isNot(c.fingerprint));
      expect(a.fingerprint, isNot(d.fingerprint));
      expect(a.refresh, isFalse);
      expect(a.page, 1);
      expect(a.perPage, 30);
      expect(a.toString(), contains('page=1'));
    });
  });

  group('事件负载映射', () {
    test('6 个 payload 的 toMap 键名与值', () {
      expect(
        const AccountSwitchedPayload(accountId: 'u1', isGuest: true).toMap(),
        <String, Object?>{'accountId': 'u1', 'isGuest': true},
      );
      expect(
        const SettingsChangedPayload(changedKeys: <String>['theme']).toMap(),
        <String, Object?>{
          'changedKeys': <String>['theme']
        },
      );
      expect(
        const CacheInvalidatedPayload(scope: 'repo', keys: <String>['a'])
            .toMap(),
        <String, Object?>{
          'scope': 'repo',
          'keys': <String>['a'],
        },
      );
      expect(
        const DownloadStateChangedPayload(
          taskId: 't1',
          status: 'running',
          progress: 0.5,
        ).toMap(),
        <String, Object?>{
          'taskId': 't1',
          'status': 'running',
          'progress': 0.5,
        },
      );
      expect(
        const NetHealthChangedPayload(
          online: false,
          dnsOk: false,
          lastError: 'timeout',
          via: 'proxy',
        ).toMap(),
        <String, Object?>{
          'online': false,
          'dnsOk': false,
          'lastError': 'timeout',
          'via': 'proxy',
        },
      );
      expect(
        const ModStateChangedPayload(modId: 'm1', state: 'loaded').toMap(),
        <String, Object?>{'modId': 'm1', 'state': 'loaded'},
      );
    });

    test('2 个新增事件名常量', () {
      expect(OgLNewDomainEvents.repoRenamed, 'repo.renamed');
      expect(OgLNewDomainEvents.permissionDenied, 'mod.permissionDenied');
    });
  });
}

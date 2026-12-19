/// L2 中枢级 · 端点扩展回归：新增 30+ 端点的「方法 / 路径 / 请求体」锁定。
///
/// 与 `gh_write_endpoints_test.dart` 同套路——脚本化回放，断言请求形状，
/// 不依赖网络与登录态。新增端点必须在此登记一行，防止路径拼错/方法写错。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/base/disk/disk_store.dart';
import 'package:ohgithublost/base/net/net_bridge.dart';
import 'package:ohgithublost/base/net/net_types.dart';
import 'package:ohgithublost/domain/gh/gh_api.dart';
import 'package:ohgithublost/domain/gh/gh_auth.dart';
import 'package:ohgithublost/domain/gh/gh_client.dart';
import 'package:ohgithublost/domain/gh/gh_models_user.dart';

class _RecordingTransport implements NetTransport {
  final List<NetRequest> received = <NetRequest>[];

  /// 可选的按后缀定制响应体（默认 `{}`）。
  final Map<String, String> bodies = <String, String>{};

  @override
  Future<NetResponse> send(NetRequest request) async {
    received.add(request);
    String body = '{}';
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

Map<String, dynamic> _body(NetRequest r) =>
    jsonDecode(r.body as String) as Map<String, dynamic>;

void main() {
  group('Pull Requests', () {
    test('PR 详情 / 提交 / 合并 / 关闭 / 评审 / 评论 / 时间线 / 新建 / 更新 / 评审人 / 更新分支',
        () async {
      final _RecordingTransport net = _RecordingTransport();
      final GhApi api = _api(net);

      await api.pull('alice/blog', 7);
      expect(net.received.last.method, NetMethod.get);
      expect(net.received.last.url, endsWith('/repos/alice/blog/pulls/7'));

      await api.pullCommits('alice/blog', 7);
      expect(
          net.received.last.url, contains('/repos/alice/blog/pulls/7/commits'));

      await api.mergePull('alice/blog', 7,
          commitTitle: 'merge it', mergeMethod: 'squash');
      expect(net.received.last.method, NetMethod.put);
      expect(
          net.received.last.url, endsWith('/repos/alice/blog/pulls/7/merge'));
      expect(_body(net.received.last)['merge_method'], 'squash');
      expect(_body(net.received.last)['commit_title'], 'merge it');

      await api.closePull('alice/blog', 7);
      expect(net.received.last.method, NetMethod.patch);
      expect(net.received.last.url, endsWith('/repos/alice/blog/issues/7'));
      expect(_body(net.received.last)['state'], 'closed');

      await api.reopenPull('alice/blog', 7);
      expect(_body(net.received.last)['state'], 'open');

      await api.createPullReview('alice/blog', 7,
          event: 'APPROVE', body: 'lgtm');
      expect(net.received.last.method, NetMethod.post);
      expect(
          net.received.last.url, endsWith('/repos/alice/blog/pulls/7/reviews'));
      expect(_body(net.received.last)['event'], 'APPROVE');

      await api.pullReviews('alice/blog', 7);
      expect(net.received.last.url, contains('/pulls/7/reviews'));

      await api.pullReviewComments('alice/blog', 7);
      expect(net.received.last.url, contains('/pulls/7/comments'));

      await api.createPullReviewComment(
        'alice/blog',
        7,
        body: 'nit',
        commitId: 'abc123',
        path: 'lib/main.dart',
        line: 12,
      );
      expect(net.received.last.method, NetMethod.post);
      expect(_body(net.received.last)['commit_id'], 'abc123');
      expect(_body(net.received.last)['line'], 12);

      await api.pullTimeline('alice/blog', 7);
      expect(net.received.last.url,
          contains('/repos/alice/blog/issues/7/timeline'));

      await api.createPull('alice/blog',
          title: 't', head: 'feat', base: 'main');
      expect(net.received.last.method, NetMethod.post);
      expect(net.received.last.url, endsWith('/repos/alice/blog/pulls'));
      expect(_body(net.received.last)['head'], 'feat');

      await api.updatePull('alice/blog', 7, title: 'new title', state: 'open');
      expect(net.received.last.method, NetMethod.patch);
      expect(_body(net.received.last)['title'], 'new title');

      await api.requestReviewers('alice/blog', 7, <String>['bob']);
      expect(net.received.last.method, NetMethod.post);
      expect(net.received.last.url, endsWith('/pulls/7/requested_reviewers'));
      expect(_body(net.received.last)['reviewers'], <String>['bob']);

      await api.removeRequestedReviewers('alice/blog', 7, <String>['bob']);
      expect(net.received.last.method, NetMethod.delete);

      await api.updatePullBranch('alice/blog', 7, expectedHeadSha: 'sha1');
      expect(net.received.last.method, NetMethod.put);
      expect(net.received.last.url, endsWith('/pulls/7/update-branch'));
      expect(_body(net.received.last)['expected_head_sha'], 'sha1');
    });

    test('pullMergeable 解析 bool / null', () async {
      final _RecordingTransport t1 = _RecordingTransport();
      t1.bodies['/pulls/7'] = '{"mergeable": true}';
      expect(await _api(t1).pullMergeable('a/b', 7), isTrue);

      final _RecordingTransport t2 = _RecordingTransport();
      t2.bodies['/pulls/7'] = '{"mergeable": null}';
      expect(await _api(t2).pullMergeable('a/b', 7), isNull);
    });
  });

  group('Notifications', () {
    test('列表 + 已读 + 订阅写操作', () async {
      final _RecordingTransport net = _RecordingTransport();
      final GhApi api = _api(net);

      await api.notifications(
          participating: true, since: '2026-01-01T00:00:00Z');
      expect(net.received.last.url, contains('/notifications'));
      expect(net.received.last.url, contains('participating=true'));
      expect(net.received.last.url, contains('since=2026-01-01T00'));

      await api.markNotificationThreadRead('t1');
      expect(net.received.last.method, NetMethod.put);
      expect(net.received.last.url, endsWith('/notifications/threads/t1'));

      await api.markAllNotificationsRead(lastReadAt: '2026-01-01T00:00:00Z');
      expect(net.received.last.method, NetMethod.put);
      expect(_body(net.received.last)['last_read_at'], '2026-01-01T00:00:00Z');

      await api.notificationThreadSubscription('t1');
      expect(net.received.last.url,
          endsWith('/notifications/threads/t1/subscription'));

      await api.subscribeNotificationThread('t1', ignored: true);
      expect(net.received.last.method, NetMethod.put);
      expect(_body(net.received.last)['ignored'], isTrue);

      await api.unsubscribeNotificationThread('t1');
      expect(net.received.last.method, NetMethod.delete);
    });
  });

  group('Milestones / assignees', () {
    test('CRUD + setIssueMilestone + 追加/移除指派人', () async {
      final _RecordingTransport net = _RecordingTransport();
      final GhApi api = _api(net);

      await api.milestones('a/b');
      expect(net.received.last.url, contains('/repos/a/b/milestones'));

      await api.milestone('a/b', 3);
      expect(net.received.last.url, endsWith('/milestones/3'));

      await api.createMilestone('a/b',
          title: 'v1', dueOn: '2026-02-01T00:00:00Z');
      expect(net.received.last.method, NetMethod.post);
      expect(_body(net.received.last)['title'], 'v1');

      await api.updateMilestone('a/b', 3, state: 'closed');
      expect(net.received.last.method, NetMethod.patch);
      expect(_body(net.received.last)['state'], 'closed');

      await api.deleteMilestone('a/b', 3);
      expect(net.received.last.method, NetMethod.delete);

      await api.setIssueMilestone('a/b', 9, 3);
      expect(net.received.last.method, NetMethod.patch);
      expect(_body(net.received.last)['milestone'], 3);

      await api.addIssueAssignees('a/b', 9, <String>['bob']);
      expect(net.received.last.method, NetMethod.post);
      expect(net.received.last.url, endsWith('/issues/9/assignees'));
      expect(_body(net.received.last)['assignees'], <String>['bob']);

      await api.removeIssueAssignee('a/b', 9, 'bob');
      expect(net.received.last.method, NetMethod.delete);
      expect(net.received.last.url, endsWith('/issues/9/assignees/bob'));

      await api.assignees('a/b');
      expect(net.received.last.url, contains('/repos/a/b/assignees'));
    });
  });

  group('Checks', () {
    test('check-runs / combined status / 汇总', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/check-runs'] =
          '{"check_runs":[{"status":"completed","conclusion":"success"},'
          '{"status":"in_progress","conclusion":null},'
          '{"status":"completed","conclusion":"failure"}]}';
      final GhApi api = _api(net);

      await api.checkRuns('a/b', 'abc');
      expect(net.received.last.url, contains('/commits/abc/check-runs'));

      await api.combinedStatus('a/b', 'abc');
      expect(net.received.last.url, contains('/commits/abc/status'));

      final s = await api.checkSummaryForRef('a/b', 'abc');
      expect(s.total, 3);
      expect(s.success, 1);
      expect(s.failure, 1);
      expect(s.pending, 1);
    });

    test('没有 check-runs 时回退 combined status', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/check-runs'] = '{"check_runs":[]}';
      net.bodies['/status'] = '{"state":"pending"}';
      final s = await _api(net).checkSummaryForRef('a/b', 'abc');
      expect(s.total, 1);
      expect(s.pending, 1);
    });
  });

  group('Users / Orgs', () {
    test('用户主页 / 仓库 / 关注 / 组织 / 搜索', () async {
      final _RecordingTransport net = _RecordingTransport();
      final GhApi api = _api(net);

      await api.user('bob');
      expect(net.received.last.url, endsWith('/users/bob'));

      await api.userRepos('bob');
      expect(net.received.last.url, contains('/users/bob/repos'));

      await api.userFollowers('bob');
      expect(net.received.last.url, contains('/users/bob/followers'));

      await api.userFollowing('bob');
      expect(net.received.last.url, contains('/users/bob/following'));

      final bool f = await api.isFollowingUser('bob');
      expect(f, isTrue);
      expect(net.received.last.url, endsWith('/user/following/bob'));

      await api.setFollowingUser('bob', true);
      expect(net.received.last.method, NetMethod.put);
      await api.setFollowingUser('bob', false);
      expect(net.received.last.method, NetMethod.delete);

      net.bodies['/search/issues'] = '{"total_count": 5}';
      final c = await api.userContribution('bob');
      expect(c.issues, 5);
      expect(c.prs, 5);

      await api.org('OGL-Teams');
      expect(net.received.last.url, endsWith('/orgs/OGL-Teams'));

      await api.orgMembers('OGL-Teams');
      expect(net.received.last.url, contains('/orgs/OGL-Teams/members'));

      await api.myOrgs();
      expect(net.received.last.url, contains('/user/orgs'));

      net.bodies['/search/users'] = '{"items":[{"login":"bob"}]}';
      final List<Map<String, dynamic>> users = await api.searchUsers('bob');
      expect(users, hasLength(1));
      expect(users.first['login'], 'bob');
      expect(net.received.last.url, contains('/search/users'));
    });

    test('isFollowingUser 200 视为已关注', () async {
      final _RecordingTransport net = _RecordingTransport();
      expect(await _api(net).isFollowingUser('nobody'), isTrue);
    });
  });

  group('Repos 元信息', () {
    test(
        'languages / contributors / topics / license / subscription / stargazers / forks',
        () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/languages'] = '{"Dart": 100, "Shell": 20}';
      net.bodies['/topics'] = '{"names": ["flutter", "github"]}';
      final GhApi api = _api(net);

      final langs = await api.repoLanguages('a/b');
      expect(langs['Dart'], 100);
      expect(langs['Shell'], 20);

      await api.repoContributors('a/b');
      expect(net.received.last.url, contains('/repos/a/b/contributors'));

      final topics = await api.repoTopicNames('a/b');
      expect(topics, <String>['flutter', 'github']);

      await api.repoLicense('a/b');
      expect(net.received.last.url, endsWith('/repos/a/b/license'));

      await api.repoSettingsSubscription('a/b');
      expect(net.received.last.url, endsWith('/repos/a/b/subscription'));

      await api.setRepoSubscription('a/b', subscribed: true, ignored: false);
      expect(net.received.last.method, NetMethod.put);
      expect(_body(net.received.last)['subscribed'], isTrue);

      await api.deleteRepoSubscription('a/b');
      expect(net.received.last.method, NetMethod.delete);

      await api.repoStargazers('a/b');
      expect(net.received.last.url, contains('/repos/a/b/stargazers'));
      expect(net.received.last.headers['accept'], contains('star+json'));

      await api.repoForks('a/b');
      expect(net.received.last.url, contains('/repos/a/b/forks'));
    });
  });

  group('ttlForPath 白名单', () {
    test('新增只读端点进缓存，写路径不进', () {
      expect(GhClient.ttlForPath('/repos/a/b/languages'), isNotNull);
      expect(GhClient.ttlForPath('/repos/a/b/contributors'), isNotNull);
      expect(GhClient.ttlForPath('/repos/a/b/topics'), isNotNull);
      expect(GhClient.ttlForPath('/repos/a/b/license'), isNotNull);
      expect(GhClient.ttlForPath('/repos/a/b/pulls/7/reviews'), isNotNull);
      expect(
          GhClient.ttlForPath('/repos/a/b/commits/abc/check-runs'), isNotNull);
      expect(GhClient.ttlForPath('/repos/a/b/milestones'), isNotNull);
      expect(GhClient.ttlForPath('/repos/a/b/stargazers'), isNotNull);
      expect(GhClient.ttlForPath('/users/bob'), isNotNull);
      expect(GhClient.ttlForPath('/users/bob/followers'), isNotNull);
      expect(GhClient.ttlForPath('/orgs/acme/members'), isNotNull);
      expect(GhClient.ttlForPath('/notifications'), isNull);
      expect(GhClient.ttlForPath('/user/following/bob'), isNull);
    });

    test('仓库名/组织名恰好叫 topics 等单词时不被误判成子资源端点', () {
      // `/repos/{owner}/{repo}` 恰好两段：应走「仓库详情」60s，而不是
      // 子资源 30s（否则只是 TTL 差，但语义分叉会继续长出错误）。
      expect(GhClient.ttlForPath('/repos/topics/foo'),
          const Duration(seconds: 60));
      expect(GhClient.ttlForPath('/repos/license/foo'),
          const Duration(seconds: 60));
      expect(GhClient.ttlForPath('/repos/owner/topics'),
          const Duration(seconds: 60));
    });
  });

  group('Users / Orgs DTO 与类型化访问器', () {
    test('userProfile 解析字段并保留 raw', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/users/bob'] = jsonEncode(<String, Object?>{
        'login': 'bob',
        'id': 7,
        'name': 'Bob',
        'avatar_url': 'https://example.com/a.png',
        'bio': 'hello',
        'company': '@acme',
        'location': 'Earth',
        'blog': 'https://bob.dev',
        'twitter_username': 'bob',
        'email': 'bob@example.com',
        'public_repos': 12,
        'public_gists': 3,
        'followers': 40,
        'following': 5,
        'created_at': '2020-01-02T03:04:05Z',
        'hireable': true,
        'site_admin': false,
        'type': 'User',
        'some_future_field': 'kept-in-raw',
      });
      final GhUserProfile? p = await _api(net).userProfile('bob');
      expect(p, isNotNull);
      expect(p!.login, 'bob');
      expect(p.id, 7);
      expect(p.name, 'Bob');
      expect(p.bio, 'hello');
      expect(p.company, '@acme');
      expect(p.publicRepos, 12);
      expect(p.followers, 40);
      expect(p.following, 5);
      expect(p.hireable, isTrue);
      expect(p.createdAt, isNotNull);
      expect(p.raw['some_future_field'], 'kept-in-raw');
    });

    test('userProfile 查无此人（getObject 返回 null）→ null', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/users/'] = 'null';
      final GhUserProfile? p = await _api(net).userProfile('nobody');
      expect(p, isNull);
    });

    test('orgProfile 解析组织字段', () async {
      final _RecordingTransport net = _RecordingTransport();
      net.bodies['/orgs/OGL'] = jsonEncode(<String, Object?>{
        'login': 'OGL',
        'id': 9001,
        'name': 'OGL Teams',
        'description': 'tools',
        'public_repos': 21,
        'public_members': 4,
        'is_verified': true,
      });
      final GhOrg? o = await _api(net).orgProfile('OGL');
      expect(o, isNotNull);
      expect(o!.login, 'OGL');
      expect(o.name, 'OGL Teams');
      expect(o.publicRepos, 21);
      expect(o.publicMembers, 4);
      expect(o.isVerified, isTrue);
    });

    test('userContribution 失败上抛（不再吞成 0）', () async {
      final _ThrowingTransport net = _ThrowingTransport();
      await expectLater(
        _api2(net).userContribution('bob'),
        throwsA(anything),
      );
    });
  });
  group('第1批审查回归（405 / 编码 / ttl / rawText / 空仓库）', () {
    test('mergePull 405 ⇒ GhUnmergeableException（不再归成权限不足）', () async {
      final _StatusTransport net =
          _StatusTransport(405, 'Pull Request is not mergeable');
      await expectLater(
        _api2(net).mergePull('a/b', 3),
        throwsA(isA<GhUnmergeableException>()),
      );
    });

    test('checkRuns / combinedStatus 对分支名做路径编码', () async {
      final _RecordingTransport net = _RecordingTransport();
      await _api(net).checkRuns('a/b', 'feature/x');
      expect(
          net.received.last.url, contains('/commits/feature%2Fx/check-runs'));
      await _api(net).combinedStatus('a/b', 'feature/x');
      expect(net.received.last.url, contains('/commits/feature%2Fx/status'));
    });

    test('renameBranch 对分支名做路径编码', () async {
      final _RecordingTransport net = _RecordingTransport();
      await _api(net).renameBranch('a/b', 'feature/x', 'feature/y');
      expect(net.received.last.url, contains('/branches/feature%2Fx/rename'));
    });

    test('rawText 拒绝非 GitHub 主机的绝对 URL', () async {
      final _RecordingTransport net = _RecordingTransport();
      await expectLater(
        _api(net).rawText('https://evil.example/x'),
        throwsA(isA<GhNotFoundException>()),
      );
      await _api(net).rawText('https://gist.githubusercontent.com/raw/x');
      expect(net.received.last.url,
          startsWith('https://gist.githubusercontent.com/'));
    });

    test('commits：空仓库 409 折空；分支不存在 422 上抛', () async {
      final _StatusTransport empty =
          _StatusTransport(409, 'Git Repository is empty.');
      expect(await _api2(empty).commits('a/b'), isEmpty);
      final _StatusTransport bad =
          _StatusTransport(422, 'No commit found for SHA: nope');
      await expectLater(_api2(bad).commits('a/b', branch: 'nope'),
          throwsA(isA<GhAuthException>()));
    });

    test('ttlForPath：/user/starred 状态查询不缓存；嵌套子资源按位置判定', () {
      expect(GhClient.ttlForPath('/user/starred'), isNotNull);
      expect(GhClient.ttlForPath('/user/starred/a/b'), isNull);
      expect(
          GhClient.ttlForPath('/repos/o/r/commits/abc/check-runs'), isNotNull);
      // 仓库名恰叫 reviews：其余端点不该被当成嵌套子资源降 TTL。
      expect(GhClient.ttlForPath('/repos/o/reviews/issues'),
          const Duration(seconds: 60));
    });
  });
}

/// 按状态码回放的传输（测 405/409/422 分支）。
class _StatusTransport implements NetTransport {
  _StatusTransport(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  Future<NetResponse> send(NetRequest request) async => NetResponse(
        statusCode: statusCode,
        body: jsonEncode(<String, dynamic>{'message': message}),
        duration: const Duration(milliseconds: 1),
      );
}

/// 永远抛错的传输（用于验证"失败不吞"）。
class _ThrowingTransport implements NetTransport {
  @override
  Future<NetResponse> send(NetRequest request) async {
    throw Exception('boom');
  }
}

GhApi _api2(NetTransport net) => GhApi(
      client: GhClient(
        net: NetBridge(transport: net, observer: NetObserver()),
        auth: GhAuthService(vault: InMemoryVault(), store: InMemoryKv()),
      ),
    );

/// L2 中枢级 · GhApi 端点域：Users / Orgs（个人主页 + 用户搜索）
///
/// `gh_api_auth.dart` 只有 `currentUser()`；这里补齐「别人的主页」：
/// 用户详情、仓库、关注/粉丝、关注操作；以及组织主页/成员/我的组织。
part of '../gh_api.dart';

/// Users / Orgs 端点。
mixin GhApiUsersMixin on GhApiBase {
  /// 用户详情（`GET /users/{username}`）。个人主页头部：头像、简介、公司、
  /// 位置、博客、关注数/粉丝数/公开仓库数。
  Future<Map<String, dynamic>?> user(String username) =>
      client.getObject('/users/$username', label: 'GET users/$username');

  /// 类型化的用户主页资料（内部复用 [user]，同一端点 + 同一 TTL 缓存）。
  ///
  /// 404（账号不存在 / 已改名）→ `null`；其余错误照常上抛。
  Future<GhUserProfile?> userProfile(String username) async {
    try {
      final Map<String, dynamic>? object = await user(username);
      return object == null ? null : GhUserProfile.fromJson(object);
    } on GhNotFoundException {
      // 404 = 账号不存在 / 已改名（与 repoLicense 同口径），其余错误上抛。
      return null;
    }
  }

  /// 用户的关注者（`GET /users/{username}/followers`）。
  Future<List<Map<String, dynamic>>> userFollowers(
    String username, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/users/$username/followers',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET users/$username/followers',
      );

  /// 用户关注的人（`GET /users/{username}/following`）。
  Future<List<Map<String, dynamic>>> userFollowing(
    String username, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/users/$username/following',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET users/$username/following',
      );

  /// 当前登录用户是否关注了 `username`（`GET /user/following/{username}`，
  /// 204 = 已关注，404 = 未关注）。
  Future<bool> isFollowingUser(String username) async {
    try {
      await client.send(GhRequest(
        path: '/user/following/$username',
        label: 'GET user/following/$username',
      ));
      return true;
    } on GhNotFoundException {
      return false;
    }
  }

  /// 关注 / 取关（`PUT/DELETE /user/following/{username}`）。
  Future<void> setFollowingUser(String username, bool following) =>
      client.send(GhRequest(
        path: '/user/following/$username',
        method: following ? NetMethod.put : NetMethod.delete,
        label: '${following ? 'PUT' : 'DELETE'} user/following/$username',
      ));

  /// 贡献数近似值的进程内短缓存（★ v30 批8-C UP-9）。
  ///
  /// `/search/` 明确**不走只读缓存**（`ttlForPath` 直接返回 null），而
  /// `userContribution` 每次要打 2 个 `/search/issues` —— 浏览 15 个用户就吃掉
  /// GitHub 的 30 次/分钟 search 配额，之后搜索页全部 403。
  /// 这里按「账号 + 登录名」记忆 10 分钟（切号后账号不同 → 天然不串号）。
  final Map<String, ({int issues, int prs, DateTime at})> _contributionMemo =
      <String, ({int issues, int prs, DateTime at})>{};

  /// 贡献数缓存的 TTL（近似值，10 分钟内看不出差别）。
  static const Duration _contributionMemoTtl = Duration(minutes: 10);

  /// 贡献数缓存的条目上限（超出即清空，避免长会话无限增长）。
  static const int _kContributionMemoLimit = 64;

  /// 用户贡献统计（`GET /users/{username}` 里的 `public_repos`/`followers`/
  /// `following` 不够；用 `/search/issues?q=author:{u}` 拿「参与度」的近似）。
  ///
  /// 返回 `{issues: 数, prs: 数}`——近似展示「名下仓库贡献度」。
  /// ★ 失败不再吞成 0：搜索配额耗尽 / 网络错误要如实上抛，让页面显示错误态
  ///   （否则用户看到「0 个 issue」会以为这人没贡献，其实是请求失败）。
  /// ★ v30 批8-C（UP-9）：命中 10 分钟 memo 直接返回（不发请求）；两个 query
  ///   并行发出（此前串行，往返时延翻倍）。
  Future<({int issues, int prs})> userContribution(String username) async {
    String account = '';
    try {
      account = await _accountIdProvider?.call() ?? '';
    } on Object {
      account = '';
    }
    final String memoKey = '$account|$username';
    final ({int issues, int prs, DateTime at})? hit =
        _contributionMemo[memoKey];
    if (hit != null &&
        DateTime.now().difference(hit.at) < _contributionMemoTtl) {
      return (issues: hit.issues, prs: hit.prs);
    }
    Future<int> count(String q) async {
      final Map<String, dynamic>? object = await client.getObject(
        '/search/issues',
        query: <String, String>{'q': q, 'per_page': '1'},
        label: 'GET search/issues ($q)',
      );
      final int v =
          GhJson.integer(object ?? const <String, dynamic>{}, 'total_count');
      return v;
    }

    final List<int> counts = await Future.wait<int>(<Future<int>>[
      count('author:$username is:issue'),
      count('author:$username is:pr'),
    ]);
    final ({int issues, int prs}) result = (issues: counts[0], prs: counts[1]);
    if (_contributionMemo.length >= _kContributionMemoLimit) {
      _contributionMemo.clear();
    }
    _contributionMemo[memoKey] =
        (issues: result.issues, prs: result.prs, at: DateTime.now());
    return result;
  }

  /// 组织详情（`GET /orgs/{org}`）。
  Future<Map<String, dynamic>?> org(String orgName) =>
      client.getObject('/orgs/$orgName', label: 'GET orgs/$orgName');

  /// 类型化的组织资料（内部复用 [org]）。
  Future<GhOrg?> orgProfile(String orgName) async {
    try {
      final Map<String, dynamic>? object = await org(orgName);
      return object == null ? null : GhOrg.fromJson(object);
    } on GhNotFoundException {
      return null;
    }
  }

  /// 组织成员（`GET /orgs/{org}/members`）。
  Future<List<Map<String, dynamic>>> orgMembers(
    String orgName, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/orgs/$orgName/members',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET orgs/$orgName/members',
      );

  /// 当前登录用户所属的组织（`GET /user/orgs`）。
  Future<List<Map<String, dynamic>>> myOrgs({
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/user/orgs',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET user/orgs',
      );

  /// 搜用户（`GET /search/users`）；返回原始 items（`login`/`avatar_url`）。
  Future<List<Map<String, dynamic>>> searchUsers(
    String query, {
    int perPage = 20,
    int page = 1,
  }) async {
    final Map<String, dynamic>? object = await client.getObject(
      '/search/users',
      query: <String, String>{
        'q': query,
        'per_page': '$perPage',
        'page': '$page',
      },
      label: 'GET /search/users',
    );
    final items = object?['items'];
    if (items is! List) {
      return const <Map<String, dynamic>>[];
    }
    return items
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .toList();
  }
}

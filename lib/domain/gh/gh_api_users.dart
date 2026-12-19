/// L2 中枢级 · GhApi 端点域：Users / Orgs（个人主页 + 用户搜索）
///
/// `gh_api_auth.dart` 只有 `currentUser()`；这里补齐「别人的主页」：
/// 用户详情、仓库、关注/粉丝、关注操作；以及组织主页/成员/我的组织。
part of 'gh_api.dart';

/// Users / Orgs 端点。
mixin GhApiUsersMixin on GhApiBase {
  /// 用户详情（`GET /users/{username}`）。个人主页头部：头像、简介、公司、
  /// 位置、博客、关注数/粉丝数/公开仓库数。
  Future<Map<String, dynamic>?> user(String username) =>
      client.getObject('/users/$username', label: 'GET users/$username');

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

  /// 用户贡献统计（`GET /users/{username}` 里的 `public_repos`/`followers`/
  /// `following` 不够；用 `/search/issues?q=author:{u}` 拿「参与度」的近似）。
  ///
  /// 返回 `{issues: 数, prs: 数}`——近似展示「名下仓库贡献度」。
  Future<({int issues, int prs})> userContribution(String username) async {
    Future<int> count(String q) async {
      try {
        final Map<String, dynamic>? object = await client.getObject(
          '/search/issues',
          query: <String, String>{'q': q, 'per_page': '1'},
          label: 'GET search/issues ($q)',
        );
        final v = object?['total_count'];
        return v is int ? v : 0;
      } on Object {
        return 0;
      }
    }

    final int issues = await count('author:$username is:issue');
    final int prs = await count('author:$username is:pr');
    return (issues: issues, prs: prs);
  }

  /// 组织详情（`GET /orgs/{org}`）。
  Future<Map<String, dynamic>?> org(String orgName) =>
      client.getObject('/orgs/$orgName', label: 'GET orgs/$orgName');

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

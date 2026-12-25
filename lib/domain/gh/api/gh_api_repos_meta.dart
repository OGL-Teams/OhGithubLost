/// L2 中枢级 · GhApi 端点域：Repos 元信息（languages / contributors / topics /
/// license / subscribers / stargazers / forks）
///
/// `gh_api_repos.dart` 是仓库 CRUD；这里补「仓库页头部信息卡」需要的只读端点。
part of '../gh_api.dart';

/// Repos 元信息端点。
mixin GhApiRepoMetaMixin on GhApiBase {
  /// 语言占比（`GET /repos/{r}/languages`）：`{Dart: 12345, ...}`（字节数）。
  Future<Map<String, int>> repoLanguages(String fullName) async {
    final Map<String, dynamic>? object = await client.getObject(
      '/repos/$fullName/languages',
      label: 'GET languages',
    );
    if (object == null) {
      return const <String, int>{};
    }
    final Map<String, int> out = <String, int>{};
    object.forEach((String key, dynamic value) {
      if (value is int) {
        out[key] = value;
      }
    });
    return out;
  }

  /// 贡献者列表（`GET /repos/{r}/contributors`）。
  Future<List<Map<String, dynamic>>> repoContributors(
    String fullName, {
    int perPage = 30,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/contributors',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET contributors',
      );

  /// 仓库 topic 列表（`GET /repos/{r}/topics`）。
  Future<List<String>> repoTopicNames(String fullName) async {
    final Map<String, dynamic>? object = await client.getObject(
      '/repos/$fullName/topics',
      label: 'GET topics',
    );
    final names = object?['names'];
    if (names is! List) {
      return const <String>[];
    }
    return names.whereType<String>().toList();
  }

  /// 仓库许可证（`GET /repos/{r}/license`；没有时 404 → null）。
  Future<Map<String, dynamic>?> repoLicense(String fullName) async {
    try {
      return await client.getObject(
        '/repos/$fullName/license',
        label: 'GET license',
      );
    } on GhNotFoundException {
      return null;
    }
  }

  /// 仓库是否被当前用户 Watch（`GET /repos/{r}/subscription`）。
  Future<Map<String, dynamic>?> repoSettingsSubscription(String fullName) =>
      client.getObject(
        '/repos/$fullName/subscription',
        label: 'GET subscription',
      );

  /// 设置 Watch 状态（`PUT /repos/{r}/subscription`）：
  /// `subscribed` + `ignored` 的组合决定「全部 / 参与 / 忽略 / 不关注」。
  Future<void> setRepoSubscription(
    String fullName, {
    required bool subscribed,
    bool ignored = false,
  }) =>
      client.send(GhRequest(
        path: '/repos/$fullName/subscription',
        method: NetMethod.put,
        body: <String, Object?>{
          'subscribed': subscribed,
          'ignored': ignored,
        },
        label: 'PUT subscription',
      ));

  /// 取消 Watch（`DELETE /repos/{r}/subscription`）。
  Future<void> deleteRepoSubscription(String fullName) => client.send(
        GhRequest(
          path: '/repos/$fullName/subscription',
          method: NetMethod.delete,
          label: 'DELETE subscription',
        ),
      );

  /// star 了该仓库的用户（`GET /repos/{r}/stargazers`；带 starred_at）。
  Future<List<Map<String, dynamic>>> repoStargazers(
    String fullName, {
    int perPage = 30,
    int page = 1,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/stargazers',
      query: <String, String>{'per_page': '$perPage', 'page': '$page'},
      headers: const <String, String>{
        'accept': 'application/vnd.github.star+json',
      },
      label: 'GET stargazers',
    ));
    // star+json 返回信封 {starred_at, user:{login, avatar_url}}：拍平成
    // {login, avatar_url, starred_at}，调用方按用户字段直接读取。
    final List<Map<String, dynamic>> raw = response.jsonAsList;
    return raw.map((Map<String, dynamic> item) {
      final Object? user = item['user'];
      if (user is Map) {
        final Map<String, dynamic> u = Map<String, dynamic>.from(user);
        final Object? at = item['starred_at'];
        return <String, dynamic>{
          ...u,
          if (at != null) 'starred_at': at,
        };
      }
      return item;
    }).toList();
  }

  /// 仓库的 fork 列表（`GET /repos/{r}/forks`）。
  Future<List<Map<String, dynamic>>> repoForks(
    String fullName, {
    String sort = 'newest',
    int perPage = 30,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/forks',
        query: <String, String>{
          'sort': sort,
          'per_page': '$perPage',
          'page': '$page',
        },
        label: 'GET forks',
      );
}

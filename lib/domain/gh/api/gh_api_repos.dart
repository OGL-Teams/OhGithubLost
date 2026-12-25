/// L2 中枢级 · GhApi 端点域：Repos
///
/// 与本库 `gh_api.dart` 同一 library（`part`），因此可直接使用
/// [GhApiBase] 的保护字段（client / 缓存 / 辅助），不破坏封装。
part of '../gh_api.dart';

/// Repos 端点。
mixin GhApiReposMixin on GhApiBase {
  /// 我的仓库。
  Future<List<GhRepo>> myRepos({
    int perPage = 100,
    int page = 1,
    String sort = 'updated',
  }) async {
    final list = await client.getList(
      '/user/repos',
      query: <String, String>{
        'per_page': '$perPage',
        'page': '$page',
        'sort': sort,
        'affiliation': 'owner,collaborator,organization_member',
      },
      label: 'GET /user/repos',
    );
    return list.map(GhRepo.fromJson).toList();
  }

  /// 星标仓库。
  Future<List<GhRepo>> starredRepos({
    int perPage = 100,
    int page = 1,
  }) async {
    final list = await client.getList(
      '/user/starred',
      query: <String, String>{'per_page': '$perPage', 'page': '$page'},
      label: 'GET /user/starred',
    );
    return list.map(GhRepo.fromJson).toList();
  }

  /// 某人名下的公开仓库。
  Future<List<GhRepo>> userRepos(
    String login, {
    int perPage = 100,
    int page = 1,
  }) async {
    final list = await client.getList(
      '/users/$login/repos',
      query: <String, String>{'per_page': '$perPage', 'page': '$page'},
      label: 'GET /users/$login/repos',
    );
    return list.map(GhRepo.fromJson).toList();
  }

  /// 组织仓库。
  Future<List<GhRepo>> orgRepos(
    String org, {
    int perPage = 100,
    int page = 1,
  }) async {
    final list = await client.getList(
      '/orgs/$org/repos',
      query: <String, String>{'per_page': '$perPage', 'page': '$page'},
      label: 'GET /orgs/$org/repos',
    );
    return list.map(GhRepo.fromJson).toList();
  }

  /// 仓库详情。
  Future<GhRepo> repo(String fullName) async {
    final object = await client.getObject('/repos/$fullName',
        label: 'GET /repos/$fullName');
    return GhRepo.fromJson(object ?? const <String, dynamic>{});
  }

  /// 新建仓库。
  Future<GhRepo> createRepo({
    required String name,
    String? description,
    bool private = false,
    bool autoInit = true,
  }) async {
    final response = await client.send(GhRequest(
      path: '/user/repos',
      method: NetMethod.post,
      body: <String, Object?>{
        'name': name,
        if (description != null) 'description': description,
        'private': private,
        'auto_init': autoInit,
      },
      label: 'POST /user/repos',
    ));
    return GhRepo.fromJson(response.jsonObject ?? const <String, dynamic>{});
  }

  /// 更新仓库设置。
  Future<GhRepo> updateRepo(
    String fullName, {
    String? name,
    String? description,
    bool? private,
    String? defaultBranch,
    String? homepage,
    bool? archived,
    List<String>? topics,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName',
      method: NetMethod.patch,
      body: <String, Object?>{
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (private != null) 'private': private,
        if (defaultBranch != null) 'default_branch': defaultBranch,
        if (homepage != null) 'homepage': homepage,
        if (archived != null) 'archived': archived,
        // topics 不在 PATCH /repos 上（GitHub 会静默忽略）：走 updateTopics。
      },
      label: 'PATCH /repos/$fullName',
    ));
    // ★ 默认分支变了就必须作废进程内记忆：缓存键、createBranch、
    //   enablePages 全部走 _defaultBranchOf——留着旧值会整条链路
    //   静默落在旧分支上（显示与实际不符），重启前都不会自愈。
    if (defaultBranch != null && defaultBranch.isNotEmpty) {
      _defaultBranchMemo[fullName] = defaultBranch;
    }
    return GhRepo.fromJson(response.jsonObject ?? const <String, dynamic>{});
  }

  /// 设置仓库 topics（`PUT /repos/{r}/topics`，与 PATCH /repos 分离）。
  Future<List<String>> updateTopics(
    String fullName,
    List<String> topics,
  ) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/topics',
      method: NetMethod.put,
      body: <String, Object?>{'names': topics},
      label: 'PUT topics',
    ));
    final Object? names = response.jsonObject?['names'];
    if (names is List) {
      return names.map((Object? e) => '$e').toList();
    }
    return topics;
  }

  /// 删除仓库（**危险操作**，调用方必须先二次确认）。
  Future<void> deleteRepo(String fullName) => client
      .send(GhRequest(
        path: '/repos/$fullName',
        method: NetMethod.delete,
        label: 'DELETE /repos/$fullName',
      ))
      .then((_) {});

  /// 复刻。
  Future<GhRepo> fork(
    String fullName, {
    String? name,
    bool defaultBranchOnly = false,
    String? organization,
  }) async {
    final Map<String, Object?> body = <String, Object?>{
      if (name != null && name.isNotEmpty) 'name': name,
      if (defaultBranchOnly) 'default_branch_only': true,
      if (organization != null && organization.isNotEmpty)
        'organization': organization,
    };
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/forks',
      method: NetMethod.post,
      body: body.isEmpty ? null : body,
      label: 'POST /repos/$fullName/forks',
    ));
    return GhRepo.fromJson(response.jsonObject ?? const <String, dynamic>{});
  }

  /// 转移仓库到其他账号（**危险操作**，调用方必须先二次确认）。
  ///
  /// `POST /repos/{owner}/{repo}/transfer`，body `new_owner`；
  /// ★ B3-A-05：官方 202 只表示**转移请求已发出、待新所有者接受**，
  ///   响应体仍是原 owner，`full_name` 此刻**未变**。调用方不得声称
  ///   「已转移 / 仓库已换址」，也不得据此丢弃当前页面；应提示用户
  ///   等待对方接受，由列表刷新自行反映最终归属。
  Future<void> transferRepo(
    String fullName, {
    required String newOwner,
  }) =>
      client
          .send(GhRequest(
            path: '/repos/$fullName/transfer',
            method: NetMethod.post,
            body: <String, Object?>{'new_owner': newOwner},
            label: 'POST /repos/$fullName/transfer',
          ))
          .then((_) {});

  /// 加星 / 取消星标。
  Future<void> setStarred(String fullName, bool starred) => client
      .send(GhRequest(
        path: '/user/starred/$fullName',
        method: starred ? NetMethod.put : NetMethod.delete,
        label: '${starred ? 'PUT' : 'DELETE'} /user/starred/$fullName',
      ))
      .then((_) {});

  /// 当前登录用户是否已 star 指定仓库。
  ///
  /// `GET /user/starred/{owner}/{repo}`：已 star 返回 204，未 star 返回 404。
  /// 404 属于**正常结果**（未 star），因此单独处理为 `false`，不当作错误抛出。
  ///
  /// 注意语义边界：对当前令牌**不可见**的仓库（无权私有仓库）GitHub 同样
  /// 返回 404——此时"未星标"是**无法判定**的猜测。调用方（仓库页）只应
  /// 在"仓库本身已可读"的上下文里使用本方法，404 才能可靠地解读为未星标。
  Future<bool> isRepoStarred(String fullName) async {
    try {
      await client.send(GhRequest(
        path: '/user/starred/$fullName',
        method: NetMethod.get,
        label: 'GET /user/starred/$fullName',
      ));
      return true;
    } on GhNotFoundException {
      return false;
    }
  }
}

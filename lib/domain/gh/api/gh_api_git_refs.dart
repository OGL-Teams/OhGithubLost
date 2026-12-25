/// L2 中枢级 · GhApi 端点域：分支与标签（refs / tags）
///
/// 从 `gh_api.dart` 主文件拆出（分支/标签这组 refs 管理）。
part of '../gh_api.dart';

/// 分支与标签端点。
mixin GhApiGitRefsMixin on GhApiBase {
  // ───────────────────────── 分支 ─────────────────────────

  /// 仓库标签列表（分页）。GET /repos/{fullName}/tags
  Future<List<GhTag>> tags(
    String fullName, {
    int perPage = 30,
    int page = 1,
  }) async {
    final list = await client.getList(
      '/repos/$fullName/tags',
      query: <String, String>{'per_page': '$perPage', 'page': '$page'},
      label: 'GET /repos/$fullName/tags',
    );
    return list.map(GhTag.fromJson).toList();
  }

  /// 单个标签（经 Git ref）。GET /repos/{fullName}/git/ref/tags/{name}
  ///
  /// ★ 返回的 `sha` 是 **ref 指向的对象**（注解标签为 tag 对象的 sha），
  ///   而 [tags] 列的是 `commit.sha`——同一标签两个入口的 sha 语义不同。
  ///   404（标签不存在）返回 `null`（与 [pagesInfo] 同口径）。
  Future<GhTag?> tag(String fullName, String name) async {
    final Map<String, dynamic>? object;
    try {
      object = await client.getObject(
        '/repos/$fullName/git/ref/tags/${Uri.encodeComponent(name)}',
        label: 'GET /repos/$fullName/git/ref/tags/$name',
      );
    } on GhNotFoundException {
      return null;
    }
    if (object == null) {
      return null;
    }
    final refObject = object['object'];
    final refJson = refObject is Map<Object?, Object?>
        ? Map<String, dynamic>.from(refObject)
        : const <String, dynamic>{};
    return GhTag(
      name: name,
      sha: GhJson.str(refJson, 'sha', fallback: GhJson.str(object, 'sha')),
      raw: object,
    );
  }

  /// 分支列表（分页）。GET /repos/{fullName}/branches
  Future<List<GhBranch>> branches(
    String fullName, {
    int perPage = 100,
    int page = 1,
  }) async {
    final list = await client.getList(
      '/repos/$fullName/branches',
      query: <String, String>{'per_page': '$perPage', 'page': '$page'},
      label: 'GET /repos/$fullName/branches',
    );
    return list.map(GhBranch.fromJson).toList();
  }

  /// 创建轻量标签。POST /repos/{fullName}/git/refs
  ///
  /// 走 Git refs 而非 Releases API：轻量标签不生成 Release。
  Future<GhTag> createTag(
    String fullName, {
    required String name,
    required String sha,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/git/refs',
      method: NetMethod.post,
      body: <String, Object?>{
        'ref': 'refs/tags/$name',
        'sha': sha,
      },
      label: 'POST /repos/$fullName/git/refs',
    ));
    final object = response.jsonObject;
    final refObject = object?['object'];
    final refJson = refObject is Map<Object?, Object?>
        ? Map<String, dynamic>.from(refObject)
        : const <String, dynamic>{};
    return GhTag(
      name: name,
      sha: GhJson.str(refJson, 'sha', fallback: sha),
      raw: object ?? <String, dynamic>{'ref': 'refs/tags/$name'},
    );
  }

  /// 删除标签。DELETE /repos/{fullName}/git/refs/tags/{name}
  ///
  /// 破坏性操作；UI 层必须二次确认后才调用。
  Future<void> deleteTag(String fullName, String name) => client
      .send(GhRequest(
        path: '/repos/$fullName/git/refs/tags/${Uri.encodeComponent(name)}',
        method: NetMethod.delete,
        label: 'DELETE tag($name)',
      ))
      .then<void>((_) {});

  /// 创建分支（基于 [fromSha] 或 [fromBranch]）。
  ///
  /// 两者都没给时，以**仓库的实际默认分支**为起点（拿不到就明确报错——
  /// 绝不猜 `main`：默认分支是 `master` 的仓库会因猜测而失败）。
  Future<void> createBranch(
    String fullName, {
    required String name,
    String? fromSha,
    String? fromBranch,
  }) async {
    var sha = fromSha;
    var source = fromBranch ?? '';
    if (sha == null) {
      if (source.isEmpty) {
        source = await _defaultBranchOf(fullName);
      }
      if (source.isEmpty) {
        throw GhAuthException(
          '无法确定起点分支（仓库详情未返回 default_branch），请显式指定 fromBranch / fromSha',
        );
      }
      final found = await _resolveBranchSha(fullName, source);
      if (found.isEmpty) {
        throw GhAuthException(
          '找不到分支「$source」（或分支数超过安全查找上限），无法创建「$name」',
        );
      }
      sha = found;
    }
    if (sha.isEmpty) {
      throw GhAuthException('起点 sha 为空，无法创建「$name」');
    }
    await client.send(GhRequest(
      path: '/repos/$fullName/git/refs',
      method: NetMethod.post,
      body: <String, Object?>{
        'ref': 'refs/heads/$name',
        'sha': sha,
      },
      label: 'POST /repos/$fullName/git/refs',
    ));
  }

  /// 在分支列表中查找某分支的顶端 sha（**跨页**，安全上限 3 页）。
  ///
  /// 旧实现只看第一页（100 条）：分支超过 100 个的仓库会"找不到"——
  /// 分支明明存在却报错。返回空串表示未找到。
  Future<String> _resolveBranchSha(String fullName, String branchName) async {
    const int pageSize = 100;
    for (var page = 1; page <= 3; page++) {
      final list = await branches(fullName, perPage: pageSize, page: page);
      for (final branch in list) {
        if (branch.name == branchName) {
          return branch.sha;
        }
      }
      if (list.length < pageSize) {
        break; // 已是最后一页
      }
    }
    return '';
  }

  /// 重命名分支。
  Future<void> renameBranch(
    String fullName,
    String from,
    String to,
  ) =>
      client
          .send(GhRequest(
            // 分支名按单段整体编码：`feature/x` 必须成 `feature%2Fx`，
            // 否则 GitHub 路由把 `feature` 当分支、`/x/rename` 当子资源 → 404。
            path:
                '/repos/$fullName/branches/${Uri.encodeComponent(from)}/rename',
            method: NetMethod.post,
            body: <String, Object?>{'new_name': to},
            label: 'POST branch rename',
          ))
          .then((_) {});

  /// 删除分支。
  Future<void> deleteBranch(String fullName, String name) => client
      .send(GhRequest(
        path: '/repos/$fullName/git/refs/heads/${Uri.encodeComponent(name)}',
        method: NetMethod.delete,
        label: 'DELETE refs/heads/$name',
      ))
      .then((_) {});
}

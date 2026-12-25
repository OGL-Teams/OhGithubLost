/// L2 中枢级 · GhApi 端点域：Pull Requests
///
/// 从 `gh_api_issues.dart` 迁出（原处只分了 `pulls`/`pullFiles`），并补齐
/// 详情、合并、评审、行内评论、时间线、新建/更新、评审人、更新分支。

part of '../gh_api.dart';

mixin GhApiPullsMixin on GhApiBase {
  Future<List<Map<String, dynamic>>> pulls(
    String fullName, {
    String state = 'open',
    int perPage = 30,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/pulls',
        query: <String, String>{
          'state': state,
          'per_page': '$perPage',
          'page': '$page',
        },
        label: 'GET pulls',
      );

  /// PR 的文件变更。
  Future<List<Map<String, dynamic>>> pullFiles(
    String fullName,
    int number, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/pulls/$number/files',
        query: <String, String>{
          'per_page': '$perPage',
          'page': '$page',
        },
        label: 'GET pull files',
      );

  /// PR 详情（含 `mergeable` / `merged` / `head` / `base` / `additions` 等）。
  ///
  /// 列表接口（[pulls]）返回的是 `Pull Request Simple`，**没有** `merged`
  /// 布尔与 `mergeable`；详情必须单独取一次。
  Future<Map<String, dynamic>?> pull(String fullName, int number) => client
      .getObject('/repos/$fullName/pulls/$number', label: 'GET pulls/$number');

  /// PR 的提交列表。
  Future<List<Map<String, dynamic>>> pullCommits(
    String fullName,
    int number, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/pulls/$number/commits',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET pulls/$number/commits',
      );

  /// 合并 PR（`merge_method`: merge / squash / rebase）。
  ///
  /// 不可合并（冲突 / 缺必需评审 / 检查未通过 / head 变了）时 GitHub 返回
  /// 405 或 422——这里折成 [GhUnmergeableException]，由 `error_presenter`
  /// 映射成「当前无法合并」；不再复用「内容已被他人修改」的冲突语义，
  /// 也不让它落到「权限不足」（405 以前被 presenter 归成 errorAuth）。
  Future<Map<String, dynamic>> mergePull(
    String fullName,
    int number, {
    String? commitTitle,
    String? commitMessage,
    String mergeMethod = 'merge',
    String? sha,
  }) async {
    try {
      final response = await client.send(GhRequest(
        path: '/repos/$fullName/pulls/$number/merge',
        method: NetMethod.put,
        body: <String, Object?>{
          if (commitTitle != null && commitTitle.trim().isNotEmpty)
            'commit_title': commitTitle.trim(),
          if (commitMessage != null && commitMessage.trim().isNotEmpty)
            'commit_message': commitMessage.trim(),
          'merge_method': mergeMethod,
          if (sha != null && sha.isNotEmpty) 'sha': sha,
        },
        label: 'PUT pulls/$number/merge',
      ));
      return response.jsonObject ?? const <String, dynamic>{};
    } on GhAuthException catch (error) {
      if (error.statusCode == 405 ||
          error.statusCode == 422 ||
          error.statusCode == 409) {
        throw GhUnmergeableException(error.message,
            statusCode: error.statusCode ?? 405);
      }
      rethrow;
    }
  }

  /// 是否可合并（只读探测）：返回 `null` 表示 GitHub 还在算（稍后重试）。
  ///
  /// GitHub 的 `mergeable` 可能是 `null`（后台异步计算），调用方需容忍"未知"；
  /// 传 `forceRefresh: true` 走 cacheBypass 回源取新鲜值。
  Future<bool?> pullMergeable(
    String fullName,
    int number, {
    bool forceRefresh = false,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/pulls/$number',
      label: 'GET pulls/$number mergeable',
      cacheBypass: forceRefresh,
    ));
    final object = response.jsonObject;
    final v = object?['mergeable'];
    return v is bool ? v : null;
  }

  /// 关闭 PR（PR 是 issue，`PATCH issues/{n}` 即可；不改 `updateIssue` 语义）。
  Future<void> closePull(String fullName, int number) => client.send(
        GhRequest(
          path: '/repos/$fullName/issues/$number',
          method: NetMethod.patch,
          body: <String, Object?>{'state': 'closed'},
          label: 'PATCH issues/$number (close PR)',
        ),
      );

  /// 重新打开 PR。
  Future<void> reopenPull(String fullName, int number) => client.send(
        GhRequest(
          path: '/repos/$fullName/issues/$number',
          method: NetMethod.patch,
          body: <String, Object?>{'state': 'open'},
          label: 'PATCH issues/$number (reopen PR)',
        ),
      );

  /// PR 评审（`event`: APPROVE / REQUEST_CHANGES / COMMENT / DISMISS）。
  ///
  /// ★ `COMMENT` / `REQUEST_CHANGES` 必须带 `body`（GitHub 422 才有提示，
  ///   体验差）；这里先本地校验，直接抛 [ArgumentError]。
  Future<Map<String, dynamic>> createPullReview(
    String fullName,
    int number, {
    required String event,
    String? body,
  }) async {
    if ((event == 'COMMENT' || event == 'REQUEST_CHANGES') &&
        (body == null || body.trim().isEmpty)) {
      throw ArgumentError.value(event, 'event', '$event 评审必须填写正文（body）');
    }
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/pulls/$number/reviews',
      method: NetMethod.post,
      body: <String, Object?>{
        'event': event,
        if (body != null && body.trim().isNotEmpty) 'body': body.trim(),
      },
      label: 'POST pulls/$number/reviews',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// PR 评审列表。
  Future<List<Map<String, dynamic>>> pullReviews(
    String fullName,
    int number, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/pulls/$number/reviews',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET pulls/$number/reviews',
      );

  /// PR 行内评论（review comments，与 issue 评论不同）。
  Future<List<Map<String, dynamic>>> pullReviewComments(
    String fullName,
    int number, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/pulls/$number/comments',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET pulls/$number/comments',
      );

  /// 发表 PR 行内评论。
  Future<Map<String, dynamic>> createPullReviewComment(
    String fullName,
    int number, {
    required String body,
    required String commitId,
    required String path,
    int? line,
    int? startLine,
    String? side,
    String? startSide,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/pulls/$number/comments',
      method: NetMethod.post,
      body: <String, Object?>{
        'body': body,
        'commit_id': commitId,
        'path': path,
        if (line != null) 'line': line,
        if (startLine != null) 'start_line': startLine,
        if (side != null) 'side': side,
        if (startSide != null) 'start_side': startSide,
      },
      label: 'POST pulls/$number/comments',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// PR 时间线（合并/关闭/评审等事件）。
  ///
  /// 用 `application/vnd.github+json`（timeline 预览已 GA）；分页默认 100。
  Future<List<Map<String, dynamic>>> pullTimeline(
    String fullName,
    int number, {
    int perPage = 100,
    int page = 1,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/issues/$number/timeline',
      query: <String, String>{'per_page': '$perPage', 'page': '$page'},
      label: 'GET issues/$number/timeline',
    ));
    return response.jsonAsList;
  }

  /// 新建 PR。
  Future<Map<String, dynamic>> createPull(
    String fullName, {
    required String title,
    required String head,
    required String base,
    String? body,
    bool draft = false,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/pulls',
      method: NetMethod.post,
      body: <String, Object?>{
        'title': title,
        'head': head,
        'base': base,
        if (body != null && body.trim().isNotEmpty) 'body': body,
        if (draft) 'draft': true,
      },
      label: 'POST pulls',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 更新 PR（标题/正文/状态）。
  Future<Map<String, dynamic>> updatePull(
    String fullName,
    int number, {
    String? title,
    String? body,
    String? state,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/pulls/$number',
      method: NetMethod.patch,
      body: <String, Object?>{
        if (title != null) 'title': title,
        if (body != null) 'body': body,
        if (state != null) 'state': state,
      },
      label: 'PATCH pulls/$number',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 请求评审人（`reviewers` 用户名列表；`team_reviewers` 可选）。
  Future<void> requestReviewers(
    String fullName,
    int number,
    List<String> reviewers,
  ) =>
      client.send(GhRequest(
        path: '/repos/$fullName/pulls/$number/requested_reviewers',
        method: NetMethod.post,
        body: <String, Object?>{'reviewers': reviewers},
        label: 'POST pulls/$number/requested_reviewers',
      ));

  /// 撤销评审请求。
  Future<void> removeRequestedReviewers(
    String fullName,
    int number,
    List<String> reviewers,
  ) =>
      client.send(GhRequest(
        path: '/repos/$fullName/pulls/$number/requested_reviewers',
        method: NetMethod.delete,
        body: <String, Object?>{'reviewers': reviewers},
        label: 'DELETE pulls/$number/requested_reviewers',
      ));

  /// 更新 PR 分支（把 base 合并进 head）。
  Future<Map<String, dynamic>> updatePullBranch(
    String fullName,
    int number, {
    String? expectedHeadSha,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/pulls/$number/update-branch',
      method: NetMethod.put,
      body: <String, Object?>{
        if (expectedHeadSha != null && expectedHeadSha.isNotEmpty)
          'expected_head_sha': expectedHeadSha,
      },
      label: 'PUT pulls/$number/update-branch',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }
}

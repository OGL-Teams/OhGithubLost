/// L2 中枢级 · GhApi 端点域：Issues（含 Labels / README）
///
/// PR/Gist/Actions 已各自拆到 `gh_api_pulls.dart` / `gh_api_gists.dart` /
/// `gh_api_actions.dart`——本文件只留 issue 评论、标签、锁、指派人、labels、readme。

part of '../gh_api.dart';

mixin GhApiIssuesMixin on GhApiBase {
  /// Issue 列表。默认返回**原始页**（含 GitHub 同时返回的 PR），以保住
  /// 分页语义：过滤会让返回数 < perPage，`PagedController` 会误判「已到底」
  /// 而截断后续页（1批A P1-1）。需要排除 PR 时传 [excludePulls] 或由界面
  /// 用 `_pagedBody(items: ...)` 过滤显示。
  Future<List<Map<String, dynamic>>> issues(
    String fullName, {
    String state = 'open',
    int perPage = 30,
    int page = 1,
    bool excludePulls = false,
  }) async {
    final List<Map<String, dynamic>> items = await client.getList(
      '/repos/$fullName/issues',
      query: <String, String>{
        'state': state,
        'per_page': '$perPage',
        'page': '$page',
        'filter': 'all',
      },
      label: 'GET issues',
    );
    if (!excludePulls) {
      return items;
    }
    return items
        .where((Map<String, dynamic> item) => !item.containsKey('pull_request'))
        .toList();
  }

  /// 单条 Issue 详情（`GET /repos/{o}/{r}/issues/{n}`）。
  ///
  /// 搜索 / 通知给出的可能只有定位字段（number），或精简对象；IssuePage
  /// 打开时必须拉一次详情再回填状态/标题/正文/标签/指派人/评论数。
  /// （PR 同样走这个接口，但合并/mergeable 另见 [pull]。）
  Future<Map<String, dynamic>?> issue(String fullName, int number) =>
      client.getObject(
        '/repos/$fullName/issues/$number',
        label: 'GET issues/$number',
      );

  /// 新建 Issue。
  Future<Map<String, dynamic>> createIssue(
    String fullName, {
    required String title,
    String? body,
    List<String> labels = const <String>[],
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/issues',
      method: NetMethod.post,
      body: <String, Object?>{
        'title': title,
        if (body != null) 'body': body,
        if (labels.isNotEmpty) 'labels': labels,
      },
      label: 'POST issues',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 更新 Issue（关闭 / 编辑）。
  Future<Map<String, dynamic>> updateIssue(
    String fullName,
    int number, {
    String? state,
    String? title,
    String? body,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/issues/$number',
      method: NetMethod.patch,
      body: <String, Object?>{
        if (state != null) 'state': state,
        if (title != null) 'title': title,
        if (body != null) 'body': body,
      },
      label: 'PATCH issues/$number',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// Issue 评论。
  Future<List<Map<String, dynamic>>> issueComments(
    String fullName,
    int number, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/issues/$number/comments',
        // ★ per_page 默认 30 会静默截断 >30 条的评论（头部计数仍按总数）。
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET issue comments',
      );

  /// 发表评论（Issue 与 PR **共用**同一端点）。
  ///
  /// GitHub 的 PR 也走 `issues/{number}/comments`，因此本方法对二者通用。
  Future<Map<String, dynamic>> createIssueComment(
    String fullName,
    int number, {
    required String body,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/issues/$number/comments',
      method: NetMethod.post,
      body: <String, Object?>{'body': body},
      label: 'POST issue comment',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 编辑评论（Issue 与 PR 共用同一端点）。
  Future<Map<String, dynamic>> updateIssueComment(
    String fullName,
    int commentId, {
    required String body,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/issues/comments/$commentId',
      method: NetMethod.patch,
      body: <String, Object?>{'body': body},
      label: 'PATCH issues/comments/$commentId',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 删除评论（Issue 与 PR 共用同一端点）。
  Future<void> deleteIssueComment(String fullName, int commentId) =>
      client.send(GhRequest(
        path: '/repos/$fullName/issues/comments/$commentId',
        method: NetMethod.delete,
        label: 'DELETE issues/comments/$commentId',
      ));

  /// 锁定讨论（GitHub 官方端点为 **PUT** `issues/lock`；用 PATCH 会 404）。
  Future<void> lockIssue(
    String fullName,
    int number, {
    String? lockReason,
  }) =>
      client
          .send(GhRequest(
            path: '/repos/$fullName/issues/$number/lock',
            method: NetMethod.put,
            body: <String, Object?>{
              if (lockReason != null && lockReason.isNotEmpty)
                'lock_reason': lockReason,
            },
            label: 'PUT issues/$number/lock',
          ))
          .then((_) {});

  /// 解锁讨论。
  Future<void> unlockIssue(String fullName, int number) =>
      client.send(GhRequest(
        path: '/repos/$fullName/issues/$number/lock',
        method: NetMethod.delete,
        label: 'DELETE issues/$number/lock',
      ));

  /// **全量替换** Issue 标签（PATCH 语义：传什么就是什么，删除项直接消失）。
  ///
  /// 传空列表 = 清空全部标签；调用方需基于当前标签算好目标集合再调用。
  Future<void> updateIssueLabels(
    String fullName,
    int number, {
    required List<String> labels,
  }) =>
      client
          .send(GhRequest(
            path: '/repos/$fullName/issues/$number',
            method: NetMethod.patch,
            body: <String, Object?>{'labels': labels},
            label: 'PATCH issues/$number labels',
          ))
          .then((_) {});

  /// **全量替换** Issue 指派人（PATCH `assignees` 语义同标签）。
  ///
  /// 传空列表 = 清空全部指派人；登录名必须是对仓库可指派者，否则 422。
  Future<void> updateIssueAssignees(
    String fullName,
    int number, {
    required List<String> assignees,
  }) =>
      client
          .send(GhRequest(
            path: '/repos/$fullName/issues/$number',
            method: NetMethod.patch,
            body: <String, Object?>{'assignees': assignees},
            label: 'PATCH issues/$number assignees',
          ))
          .then((_) {});

  /// 取任意 raw 文本（gist 的 `raw_url` 等）。
  ///
  /// ★ 安全：url 只能来自 GitHub 响应里的 raw 地址——这里做**主机白名单**
  ///   校验（`*.githubusercontent.com` / `raw.github.com` / `api.github.com`），
  ///   拒绝任意 URL 被当作请求目标；即便放行，`GhClient.send` 也只对与
  ///   API 基点同源的请求附 `authorization`（gist raw 主机拿不到令牌）。
  Future<String> rawText(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        (uri.hasPort && uri.port != 443) ||
        !_isRawAllowedHost(uri.host)) {
      throw GhNotFoundException(url, body: 'raw 文本地址不在允许的 GitHub 主机范围内');
    }
    final response = await client.send(
      GhRequest(path: url, label: 'GET raw'),
    );
    return response.body;
  }

  static bool _isRawAllowedHost(String host) {
    final String h = host.toLowerCase();
    return h == 'api.github.com' ||
        h == 'raw.github.com' ||
        h == 'githubusercontent.com' ||
        h.endsWith('.githubusercontent.com');
  }

  /// 读取仓库文件文本（走 `contents` 一致性缓存；文件不存在返回 null）。
  Future<String?> rawFileText(
    String fullName,
    String path, {
    String? branch,
  }) async {
    try {
      final GhContent? content =
          await this.content(fullName, path, branch: branch);
      return content?.text;
    } on GhNotFoundException {
      return null;
    }
  }

  /// 仓库标签列表。GET /repos/{fullName}/labels
  Future<List<Map<String, dynamic>>> labels(
    String fullName, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/labels',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET labels',
      );

  /// README（Markdown 原文）。
  ///
  /// 直接走 GitHub 的 `GET /repos/{o}/{r}/readme`：一次请求就能拿到仓库
  /// 实际的 README（含 `README.rst` 等），**不需要先探测 `README.md`**——
  /// 后者会让"没有 README 的仓库"每次白打一次 404。
  Future<String?> readme(String fullName, {String? branch}) async {
    try {
      final object = await client.getObject(
        '/repos/$fullName/readme',
        query: <String, String>{
          if (branch != null && branch.isNotEmpty) 'ref': branch,
        },
        label: 'GET readme',
      );
      final encoded =
          GhJson.str(object ?? const <String, dynamic>{}, 'content');
      return GhContent.decodeContent(
        encoded,
        GhJson.str(
          object ?? const <String, dynamic>{},
          'encoding',
          fallback: 'base64',
        ),
      );
    } on GhNotFoundException {
      return null;
    }
  }
}

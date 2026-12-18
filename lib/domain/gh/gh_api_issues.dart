/// L2 中枢级 · GhApi 端点域：Issues
///
/// 与本库 `gh_api.dart` 同一 library（`part`），因此可直接使用
/// [GhApiBase] 的保护字段（client / 缓存 / 辅助），不破坏封装。
part of 'gh_api.dart';

/// Issues 端点。
mixin GhApiIssuesMixin on GhApiBase {
  /// Issues 列表（不含 PR）。
  Future<List<Map<String, dynamic>>> issues(
    String fullName, {
    String state = 'open',
    int perPage = 30,
    int page = 1,
  }) =>
      client
          .getList(
            '/repos/$fullName/issues',
            query: <String, String>{
              'state': state,
              'per_page': '$perPage',
              'page': '$page',
              'filter': 'all',
            },
            label: 'GET issues',
          )
          .then((List<Map<String, dynamic>> items) => items
              .where((Map<String, dynamic> item) =>
                  !item.containsKey('pull_request'))
              .toList());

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
    int number,
  ) =>
      client.getList(
        '/repos/$fullName/issues/$number/comments',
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

  /// PR 列表。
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

  /// Gist 列表。
  Future<List<Map<String, dynamic>>> gists({
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/gists',
        query: <String, String>{
          'per_page': '$perPage',
          'page': '$page',
        },
        label: 'GET gists',
      );

  /// 单个 Gist（含文件内容；大文件可能被服务端截断）。
  Future<Map<String, dynamic>?> gist(String id) =>
      client.getObject('/gists/$id', label: 'GET gists/$id');

  /// 新建 Gist（`files`: 文件名 → 内容）。
  Future<Map<String, dynamic>> createGist({
    required Map<String, String> files,
    String? description,
    bool public = false,
  }) async {
    final response = await client.send(GhRequest(
      path: '/gists',
      method: NetMethod.post,
      body: <String, Object?>{
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
        'public': public,
        'files': <String, Object?>{
          for (final MapEntry<String, String> e in files.entries)
            e.key: <String, Object?>{'content': e.value},
        },
      },
      label: 'POST gists',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 更新 Gist。
  ///
  /// `files` 中值为 `null` 表示**删除该文件**（GitHub 的语义）。
  Future<Map<String, dynamic>> updateGist(
    String id, {
    String? description,
    Map<String, String?>? files,
  }) async {
    final response = await client.send(GhRequest(
      path: '/gists/$id',
      method: NetMethod.patch,
      body: <String, Object?>{
        if (description != null) 'description': description,
        if (files != null)
          'files': <String, Object?>{
            for (final MapEntry<String, String?> e in files.entries)
              e.key: e.value == null
                  ? null
                  : <String, Object?>{'content': e.value},
          },
      },
      label: 'PATCH gists/$id',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 删除 Gist。
  Future<void> deleteGist(String id) => client.send(GhRequest(
        path: '/gists/$id',
        method: NetMethod.delete,
        label: 'DELETE gists/$id',
      ));

  /// 读取任意纯文本 URL（Gist `raw_url`、原始文件等）。
  Future<String> rawText(String url) async {
    final response = await client.send(
      GhRequest(path: url, label: 'GET raw'),
    );
    return response.body;
  }

  /// Actions 运行列表。
  Future<List<Map<String, dynamic>>> workflowRuns(
    String fullName, {
    String? branch,
    int perPage = 20,
    int page = 1,
  }) async {
    final object = await client.getObject(
      '/repos/$fullName/actions/runs',
      query: <String, String>{
        'per_page': '$perPage',
        'page': '$page',
        if (branch != null && branch.isNotEmpty) 'branch': branch,
      },
      label: 'GET actions/runs',
    );
    final runs = object?['workflow_runs'];
    if (runs is! List) {
      return const <Map<String, dynamic>>[];
    }
    return runs
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .toList();
  }

  /// 仓库工作流列表（用于"手动触发"选择目标）。
  Future<List<Map<String, dynamic>>> workflows(String fullName) async {
    final object = await client.getObject(
      '/repos/$fullName/actions/workflows',
      query: const <String, String>{'per_page': '100'},
      label: 'GET actions/workflows',
    );
    final items = object?['workflows'];
    if (items is! List) {
      return const <Map<String, dynamic>>[];
    }
    return items
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .toList();
  }

  /// 读取仓库内一个文件的**原始文本**（用于解析工作流 YAML）。
  ///
  /// 走内容接口（`contents`），失败返回 `null`（调用方据此提示，不静默）。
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

  /// 手动触发工作流（`workflow_dispatch`）。
  ///
  /// [workflowIdOrFile] 可用工作流数字 ID，或文件名（如 `build.yml`）。
  /// GitHub 对**未声明 `workflow_dispatch`** 的工作流会返回 422。
  Future<void> dispatchWorkflow(
    String fullName, {
    required String workflowIdOrFile,
    required String ref,
    Map<String, String> inputs = const <String, String>{},
  }) =>
      client
          .send(GhRequest(
            path:
                '/repos/$fullName/actions/workflows/$workflowIdOrFile/dispatches',
            method: NetMethod.post,
            body: <String, Object?>{
              'ref': ref,
              if (inputs.isNotEmpty) 'inputs': inputs,
            },
            label: 'POST actions/workflows/$workflowIdOrFile/dispatches',
          ))
          .then((_) {});

  /// 单个 Actions 运行详情。
  Future<Map<String, dynamic>?> workflowRun(String fullName, int runId) =>
      client.getObject(
        '/repos/$fullName/actions/runs/$runId',
        label: 'GET actions/runs/$runId',
      );

  /// Actions 运行的作业列表（含步骤）。
  Future<List<Map<String, dynamic>>> workflowRunJobs(
    String fullName,
    int runId,
  ) async {
    final object = await client.getObject(
      '/repos/$fullName/actions/runs/$runId/jobs',
      query: const <String, String>{'per_page': '50'},
      label: 'GET actions/runs/$runId/jobs',
    );
    final jobs = object?['jobs'];
    if (jobs is! List) {
      return const <Map<String, dynamic>>[];
    }
    return jobs
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .toList();
  }

  /// 一次运行的日志压缩包地址（302 → zip；需带令牌请求）。
  ///
  /// 由域层服务 `IxActionLogs` 负责带令牌下载并解压（见 `domain/ix/ix_action_logs.dart`）。
  String workflowRunLogsUrl(String fullName, int runId) =>
      '${client.baseUrl}/repos/$fullName/actions/runs/$runId/logs';

  /// 默认 API 根（供域层服务拼日志地址）。
  String get apiBaseUrl => client.baseUrl;

  /// 一次运行的产物（artifacts）列表。
  Future<List<Map<String, dynamic>>> workflowRunArtifacts(
    String fullName,
    int runId,
  ) async {
    final object = await client.getObject(
      '/repos/$fullName/actions/runs/$runId/artifacts',
      query: const <String, String>{'per_page': '100'},
      label: 'GET actions/runs/$runId/artifacts',
    );
    final items = object?['artifacts'];
    if (items is! List) {
      return const <Map<String, dynamic>>[];
    }
    return items
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .toList();
  }

  /// 单个产物的下载地址（zip）。
  String artifactDownloadUrl(String fullName, int artifactId) =>
      '${client.baseUrl}/repos/$fullName/actions/artifacts/$artifactId/zip';

  /// 重新运行一次工作流（**写操作**）。
  Future<void> rerunWorkflowRun(String fullName, int runId) =>
      client.send(GhRequest(
        path: '/repos/$fullName/actions/runs/$runId/rerun',
        method: NetMethod.post,
        label: 'POST actions/runs/$runId/rerun',
      ));

  /// 取消一次运行中的工作流（**写操作**）。
  Future<void> cancelWorkflowRun(String fullName, int runId) =>
      client.send(GhRequest(
        path: '/repos/$fullName/actions/runs/$runId/cancel',
        method: NetMethod.post,
        label: 'POST actions/runs/$runId/cancel',
      ));

  /// 标签列表。
  Future<List<Map<String, dynamic>>> labels(String fullName) =>
      client.getList('/repos/$fullName/labels', label: 'GET labels');

  /// README（Markdown 原文）。
  ///
  /// 直接走 GitHub 的 `GET /repos/{o}/{r}/readme`：一次请求就能拿到仓库
  /// 实际的 README（含 `README.rst` 等），**不需要先探测 `README.md`**——
  /// 后者会让"没有 README 的仓库"每次白打一次 404。
  Future<String?> readme(String fullName) async {
    try {
      final object = await client.getObject(
        '/repos/$fullName/readme',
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

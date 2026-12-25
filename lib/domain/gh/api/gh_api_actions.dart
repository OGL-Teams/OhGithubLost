/// L2 中枢级 · GhApi 端点域：Actions（workflow runs / jobs / artifacts）
///
/// 从 `gh_api_issues.dart` 迁出（原处混在 issues 里）。

part of '../gh_api.dart';

mixin GhApiActionsMixin on GhApiBase {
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
}

/// L2 中枢级 · GhApi 端点域：Milestones（里程碑）
///
/// Issue 侧此前只能在 `issue_page` 只读展示 `milestone.title`，没有 CRUD。
/// 本 part 补齐里程碑列表/建/改/删 + 「追加/移除单个指派人」等 issue 侧缺口。
part of '../gh_api.dart';

/// Milestones 端点。
mixin GhApiMilestonesMixin on GhApiBase {
  /// 里程碑列表（`state`: open / closed / all）。
  Future<List<Map<String, dynamic>>> milestones(
    String fullName, {
    String state = 'open',
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/milestones',
        query: <String, String>{
          'state': state,
          'per_page': '$perPage',
          'page': '$page',
        },
        label: 'GET milestones',
      );

  /// 单个里程碑。
  Future<Map<String, dynamic>?> milestone(String fullName, int number) =>
      client.getObject(
        '/repos/$fullName/milestones/$number',
        label: 'GET milestones/$number',
      );

  /// 新建里程碑。
  Future<Map<String, dynamic>> createMilestone(
    String fullName, {
    required String title,
    String? description,
    String? dueOn,
    String? state,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/milestones',
      method: NetMethod.post,
      body: <String, Object?>{
        'title': title,
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
        if (dueOn != null && dueOn.isNotEmpty) 'due_on': dueOn,
        if (state != null && state.isNotEmpty) 'state': state,
      },
      label: 'POST milestones',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 更新里程碑（改标题/描述/截止日/状态）。
  Future<Map<String, dynamic>> updateMilestone(
    String fullName,
    int number, {
    String? title,
    String? description,
    String? dueOn,
    String? state,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/milestones/$number',
      method: NetMethod.patch,
      body: <String, Object?>{
        if (title != null) 'title': title,
        if (description != null) 'description': description,
        if (dueOn != null) 'due_on': dueOn,
        if (state != null) 'state': state,
      },
      label: 'PATCH milestones/$number',
    ));
    return response.jsonObject ?? const <String, dynamic>{};
  }

  /// 删除里程碑。
  Future<void> deleteMilestone(String fullName, int number) => client.send(
        GhRequest(
          path: '/repos/$fullName/milestones/$number',
          method: NetMethod.delete,
          label: 'DELETE milestones/$number',
        ),
      );

  /// 设置 issue 的里程碑（`PATCH issues/{n}` 的 `milestone` 字段；null 清除）。
  Future<void> setIssueMilestone(String fullName, int number, int? milestone) =>
      client.send(GhRequest(
        path: '/repos/$fullName/issues/$number',
        method: NetMethod.patch,
        body: <String, Object?>{'milestone': milestone},
        label: 'PATCH issues/$number milestone',
      ));

  /// 追加一名指派人（`POST issues/{n}/assignees`，不替换原名单）。
  Future<void> addIssueAssignees(
    String fullName,
    int number,
    List<String> assignees,
  ) =>
      client.send(GhRequest(
        path: '/repos/$fullName/issues/$number/assignees',
        method: NetMethod.post,
        body: <String, Object?>{'assignees': assignees},
        label: 'POST issues/$number/assignees',
      ));

  /// 移除一名指派人（`DELETE issues/{n}/assignees/{assignee}`）。
  Future<void> removeIssueAssignee(
    String fullName,
    int number,
    String assignee,
  ) =>
      client.send(GhRequest(
        path: '/repos/$fullName/issues/$number/assignees/$assignee',
        method: NetMethod.delete,
        label: 'DELETE issues/$number/assignees/$assignee',
      ));

  /// 可指派的候选人（`GET repos/{r}/assignees`；PR 与 issue 通用）。
  Future<List<Map<String, dynamic>>> assignees(
    String fullName, {
    int perPage = 100,
    int page = 1,
  }) =>
      client.getList(
        '/repos/$fullName/assignees',
        query: <String, String>{'per_page': '$perPage', 'page': '$page'},
        label: 'GET assignees',
      );
}

/// L2 中枢级 · GhApi 端点域：Checks / Statuses（CI 状态）
///
/// PR 页/Commit 页的「CI 红绿」徽标——只读，不改写任何数据。
part of 'gh_api.dart';

/// Checks 端点。
mixin GhApiChecksMixin on GhApiBase {
  /// 某 ref（commit sha / 分支）的 check-runs。
  ///
  /// 返回 `{total_count, check_runs: [...]}`；只看 `conclusion/status` 的调用方
  /// 可直接用 [checkSummaryForRef] 拿汇总。
  Future<Map<String, dynamic>?> checkRuns(String fullName, String ref) =>
      client.getObject(
        '/repos/$fullName/commits/$ref/check-runs',
        query: const <String, String>{'per_page': '100'},
        label: 'GET commits/$ref/check-runs',
      );

  /// 某 ref 的组合状态（`GET commits/{ref}/status`；老式 commit status）。
  Future<Map<String, dynamic>?> combinedStatus(String fullName, String ref) =>
      client.getObject(
        '/repos/$fullName/commits/$ref/status',
        label: 'GET commits/$ref/status',
      );

  /// CI 汇总：把 check-runs 折成 `{total, success, failure, pending}`。
  ///
  /// 失败/超时/取消都算 failure；queued/in_progress 算 pending；
  /// 没有 check-runs 时回退到 combined status（`state`: success/failure/pending）。
  Future<({int total, int success, int failure, int pending})>
      checkSummaryForRef(
    String fullName,
    String ref,
  ) async {
    final Map<String, dynamic>? runs = await checkRuns(fullName, ref);
    final List<Map<String, dynamic>> list = (runs?['check_runs'] is List)
        ? (runs!['check_runs'] as List)
            .whereType<Map<Object?, Object?>>()
            .map(Map<String, dynamic>.from)
            .toList()
        : const <Map<String, dynamic>>[];
    if (list.isEmpty) {
      final Map<String, dynamic>? status = await combinedStatus(fullName, ref);
      final String state = '${status?['state'] ?? ''}';
      switch (state) {
        case 'success':
          return (total: 1, success: 1, failure: 0, pending: 0);
        case 'failure':
        case 'error':
          return (total: 1, success: 0, failure: 1, pending: 0);
        case 'pending':
          return (total: 1, success: 0, failure: 0, pending: 1);
        default:
          return (total: 0, success: 0, failure: 0, pending: 0);
      }
    }
    int success = 0, failure = 0, pending = 0;
    for (final Map<String, dynamic> run in list) {
      final String status = '${run['status'] ?? ''}';
      final String conclusion = '${run['conclusion'] ?? ''}';
      if (status != 'completed' || conclusion.isEmpty) {
        pending++;
      } else if (conclusion == 'success' ||
          conclusion == 'neutral' ||
          conclusion == 'skipped') {
        success++;
      } else {
        failure++;
      }
    }
    return (
      total: list.length,
      success: success,
      failure: failure,
      pending: pending,
    );
  }
}

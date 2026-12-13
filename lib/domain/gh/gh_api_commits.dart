/// L2 中枢级 · GhApi 端点域：Commits
///
/// 与本库 `gh_api.dart` 同一 library（`part`），因此可直接使用
/// [GhApiBase] 的保护字段（client / 缓存 / 辅助），不破坏封装。
part of 'gh_api.dart';

/// Commits 端点。
mixin GhApiCommitsMixin on GhApiBase {
  /// 提交历史。
  Future<List<GhCommit>> commits(
    String fullName, {
    String? path,
    String? branch,
    int perPage = 50,
    int page = 1,
  }) async {
    try {
      final list = await client.getList(
        '/repos/$fullName/commits',
        query: <String, String>{
          'per_page': '$perPage',
          'page': '$page',
          if (path != null && path.isNotEmpty) 'path': path,
          if (branch != null && branch.isNotEmpty) 'sha': branch,
        },
        label: 'GET commits',
      );
      return list.map(GhCommit.fromJson).toList();
    } on GhNotFoundException {
      return const <GhCommit>[];
    } on GhAuthException catch (error) {
      // 空仓库 / 分支不存在 ⇒ "没有提交"，不是失败。
      if (_isAbsentStatus(error.statusCode)) {
        return const <GhCommit>[];
      }
      rethrow;
    }
  }

  /// 两个引用之间的差异（返回 `files` 数组）。
  Future<List<Map<String, dynamic>>> compare(
    String fullName,
    String base,
    String head,
  ) async {
    final object = await client.getObject(
      '/repos/$fullName/compare/$base...$head',
      label: 'GET compare',
    );
    final files = object?['files'];
    if (files is! List) {
      return const <Map<String, dynamic>>[];
    }
    return files
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .toList();
  }
}

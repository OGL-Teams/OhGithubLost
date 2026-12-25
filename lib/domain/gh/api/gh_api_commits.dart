/// L2 中枢级 · GhApi 端点域：Commits
///
/// 与本库 `gh_api.dart` 同一 library（`part`），因此可直接使用
/// [GhApiBase] 的保护字段（client / 缓存 / 辅助），不破坏封装。
part of '../gh_api.dart';

/// Commits 端点。
mixin GhApiCommitsMixin on GhApiBase {
  /// GitHub 空仓库报错：`409 {"message":"Git Repository is empty."}`。
  /// 只有它当作「没有提交」；其它 404/422 照常上抛（分支写错等要可见）。
  bool _isEmptyRepoError(GhAuthException error) =>
      (error.statusCode == 409 || error.statusCode == 422) &&
      error.message.toLowerCase().contains('empty');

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
    } on GhAuthException catch (error) {
      // 只把**空仓库**（GitHub 409 `Git Repository is empty.`）折成空列表。
      // ★ 此前把 404/409/422 一律折空：分支名写错 / sha 不存在（422
      //   `No commit found for SHA`）会伪装成「仓库没有提交」，与文件页
      //   同场景报错的口径自相矛盾。
      if (_isEmptyRepoError(error)) {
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
      '/repos/$fullName/compare/${Uri.encodeComponent(base)}...${Uri.encodeComponent(head)}',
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

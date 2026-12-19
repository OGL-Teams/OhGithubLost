/// L2 中枢级 · GhApi 端点域：Gists
///
/// 从 `gh_api_issues.dart` 迁出（原处混在 issues 里）。

part of 'gh_api.dart';

mixin GhApiGistsMixin on GhApiBase {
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
}

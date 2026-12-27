/// L2 中枢级 · GhApi 端点域：Releases
///
/// 与本库 `gh_api.dart` 同一 library（`part`），因此可直接使用
/// [GhApiBase] 的保护字段（client / 缓存 / 辅助），不破坏封装。
part of '../gh_api.dart';

/// Releases 端点。
mixin GhApiReleasesMixin on GhApiBase {
  /// 发布列表。
  Future<List<GhRelease>> releases(
    String fullName, {
    int perPage = 30,
    int page = 1,
  }) async {
    final list = await client.getList(
      '/repos/$fullName/releases',
      query: <String, String>{'per_page': '$perPage', 'page': '$page'},
      label: 'GET releases',
    );
    return list.map(GhRelease.fromJson).toList();
  }

  /// 按 tag 取单个发布（`GET /repos/{owner}/{repo}/releases/tags/{tag}`）。
  ///
  /// ★ 批2C #3：发布详情页此前"刷新"只取列表第 1 页（per_page=30）再按 tag
  ///   查找，不属于前 30 条的发布永远刷不到任何更新，而且界面无任何提示。
  ///   单 tag 端点一次命中，与发布在列表中的位置无关。
  Future<GhRelease?> releaseByTag(String fullName, String tag) async {
    final response = await client.getObject(
      '/repos/$fullName/releases/tags/${Uri.encodeComponent(tag)}',
      label: 'GET release by tag',
    );
    if (response == null) {
      return null;
    }
    return GhRelease.fromJson(response);
  }

  /// 创建发布。
  Future<GhRelease> createRelease(
    String fullName, {
    required String tagName,
    String? name,
    String? body,
    bool prerelease = false,
    bool draft = false,
    String? targetCommitish,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/releases',
      method: NetMethod.post,
      body: <String, Object?>{
        'tag_name': tagName,
        if (name != null) 'name': name,
        if (body != null) 'body': body,
        'prerelease': prerelease,
        'draft': draft,
        if (targetCommitish != null) 'target_commitish': targetCommitish,
      },
      label: 'POST releases',
    ));
    return GhRelease.fromJson(
      response.jsonObject ?? const <String, dynamic>{},
    );
  }

  /// 删除发布。
  Future<void> deleteRelease(String fullName, int releaseId) => client
      .send(GhRequest(
        path: '/repos/$fullName/releases/$releaseId',
        method: NetMethod.delete,
        label: 'DELETE release($releaseId)',
      ))
      .then((_) {});

  /// 更新发布（标题 / 说明 / 草稿 / 预发布 / 标签）。
  Future<GhRelease> updateRelease(
    String fullName,
    int releaseId, {
    String? tagName,
    String? name,
    String? body,
    bool? draft,
    bool? prerelease,
  }) async {
    final response = await client.send(GhRequest(
      path: '/repos/$fullName/releases/$releaseId',
      method: NetMethod.patch,
      body: <String, Object?>{
        if (tagName != null) 'tag_name': tagName,
        if (name != null) 'name': name,
        if (body != null) 'body': body,
        if (draft != null) 'draft': draft,
        if (prerelease != null) 'prerelease': prerelease,
      },
      label: 'PATCH release($releaseId)',
    ));
    return GhRelease.fromJson(response.jsonObject ?? const <String, dynamic>{});
  }
}

/// L2 中枢级 · GhApi 端点域：Pages
///
/// 由 `gh_api.dart` 以 `part` 引入，共享 [GhApi] 的客户端 / 缓存 / 辅助。
part of 'gh_api.dart';

/// Pages 端点：以 extension 拆分，避免 GhApi 单文件无限膨胀。
extension GhApiPages on GhApi {
  /// 查询 Pages 状态（未启用返回 `null`）。
  Future<Map<String, dynamic>?> pagesInfo(String fullName) async {
    try {
      return await client.getObject(
        '/repos/$fullName/pages',
        label: 'GET pages',
      );
    } on GhNotFoundException {
      return null;
    }
  }

  /// 启用 Pages。
  ///
  /// [branch] 为空（或未给）时使用仓库的**实际默认分支**——绝不猜 `main`。
  Future<void> enablePages(
    String fullName, {
    String? branch,
    String path = '/',
  }) async {
    final target = (branch == null || branch.isEmpty)
        ? await _defaultBranchOf(fullName)
        : branch;
    if (target.isEmpty) {
      throw GhAuthException(
        '无法确定 Pages 的源分支（仓库详情未返回 default_branch），请稍后重试或先补齐仓库信息',
      );
    }
    await client
        .send(GhRequest(
          path: '/repos/$fullName/pages',
          method: NetMethod.post,
          body: <String, Object?>{
            'source': <String, Object?>{'branch': target, 'path': path},
          },
          label: 'POST pages',
        ))
        .then((_) {});
  }

  /// 关闭 Pages。
  Future<void> disablePages(String fullName) => client
      .send(GhRequest(
        path: '/repos/$fullName/pages',
        method: NetMethod.delete,
        label: 'DELETE pages',
      ))
      .then((_) {});

  /// 读 CNAME。
  Future<String?> readCname(String fullName) async {
    final content = await this.content(fullName, 'CNAME');
    return content?.text?.trim();
  }

  /// 写 CNAME（自定义域名）。
  Future<void> writeCname(
    String fullName,
    String domain, {
    required String baseSha,
  }) =>
      putContent(
        fullName,
        'CNAME',
        content: '$domain\n',
        message: 'chore: configure custom domain',
        baseSha: baseSha,
      );
}

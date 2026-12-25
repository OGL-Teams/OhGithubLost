/// L2 中枢级 · GhApi 的 `CacheRemote` 实现（底座一致性引擎 D1–D9 的端点面）。
///
/// 从 `gh_api.dart` 主文件拆出：主文件只留共享骨架（`GhApiBase`），
/// 一致性引擎这一组读写放在独立 `part`，改缓存语义时不必翻整个 API 文件。
part of '../gh_api.dart';

/// `CacheRemote` 实现（给底座一致性引擎用）：read / write / delete。
mixin GhApiCacheRemoteMixin on GhApiBase {
  // ───────────────────────── ★ CacheRemote 实现 ─────────────────────────

  /// 读取远端文档（给一致性引擎用）。
  ///
  /// 大文件（>1 MB）会经 Blobs API 补齐内容——**绝不返回"空内容"当成功**。
  @override
  Future<RemoteDocument?> read(CacheKey key) async {
    final repo = key.scope.repo;
    final branch = key.scope.branch;
    final String path = key.path;
    String body;
    try {
      final response = await client.send(GhRequest(
        path: '/repos/$repo/contents/${_ghPath(path)}',
        query: <String, String>{
          if (branch.isNotEmpty) 'ref': branch,
        },
        label: 'GET contents/$path',
      ));
      body = response.body;
    } on GhNotFoundException {
      // 404 在 GitHub Contents API 的语义就是「该路径在此 ref 下不存在」；
      // 权限不足返回 403（会经下面的 GhAuthException 原样上抛）。
      return null;
    } on GhAuthException {
      // ★ B2-A-05 P0：409/422 属冲突态、401/403 属权限态，
      //   **绝不能折成 null**。D1 用 `latest == null` 判"远端不存在"并
      //   放行无基线 PUT（不带 sha），而 GitHub 对已存在路径的无 sha PUT
      //   是覆盖更新——读不确定时放行 = 静默覆盖远端已有文件。
      //   原样上抛，由 D6 折成可见失败结果（不吞、不误判新建）。
      rethrow;
    }

    // 目录：Contents API 返回数组 → 用 `dir:` 标记，把整份列表 JSON 缓存起来。
    final String probe = body.trimLeft();
    if (probe.startsWith('[')) {
      final String marker =
          '$GhApiBase._dirShaPrefix${sha1.convert(utf8.encode(body))}';
      return RemoteDocument(content: body, sha: marker);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on Object catch (error) {
      // ★ B2-A-05：截断/非 JSON 响应体不是"远端不存在"，是读失败。
      throw GhAuthException('目录/内容响应解析失败：$error', statusCode: 200);
    }
    if (decoded is! Map) {
      throw const GhAuthException('内容响应不是对象（可能被代理改写）', statusCode: 200);
    }
    final parsed = GhContent.fromJson(Map<String, dynamic>.from(decoded));
    var text = parsed.text;
    // Contents API 对 >1 MB 的文件会省略 content（且不报错），
    // 这里显式改走 Blobs API —— 否则会"静默拿到空内容"。
    final oversized = parsed.size > GhApiBase._contentSizeLimit;
    if (text == null && (parsed.isTooLarge || oversized)) {
      try {
        text = await blobText(repo, parsed.sha);
      } on GhNotFoundException {
        text = null; // Blobs 也拿不到：如实当作读不到，不编内容。
      }
    }
    if (text == null) {
      // ★ 空文件（GitHub 返回 content==""、size==0）是真实存在的文件：
      //   内容就是空串——必须与"拿不到内容"区分，否则写链路把它当
      //   "远端不存在"，空文件的合法保存走错分支。
      if (!parsed.isDirectory && parsed.size == 0 && parsed.sha.isNotEmpty) {
        text = '';
      } else {
        // ★ B2-A-05 P0：内容读不到 ≠ 远端不存在。折成 null 会让 D1 放行
        //   无基线 PUT 覆盖已有文件；必须抛，由 D6 折成可见失败结果。
        throw const GhAuthException(
          '远端文件存在但内容不可读（Blobs 回退失败或响应被截断）；'
          '为防覆盖已阻止写入',
          statusCode: 200,
        );
      }
    }
    return RemoteDocument(content: text, sha: parsed.sha);
  }

  /// 按期望 sha 写入（给一致性引擎用）。
  ///
  /// 409/422 会被翻译成 [RemoteConflictException]，交由 D2/D3 处理。
  @override
  Future<RemoteDocument> write(
    CacheKey key,
    String content, {
    required String message,
    String? expectedSha,
  }) async {
    final repo = key.scope.repo;
    final branch = key.scope.branch;
    final written = await putContent(
      repo,
      key.path,
      content: content,
      message: message,
      baseSha: expectedSha,
      branch: branch,
    );
    return RemoteDocument(content: content, sha: written.sha);
  }

  /// 按期望 sha 删除（给一致性引擎用）。
  @override
  Future<void> delete(
    CacheKey key, {
    required String message,
    required String expectedSha,
  }) =>
      deleteContent(
        key.scope.repo,
        key.path,
        message: message,
        baseSha: expectedSha,
        branch: key.scope.branch,
      );
}

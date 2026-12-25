/// L2 中枢级 · GhApi 端点域：Drafts
///
/// 与本库 `gh_api.dart` 同一 library（`part`），因此可直接使用
/// [GhApiBase] 的保护字段（client / 缓存 / 辅助），不破坏封装。
part of '../gh_api.dart';

/// Drafts 端点。
mixin GhApiDraftsMixin on GhApiBase {
  /// 列出**当前账号**的本机草稿（草稿箱数据源 / 角标）。
  ///
  /// ★ 草稿键里带 accountId（多账号隔离）：不过滤会把上一账号未提交的正文
  ///   显示给当前账号（切号后草稿箱串号），也与 [clearAccountDrafts] 的
  ///   「草稿是用户数据、按账号隔离」语义一致。
  Future<List<GhDraft>> drafts() async {
    final store = _cache?.drafts;
    if (store == null) {
      return const <GhDraft>[];
    }
    String want = 'guest';
    try {
      final String? id = await _accountIdProvider?.call();
      if (id != null && id.isNotEmpty) {
        want = id;
      }
    } catch (_) {
      want = 'guest';
    }
    final all = await store.all();
    return <GhDraft>[
      for (final record in all)
        if (record.key.scope.accountId == want)
          GhDraft(
            repo: record.key.scope.repo,
            branch: record.key.scope.branch,
            path: record.key.path,
            content: record.content,
            revision: record.revision,
            updatedAt: record.updatedAt,
          ),
    ];
  }

  /// 草稿数量（角标数据源）。
  Future<int> draftCount() async => (await drafts()).length;

  /// 读取某文件的草稿内容（无草稿返回 `null`）。
  ///
  /// 键与写入路径完全一致（同一账号 / 仓库 / 分支 / 路径），
  /// 因此编辑器保存的草稿能被草稿箱与"重新进入"读到。
  Future<GhDraftRecord?> loadDraftRecord(
    String fullName,
    String path, {
    String? branch,
  }) async {
    final key = await _cacheKeyFor(fullName, path, branch);
    final cache = _cache;
    if (key == null || cache == null) {
      return null;
    }
    final DraftSnapshot? snapshot = await cache.loadDraftSnapshot(key);
    if (snapshot == null) {
      return null;
    }
    return GhDraftRecord(content: snapshot.content, baseSha: snapshot.baseSha);
  }

  /// 兼容只读取正文的调用方。
  Future<String?> loadDraft(
    String fullName,
    String path, {
    String? branch,
  }) async =>
      (await loadDraftRecord(fullName, path, branch: branch))?.content;

  /// 保存草稿（编辑器防抖调用）。
  Future<void> saveDraft(
    String fullName,
    String path,
    String content, {
    String? branch,
    String? baseSha,
  }) async {
    final key = await _cacheKeyFor(fullName, path, branch);
    final store = _cache?.drafts;
    if (key == null || store == null) {
      return;
    }
    await store.save(key, content, baseSha: baseSha);
  }

  /// 清空**指定账号**的草稿（移除该账号时调用）。
  ///
  /// ★ 只清这一个账号：此前 `clearAllDrafts()` 会清空全部账号的草稿，而
  ///   切号也会调到它 —— 切换账号等于把**所有人的草稿删光**（数据丢失）。
  ///   草稿是用户数据，不是缓存。
  Future<int> clearAccountDrafts(String accountId) async {
    final store = _cache?.drafts;
    if (store == null) {
      return 0;
    }
    return store.clearAccount(accountId);
  }

  /// 丢弃某文件的草稿（提交成功后缓存引擎也会自动清理）。
  Future<void> discardDraft(
    String fullName,
    String path, {
    String? branch,
  }) async {
    final key = await _cacheKeyFor(fullName, path, branch);
    final store = _cache?.drafts;
    if (key == null || store == null) {
      return;
    }
    await store.discard(key);
  }
}

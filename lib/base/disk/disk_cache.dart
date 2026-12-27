/// L1 底座级 · 硬盘逻辑：缓存一致性引擎（七道防线 D1–D7 + 完整性 + 有界淘汰）。
///
/// 这是全项目**最危险**的一段代码：它决定了用户的代码会不会被悄悄覆盖。
/// 因此这里的每一条规则都对应 `docs/CONSISTENCY.md` 的一道防线，
/// 并且**不提供任何"绕过"开关**——想绕过必须显式传 `force` / `dangerous`
/// **且**经过二次确认，且全程留痕。
///
/// | 防线 | 含义 | 落点 |
/// | --- | --- | --- |
/// | D1 | 写前必读 | 缺少 `baseSha` 直接拒绝（`requiresRead`） |
/// | D2 | SHA 乐观锁 | `baseSha != 远端 sha` ⇒ `staleSha` |
/// | D3 | 409/422 冲突重试 | 仅在提供 `rebase` 时按上限重试，否则上报 |
/// | D4 | 本地写队列串行化 | 逐键互斥，**读写一并纳入** |
/// | D5 | 写后失效 + 回读 | 回读带少量重试；仍不一致即 `verificationFailed` |
/// | D6 | 失败可感知 | 一切失败都**返回结果 + 记审计**，绝不外抛 |
/// | D7 | 危险操作二次确认 | `dangerous` **或** `force` 未确认 ⇒ `needsConfirmation` |
///
/// 除七道防线外，本文件还负责三件"数据无价"的前提：
/// 1. **完整性**：索引保存内容长度与 SHA-256，读取时校验，损坏即丢弃；
/// 2. **有界**：支持 TTL 与条目上限，并提供 [RepositoryCache.prune] / [RepositoryCache.purge]；
/// 3. **审计**：诊断中枢可绑定（[RepositoryCache.attachDiagnostics]），D6 不落空。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, kIsWeb;

import '../../kernel/contract/consistency_cache.dart';
import '../../kernel/diagnostics.dart';
import './draft/disk_draft.dart';
import './draft/draft_adapter.dart';
import 'disk_journal.dart';
import 'disk_store.dart';
import 'disk_types.dart';

// ★ 单一事实源：`CacheRemote` 已上提到 L0 契约，转发导出保持既有引用。
export '../../kernel/contract/consistency_cache.dart' show CacheRemote;

/// ★ 批 11 层级倒置：`CacheRemote` 已上提到 L0 契约
///   （`kernel/contract/consistency_cache.dart`）。这里转发导出，
///   底座内部与既有引用无需改动；`GhApi`（L2）直接依赖契约。
/// 未绑定远端时的占位实现（启动早期 / 纯离线）。
///
/// 有意让它**抛异常而不是静默成功**——静默成功等于把用户数据丢掉。
class UnavailableCacheRemote implements CacheRemote {
  /// 创建占位实现。
  const UnavailableCacheRemote();

  @override
  Future<RemoteDocument?> read(CacheKey key) async =>
      throw StateError('缓存远端未绑定（等待 API 中枢注入）');

  @override
  Future<RemoteDocument> write(
    CacheKey key,
    String content, {
    required String message,
    String? expectedSha,
  }) async =>
      throw StateError('缓存远端未绑定（等待 API 中枢注入）');

  @override
  Future<void> delete(
    CacheKey key, {
    required String message,
    required String expectedSha,
  }) async =>
      throw StateError('缓存远端未绑定（等待 API 中枢注入）');
}

/// 逐键互斥：保证**同一目标**的读写按提交顺序串行执行（D4）。
///
/// 为什么读也要进来：写已落远端、本地尚未刷新时，一次并发读会把
/// **旧内容写回本地**，本地版本随之倒退。看起来只是"显示旧了"，
/// 但它会成为下一次写的基线来源——所以必须同锁串行。
class _KeyedMutex {
  final Map<String, Future<void>> _tails = <String, Future<void>>{};

  /// 前序任务失败时的留痕回调（由宿主注入；`null` = 不记录）。
  ///
  /// swallow 前序失败是**有意的**（保证本任务仍执行），但完全静默会让
  /// 「为什么这次写没生效」无从排查。
  void Function(String key, Object error)? onPreviousFailed;

  Future<T> run<T>(String key, Future<T> Function() action) async {
    final previous = _tails[key] ?? Future<void>.value();
    final completer = Completer<void>();
    _tails[key] = completer.future;
    try {
      await previous;
    } catch (error) {
      onPreviousFailed?.call(key, error);
    }
    try {
      return await action();
    } finally {
      completer.complete();
      if (identical(_tails[key], completer.future)) {
        _tails.remove(key);
      }
    }
  }

  /// 当前仍在排队的键数量（诊断用）。
  int get pendingKeys => _tails.length;
}

/// 本地索引元数据（用于淘汰扫描）。
typedef _LocalMeta = ({String encoded, DateTime fetchedAt});

/// 仓库缓存（一致性引擎）。
class RepositoryCache implements ConsistencyCache {
  /// 创建缓存。
  ///
  /// [defaultMaxAge] 为条目存活时长（`<= Duration.zero` 表示不设 TTL）；
  /// [defaultMaxEntries] 为条目上限（`<= 0` 表示不设上限）；
  /// [readbackAttempts] 为 D5 回读校验的尝试次数（抵御读路径的瞬时陈旧）。
  RepositoryCache({
    CacheRemote? remote,
    DiskKv? index,
    DiskFileStore? blobs,
    KernelDiagnostics? diagnostics,
    this.maxConflictRetries = 2,
    this.defaultMaxEntries = 512,
    this.defaultMaxAge = const Duration(days: 30),
    this.readbackAttempts = 1,
    this.readbackDelay = const Duration(milliseconds: 150),
  })  : _remote = remote ?? const UnavailableCacheRemote(),
        _index = index ?? InMemoryKv(),
        _blobs = blobs ?? InMemoryFileStore(),
        _diagnostics = diagnostics ?? KernelDiagnostics();

  static const String _indexPrefix = 'ogl.cache.meta.';
  static const String _blobPrefix = 'cache/';

  final DiskKv _index;
  final DiskFileStore _blobs;

  /// D3 冲突重试上限。
  final int maxConflictRetries;

  /// 条目数量上限。
  final int defaultMaxEntries;

  /// 条目存活时长。
  final Duration defaultMaxAge;

  /// D5 回读校验尝试次数。
  final int readbackAttempts;

  /// D5 回读重试间隔。
  final Duration readbackDelay;

  KernelDiagnostics _diagnostics;
  CacheRemote _remote;
  WriteJournal? _journal;
  DraftStore? _drafts;
  int _revision = 0;

  /// ★ B2-C-11：`prune()` 此前在 lib/ 内零调用，512 上限/30 天 TTL
  ///   只是"能力"，运行时缓存无界增长。按写入次数与时间间隔节流触发。
  int _writesSincePrune = 0;
  DateTime _lastPruneAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _pruneInFlight = false;

  /// 绑定提交日志（D8：写前落盘，崩溃可恢复）。
  void attachJournal(WriteJournal journal) {
    _journal = journal;
  }

  /// 绑定草稿仓库（D9：提交成功后自动清草稿）。
  void attachDrafts(DraftStore drafts) {
    _drafts = drafts;
    _draftsAdapter = null;
  }

  /// 当前提交日志（未绑定为 `null`）。
  WriteJournal? get journal => _journal;

  /// 读取一条草稿的编辑态快照（正文 + 基线）。
  ///
  /// 逻辑层通过它拿到草稿，而不必知道底座 `DraftRecord` 的实现类型。
  @override
  Future<DraftSnapshot?> loadDraftSnapshot(CacheKey key) async {
    final DraftRecord? record = await _drafts?.load(key);
    if (record == null) {
      return null;
    }
    return DraftSnapshot(content: record.content, baseSha: record.baseSha);
  }

  /// 当前草稿仓库（未绑定为 `null`）。
  ///
  /// ★ 批 11：对外只暴露 L0 契约 `DraftRepository`，L2 不再认识
  ///   `DraftStore` / `DraftRecord` 等底座实现类型。
  @override
  DraftRepository? get drafts {
    final DraftStore? store = _drafts;
    if (store == null) {
      return null;
    }
    return _draftsAdapter ??= DraftRepositoryAdapter(store);
  }

  DraftRepositoryAdapter? _draftsAdapter;

  /// 草稿变更通知（未接线时返回永不通知的占位）。
  @override
  Listenable get draftsChanged => _drafts ?? _neverNotifier;

  static final ChangeNotifier _neverNotifier = ChangeNotifier();

  /// 绑定诊断中枢（装配阶段调用）。
  ///
  /// 不绑定也"能用"，但 D6 的审计链会断——数据事故后无从追溯。
  void attachDiagnostics(KernelDiagnostics diagnostics) {
    _diagnostics = diagnostics;
  }

  /// 绑定远端实现（API 中枢在装配阶段调用）。
  void bindRemote(CacheRemote remote) {
    _remote = remote;
  }

  /// 当前远端实现。
  CacheRemote get remote => _remote;

  /// 读取：优先本地（未过期），缺失 / 过期 / 强制刷新时回源。
  ///
  /// [maxAge] 覆盖默认 TTL：调用方可为"变化快的浏览数据"设更短的有效期
  /// （例如目录列表 1 分钟），而不用改全局默认。
  ///
  /// **永不同步抛出**：失败以 Future 异常形式返回（非法键则抛
  /// [CacheScopeException] / [CacheKeyException]），调用方可统一 try/catch。
  @override
  Future<CacheEntry?> read(
    CacheKey key, {
    bool refresh = false,
    Duration? maxAge,
  }) async {
    _ensureKey(key);
    _wireMutexDiagnostics();
    return _mutex.run(
      key.encode(),
      () => _readLocked(key, refresh: refresh, maxAge: maxAge),
    );
  }

  /// 写入：完整走 D1–D7。
  ///
  /// **永不外抛**（除非法键这一编程错误外）：一切失败都体现在
  /// [WriteOutcome.conflict] 与 [WriteOutcome.detail] 上。
  ///
  /// [recordJournal] 为 `false` 时**不写提交日志**——仅供
  /// [replayPending] 使用（它自己负责原记录的收尾，避免重复入队）。
  @override
  Future<WriteOutcome> write(
    WriteIntent intent, {
    bool confirmed = false,
    bool recordJournal = true,
  }) async {
    _ensureKey(intent.key);
    return _mutex.run(intent.key.encode(), () async {
      try {
        return await _writeLocked(
          intent,
          confirmed: confirmed,
          recordJournal: recordJournal,
        );
      } on CacheScopeException {
        rethrow;
      } on CacheKeyException {
        rethrow;
      } catch (error) {
        // D6：任何非预期异常（网络 / 磁盘 / 解析）都必须变成可感知的失败结果。
        // D8：队列里那条 pending 要同步标注，否则 UI 的"待同步"会失真。
        const detail = '写入异常终止';
        // ★ 承诺「永不外抛」：磁盘满 / KV 不可写时 catch 里的 journal 与
        //   _fail 也会二次抛（同一个根因）→ 直接把异常穿透到 UI。
        // 重放（recordJournal:false）由 replayPending 自己按结果收尾，
        // 这里再 failByKey 会与 journal.fail 双重计数（3 次就 abandon）。
        if (recordJournal) {
          try {
            await _journal?.failByKey(intent.key, '$detail：$error');
          } catch (_) {/* 失败记账失败不影响主流程 */}
        }
        try {
          return await _fail(
            intent,
            WriteConflict.server,
            '$detail：$error',
            code: 'OGL-CONS-206',
          );
        } catch (_) {
          return WriteOutcome.failure(
            WriteConflict.server,
            detail: '$detail：$error',
          );
        }
      }
    });
  }

  /// 仅失效本地缓存（D5 的"写后失效"也可独立调用）。
  @override
  Future<void> invalidate(CacheKey key) async {
    _ensureKey(key);
    return _mutex.run(key.encode(), () => _evictEncoded(key.encode()));
  }

  /// ★ 审计 b1b #1：整体失效本地缓存（只读刷新 / 切号），
  ///   避免调用方只能靠有界 `_trackedKeys` 逐条 invalidate 而漏掉早期 key。
  @override
  Future<int> clearAll() => purge();

  /// 删除（**危险操作**）：完整走 D1 / D2 / D7。
  ///
  /// 为什么**不入提交日志**：日志记录会被 [replayPending] 还原成 [WriteIntent]
  /// 重放，而删除无法用 WriteIntent 表达——强行入队，重放会把它当成"写入空内容"，
  /// 反而制造数据事故。因此删除只做**在线加锁**，失败如实返回、由用户重试。
  @override
  Future<WriteOutcome> delete(
    CacheKey key, {
    required String message,
    required String baseSha,
    bool confirmed = false,
  }) async {
    _ensureKey(key);
    return _mutex.run(key.encode(), () async {
      final WriteIntent intent = WriteIntent(
        key: key,
        content: '',
        message: message,
        baseSha: baseSha,
        dangerous: true,
      );
      // D7：危险操作必须二次确认。
      if (!confirmed) {
        return _fail(
          intent,
          WriteConflict.needsConfirmation,
          '删除属于危险操作，需二次确认（D7）',
          code: 'OGL-CONS-208',
        );
      }
      try {
        // D1/D2：删除前确认目标仍在，且基线未过期。
        final RemoteDocument? latest = await _remote.read(key);
        if (latest == null) {
          return await _fail(
            intent,
            WriteConflict.notFound,
            '目标已不存在（可能已被删除）',
            code: 'OGL-CONS-210',
          );
        }
        if (latest.sha != baseSha) {
          return await _fail(
            intent,
            WriteConflict.staleSha,
            '本地基线已过期：期望 ${shortSha(baseSha)}，'
            '远端 ${shortSha(latest.sha)}（D2）',
            sha: latest.sha,
            baseSha: baseSha,
            threeWay: ConflictThreeWay(
              local: '',
              base: null,
              remote: latest.content,
            ),
            code: 'OGL-CONS-202',
          );
        }
        await _remote.delete(key, message: message, expectedSha: baseSha);
        // 远端已删除成功：本地失效失败只告警，不得把成功删改判为「异常终止」。
        try {
          await _evictEncoded(key.encode());
        } catch (error) {
          _diagnostics.warn(
            'CACHE',
            '删除成功但本地条目失效失败：$error',
            code: 'OGL-CONS-005-ERR',
            data: <String, Object?>{'key': key.encode()},
          );
        }
        _diagnostics.info(
          'CACHE',
          '删除成功',
          code: 'OGL-CONS-005',
          data: <String, Object?>{
            'key': key.encode(),
            'sha': shortSha(baseSha),
          },
        );
        return WriteOutcome(
          ok: true,
          conflict: WriteConflict.none,
          baseSha: baseSha,
        );
      } on RemoteConflictException catch (error) {
        return _fail(
          intent,
          _classify(error),
          '远端冲突未解决（HTTP ${error.statusCode}）',
          sha: error.currentSha,
          baseSha: baseSha,
          code: 'OGL-CONS-203',
        );
      } catch (error) {
        return _fail(
          intent,
          WriteConflict.server,
          '删除异常终止：$error',
          code: 'OGL-CONS-206',
        );
      }
    });
  }

  /// 本地有效条目数（诊断）。
  Future<int> localCount() async {
    final metas = await _scanMetas();
    return metas.length;
  }

  /// 按上限与 TTL 淘汰本地缓存，返回清理条目数。
  ///
  /// **磁盘是有界的**。没有淘汰策略的缓存，最终会写满磁盘，
  /// 之后连"保存用户刚写的文件"都会失败——那才是真的事故。
  Future<int> prune({int? maxEntries, Duration? maxAge}) async {
    final limit = maxEntries ?? defaultMaxEntries;
    final age = maxAge ?? defaultMaxAge;
    final now = DateTime.now();
    final survivors = <_LocalMeta>[];
    var removed = 0;

    for (final meta in await _scanMetas()) {
      if (age > Duration.zero && now.difference(meta.fetchedAt) > age) {
        if (await _evictIfStale(meta.encoded, meta.fetchedAt)) {
          removed++;
        }
      } else {
        survivors.add(meta);
      }
    }

    if (limit > 0 && survivors.length > limit) {
      survivors.sort((a, b) => a.fetchedAt.compareTo(b.fetchedAt));
      while (survivors.length > limit) {
        final victim = survivors.removeAt(0);
        if (await _evictIfStale(victim.encoded, victim.fetchedAt)) {
          removed++;
        }
      }
    }

    if (removed > 0) {
      _diagnostics.info(
        'CACHE',
        '缓存淘汰完成',
        code: 'OGL-CONS-002',
        data: <String, Object?>{
          'removed': removed,
          'remaining': survivors.length
        },
      );
    }
    return removed;
  }

  /// 重放待完成提交（启动 / 网络恢复 / 用户点「重试」时调用）。
  ///
  /// 重放会**完整重走 D1–D7**：基线过期的记录仍会被拦下并返回冲突，
  /// 绝不会因为"它来自队列"就降低标准。
  ///
  /// 每条记录的重放都**不重复入队**（[write] 的 `recordJournal: false`），
  /// 由本方法按结果对**原记录**收尾，避免队列出现"重影"。
  Future<List<WriteOutcome>> replayPending({bool confirmed = false}) async {
    final journal = _journal;
    if (journal == null) {
      return const <WriteOutcome>[];
    }

    final outcomes = <WriteOutcome>[];
    for (final record in await journal.records(status: JournalStatus.pending)) {
      final outcome = await write(
        record.toIntent(),
        confirmed: confirmed,
        recordJournal: false,
      );
      final reason = outcome.detail ?? outcome.conflict.name;
      if (outcome.ok) {
        await journal.complete(record.id);
      } else if (outcome.conflict == WriteConflict.needsConfirmation) {
        // D7 未确认：**必须保持 pending**。
        // 若按"语义冲突"放弃，用户已经在队列里排好的危险操作会被静默丢掉。
        // 正确语义是"等用户点头，再继续"。
      } else if (_isRetryable(outcome.conflict)) {
        await journal.fail(record.id, reason);
      } else {
        // 语义性冲突：不自动重放，交回用户重新决策。
        await journal.abandon(record.id, reason);
      }
      outcomes.add(outcome);
    }

    _diagnostics.info(
      'JOURNAL',
      '待完成提交已重放',
      code: 'OGL-JOURNAL-004',
      data: <String, Object?>{
        'total': outcomes.length,
        'succeeded': outcomes.where((WriteOutcome o) => o.ok).length,
      },
    );
    return outcomes;
  }

  /// 清空全部本地缓存（schema 升级 / 用户手动清理），返回清理条目数。
  Future<int> purge() async {
    // ★ 审计 b4a #5：全局串行化 purge / purgeOrphans —— 切号清缓存期间
    //   页面可能仍在写缓存，不串行就会出现「blob 已写、索引未落 →
    //   purgeOrphans 当成孤儿删掉 → 索引随后指向不存在的 blob」。
    return _purgeSerial(() async {
      var removed = 0;
      for (final meta in await _scanMetas()) {
        // ★ 审计 b4c #13：`purge()` 语义是「清空」，不能沿用 prune 的
        //   "熟数据保留"判断——扫描后被并发刷新的条目也必须删掉，
        //   否则切号后下一个账号可在同一进程内命中旧条目。
        if (await _evictIfStale(meta.encoded, meta.fetchedAt, force: true)) {
          removed++;
        }
      }
      // 补一刀：清掉一切"没有索引引用"的孤儿内容文件——
      // 它们来自 `_saveLocal` / `_evictEncoded` 中断在半路（blob 已写、索引未动）
      // 或坏索引被清理的时刻。没有这一步，这些文件会永远占着磁盘。
      removed += await _purgeOrphansLocked();
      _diagnostics.info(
        'CACHE',
        '缓存已清空',
        code: 'OGL-CONS-003',
        data: <String, Object?>{'removed': removed},
      );
      return removed;
    });
  }

  /// 清掉孤儿 blob（无索引引用的内容文件），返回删除数量。
  ///
  /// 与 [purge] 的区别：本方法**只删孤儿**，不触碰仍被索引引用的有效缓存。
  /// 判定依据是"文件名是否出现在现存索引集合中"——反向（索引在、文件丢）
  /// 由 [_loadLocal] 在读取时自愈。
  Future<int> purgeOrphans() => _purgeSerial(_purgeOrphansLocked);

  /// [purgeOrphans] 的锁内实现：调用方必须已持有 [_purgeSerial] 的串行位
  /// （`purge()` 内部直接调它，不能再包一层否则自锁）。
  Future<int> _purgeOrphansLocked() async {
    final referenced = <String>{
      for (final meta in await _scanMetas()) blobNameOf(meta.encoded),
    };
    var removed = 0;
    for (final name in await _blobs.list('cache')) {
      if (!name.endsWith('.txt')) {
        continue; // 只认 blob 的命名习惯，其它文件一律不动（保守）。
      }
      if (referenced.contains(name)) {
        continue;
      }
      // ★ 审计 b4a #7：删除前**复核索引仍无该 blob 的引用**——
      //   若 `_saveLocal` 刚写完 blob、索引正要落盘，复核会看到索引条目
      //   并放过这个 blob，避免"刚写成功就被 purgeOrphans 删掉"。
      //   blob 名是 sha256(encoded)，故按现存索引的 blobNameOf 集合复核。
      final bool stillReferenced = (await _scanMetas()).any(
        (_LocalMeta meta) => blobNameOf(meta.encoded) == name,
      );
      if (stillReferenced) {
        continue;
      }
      await _blobs.delete('$_blobPrefix$name');
      removed++;
    }
    if (removed > 0) {
      _diagnostics.info(
        'CACHE',
        '孤儿缓存文件已清理',
        code: 'OGL-CONS-004',
        data: <String, Object?>{'removed': removed},
      );
    }
    return removed;
  }

  // ───────────────────────── 内部实现 ─────────────────────────

  final _KeyedMutex _mutex = _KeyedMutex();

  /// ★ 审计 b4a #7：`purge` / `purgeOrphans` 的全局串行尾链（单飞互斥）。
  Future<void>? _purgeTail;

  Future<T> _purgeSerial<T>(Future<T> Function() action) {
    final Future<void>? previous = _purgeTail;
    final Completer<void> gate = Completer<void>();
    _purgeTail = gate.future;
    return Future<T>.sync(() async {
      if (previous != null) {
        try {
          await previous;
        } catch (_) {
          // 前序失败不阻断本操作（尾链以 complete() 收口，永不 reject）。
        }
      }
      return action();
    }).whenComplete(gate.complete);
  }

  bool _mutexWired = false;

  /// 接上前序任务失败的留痕（首次使用时惰性接线）。
  void _wireMutexDiagnostics() {
    if (_mutexWired) {
      return;
    }
    _mutexWired = true;
    _mutex.onPreviousFailed = (String key, Object error) {
      _diagnostics.debug(
        'CONS',
        '前序缓存任务失败（按设计继续）：$error',
        code: 'OGL-CONS-MUTEX-PREV',
        data: <String, Object?>{'key': key},
      );
    };
  }

  Future<CacheEntry?> _readLocked(
    CacheKey key, {
    required bool refresh,
    Duration? maxAge,
  }) async {
    if (!refresh) {
      final cached = await _loadLocal(key);
      if (cached != null) {
        if (_isExpired(cached, maxAge)) {
          // 过期即清理，随后回源——宁可多一次请求，也不给上层陈旧数据。
          await _evictEncoded(key.encode());
        } else {
          _diagnostics.debug(
            'CACHE',
            '本地命中',
            data: <String, Object?>{
              'key': key.encode(),
              'sha': shortSha(cached.sha),
            },
          );
          return cached;
        }
      }
    }

    final document = await _remote.read(key);
    if (document == null) {
      await _evictEncoded(key.encode());
      return null;
    }
    final entry = await _entryOf(key, document);
    await _saveLocal(entry);
    return entry;
  }

  Future<WriteOutcome> _writeLocked(
    WriteIntent intent, {
    required bool confirmed,
    required bool recordJournal,
  }) async {
    // D7：危险操作与强制覆盖都必须二次确认。
    // force 会跳过 D2 对"本地基线"的校验，等价于放宽覆盖条件——
    // 它与删除同属"可能顶掉别人提交"的操作，必须同等对待。
    if ((intent.dangerous || intent.force) && !confirmed) {
      return _fail(
        intent,
        WriteConflict.needsConfirmation,
        intent.force ? '强制覆盖需二次确认（D7）：将跳过本地基线校验' : '危险操作需二次确认（D7）',
        code: 'OGL-CONS-207',
      );
    }

    // D1：写前必读——没有基线就不允许写。
    // ★ 空串基线 = 无基线（SD-01）：调用方契约里 baseSha 是 `required String`
    //   （putContentLocked / drafts_page 的"新建"语义只能用空串表达），
    //   只判 `== null` 会把空串误当成"基线存在"，进而落入 D2 的
    //   `'' != latest.sha` 恒真分支——新建文件的保存被永远拦成 staleSha。
    final String? baselineSha =
        (intent.baseSha == null || intent.baseSha!.isEmpty)
            ? null
            : intent.baseSha;
    final latest = await _remote.read(intent.key);
    // ★ D1 的完整语义（SD-01）：
    //   - 远端**已存在**且没有基线 → 拦下（不许盲写已有文件）；
    //   - 远端**不存在**且没有基线 → 合法新建（GitHub 用"无 sha 即拒绝覆盖"
    //     兜底并发创建；此前一律拦成 requiresRead，新建/草稿保存 100% 失败）。
    if (baselineSha == null && !intent.force && latest != null) {
      return _fail(
        intent,
        WriteConflict.requiresRead,
        '缺少基线 SHA，请先读取目标（D1）',
        code: 'OGL-CONS-201',
      );
    }

    // D2：SHA 乐观锁——本地基线必须与远端一致。
    if (!intent.force && latest != null && baselineSha != latest.sha) {
      return _fail(
        intent,
        WriteConflict.staleSha,
        '本地基线已过期：期望 ${shortSha(intent.baseSha)}，'
        '远端 ${shortSha(latest.sha)}（D2）',
        sha: latest.sha,
        baseSha: intent.baseSha,
        threeWay: await _threeWayFor(intent, latest),
        code: 'OGL-CONS-202',
      );
    }

    // D2′：基线存在、远端却已消失——大概率是**他人删除了它**。
    // 这不是"可以写"的情形：带着旧 sha 去覆盖一个已不存在的目标，
    // 轻则被服务端拒绝，重则在"删除又重建"的竞态里把新内容写歪。
    // 必须拦下并交回用户（新建请显式传 baseSha = null 或空串）。
    if (!intent.force && baselineSha != null && latest == null) {
      return _fail(
        intent,
        WriteConflict.staleSha,
        '本地基线仍在，但远端目标已不存在（可能被他人删除）：'
        '${shortSha(intent.baseSha)}（D2）',
        baseSha: intent.baseSha,
        threeWay: ConflictThreeWay(
          local: intent.content,
          base: null,
          remote: '',
        ),
        code: 'OGL-CONS-209',
      );
    }

    // D8：写前落盘。只有"真正要发出去的写"才入队——
    // D1/D2/D7 拦下的意图不产生待办，避免污染用户看到的"待同步"列表。
    final journalRecord = (!recordJournal || _journal == null)
        ? null
        : await _journal!.enqueue(intent);

    var content = intent.content;
    // force 仍然以"刚读到的远端版本"为期望值：既不盲写，也不放行并发覆盖。
    // ★ 用归一化基线（SD-01）：空串原样发给 GitHub 等于带一个非法 sha，
    //   服务端 422；无基线（新建）必须不带 sha 才能命中"无 sha 即拒绝覆盖"。
    var expectedSha = intent.force ? latest?.sha : baselineSha;
    var attempt = 0;

    while (true) {
      attempt++;
      try {
        final written = await _remote.write(
          intent.key,
          content,
          message: intent.message,
          expectedSha: expectedSha,
        );

        // D5：写后失效 + 回读校验。
        // PUT 的响应体已带权威 sha（服务端回执）；回读只用于本地缓存对齐。
        // 此前回读 2 次都失败就整单判 verificationFailed（可重试），
        // 但**远端其实已经提交成功**——判失败会让 UI 假报错、重试重复提交。
        // 现在：回读成功 → 正常入缓存；失败 → 视为"已提交（待确认）"，
        // 缓存失效靠下次读取自愈，提交本身按成功收尾。
        // ★ 从 `_remote.write` 返回这一刻起，提交已是既成事实：
        //   下面任一步（本地缓存、草稿、日志）失败都只能降级为告警，
        //   绝不能再把整单判失败（否则 UI 假报错 + 重试重复提交）。
        try {
          await _evictEncoded(intent.key.encode());
        } catch (_) {/* 缓存淘汰失败只降级 */}
        RemoteDocument? verified;
        try {
          verified = await _verifyReadback(intent.key, written.sha);
        } catch (_) {
          verified = null;
        }
        // ★ 审计 b2a #1（v28.13）：回读校验失败时**不再**把本地内容套上
        //   服务端 sha 写进缓存——那会让"sha=远端、内容=本地"的条目成为下次
        //   编辑的基线，静默覆盖远端真实内容（若服务端做了行尾/编码转换）。
        //   宁可丢掉这条缓存（下次读回源），也不要造假。
        if (verified == null) {
          _diagnostics.warn(
            'CACHE',
            '写入成功但回读校验未通过：不写入缓存条目（下次读取回源）',
            code: 'OGL-CONS-001-STALE',
            data: <String, Object?>{'key': intent.key.encode()},
          );
        }
        final CacheEntry entry = await _entryOf(
          intent.key,
          verified ?? RemoteDocument(content: content, sha: written.sha),
        );
        try {
          // 只有回读校验通过才落盘；未通过时上面的 entry 仅供本次返回值。
          if (verified != null) {
            await _saveLocal(entry);
          }
        } catch (error) {
          // 提交已成既成事实：本地缓存对齐失败只告警，不得把成功改判失败。
          _diagnostics.warn(
            'CACHE',
            '写入成功但本地缓存对齐失败：$error',
            code: 'OGL-CONS-001-LOCAL',
            data: <String, Object?>{'key': intent.key.encode()},
          );
        }

        // D9：提交成功 → 草稿必须清空，否则旧草稿会盖住刚提交的新内容。
        try {
          await _drafts?.discard(intent.key);
        } catch (_) {/* 草稿清空失败不盖主结果 */}

        // D8：提交落定 → 移出待同步队列。
        if (journalRecord != null) {
          try {
            await _journal!.complete(journalRecord.id);
          } catch (_) {/* 完成标记失败不回滚提交 */}
        }

        _diagnostics.info(
          'CACHE',
          '写入成功',
          code: 'OGL-CONS-001',
          data: <String, Object?>{
            'key': intent.key.encode(),
            'sha': shortSha(entry.sha),
            'attempts': attempt,
          },
        );
        return WriteOutcome.success(entry: entry, attempts: attempt);
      } on RemoteConflictException catch (error) {
        // D3：仅当调用方提供了重定基函数时才自动重试。
        if (!error.isStale ||
            attempt > maxConflictRetries ||
            intent.rebase == null) {
          return _fail(
            intent,
            _classify(error),
            '远端冲突未解决（D3, HTTP ${error.statusCode}）'
            '${intent.rebase == null ? '：未提供重定基函数，拒绝自动覆盖' : ''}',
            sha: error.currentSha,
            baseSha: intent.baseSha,
            code: 'OGL-CONS-203',
            attempts: attempt,
            journalId: journalRecord?.id,
          );
        }

        final RemoteDocument? fresh;
        try {
          fresh = await _remote.read(intent.key);
        } on Object catch (error) {
          // ★ B2-A-07：冲突后重读失败 = 远端状态不确定，绝不带着
          //   `expectedSha = null` 进入下一轮 PUT（那会变成无基线盲写，
          //   覆盖他人提交且日志谎报「已重定基后重试成功」）。
          return _fail(
            intent,
            WriteConflict.server,
            '冲突后无法重读远端（$error）；已停止重试以免覆盖他人提交（D3）',
            baseSha: intent.baseSha,
            code: 'OGL-CONS-203',
            attempts: attempt,
            journalId: journalRecord?.id,
          );
        }
        final String? nextBase = error.currentSha ?? fresh?.sha;
        if (nextBase == null || nextBase.isEmpty) {
          // 冲突响应里没有新 sha、重读也拿不到：同样停止，不猜。
          return _fail(
            intent,
            WriteConflict.server,
            '冲突后拿不到新的远端基线；已停止重试以免盲写覆盖（D3）',
            sha: error.currentSha,
            baseSha: intent.baseSha,
            code: 'OGL-CONS-203',
            attempts: attempt,
            journalId: journalRecord?.id,
          );
        }
        // ★ 审计 b2a #3（v28.13）：这三处「冲突后重读失败」是**网络/抖动**
        //   而非「远端确实变了」，误用 staleSha 会让 journal 永久 abandon
        //   一条本可重放的记录。归类为 server（可重试，保留 pending）。
        // ★ 拿不到远端最新内容就绝不能重定基：`fresh?.content ?? ''` 会把
        //   空串当"远端最新版"喂给合并函数，合并结果基于错误基线写出，
        //   等于顶掉他人改动（违背 D3「绝不盲写」）。没有权威基线 → 停止。
        if (fresh == null) {
          return _fail(
            intent,
            WriteConflict.server,
            '冲突后读不到远端内容，拒绝以空基线重定基（D3）',
            sha: error.currentSha,
            baseSha: intent.baseSha,
            code: 'OGL-CONS-203',
            attempts: attempt,
            journalId: journalRecord?.id,
          );
        }
        content = intent.rebase!(fresh.content, intent.content);
        expectedSha = nextBase;
        _diagnostics.warn(
          'CACHE',
          '检测到冲突，已重定基后重试',
          code: 'OGL-CONS-204',
          data: <String, Object?>{
            'key': intent.key.encode(),
            'attempt': attempt,
            'base': shortSha(expectedSha),
          },
        );
      }
    }
  }

  /// D5：回读校验（带少量重试，抵御读路径的瞬时陈旧，避免误报失败）。
  Future<RemoteDocument?> _verifyReadback(
    CacheKey key,
    String expectedSha,
  ) async {
    for (var index = 0; index < readbackAttempts; index++) {
      final document = await _remote.read(key);
      if (document != null && document.sha == expectedSha) {
        return document;
      }
      if (index < readbackAttempts - 1) {
        await Future<void>.delayed(readbackDelay);
      }
    }
    return null;
  }

  static WriteConflict _classify(RemoteConflictException error) {
    if (error.statusCode == 404) {
      return WriteConflict.notFound;
    }
    if (error.statusCode == 403) {
      return WriteConflict.forbidden;
    }
    return error.isStale ? WriteConflict.staleSha : WriteConflict.server;
  }

  /// 统一失败出口：**先记账，再返回**。
  ///
  /// 这里同时承担 D8 的队列状态机：
  /// - 可重试的失败（网络 / 回读校验）→ 保留 `pending`，等待重放；
  /// - 语义性冲突（基线过期 / 权限 / 目标不存在）→ 标记 `abandoned`，
  ///   **绝不自动重放**——因为重放它就意味着覆盖别人。
  Future<WriteOutcome> _fail(
    WriteIntent intent,
    WriteConflict conflict,
    String detail, {
    required String code,
    String? sha,
    String? baseSha,
    int attempts = 1,
    ConflictThreeWay? threeWay,
    String? journalId,
  }) async {
    _diagnostics.error(
      'CACHE',
      '写入失败：${conflict.name}',
      code: code,
      data: <String, Object?>{
        'key': intent.key.encode(),
        'detail': detail,
        if (journalId != null) 'journalId': journalId,
      },
    );

    final journal = _journal;
    if (journalId != null && journal != null) {
      if (_isRetryable(conflict)) {
        await journal.fail(journalId, detail);
      } else {
        await journal.abandon(journalId, detail);
      }
    }

    return WriteOutcome.failure(
      conflict,
      detail: detail, // D6：失败必须可感知（返回 + 日志双通道）。
      sha: sha,
      baseSha: baseSha,
      attempts: attempts,
      threeWay: threeWay,
    );
  }

  /// 该冲突是否值得重放（只有"可能因为外部原因失败"的才重放）。
  static bool _isRetryable(WriteConflict conflict) =>
      conflict == WriteConflict.server ||
      conflict == WriteConflict.verificationFailed;

  /// D10：组装冲突三方信息。
  ///
  /// base 只在"本地缓存仍持有用户基线那一版"时才敢给出；
  /// 若本地已被刷新过，就如实返回 `null`——**不知道就说不知道**。
  Future<ConflictThreeWay> _threeWayFor(
    WriteIntent intent,
    RemoteDocument latest,
  ) async {
    final localBase = await _loadLocal(intent.key);
    return ConflictThreeWay(
      local: intent.content,
      base: (localBase != null && localBase.sha == intent.baseSha)
          ? localBase.content
          : null,
      remote: latest.content,
    );
  }

  Future<CacheEntry> _entryOf(CacheKey key, RemoteDocument document) async {
    return CacheEntry(
      key: key,
      content: document.content,
      sha: document.sha,
      fetchedAt: DateTime.now(),
      revision: ++_revision,
      contentHash: await _hashOf(document.content),
    );
  }

  bool _isExpired(CacheEntry entry, [Duration? maxAge]) {
    final limit = maxAge ?? defaultMaxAge;
    if (limit <= Duration.zero) {
      return false;
    }
    return DateTime.now().difference(entry.fetchedAt) > limit;
  }

  void _ensureKey(CacheKey key) {
    if (!key.scope.isWellFormed) {
      throw CacheScopeException(
        '缓存作用域非法（拒绝进入缓存层，防止错位覆盖）: ${key.scope.encode()}',
      );
    }
    if (!key.isPathWellFormed) {
      throw CacheKeyException(
        '缓存路径非法（拒绝进入缓存层）: ${key.path}',
      );
    }
  }

  /// 内容完整性摘要。
  ///
  /// 大内容（1MB 级）的 `utf8.encode` + SHA-256 在主线程要几十毫秒，
  /// 挪到 isolate（`Isolate.run`）；小内容直接算（isolate 启动 ~2ms
  /// 对小输入反而不划算）。
  static Future<String> _hashOf(String content) async {
    // Web 上 `Isolate.run` 不可用（dart:isolate 在浏览器里没有真实 isolate），
    // 必须留在主线程算——否则大文件写入直接抛 UnsupportedError。
    if (kIsWeb || content.length < 128 * 1024) {
      return sha256.convert(utf8.encode(content)).toString();
    }
    return Isolate.run(() => sha256.convert(utf8.encode(content)).toString());
  }

  String _metaKeyOf(String encoded) => '$_indexPrefix$encoded';

  /// blob 文件名 = `sha256(编码键)` + `.txt`。
  ///
  /// **为什么必须摘要（而不是直接拼键）**：编码键形如 `scope|path`，
  /// 其中的 `|` 在 Windows 上是**非法文件名字符** —— 直接拼名字会让
  /// 整块本地缓存写不进去（`FileSystemException`）。
  /// 摘要顺带解决了两件事：路径过长、以及 Windows 大小写不敏感导致的碰撞。
  static String blobNameOf(String encoded) =>
      '${sha256.convert(utf8.encode(encoded))}.txt';

  String _blobPathOf(String encoded) => '$_blobPrefix${blobNameOf(encoded)}';

  Future<List<_LocalMeta>> _scanMetas() async {
    final result = <_LocalMeta>[];
    for (final key in await _index.keys()) {
      if (!key.startsWith(_indexPrefix)) {
        continue;
      }
      final meta = await _readMeta(key);
      if (meta == null) {
        // 索引损坏：直接清掉（内容由 _loadLocal / purge 兜底）。
        await _index.remove(key);
        continue;
      }
      result.add(meta);
    }
    return result;
  }

  Future<_LocalMeta?> _readMeta(String indexKey) async {
    final raw = await _index.read(indexKey);
    if (raw == null) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return (
        encoded: indexKey.substring(_indexPrefix.length),
        fetchedAt: DateTime.parse(decoded['fetchedAt'] as String),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveLocal(CacheEntry entry) async {
    final encoded = entry.key.encode();
    // ★ 审计 b4a #7：先写索引再写 blob。反过来时若两阶段之间发生
    //   `purgeOrphans`，刚写好的 blob 会被当成孤儿删掉 → 索引指向不存在的
    //   内容；先立索引后，孤儿清理会看见引用而放过它（读取端 `_loadLocal`
    //   已有"blob 缺失即清脏索引"的自愈逻辑，不会把半成品当命中）。
    await _index.write(_metaKeyOf(encoded), jsonEncode(entry.toJson()));
    await _blobs.writeText(_blobPathOf(encoded), entry.content);
    _maybePrune();
  }

  /// 节流淘汰：每 20 次写入或距上次超过 10 分钟触发一次。
  /// 不 await（不拖慢写路径）；失败只留痕，绝不改变"写已成功"的事实。
  void _maybePrune() {
    _writesSincePrune++;
    final DateTime now = DateTime.now();
    final bool due = _writesSincePrune >= 20 ||
        now.difference(_lastPruneAt) > const Duration(minutes: 10);
    if (!due || _pruneInFlight) {
      return;
    }
    _pruneInFlight = true;
    _writesSincePrune = 0;
    _lastPruneAt = now;
    unawaited(prune().then((int removed) {
      _pruneInFlight = false;
      if (removed > 0) {
        _diagnostics.info('CACHE', '周期性淘汰完成',
            code: 'OGL-CONS-006', data: <String, Object?>{'removed': removed});
      }
    }).catchError((Object error) {
      _pruneInFlight = false;
      _diagnostics.error('CACHE', '周期性淘汰失败（不影响写入）：$error',
          code: 'OGL-CONS-004-ERR');
    }));
  }

  Future<CacheEntry?> _loadLocal(CacheKey key) async {
    final encoded = key.encode();
    final meta = await _index.read(_metaKeyOf(encoded));
    if (meta == null) {
      return null;
    }
    final content = await _blobs.readText(_blobPathOf(encoded));
    if (content == null) {
      // 索引在、内容丢：视为未命中并清掉脏索引。
      await _evictEncoded(encoded);
      return null;
    }
    try {
      final decoded = jsonDecode(meta) as Map<String, dynamic>;
      final expectedLength = decoded['len'] as int;
      final expectedHash = decoded['hash'] as String;

      // 完整性校验：长度 + SHA-256，任一不符即判定损坏并丢弃。
      // 撕裂写（掉电 / 中断）在这里被挡住，坏内容绝不会流向上层或远端。
      if (content.length != expectedLength ||
          (await _hashOf(content)) != expectedHash) {
        // ★ 6 P3-4：完整性失败独立事件码（208 是 D7 需确认）。
        _diagnostics.error(
          'CACHE',
          '本地内容完整性校验失败，已丢弃',
          code: 'OGL-CONS-211',
          data: <String, Object?>{
            'key': encoded,
            'expectedLen': expectedLength,
            'actualLen': content.length,
          },
        );
        await _evictEncoded(encoded);
        return null;
      }

      return CacheEntry(
        key: key,
        content: content,
        sha: decoded['sha'] as String,
        fetchedAt: DateTime.parse(decoded['fetchedAt'] as String),
        revision: decoded['revision'] as int,
        contentHash: expectedHash,
      );
    } catch (_) {
      // 结构不兼容（旧 schema / 损坏）：静默丢弃，下次回源重建。
      await _evictEncoded(encoded);
      return null;
    }
  }

  Future<void> _evictEncoded(String encoded) async {
    await _index.remove(_metaKeyOf(encoded));
    await _blobs.delete(_blobPathOf(encoded));
  }

  /// 在键锁内**复核之后再淘汰**，返回是否真的删掉了。
  ///
  /// 扫描（`_scanMetas`）与淘汰之间存在时间窗：这期间用户可能刚打开文件、
  /// 缓存刚被刷新过。若照扫描结果无脑删，就会把**刚刚取回来的热数据**删掉，
  /// 下一次读又要回源——在弱网下这就是"越用越慢"的根源。
  ///
  /// 判定依据是 `fetchedAt` 是否**晚于**扫描时看到的那一版：
  /// 晚了 ⇒ 数据已更新 ⇒ 放弃本次淘汰。
  Future<bool> _evictIfStale(
    String encoded,
    DateTime scannedAt, {
    bool force = false,
  }) async {
    var removed = false;
    await _mutex.run(encoded, () async {
      // ★ 审计 b4c #13：purge 走 force=true，忽略"熟数据保留"判断。
      if (!force) {
        final decoded = CacheKey.decode(encoded);
        if (decoded != null) {
          final fresh = await _loadLocal(decoded);
          if (fresh != null && fresh.fetchedAt.isAfter(scannedAt)) {
            return; // 已被并发写刷新 —— 不淘汰。
          }
        }
      }
      await _evictEncoded(encoded);
      removed = true;
    });
    return removed;
  }
}

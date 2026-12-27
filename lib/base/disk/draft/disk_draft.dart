/// L1 底座级 · 硬盘逻辑：草稿持久化（Draft Store，防线 D9）。
///
/// ## 它解决什么问题
/// 用户改了文件、还没点提交，此时崩溃 / 被系统杀 / 切走再也没回来——
/// **用户敲的字就没了**。这对"数据无价"而言不可接受。
///
/// ## 规则
/// 1. **先落盘，再展示**：编辑器每次变更都要 `save()`（调用方做防抖）；
/// 2. **提交成功即清草稿**：由 `RepositoryCache` 在写成功后调用 [discard]，
///    保证"草稿"不会在提交成功后阴魂不散地盖住新内容；
/// 3. **草稿带基线**：记录起草时基于哪个远端版本，冲突判定才有依据；
/// 4. **变更可观察**：本类是可监听的（[ChangeNotifier]），草稿箱与角标
///    据此实时刷新，不再靠"一次性 FutureBuilder"造成状态滞后。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../kernel/diagnostics.dart';
import '../disk_store.dart';
import '../disk_types.dart';

/// 草稿记录。
class DraftRecord {
  /// 创建草稿。
  const DraftRecord({
    required this.key,
    required this.content,
    required this.updatedAt,
    this.baseSha,
    this.revision = 0,
  });

  /// 目标键。
  final CacheKey key;

  /// 草稿内容（用户当前看到的、尚未提交的文本）。
  final String content;

  /// 起草时基于的远端版本。
  final String? baseSha;

  /// 草稿修订号（每次保存递增）。
  final int revision;

  /// 最后更新时间。
  final DateTime updatedAt;

  /// 复制并覆盖部分字段。
  DraftRecord copyWith({
    String? content,
    String? baseSha,
    DateTime? updatedAt,
    int? revision,
  }) =>
      DraftRecord(
        key: key,
        content: content ?? this.content,
        baseSha: baseSha ?? this.baseSha,
        revision: revision ?? this.revision,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  /// 序列化。
  Map<String, Object?> toJson() => <String, Object?>{
        'key': key.encode(),
        'content': content,
        if (baseSha != null) 'baseSha': baseSha,
        'revision': revision,
        'updatedAt': updatedAt.toIso8601String(),
      };

  /// 反序列化；结构不合法返回 `null`。
  static DraftRecord? fromJson(Map<String, dynamic> json) {
    try {
      final key = CacheKey.decode(json['key'] as String);
      if (key == null) {
        return null;
      }
      return DraftRecord(
        key: key,
        content: json['content'] as String,
        baseSha: json['baseSha'] as String?,
        revision: json['revision'] as int? ?? 0,
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  String toString() =>
      'DraftRecord(${key.encode()}, rv=$revision, ${content.length}B)';
}

/// 草稿仓库（持久化，**可观察**）。
class DraftStore extends ChangeNotifier {
  /// 创建草稿仓库。
  DraftStore({
    DiskKv? store,
    KernelDiagnostics? diagnostics,
    this.namespace = 'ogl.draft.',
  })  : _store = store ?? InMemoryKv(),
        _diagnostics = diagnostics ?? KernelDiagnostics();

  /// 键前缀。
  final String namespace;

  final DiskKv _store;
  final Map<String, Future<void>> _operations = <String, Future<void>>{};
  KernelDiagnostics _diagnostics;

  /// 绑定诊断中枢（装配阶段调用）。
  void attachDiagnostics(KernelDiagnostics diagnostics) {
    _diagnostics = diagnostics;
  }

  /// 同一草稿的读写删除串行执行，避免旧写入覆盖新内容或复活已提交内容。
  ///
  /// 注意：**队列内部不得再调用会入队的公开方法**（读取失败时若回调删除，
  /// 就会等待自己正在执行的那一步 → 自死锁）。因此失败分支只做直接清理。
  Future<T> _ordered<T>(CacheKey key, Future<T> Function() action) async {
    final String name = _keyOf(key);
    final Future<void> previous = _operations[name] ?? Future<void>.value();
    final Completer<void> done = Completer<void>();
    _operations[name] = done.future;
    try {
      return await previous.then<T>((_) => action());
    } finally {
      done.complete();
      // 只清掉自己这一格：后面排队的新操作不能被顺手移除。
      if (identical(_operations[name], done.future)) {
        _operations.remove(name);
      }
    }
  }

  /// 读取草稿（**不排队**）：仅供队列内部与只读查询使用。
  Future<DraftRecord?> _loadUnlocked(CacheKey key) async {
    final String? raw = await _store.read(_keyOf(key));
    if (raw == null) {
      return null;
    }
    try {
      final DraftRecord? record =
          DraftRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (record == null) {
        // ★ 6 P2-7：损坏草稿删除前留痕（用户编辑不能无声消失）。
        _diagnostics.error(
          'DRAFT',
          '草稿记录结构损坏，已丢弃',
          code: 'OGL-DRAFT-004',
          data: <String, Object?>{'key': key.encode()},
        );
        await _store.remove(_keyOf(key));
      }
      return record;
    } catch (error) {
      // 记录损坏：直接清掉，不走队列（此刻可能正在队列里）。
      _diagnostics.error(
        'DRAFT',
        '草稿记录解析失败，已丢弃：$error',
        code: 'OGL-DRAFT-004',
        data: <String, Object?>{'key': key.encode()},
      );
      await _store.remove(_keyOf(key));
      return null;
    }
  }

  /// 保存草稿（不存在则新建；[baseSha] 缺省沿用已有值）。
  Future<DraftRecord> save(
    CacheKey key,
    String content, {
    String? baseSha,
  }) =>
      _ordered(key, () async {
        final DraftRecord? existing = await _loadUnlocked(key);
        final DraftRecord record = DraftRecord(
          key: key,
          content: content,
          baseSha: baseSha ?? existing?.baseSha,
          revision: (existing?.revision ?? 0) + 1,
          updatedAt: DateTime.now(),
        );
        await _store.write(_keyOf(key), jsonEncode(record.toJson()));
        notifyListeners();
        // ★ 审计 b2a：机会性清理（过期 + 单账号超量）。失败不影响本次保存。
        // ★ 批2A #7：`keep: key`——此刻正持有该键的串行区，清理不得再等它。
        try {
          await prune(keep: key);
        } catch (error) {
          _diagnostics.warn('DRAFT', '保存后清理草稿失败：$error', code: 'OGL-DRAFT-005');
        }
        return record;
      });

  /// 读取草稿；不存在返回 `null`。
  Future<DraftRecord?> load(CacheKey key) =>
      _ordered(key, () => _loadUnlocked(key));

  /// 是否存在草稿。
  Future<bool> has(CacheKey key) async => await load(key) != null;

  /// 丢弃草稿（提交成功后由缓存引擎调用）。
  Future<void> discard(CacheKey key) => _ordered(key, () async {
        await _store.remove(_keyOf(key));
        notifyListeners();
      });

  /// 列出全部草稿（按更新时间升序，便于"恢复上次编辑"列表）。
  Future<List<DraftRecord>> all() async {
    final result = <DraftRecord>[];
    for (final key in await _store.keys()) {
      if (!key.startsWith(namespace)) {
        continue;
      }
      final raw = await _store.read(key);
      if (raw == null) {
        continue;
      }
      try {
        final record =
            DraftRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        if (record == null) {
          _diagnostics.error('DRAFT', '草稿记录结构损坏，已丢弃',
              code: 'OGL-DRAFT-004', data: <String, Object?>{'key': key});
          await _store.remove(key);
          continue;
        }
        result.add(record);
      } catch (_) {
        _diagnostics.error('DRAFT', '草稿记录解析失败，已丢弃',
            code: 'OGL-DRAFT-004', data: <String, Object?>{'key': key});
        await _store.remove(key);
      }
    }
    result.sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    return result;
  }

  /// 草稿数量（UI 角标数据源）。
  Future<int> count() async => (await all()).length;

  /// 单账号最多保留的草稿数（审计 b2a：此前完全没有清理，只会无限膨胀）。
  static const int maxDraftsPerAccount = 100;

  /// 草稿最长保留时间。
  static const Duration maxDraftAge = Duration(days: 30);

  /// 清理过期与超量的草稿（按账号分组，保留最新的 [maxDraftsPerAccount] 条）。
  ///
  /// 返回被删除的条数。**不抛异常**（清理失败只记诊断，不影响保存）。
  ///
  /// [keep]：调用方正持有该键的串行区（[save] 内调用时传自己的键），清理
  /// 一律不动它——否则会在同键队列上自等待，且刚保存的内容不该被清理。
  Future<int> prune({DateTime? now, CacheKey? keep}) async {
    final DateTime cutoff = (now ?? DateTime.now()).subtract(maxDraftAge);
    final List<DraftRecord> records = await all();
    final Map<String, List<DraftRecord>> byAccount =
        <String, List<DraftRecord>>{};
    final String? keepName = keep == null ? null : _keyOf(keep);
    int removed = 0;
    for (final DraftRecord r in records) {
      final bool isKeep = _keyOf(r.key) == keepName;
      if (r.updatedAt.isBefore(cutoff)) {
        if (isKeep) {
          continue; // 正在保存的这一条：既不删，也不参与后续配额。
        }
        try {
          if (await _deleteIfStale(r, expiredBefore: cutoff)) {
            removed++;
          }
        } catch (error) {
          _diagnostics.warn('DRAFT', '清理过期草稿失败：$error', code: 'OGL-DRAFT-005');
        }
        continue;
      }
      // ★ 配额统计必须把 keep 也算进去：它只是「本轮不删」，不是「不占名额」。
      (byAccount[r.key.scope.accountId] ??= <DraftRecord>[]).add(r);
    }
    for (final List<DraftRecord> list in byAccount.values) {
      if (list.length <= maxDraftsPerAccount) {
        continue;
      }
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      for (final DraftRecord old in list.skip(maxDraftsPerAccount)) {
        if (_keyOf(old.key) == keepName) {
          continue; // 本轮不删 keep（它的串行区仍被 save 持有）。
        }
        try {
          if (await _deleteIfStale(old)) {
            removed++;
          }
        } catch (error) {
          _diagnostics.warn('DRAFT', '清理超量草稿失败：$error', code: 'OGL-DRAFT-005');
        }
      }
    }
    if (removed > 0) {
      notifyListeners();
    }
    return removed;
  }

  /// 在草稿自身的串行区内**复核**后删除（★ 批2A #7）。
  ///
  /// 此前 prune 对 `all()` 快照直接 `_store.remove`，与并发的 [save] 竞态：
  /// 快照里某条是旧记录，但此刻该键刚被写入新内容，于是新草稿被按快照
  /// 整条删掉（用户输入丢失）。现在走同键队列，锁内读回最新记录：
  /// 若快照之后被重新保存过（`updatedAt` / `revision` 变了）就放弃删除；
  /// [expiredBefore] 非空时还要求它确实早于截止时刻。
  Future<bool> _deleteIfStale(
    DraftRecord snapshot, {
    DateTime? expiredBefore,
  }) =>
      _ordered<bool>(snapshot.key, () async {
        final DraftRecord? current = await _loadUnlocked(snapshot.key);
        if (current == null) {
          return false;
        }
        if (current.updatedAt != snapshot.updatedAt ||
            current.revision != snapshot.revision) {
          return false; // 快照之后被重新保存过：这是新内容。
        }
        if (expiredBefore != null &&
            !current.updatedAt.isBefore(expiredBefore)) {
          return false;
        }
        await _store.remove(_keyOf(snapshot.key));
        return true;
      });

  /// 只清某一个账号的草稿（**移除账号**时调用）。
  ///
  /// 为什么要按账号清：`clear()` 会清空**全部**账号的草稿而草稿是用户数据
  /// （不是缓存）——移除 A 不应连带删掉 B 的草稿。
  Future<int> clearAccount(String accountId) async {
    final List<DraftRecord> records = await all();
    int removed = 0;
    for (final DraftRecord record in records) {
      if (record.key.scope.accountId != accountId) {
        continue;
      }
      await discard(record.key);
      removed++;
    }
    return removed;
  }

  /// 清空全部草稿。
  Future<int> clear() async {
    final removed = await all();
    for (final record in removed) {
      await discard(record.key);
    }
    _diagnostics.info(
      'DRAFT',
      '草稿已清空',
      code: 'OGL-DRAFT-002',
      data: <String, Object?>{'removed': removed.length},
    );
    notifyListeners();
    return removed.length;
  }

  String _keyOf(CacheKey key) => '$namespace${key.encode()}';
}

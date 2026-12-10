/// L2 中枢级 · 仓库文件操作的数据类型（操作 / 阶段 / 进度 / 结果 / 批量指令）。
///
/// 从 `repo_file_service.dart` 抽出：服务实现与数据类型分离，
/// 服务文件重新导出本文件，既有 import 路径保持可用。
library;

import '../../kernel/contract/disk_types.dart';

enum RepoFileOp {
  /// 新建单文件。
  create,

  /// 删除（文件或目录递归）。
  delete,

  /// 重命名 / 移动（文件或目录）。
  rename,

  /// 复制（文件或目录）。
  copy,

  /// 批量删除（目录递归 / 多条目）。
  batchDelete,

  /// 批量移动。
  batchMove,

  /// 批量复制。
  batchCopy;

  /// 是否为批量类别。
  ///
  /// [RepoFileService.batch] 的组合操作**只接受**非批量类别
  /// （批量类别用于描述"目录递归 / 多条目"这类由服务内部展开的动作）。
  bool get isBatchKind =>
      this == batchDelete || this == batchMove || this == batchCopy;
}

/// 进度阶段。
enum RepoFilePhase {
  /// 扫描 / 校验 / 基线解析中。
  preparing,

  /// 逐文件读取内容（rename / copy / batch 需要读旧内容）。
  reading,

  /// 正在把一批变更写入远端（blob / 内容上传开始）。
  uploading,

  /// 一批变更的提交已落定（commit + 引用更新完成）。
  committing,

  /// 全部完成。
  done,
}

/// 进度回调载荷。
///
/// `current` 的含义随阶段变化（都表示"已完成条目数"的口径）：
/// - `preparing`：已扫描条目数（通常 0）；
/// - `reading`：已读取文件数；
/// - `uploading`：本批开始时**已提交完成**的条目数；
/// - `committing`：该批提交后已完成的条目数；
/// - `done`：`total`。
class RepoFileProgress {
  /// 创建进度。
  const RepoFileProgress({
    required this.phase,
    required this.current,
    required this.total,
    required this.currentPath,
  });

  /// 阶段。
  final RepoFilePhase phase;

  /// 已完成条目数。
  final int current;

  /// 总条目数（未知时为 0）。
  final int total;

  /// 当前正在处理的路径（批次级事件为批次代表路径，可能为空串）。
  final String currentPath;

  /// 完成比例（0–1；总数未知时为 0）。
  double get ratio => total <= 0 ? 0 : (current / total).clamp(0, 1).toDouble();

  @override
  String toString() =>
      'RepoFileProgress(${phase.name}, $current/$total, $currentPath)';
}

/// 单条结果。
class RepoFileItemResult {
  /// 创建结果。
  const RepoFileItemResult({required this.path, required this.ok, this.error});

  /// 成功项。
  ///
  /// rename / copy 的 [path] 是**新路径**（结果视角：文件现在在哪）；
  /// delete 是**被删除的路径**；create 是**创建的路径**。
  factory RepoFileItemResult.success(String path) =>
      RepoFileItemResult(path: path, ok: true);

  /// 失败项（[error] 形如 `code: message`）。
  factory RepoFileItemResult.failure(String path, String error) =>
      RepoFileItemResult(path: path, ok: false, error: error);

  /// 相关路径（见 [RepoFileItemResult.success] 的说明）。
  final String path;

  /// 是否成功。
  final bool ok;

  /// 结构化错误码或描述（`code: message`），成功时为 `null`。
  final String? error;

  @override
  String toString() =>
      'RepoFileItemResult($path ${ok ? 'OK' : 'FAIL: $error'})';
}

/// 操作结果（含逐项明细）。
class RepoFileResult {
  /// 创建结果。
  const RepoFileResult({required this.ok, required this.items, this.commitSha});

  /// 是否全部成功。
  final bool ok;

  /// 逐项明细。
  final List<RepoFileItemResult> items;

  /// 最后一次提交的 SHA（如有）。
  ///
  /// 说明：Git Data API 的提交（rename / copy / delete 目录 / batch）必然可得；
  /// Contents API 的单文件写入（create / 单文件 delete）拿不到 commit SHA
  /// （`GhApi.putContent` 只解析内容体，不解析响应里的 commit 字段），
  /// 此时为 `null`，**不拿 blob sha 冒充**。
  final String? commitSha;

  /// 条目总数。
  int get total => items.length;

  /// 成功数。
  int get succeeded => items.where((RepoFileItemResult item) => item.ok).length;

  /// 失败数。
  int get failed => items.where((RepoFileItemResult item) => !item.ok).length;

  /// 一行摘要（通知 / 角标用）。
  String get summary => '成功 $succeeded / 失败 $failed';

  @override
  String toString() => 'RepoFileResult(ok=$ok, $summary, '
      'commit=${commitSha == null ? '-' : shortSha(commitSha)})';
}

/// 批量组合操作的单条描述。
///
/// [RepoFileService.batch] 需要操作携带**路径与内容**，而 [RepoFileOp] 只是
/// 类别枚举，因此用本类承载一条具体操作。
class RepoFileBatchOp {
  /// 新建一个文件（[content] 不能为空；`.gitkeep` 例外——它就是空占位）。
  RepoFileBatchOp.create({required this.path, required this.content})
      : op = RepoFileOp.create,
        newPath = null,
        isDirectory = false;

  /// 删除（[isDirectory] 为真时递归删除目录下全部文件）。
  RepoFileBatchOp.delete({required this.path, this.isDirectory = false})
      : op = RepoFileOp.delete,
        content = null,
        newPath = null;

  /// 重命名 / 移动（文件或目录，自动探测）。
  RepoFileBatchOp.rename({required this.path, required this.newPath})
      : op = RepoFileOp.rename,
        content = null,
        isDirectory = false;

  /// 复制（文件或目录，自动探测；不删源）。
  RepoFileBatchOp.copy({required this.path, required this.newPath})
      : op = RepoFileOp.copy,
        content = null,
        isDirectory = false;

  /// 操作类别（**只允许** create / delete / rename / copy）。
  final RepoFileOp op;

  /// 源路径（create 为新建路径）。
  final String path;

  /// 目标路径（仅 rename / copy）。
  final String? newPath;

  /// 文件内容（仅 create）。
  final String? content;

  /// 是否目录（仅 delete 使用）。
  final bool isDirectory;

  /// 可读摘要（日志 / 诊断用）。
  Map<String, Object?> describe() => <String, Object?>{
        'op': op.name,
        'path': path,
        if (newPath != null) 'newPath': newPath,
        if (isDirectory) 'isDirectory': true,
      };

  @override
  String toString() =>
      'RepoFileBatchOp(${op.name} $path${newPath == null ? '' : ' → $newPath'})';
}

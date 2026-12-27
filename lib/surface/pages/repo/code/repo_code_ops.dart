/// L3 展示级 · 仓库页「代码」标签的文件操作（新建 / 删除 / 重命名 / 下载 / 详情 / 长按菜单）。
///
/// 由 `repo_page.dart` 的 `_CodeTabState` 抽出：这些对话框与写操作需要宿主的
/// busy 态、进度状态行、目录列表、刷新与提示通道，统一经 [RepoCodeOps] 的
/// 构造参数（回调）显式传入，本类不持有任何 State 引用。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../kernel/contract/disk_types.dart';
import '../../../controller/feedback/clipboard_x.dart';
import '../../../controller/feedback/error_presenter.dart';
import '../../../controller/feedback/notifier.dart';
import '../../../controller/feedback/overlays.dart';
import '../../../controller/format/gh_format.dart';
import '../../../controller/format/path_rules.dart';
import '../../../controller/guard/token_exit_warning.dart';
import '../../../controller/notice_center.dart';
import '../../../controller/og_l_diagnostics.dart';
import '../../../core/i18n/og_l_i18n.dart';
import '../../../surface_bridge.dart';
import '../../../types.dart';
import '../../../view/theme.dart';
import '../../../view/tokens/file_icons.dart';
import '../../../view/tokens/og_l_font.dart';
import '../../../view/tokens/og_l_icons.dart';
import '../../../view/tokens/og_l_space.dart';
import '../../download_manager_page.dart';
import '../repo_shared.dart';

/// 代码标签的文件操作集合（新建 / 删除 / 重命名 / 下载 / 详情 / 长按菜单）。
class RepoCodeOps {
  /// 创建操作集合。
  RepoCodeOps({
    required this.surface,
    required this.fullName,
    required this.branch,
    required this.repoPrivate,
    required this.canWrite,
    required this.contextNow,
    required this.mountedNow,
    required this.notifierNow,
    required this.entriesNow,
    required this.dirNow,
    required this.isBusyNow,
    required this.setOpState,
    required this.setStatus,
    required this.clearFileIf,
    required this.reload,
    required this.rawUrlOf,
    required this.onShowOpenWith,
    required this.newPath,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名。
  final String fullName;

  /// 当前分支。
  final String branch;

  /// 仓库是否私有。
  final bool repoPrivate;

  /// 当前用户是否可写（`permissions.push`）。
  final bool canWrite;

  /// 取当前 [BuildContext]（宿主已卸载时返回 null）。
  final BuildContext? Function() contextNow;

  /// 宿主是否仍挂载。
  final bool Function() mountedNow;

  /// 取当前提示入口（宿主已卸载时返回 null）。
  final OgLNotifier? Function() notifierNow;

  /// 当前目录列表（用于同名条目预判）。
  final List<GhContent> Function() entriesNow;

  /// 当前目录路径。
  final String Function() dirNow;

  /// 是否有写操作在途。
  final bool Function() isBusyNow;

  /// 设置 busy 与进度状态行。
  final void Function(bool busy, String status) setOpState;

  /// 只更新进度状态行。
  final void Function(String status) setStatus;

  /// 被删/改的路径若正是正在查看的文件则清空。
  final void Function(String path) clearFileIf;

  /// 重新拉取当前目录。
  final Future<void> Function() reload;

  /// 条目的 raw 直链（仅展示用）。
  final String? Function(GhContent entry) rawUrlOf;

  /// 打开「打开方式」弹层。
  final Future<void> Function(GhContent entry) onShowOpenWith;

  /// 新建对话框里的路径输入控制器。
  final TextEditingController newPath;

  BuildContext get _ctx {
    final BuildContext? ctx = contextNow();
    if (ctx == null) {
      throw StateError('RepoCodeOps used after unmount');
    }
    return ctx;
  }

  /// 统一提示入口（宿主已卸载时为 null，调用点一律 `?.`）。
  OgLNotifier? get _notifier => notifierNow();

  /// 服务进度回调 → 列表顶部的状态行（[_operationStatus]）。
  ///
  /// 阶段名走 i18n（`repo` 分片），计数是动态数据；`done` 只保持当前文本 ——
  /// 状态行的清理由操作结束的 `finally` 统一做，避免收尾间隙闪一帧转圈。
  void onRepoProgress(RepoFileProgress progress) {
    if (!mountedNow() || progress.phase == RepoFilePhase.done) {
      return;
    }
    final String label = switch (progress.phase) {
      RepoFilePhase.preparing => repoT('opPreparing'),
      RepoFilePhase.reading => repoT('opReading'),
      RepoFilePhase.uploading => repoT('opUploading'),
      RepoFilePhase.committing => repoT('opCommitting'),
      // 上面的早退已排除 `done`；保留空臂仅为 switch 的穷尽性。
      RepoFilePhase.done => '',
    };
    final String text = progress.total > 0
        ? '$label ${progress.current}/${progress.total}'
        : label;
    setStatus(text);
  }

  /// 消费服务结果：把**失败项**逐条报给用户（同一文案只报一次）。
  ///
  /// [RepoFileService] 永不抛：网络 / 冲突 / 校验失败都折叠在 `result.items`
  /// 里，这里是把它们摊开显示的唯一位置；整体成败只看 `result.ok`（由调用方
  /// 判断成功路径）。目录级失败会展开成成百条同因条目（如批次冲突后统一标
  /// `aborted`），同一条文案只报一次，避免重复 SnackBar 淹没界面。

  /// 仓库文件逐项失败码 → 本地化人话（★ 3批C P1-2）。
  ///
  /// ★ audit15 b1c #19：此前只映射 7 个码，服务真实还会产出 `invalidRepo` /
  /// `invalidPath` / `isDirectory` / `notDirectory` / `emptyContent` /
  /// `treeTruncated` / `tooManyFiles` / `unsupported` / `aborted` —— 全部落
  /// `errorUnknown`（"操作未完成，请稍后重试"），用户无法定位。这里补齐，
  /// 全部复用既有键（不新增 i18n key）。
  String repoFileErrorLabel(String code) {
    String shell(String key) => OgLI18n.instance.t('shell', key);
    String common(String key) => OgLI18n.instance.t('common', key);
    switch (code) {
      case 'exists':
        return repoT('alreadyExists');
      case 'notFound':
        return shell('errorNotFound');
      case 'conflict':
      case 'staleSha':
        return shell('errorConflict');
      case 'rateLimit':
        return shell('errorRateLimited');
      case 'auth':
      case 'forbidden':
        return shell('errorAuth');
      case 'invalidPath':
        return common('pathInvalid');
      case 'emptyContent':
        return common('pathEmptyContent');
      case 'treeTruncated':
      case 'tooManyFiles':
        return repoT('dirTooLarge');
      case 'invalidRepo':
      case 'unsupported':
      case 'isDirectory':
      case 'notDirectory':
      case 'aborted':
        // 仓库标识 / 操作类型 / 目标类型不符 / 批次被前序失败中止：
        // 都属于"服务端拒绝了这次操作"一类，比"未知错误"更能定位。
        return shell('errorRejected');
      default:
        return shell('errorUnknown');
    }
  }

  void reportFailures(
    RepoFileResult result,
    String Function(String error) wrap,
  ) {
    // 页面可能已退出（写操作在途返回上一页）：不要在已卸载 State 上弹通知。
    if (!mountedNow()) {
      return;
    }
    // ① 通知中心 / 调试日志：**每个失败项各记一条**，带文件路径，不去重、
    //    不截断数量——这是普通用户能看到的"最大日志源"，丢了就没处查。
    if (!result.ok) {
      OgLAppLog.instance.add(
        repoT('repo'),
        ogLDiagnoseBatch(result),
        severity: OgLNoticeSeverity.warning,
        logLevel: 'ERR',
      );
      for (final RepoFileItemResult item in result.items) {
        if (item.ok) {
          continue;
        }
        OgLAppLog.instance.add(
          repoT('repo'),
          ogLDiagnoseItem(item),
          severity: OgLNoticeSeverity.warning,
          logLevel: 'ERR',
        );
      }
    }
    // ② 用户提示：同因失败聚合，但**列出受影响文件**，让人分得清
    //    「002 错误」发生在哪些文件上（此前按文案去重，文件全丢了）。
    final Map<String, List<String>> byError = <String, List<String>>{};
    for (final RepoFileItemResult item in result.items) {
      if (item.ok) continue;
      // ★ 3批C P1-2：RepoFileItemResult.error 形如 "code: 逐文件中文说明"，
      //   按 code 分组才能聚合；界面文案由 repoFileErrorLabel 映射人话。
      final String raw = item.error ?? 'failed';
      final int sep = raw.indexOf(':');
      final String code = sep > 0 ? raw.substring(0, sep) : raw;
      byError.putIfAbsent(code, () => <String>[]).add(item.path);
    }
    // 冲突处置弹窗只弹一次（见下）。
    bool conflictShown = false;
    for (final MapEntry<String, List<String>> entry in byError.entries) {
      if (entry.key == 'conflict' || entry.key == 'staleSha') {
        // 基线过期 / 冲突不再只弹一句 errorConflict：走冲突处置弹窗。
        //
        // ★ audit15 b1c #20：一次批量里同时有 `conflict` 与 `staleSha` 两组时
        //   此前会各弹一次 → 两个冲突对话框叠在一起。这里只弹一次。
        if (conflictShown) {
          continue;
        }
        conflictShown = true;
        unawaited(_resolveWriteConflict());
        continue;
      }
      final String files = entry.value.length <= 3
          ? entry.value.join(' / ')
          : '${entry.value.take(3).join(' / ')} '
              '${repoT('andNMoreFiles', {
                  'count': '${entry.value.length - 3}'
                })}';
      final String message = '${wrap(repoFileErrorLabel(entry.key))}（$files）';
      _notifier?.warning(message);
    }
  }

  /// 写操作返回基线过期 / 冲突时的最小处置闭环（重试 = 重新读取后由用户再试 / 取消）。
  ///
  /// 与 `domain/ix/ix_conflict.dart` 的 `IxConflictPrompt` 差距（如实登记）：
  /// - 按 arch 规则展示层不能直连 `domain/ix`（只可依赖 `kernel/contract`），
  ///   且 [IxConflictPrompt] 的 label 为中文硬编码、没有 i18n key，直接渲染会绕开
  ///   全部 38 语种；这里改用契约层 [resolveConflictActions] 判定可处置动作，
  ///   按钮文案复用 `repo` / `common` / `shell` 既有键，不新增 key。
  /// - `viewDiff` 的三方差异页与远端预览 API 均不可得，无法生成差异视图；
  /// - 重放写操作需要原始操作闭包（含入口对象 / 内容），[reportFailures] 只收到
  ///   结果集合，故「重试」落为 [reload] 刷新最新目录/文件后由用户重新发起，
  ///   而不是自动覆盖（也避免在未看清差异时静默强推）。
  Future<void> _resolveWriteConflict() async {
    if (!mountedNow()) {
      return;
    }
    final List<ConflictAction> actions =
        resolveConflictActions(WriteConflict.staleSha);
    final bool canRetry = actions.contains(ConflictAction.retry) ||
        actions.contains(ConflictAction.pullRemote) ||
        actions.contains(ConflictAction.viewDiff) ||
        actions.contains(ConflictAction.forceOverwrite);
    final bool? retry = await ogLShowDialog<bool>(
      context: _ctx,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('shell', 'errorConflict')),
        content: Text(OgLI18n.instance.t('common', 'writeConflictStaleSha')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(repoT('cancel')),
          ),
          if (canRetry)
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(repoT('retry')),
            ),
        ],
      ),
    );
    if (retry != true || !mountedNow()) {
      return;
    }
    await reload();
  }

  /// 新建条目（文件 / 目录）。**单一 "+" 入口**。
  ///
  /// - 路径以 `/` 结尾 → **建目录**（用 `.gitkeep` 占位；Git 不跟踪空目录）；
  /// - 否则 → **建文件**，内容**必填**（禁止空文件）；
  /// - 路径禁止中文 / 全角 / 特殊字符（见 `util/path_rules.dart`）。
  Future<void> createFile() async {
    if (!canWrite) {
      _notifier?.warning(repoT('noWritePerm'));
      return;
    }
    // 防重复点按：写操作在途时不再开新的新建对话框。
    if (isBusyNow()) {
      return;
    }
    final String dir = dirNow();
    newPath.text = dir.isEmpty ? '' : '$dir/';
    final TextEditingController content = TextEditingController();
    final bool? ok = await ogLShowDialog<bool>(
      context: _ctx,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext _, StateSetter setLocal) {
          final bool directory = newPath.text.trim().endsWith('/');
          // ★ 校验在对话框**内**实时做（UI 审计 U1）：校验后置会导致
          //   "关框才发现非法 → content 已 dispose → 用户多行输入全丢"。
          final String raw = newPath.text.trim();
          final String? pathError = raw.isEmpty
              ? null
              : ogLValidateRepoEntryPath(raw, directory: directory);
          final String? contentError =
              directory ? null : ogLValidateFileContent(raw, content.text);
          final bool canCreate =
              raw.isNotEmpty && pathError == null && contentError == null;
          return AlertDialog(
            title: Text(directory ? repoT('newDirectory') : repoT('newFile')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  TextField(
                    controller: newPath,
                    autofocus: true,
                    onChanged: (String _) => setLocal(() {}),
                    decoration: InputDecoration(
                      labelText: repoT('pathLabel'),
                      hintText: repoT('pathHint'),
                      helperText: repoT('pathHintSlash'),
                      errorText: pathError,
                    ),
                  ),
                  const SizedBox(height: OgLSpace.md),
                  if (directory)
                    Text(repoT('gitkeepHint'))
                  else
                    TextField(
                      controller: content,
                      minLines: 4,
                      maxLines: 8,
                      // ★ 必须 onChanged：否则输入正文不触发 setLocal，canCreate 不会重算，
                      //   「创建」按钮永远禁用（校验也在 builder 里实时做）。
                      onChanged: (String _) => setLocal(() {}),
                      style: const TextStyle(
                        fontFamily: kOglMonoFamily,
                        fontSize: OgLFont.monoMd,
                      ),
                      decoration: InputDecoration(
                        labelText: repoT('contentRequired'),
                        errorText: contentError,
                      ),
                    ),
                  const SizedBox(height: OgLSpace.sm),
                  Text(
                    repoT('pathCharsetHint'),
                    style: TextStyle(fontSize: OgLFont.monoSm),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(repoT('cancel')),
              ),
              FilledButton(
                onPressed: canCreate
                    ? () => Navigator.of(dialogContext).pop(true)
                    : null,
                child: Text(repoT('create')),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !mountedNow()) {
      content.dispose();
      return;
    }
    // 对话框期间可能已有另一个写操作在途（快速连点 FAB 会叠出多个对话框）：
    // 确认时再拦一次，保证同一时刻只有一次写。
    if (isBusyNow()) {
      content.dispose();
      return;
    }
    final String raw = newPath.text.trim();
    final bool directory = raw.endsWith('/');
    final String? pathError =
        ogLValidateRepoEntryPath(raw, directory: directory);
    if (pathError != null) {
      content.dispose();
      _notifier?.warning(pathError);
      return;
    }
    final String path = directory ? ogLGitKeepPathFor(raw) : raw;
    final String? contentError = ogLValidateFileContent(path, content.text);
    if (contentError != null) {
      content.dispose();
      _notifier?.warning(contentError);
      return;
    }
    // 同名条目已存在 → 先拦下（GitHub 同名 PUT 会 422，这里给清晰原因）。
    final bool exists = entriesNow().any((GhContent e) => e.path == path);
    if (exists) {
      content.dispose();
      _notifier?.warning(repoT('alreadyExists', {'path': path}));
      return;
    }
    setOpState(true, '');
    try {
      // 新建走文件操作服务（`RepoFileService.create`）：路径与内容先在服务端
      // 规则里校验，写入带**文件级基线**（create 不覆盖既有文件）。
      final RepoFileResult result = await surface.repoFiles.create(
        fullName,
        branch,
        path,
        content.text,
        message: directory ? 'chore: add directory $raw' : 'chore: add $path',
      );
      if (!result.ok) {
        reportFailures(
          result,
          (String shownErr) => repoT('branchCreateFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result(
        '仓库',
        directory ? repoT('dirCreated') : repoT('fileCreated'),
        path,
      );
      if (!mountedNow()) {
        return;
      }
      _notifier?.success(
        directory
            ? repoT('createdDir', {'path': raw})
            : repoT('createdPath', {'path': path}),
      );
      await reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mountedNow()) {
        _notifier?.warning(
            repoT('branchCreateFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      content.dispose();
      if (mountedNow()) {
        setOpState(false, '');
      }
    }
  }

  Future<void> deleteEntry(GhContent entry) async {
    if (!canWrite) {
      _notifier?.warning(repoT('noWritePerm'));
      return;
    }
    if (isBusyNow()) {
      return;
    }
    if (entry.isDirectory) {
      await deleteDirectory(entry);
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      // ignore: use_build_context_synchronously
      context: _ctx,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('deleteFileAction')),
        content: Text(repoT('deleteFileDesc', {'path': entry.path})),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(repoT('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mountedNow()) {
      return;
    }
    if (isBusyNow()) {
      return;
    }
    setOpState(true, '');
    try {
      // 删除走文件操作服务（`RepoFileService.delete`）：服务先探测目标、
      // 用**文件级基线**删除（乐观锁：不会删错版本），失败折叠进 `items`。
      final RepoFileResult result = await surface.repoFiles.delete(
        fullName,
        branch,
        entry.path,
        message: 'chore: delete ${entry.path}',
        expectedFileSha: entry.sha,
      );
      if (!result.ok) {
        reportFailures(
          result,
          (String shownErr) => repoT('branchDeleteFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result('仓库', repoT('branchDeleted'), entry.path);
      if (!mountedNow()) {
        return;
      }
      clearFileIf(entry.path);
      _notifier?.success(repoT('deletedPath', {'path': entry.path}));
      await reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mountedNow()) {
        _notifier?.warning(
            repoT('branchDeleteFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mountedNow()) {
        setOpState(false, '');
      }
    }
  }

  /// 删除**目录**（含其下全部文件，一次原子提交）。
  ///
  /// 为什么单列：Git 不跟踪空目录，目录本身只是一组文件路径的前缀，
  /// 因此"删目录"= 删掉该前缀下的**全部 blob**。实际删除交给文件操作服务
  /// （`isDirectory: true`）：服务端重新展开前缀、按 ≤200 个文件一批串行提交
  /// （基线链式推进），**不再有页面级 200 文件上限**；这里的预扫描只用于
  /// 确认对话框的文件计数，以及提前拦下截断 / 空目录。
  Future<void> deleteDirectory(GhContent entry) async {
    final String prefix = '${entry.path}/';
    final List<String> paths = <String>[];
    try {
      final GhTree tree = await surface.domain.api.tree(
        fullName,
        branch: branch,
      );
      if (tree.truncated) {
        if (mountedNow()) {
          _notifier?.warning(repoT('dirTooLarge'));
        }
        return;
      }
      for (final GhTreeEntry node in tree.entries) {
        if (node.isFile && node.path.startsWith(prefix)) {
          paths.add(node.path);
        }
      }
    } catch (error) {
      if (mountedNow()) {
        _notifier
            ?.warning(repoT('readDirFailed', {'error': ogLUserError(error)}));
      }
      return;
    }
    if (!mountedNow()) {
      return;
    }
    if (paths.isEmpty) {
      _notifier?.warning(repoT('noDeletableFiles'));
      return;
    }
    if (!mountedNow()) {
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      // ignore: use_build_context_synchronously
      context: _ctx,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('deleteDirAction')),
        content: Text(
          repoT('deleteDirDesc', {'path': entry.path, 'count': paths.length}) +
              repoT('deleteDirDesc2'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(repoT('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mountedNow()) {
      return;
    }
    if (isBusyNow()) {
      return;
    }
    setOpState(true, repoT('opPreparing'));
    try {
      // 目录递归删除走文件操作服务：服务端展开 → 逐批提交（≤200/批，基线
      // 链式推进）；进度经 [onProgress] 摊到列表顶部（见 [onRepoProgress]）。
      final RepoFileResult result = await surface.repoFiles.delete(
        fullName,
        branch,
        entry.path,
        isDirectory: true,
        message: 'chore: delete directory ${entry.path}',
        onProgress: onRepoProgress,
      );
      if (!result.ok) {
        reportFailures(
          result,
          (String shownErr) => repoT('deleteDirFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result('仓库', repoT('dirDeleted'),
          repoT('dirDeletedMeta', {'path': entry.path, 'count': paths.length}));
      if (!mountedNow()) {
        return;
      }
      // ★ audit15 b1c #22：目录被删 → 若正打开的文件在该目录下，也要把
      //   查看器清掉（此前只在删单文件时调 clearFileIf）。
      clearFileIf(entry.path);
      _notifier?.success(repoT('dirDeletedPath', {'path': entry.path}));
      await reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mountedNow()) {
        _notifier
            ?.warning(repoT('deleteDirFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mountedNow()) {
        setOpState(false, '');
      }
    }
  }

  /// 重命名**文件**（一次提交：新增新路径 + 删除旧路径，由文件操作服务完成）。
  ///
  /// 目录重命名不在此支持：它需要逐个文件搬运内容，代价与风险都高，
  /// 会明确提示用户（不静默失败）。
  Future<void> renameEntry(GhContent entry) async {
    if (!canWrite) {
      _notifier?.warning(repoT('noWritePerm'));
      return;
    }
    if (entry.isDirectory) {
      _notifier?.warning(repoT('renameDirUnsupported'));
      return;
    }
    final TextEditingController target =
        TextEditingController(text: entry.path);
    final bool? ok = await ogLShowDialog<bool>(
      context: _ctx,
      // ★ audit15 b1c #21：与 `createFile` 的实时校验对齐 —— 此前确认按钮
      //   无条件可点，用户填了非法新路径 → 对话框关闭 + 输入丢失 + 才弹提示。
      //   现在框内实时校验（非法即禁用确认并显示原因），和新建文件同一口径。
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext _, StateSetter setLocal) {
          final String raw = target.text.trim();
          final String? pathError = raw.isEmpty || raw == entry.path
              ? null
              : ogLValidateRepoEntryPath(raw, directory: false);
          final bool canRename = raw.isNotEmpty && pathError == null;
          return AlertDialog(
            title: Text(repoT('renameFileTitle')),
            content: TextField(
              controller: target,
              autofocus: true,
              onChanged: (String _) => setLocal(() {}),
              decoration: InputDecoration(
                labelText: repoT('newPath'),
                helperText: repoT('pathCharsetHintShort'),
                errorText: pathError,
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(repoT('cancel')),
              ),
              FilledButton(
                onPressed: canRename
                    ? () => Navigator.of(dialogContext).pop(true)
                    : null,
                child: Text(repoT('rename')),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !mountedNow()) {
      target.dispose();
      return;
    }
    final String next = target.text.trim();
    target.dispose();
    if (next == entry.path) {
      return;
    }
    final String? pathError = ogLValidateRepoEntryPath(next, directory: false);
    if (pathError != null) {
      _notifier?.warning(pathError);
      return;
    }
    if (ogLIsGitKeep(next)) {
      _notifier?.warning(repoT('gitkeepNotRenamable'));
      return;
    }
    if (isBusyNow()) {
      return;
    }
    setOpState(true, repoT('opPreparing'));
    try {
      // 重命名走文件操作服务：服务内部先读旧内容（文本走 `commitFiles`、
      // 二进制 / 符号链接 / 大文件走 Blobs 或 sha 引用，字节精确），再一次
      // 提交「写新路径 + 删旧路径」——不经过页面缓存，旧内容不会被回写。
      final RepoFileResult result = await surface.repoFiles.rename(
        fullName,
        branch,
        entry.path,
        next,
        message: 'chore: rename ${entry.path} -> $next',
        onProgress: onRepoProgress,
      );
      if (!result.ok) {
        reportFailures(
          result,
          (String shownErr) => repoT('branchRenameFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance
          .result('仓库', repoT('branchRenamed'), '${entry.path} → $next');
      if (!mountedNow()) {
        return;
      }
      _notifier?.success(repoT('renamedTo', {'path': next}));
      await reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mountedNow()) {
        _notifier?.warning(
            repoT('branchRenameFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mountedNow()) {
        setOpState(false, '');
      }
    }
  }

  /// 原始下载直链（路径分段做 URL 编码）。
  Future<void> downloadEntry(GhContent entry) async {
    if (entry.isDirectory) {
      _notifier?.warning(repoT('noDownloadLink'));
      return;
    }
    try {
      // 取法由表面桥统一决定（见 `SurfaceBridge.planRepoFileDownload`）：
      // 不加速 → API + 认证；加速（公开仓库 + 自备通道）→ 代理 + raw 链接。
      final ({List<String> urls, Map<String, String> headers}) plan =
          await surface.planRepoFileDownload(
        fullName: fullName,
        path: entry.path,
        branch: branch,
        repoPrivate: repoPrivate,
        size: entry.size,
      );
      // TOKEN-EXIT-01: 计划里的最终地址若带令牌发往非 GitHub 主机，先警告。
      if (!mountedNow()) {
        return;
      }
      final bool allowed = await ogLGuardTokenExitDownload(
        // ignore: use_build_context_synchronously
        _ctx,
        url: plan.urls.first,
        headers: plan.headers,
        targetSummary: ghPathName(entry.path),
      );
      if (!allowed) {
        if (mountedNow()) {
          _notifier?.warning(repoT('tokenExitCancelled', <String, Object?>{
            'host': Uri.tryParse(plan.urls.first)?.host ?? plan.urls.first,
          }));
        }
        return;
      }
      await surface.domain.downloads.enqueue(
        url: plan.urls.first,
        fallbackUrls: plan.urls.skip(1).toList(),
        headers: plan.headers,
        fileName: ghPathName(entry.path),
        category: IxDownloadCategory.repo,
        connections: surface.settings.settings.downloadConnections,
      );
      if (!mountedNow()) {
        return;
      }
      // ignore: use_build_context_synchronously
      OgLDownloadNotice.instance.show(_ctx, surface,
          message: repoT('addedToDownload', {'name': ghPathName(entry.path)}));
    } catch (error) {
      if (mountedNow()) {
        _notifier?.warning(
            repoT('addDownloadFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  void showEntryDetails(GhContent entry) {
    final ThemeData theme = Theme.of(_ctx);
    final String url = rawUrlOf(entry) ?? '';
    ogLShowDialog<void>(
      context: _ctx,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(ghPathName(entry.path)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              detailRow(theme, repoT('pathLabel'), entry.path),
              detailRow(theme, repoT('typeLabel'),
                  entry.isDirectory ? repoT('dir') : repoT('file')),
              if (!entry.isDirectory)
                detailRow(theme, repoT('sizeLabel'), ghSizeText(entry.size)),
              detailRow(theme, 'SHA', entry.sha.isEmpty ? '—' : entry.sha),
              if (url.isNotEmpty) detailRow(theme, repoT('directLink'), url),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              await ogLCopyText(entry.path, tag: '路径');
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
                _notifier?.success(repoT('pathCopied'));
              }
            },
            child: Text(repoT('copyPath')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(repoT('close')),
          ),
        ],
      ),
    );
  }

  Widget detailRow(ThemeData theme, String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: OgLSpace.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: theme.textTheme.labelSmall),
            SelectableText(
              value,
              style: const TextStyle(
                  fontFamily: kOglMonoFamily, fontSize: OgLFont.monoSm),
            ),
          ],
        ),
      );

  Future<void> showEntryMenu(GhContent entry) async {
    final ThemeData theme = Theme.of(_ctx);
    await ogLShowSheet<void>(
      context: _ctx,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: Icon(
                ogLFileVisualFor(entry.path, isDirectory: entry.isDirectory)
                    .icon,
                color:
                    ogLFileVisualFor(entry.path, isDirectory: entry.isDirectory)
                        .color,
              ),
              title: Text(
                ghPathName(entry.path),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(entry.isDirectory ? repoT('dir') : repoT('file')),
            ),
            const Divider(height: 1),
            if (!entry.isDirectory)
              ListTile(
                leading: const Icon(OgLIcons.openExternal),
                title: Text(OgLI18n.instance.t('common', 'openWith')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(onShowOpenWith(entry));
                },
              ),
            if (!entry.isDirectory)
              ListTile(
                leading: const Icon(OgLIcons.downloadOutlined),
                title: Text(repoT('download')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(downloadEntry(entry));
                },
              ),
            ListTile(
              leading: const Icon(OgLIcons.infoOutline),
              title: Text(repoT('detailInfo')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                showEntryDetails(entry);
              },
            ),
            if (canWrite && !entry.isDirectory)
              ListTile(
                leading: const Icon(OgLIcons.driveFileRenameOutline),
                title: Text(repoT('rename')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(renameEntry(entry));
                },
              ),
            if (canWrite)
              ListTile(
                leading: Icon(OgLIcons.delete, color: theme.colorScheme.error),
                title: Text(
                  entry.isDirectory
                      ? repoT('deleteDirAction')
                      : repoT('deleteFileAction'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(deleteEntry(entry));
                },
              ),
          ],
        ),
      ),
    );
  }
}

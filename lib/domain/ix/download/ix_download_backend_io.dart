/// L2 中枢级 · 下载后端的**原生实现**（`background_downloader` + `dart:io`）。
///
/// 负责：后台下载入队、暂停 / 继续 / 取消、落盘路径、成品读回（大小 / sha256 /
/// 删除）。**所有 `File` / `Directory` 的使用都隔离在本文件里**，
/// `ix_download.dart` 本体不碰 `dart:io`。
library;

import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';

import '../ix_download.dart';

/// 按平台创建下载后端。
IxDownloadBackend createDownloadBackend() => IoDownloadBackend();

/// 原生下载后端（`background_downloader`）。
class IoDownloadBackend implements IxDownloadBackend {
  /// 创建后端（含订阅库的更新流）。
  IoDownloadBackend({FileDownloader? downloader, bool subscribeEvents = true})
      : _downloader = downloader ?? FileDownloader() {
    // ★ 6批C P1-1：单测可关闭事件订阅（避免 connectivity 平台通道依赖）。
    if (subscribeEvents) {
      _subscription = _downloader.updates.listen(_onUpdate);
    }
  }

  final FileDownloader _downloader;
  final StreamController<IxDownloadEvent> _events =
      StreamController<IxDownloadEvent>.broadcast();

  /// 本层任务 id → 库任务（暂停 / 继续 / 取消要传库对象）。
  final Map<String, DownloadTask> _tasks = <String, DownloadTask>{};

  /// 库任务 id → 本层任务 id（库的更新事件只有它自己的 id）。
  final Map<String, String> _idsByLibraryId = <String, String>{};

  /// 每个任务 id 的入队代次（`enqueue` 时 +1）。事件带代次 → 管理器丢弃迟到事件。
  final Map<String, int> _rounds = <String, int>{};

  StreamSubscription<TaskUpdate>? _subscription;

  /// 落盘目录裁决器（装配根注入；`null` = 应用私有目录，见契约注释）。
  Future<String?> Function()? _downloadDirProvider;

  @override
  set downloadDirProvider(Future<String?> Function()? provider) {
    _downloadDirProvider = provider;
  }

  @override
  Stream<IxDownloadEvent> get events => _events.stream;

  @override
  bool get canReadLocalFile => true;

  @override
  bool get supportsRanged => true;

  @override
  bool get supportsPauseResume => true;

  /// 构造库任务（`pathFor` 与 `enqueue` 共用同一份参数，保证 taskId 一致）。
  ///
  /// ★ 落盘去处跟随存储裁决（[downloadDirProvider]）：
  ///   - 公共目录档（用户拿到 ogl 权限）→ `directory` 指向
  ///     `/storage/emulated/0/ogl/download/…`，**直接写用户可见目录**；
  ///   - SAF / 内部档 → 裁决器返回的是私有根，行为与旧版一致
  ///     （SAF 档完成后仍由导出器粘贴过去）；
  ///   - 裁决器不可用 / 抛异常 → 回退旧版私有目录，**绝不阻塞下载**。
  ///
  /// 注意：库的 `directory` 是**相对** baseDirectory 的路径；这里在桌面 /
  /// 公共目录场景传绝对路径，用 [BaseDirectory.root]（库对 root + 以 `/`
  /// 开头的 directory 会按绝对路径处理）。
  Future<DownloadTask> _build(IxDownloadSpec spec) async {
    final ({String directory, BaseDirectory base}) resolvedDir =
        await _resolveDirectory(spec);
    return DownloadTask(
      url: spec.url,
      filename: spec.fileName,
      directory: resolvedDir.directory,
      baseDirectory: resolvedDir.base,
      headers: spec.headers,
      updates: Updates.statusAndProgress,
      allowPause: true,
      retries: 2,
    );
  }

  /// 落盘目录的解析（`_build` 与 [resolveUniqueSavePath] 共用一份口径，
  /// 保证「探测到的路径」与「库任务真正写的路径」永远一致）。
  Future<({String directory, BaseDirectory base})> _resolveDirectory(
    IxDownloadSpec spec,
  ) async {
    String directory = 'ogl/download/${spec.folder}';
    BaseDirectory base = BaseDirectory.applicationDocuments;
    try {
      final String? resolved = await _downloadDirProvider?.call();
      if (resolved != null && resolved.isNotEmpty) {
        directory = '$resolved/${spec.folder}';
        base = BaseDirectory.root;
      }
    } catch (_) {
      // 裁决失败：维持私有目录（下载可用性优先）。
    }
    return (directory: directory, base: base);
  }

  @override
  Future<String> resolveUniqueSavePath(
    IxDownloadSpec spec, {
    String? intendedPath,
  }) async {
    final String base;
    if (intendedPath == null || intendedPath.isEmpty) {
      base = await pathFor(spec);
    } else {
      base = intendedPath;
    }
    // ★ 批 11 · C-03/C-04 收敛：**绝不返回已存在的路径**。
    //   用 `File.create(exclusive: true)` 原子占位：并发两个任务抢同一个
    //   `a (1).zip` 时只有一个能创建成功，另一个自动顺延到 `a (2)`
    //   —— 同时解决「探测异常 fail-open 覆盖」与「TOCTOU 竞态」。
    //   占位文件仅用于判定，创建成功后立即删除，把干净的目标路径
    //   交还下载器（库任务 / 分片引擎各自以写模式打开，不冲突）。
    Future<bool> claim(String path) async {
      try {
        // `exclusive: true` 在文件已存在时抛 FileSystemException——
        // 这正是我们要的原子互斥（Dart 的 FileMode 没有 O_EXCL）。
        await File(path).create(exclusive: true);
        await File(path).delete();
        return true;
      } on FileSystemException catch (error) {
        // 已存在 / 目录不存在 / 无权限：都视为「这个位置拿不到」，
        // 绝不把它当成可用路径返回（数据无价，失败必须闭合）。
        if (await File(path).exists()) {
          return false; // 单纯撞名 → 由调用方顺延
        }
        throw FileSystemException('无法为下载目标创建独占占位：$path（${error.message}）');
      }
    }

    final File candidate = File(base);
    // ★ 1批C P0-1：下载分类目录此前无人创建 → 首次下载 claim 必抛。
    await candidate.parent.create(recursive: true);
    if (await claim(base)) {
      return base;
    }
    final String dir = candidate.parent.path;
    if (dir == base || dir.isEmpty) {
      throw FileSystemException('下载目标已存在且无法确定目录：$base');
    }
    final String name = candidate.uri.pathSegments.last;
    final int dot = name.lastIndexOf('.');
    final String stem = dot > 0 ? name.substring(0, dot) : name;
    final String ext = dot > 0 ? name.substring(dot) : '';
    for (int i = 1; i < 1000; i++) {
      final String next = '$dir/$stem ($i)$ext';
      if (await claim(next)) {
        return next;
      }
    }
    // 999 个都已占用：失败闭合，绝不返回可覆盖的旧路径。
    throw FileSystemException('下载目录已存在 1000 个同名候选，拒绝覆盖：$base');
  }

  @override
  Future<String> pathFor(IxDownloadSpec spec) async {
    try {
      return await (await _build(spec)).filePath();
    } catch (_) {
      // ★ 1批C P2-5：绝不退回裸文件名（相对路径会写进进程 CWD）。
      rethrow;
    }
  }

  @override
  Future<void> enqueue(IxDownloadSpec spec) async {
    final DownloadTask task = await _build(spec);
    // ★ 同一 taskId 的旧终态记录必须先清：库对「已完成/已失败」的 taskId
    //   重新 enqueue 会拒绝或直接补一个旧状态事件——于是「下载 → 移除 →
    //   再下载同一条」第二次必然失败且无任何界面提示（横幅也不弹）。
    //   先 cancel 再 enqueue = 库内重置该 id 的状态机。
    try {
      await _downloader.cancelTaskWithId(task.taskId);
    } catch (_) {
      // 无旧任务时忽略。
    }
    _tasks[spec.id] = task;
    _idsByLibraryId[task.taskId] = spec.id;
    _rounds[spec.id] = (_rounds[spec.id] ?? 0) + 1;
    _touchRound(spec.id);
    try {
      await _downloader.enqueue(task);
    } catch (error) {
      // ★ 审计 b4b #8（v28.14）：入队失败此前不回滚 —— `hasLiveTask(id)`
      //   恒为 true，用户 resume() 不会重新入队而是对不存在的库任务
      //   空转，界面永远卡在「排队中」。失败就把登记撤掉再抛。
      _tasks.remove(spec.id);
      _idsByLibraryId.remove(task.taskId);
      _rounds[spec.id] = (_rounds[spec.id] ?? 1) - 1;
      rethrow;
    }
  }

  /// 是否还有**活跃**的库任务。
  ///
  /// ★ 终态（complete / failed / canceled / notFound）必须移除 `_tasks` 记录：
  ///   此前只增不删 → 对所有曾入队过的 id 永远返回 true → resume() 走
  ///   `_backend.resume`（对已终结任务为空操作）而不是「重新入队」，
  ///   界面随后 _applyStatus(running) 永久停在「下载中」；同时 _tasks /
  ///   _idsByLibraryId 无界增长、id 复用时 hasLiveTask 仍是旧状态。
  @override
  bool hasLiveTask(String id) => _tasks.containsKey(id);

  @override
  Future<bool> openFile(String path) async {
    try {
      // 库的 openFile 用 FileProvider（Android）/ UIDocumentInteraction（iOS）
      // / 系统默认关联（桌面）打开文件；不依赖 file:// URI 跨应用共享。
      return await _downloader.openFile(filePath: path);
    } catch (_) {
      return false;
    }
  }

  @override
  int roundOf(String id) => _rounds[id] ?? 0;

  @override
  Future<void> pause(String id) async {
    final DownloadTask? task = _tasks[id];
    if (task != null) {
      await _downloader.pause(task);
    }
  }

  @override
  Future<void> resume(String id) async {
    final DownloadTask? task = _tasks[id];
    if (task != null) {
      await _downloader.resume(task);
    }
  }

  @override
  Future<void> cancel(String id) async {
    final DownloadTask? task = _tasks[id];
    if (task != null) {
      await _downloader.cancelTaskWithId(task.taskId);
    }
    _forget(id);
  }

  /// 待回收的旧代次上限（★ 批2B #13）。
  ///
  /// `_rounds` 此前只增不减（taskId 由 url+文件名派生，随会话无界增长）。
  /// 清掉会引入「旧代事件冒充新代」的风险，因此改为**限额 + 只删最旧的**：
  /// 刚被清理的代次不可能还有迟到事件（事件只来自当前活跃任务）。
  static const int _maxRememberedRounds = 256;
  final Map<String, int> _roundsOrder = <String, int>{};
  int _roundsTick = 0;

  void _touchRound(String id) {
    final int tick = ++_roundsTick;
    _roundsOrder.remove(id);
    _roundsOrder[id] = tick;
    while (_roundsOrder.length > _maxRememberedRounds) {
      final String oldest = _roundsOrder.keys.first;
      _roundsOrder.remove(oldest);
      _rounds.remove(oldest);
    }
  }

  /// 忘记某任务（终态 / 取消后）：清 `_tasks` 与反向表；`_rounds` 按[限额]
  /// 保留（代次仍只增，只把最老的代次回收掉）。
  void _forgetByTaskId(String taskId) {
    final String? id = _idsByLibraryId.remove(taskId);
    if (id != null) {
      _tasks.remove(id);
      _touchRound(id);
    }
  }

  void _forget(String id) {
    final DownloadTask? task = _tasks.remove(id);
    final String? taskId = task?.taskId;
    if (taskId != null && _idsByLibraryId[taskId] == id) {
      _idsByLibraryId.remove(taskId);
    }
    _touchRound(id);
  }

  @override
  Future<int?> completedSize(String id, {String? path}) async {
    final File? file = await _fileOf(id, path);
    if (file == null) {
      return null;
    }
    try {
      return await file.length();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> fileSha256(String id, {String? path}) async {
    final File? file = await _fileOf(id, path);
    if (file == null) {
      return null;
    }
    try {
      return (await sha256.bind(file.openRead()).first).toString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> deleteFile(String id, {String? path}) async {
    final File? file = await _fileOf(id, path);
    if (file == null || !await file.exists()) {
      return; // 不存在视为已删除
    }
    // ★ 1批C P1-6：删除失败必须外抛，上层据此如实显示「坏文件未能删除」。
    await file.delete();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _events.close();
  }

  /// 把库的更新翻译成本层的状态 / 进度事件。
  void _onUpdate(TaskUpdate update) {
    if (_events.isClosed) {
      return;
    }
    if (update is TaskStatusUpdate) {
      final String taskId = update.task.taskId;
      final String? id = _idsByLibraryId[taskId];
      if (id == null) {
        return;
      }
      _events.add(
        IxDownloadEvent.state(
          id,
          _mapStatus(update.status),
          error: update.exception?.description,
          round: _rounds[id] ?? 0,
        ),
      );
      // 终态后从活跃表移除（见 hasLiveTask 注释）。
      if (update.status == TaskStatus.complete ||
          update.status == TaskStatus.canceled ||
          update.status == TaskStatus.failed ||
          update.status == TaskStatus.notFound) {
        _forgetByTaskId(taskId);
      }
      return;
    }
    if (update is TaskProgressUpdate) {
      final String? id = _idsByLibraryId[update.task.taskId];
      if (id == null) {
        return;
      }
      final int total =
          update.expectedFileSize > 0 ? update.expectedFileSize : 0;
      // ★ 库对终态补发的 progress 是负数（progressFailed=-1.0 等），
      //   不守卫会算出负的 received → 界面显示「-4.3 MB / 4.3 MB」。
      final double clamped = update.progress < 0 ? 0 : update.progress;
      final int received = total > 0 ? (clamped * total).round() : 0;
      _events.add(
        IxDownloadEvent.progress(id,
            received: received,
            total: total,
            // ★ D-5：服务端没给 Content-Length（chunked / 部分 CDN）时
            //   `total` 恒 0、`received` 也算不出来 → 此前进度恒 0 B、
            //   无进度条无速率，界面看起来完全卡死。把库已经给的
            //   `progress`（0..1）原样带上去，界面据此画「进行中 x%」。
            fraction: total > 0 ? null : clamped.clamp(0.0, 1.0),
            round: _rounds[id] ?? 0),
      );
    }
  }

  /// 解析任务对应的本地文件（不存在返回 `null`，**不抛**）。
  ///
  /// [path] 为调用方给出的落盘路径（`savePath`）时**优先使用它**：
  /// 分片引擎自己写盘的任务从未进过库队列（`_tasks[id] == null`），
  /// 只按 id 查库表会一律返回 `null`，于是刚下好的成品被读成"不存在"。
  Future<File?> _fileOf(String id, String? path) async {
    final String? explicit = (path == null || path.isEmpty) ? null : path;
    try {
      if (explicit != null) {
        final File file = File(explicit);
        return await file.exists() ? file : null;
      }
      final DownloadTask? task = _tasks[id];
      if (task == null) {
        return null;
      }
      final File file = File(await task.filePath());
      if (!await file.exists()) {
        return null;
      }
      return file;
    } catch (_) {
      return null;
    }
  }

  /// 库状态 → 本应用状态。
  ///
  /// ★ 用 if 链而不是 switch：`TaskStatus` 是**第三方枚举**，
  ///   - 写成穷尽 switch + `default` 时，若该枚举的取值恰好被上面列全，
  ///     `default` 会被判为不可达（`--fatal-warnings` 直接红）；
  ///   - 去掉 `default` 又在枚举新增取值时变成「未穷尽」编译错误。
  ///   if 链对两种情况都成立，且语义就是「已知的逐个映射，其余归失败」。
  static IxDownloadStatus _mapStatus(TaskStatus status) {
    if (status == TaskStatus.enqueued) {
      return IxDownloadStatus.queued;
    }
    if (status == TaskStatus.running) {
      return IxDownloadStatus.running;
    }
    if (status == TaskStatus.complete) {
      return IxDownloadStatus.completed;
    }
    if (status == TaskStatus.paused) {
      return IxDownloadStatus.paused;
    }
    if (status == TaskStatus.canceled) {
      return IxDownloadStatus.canceled;
    }
    // ★ 库的指数退避重试窗口（非终态）：映射为排队，否则界面显示「失败」
    //   然后下一个 running 又把它改回来（闪烁）。
    if (status == TaskStatus.waitingToRetry) {
      return IxDownloadStatus.queued;
    }
    // failed / notFound / 该库将来新增的取值：一律按失败处理。
    return IxDownloadStatus.failed;
  }
}

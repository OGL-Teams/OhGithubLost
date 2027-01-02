/// L2 中枢级 · 内建下载器（**仅原生平台**；Web 无下载后端）。
///
/// ## 公开契约保持不变
/// [IxDownloadManager] / [IxDownloadTask] / [IxDownloadCategory] /
/// [IxDownloadStatus] 的名字与语义不变，页面（下载管理、Release、仓库文件）
/// 不碰实现、只读快照。唯一例外：`IxDownloadTask.error` 由裸 `String` 升级为
/// 结构化 [IxDownloadError]，只看字符串的调用点改读 `errorText` 即可。
///
/// ## 为什么要有"后端"
/// 把"怎么下载"抽成 [IxDownloadBackend]（本文件声明接口），实现收敛在
/// `ix_download_backend_io.dart`：`background_downloader` 提供后台下载、
/// 断点续传、队列与通知，成品落到应用文档目录。
/// `File` / `Directory` 的使用**全部**隔离在该实现里。
library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../kernel/contract/download_engine.dart';
import '../../kernel/contract/event_bus.dart';
import '../../kernel/contract/storage_export.dart';
import '../../kernel/diagnostics.dart';
import 'download/ix_download_backend_io.dart';
import 'download/ix_download_error.dart';
import 'download/ix_download_store.dart';
import 'download/ix_download_types.dart';
import 'ix_notify.dart';

export 'download/ix_download_store.dart';
export 'download/ix_download_types.dart';

part 'download/ix_download_integrity.dart';
part 'download/ix_download_rules.dart';
part 'ix/ix_download_export_part.dart';
part 'ix/ix_download_persist_part.dart';
part 'ix/ix_download_finish_part.dart';
part 'ix/ix_download_ranged_part.dart';

/// [IxDownloadTask.copyWith] 里「**未传** `error`」的哨兵。
///
/// Dart 的可选参数分不清"没传"与"传了 `null`"，而这两件事对 `error` 语义相反
/// （保留旧错误 / 清空），因此用私有实例做哨兵（`identical` 比较）。
const Object _kUnset = _UnsetSentinel();

/// 哨兵的私有类型（避免与外部任何 `const Object()` 撞车）。
class _UnsetSentinel {
  const _UnsetSentinel();
}

/// 一个下载任务的可读快照（不可变）。
@immutable
class IxDownloadTask {
  /// 创建快照。
  const IxDownloadTask({
    required this.id,
    required this.url,
    required this.fileName,
    required this.category,
    required this.savePath,
    required this.status,
    required this.received,
    required this.total,
    required this.bytesPerSecond,
    required this.createdAt,
    this.error,
    this.verified,
    this.accountId,
    this.fraction,
  });

  /// 任务 id。
  final String id;

  /// 源地址。
  final String url;

  /// 文件名。
  final String fileName;

  /// 分类。
  final IxDownloadCategory category;

  /// 保存路径（绝对路径）。
  ///
  /// **Web**：浏览器不给页面文件路径，这里放**下载地址**（成品由浏览器的
  /// 下载器落盘，位置由浏览器决定）——界面据此展示，而不是假装有一个本地路径。
  final String savePath;

  /// 状态。
  final IxDownloadStatus status;

  /// 已收字节。
  final int received;

  /// 总字节（0 表示未知）。
  final int total;

  /// 即时速率（字节 / 秒）。
  final double bytesPerSecond;

  /// 创建时间。
  final DateTime createdAt;

  /// 失败原因（结构化：分类 + 说明 + 诊断码；`null` = 没有失败）。
  ///
  /// ★ 曾经是裸 `String`：没有分类、没有诊断码，页面只能整段回显。
  ///   只看字符串的既有调用点改读 [errorText]（字段换成对象后
  ///   `Text(task.error!)` 不再能编译）。
  final IxDownloadError? error;

  /// 完整性校验结果（三态，**不谎称验过**）：
  /// - `true`：已按期望摘要校验**通过**；
  /// - `false`：校验过但**不匹配** —— 任务会被置为失败；
  /// - `null`：**没有摘要可比对**，或**本平台拿不到成品字节**（Web）——
  ///   界面须如实呈现为「未校验」。
  final bool? verified;

  /// 发起该任务的账号 id（`null` = 游客 / 未登录）。
  ///
  /// ★ D-2：此前任务没有账号归属 —— A 账号下载的私有仓库附件，切到 B 账号后
  ///   仍原样留在列表里（B 看到 A 的私有仓库名与文件名），点「重试」还会拿 B
  ///   的令牌去请求 A 的地址（必然 401/404，界面只说"失败"）。列表按账号过滤
  ///   即修复：文件不动，只决定"谁能看见这条记录"。
  final String? accountId;

  /// 进度比例（0..1）；**仅当总长未知**（[total] == 0）时由后端补上（D-5）。
  final double? fraction;

  /// 面向用户的错误文本（没有错误时为空串）。
  ///
  /// ★ 给"只认字符串"的既有调用点留的兼容出口：字段从 `String?` 换成
  ///   [IxDownloadError] 之后，`Text(task.error!)` 不再能编译，改读本 getter
  ///   即可（内容与原先的展示文本一致）。
  String get errorText => error?.message ?? '';

  /// 进度（总长未知时为 0）。
  ///
  /// ★ C-12：不再把超量字节静默裁成 1（100%）——服务端给了比声明总量
  ///   更多的数据是**异常**，裁掉就等于掩盖。保留真实比例，UI 层显示
  ///   >100% 时能如实提示「收到字节超出声明总量」。
  ///
  /// ★ D-5：总长未知（`total <= 0`）时改用后端给的 [fraction]（库的
  ///   `progress` 0..1）。此前恒返回 0 → 界面永远显示 0 B、无进度条。
  double get progress => total <= 0 ? (fraction ?? 0) : received / total;

  /// 百分比（0–100）。
  int get percent => (progress * 100).round();

  /// 是否仍在进行。
  bool get busy =>
      status == IxDownloadStatus.running || status == IxDownloadStatus.queued;

  /// 是否已完成。
  bool get done => status == IxDownloadStatus.completed;

  /// 复制并覆盖部分字段。
  ///
  /// ★ [error] 用**哨兵**区分「未传参」与「显式传 `null`」：
  ///   - 不传 → 保留原值（进度事件不会顺手擦掉失败原因）；
  ///   - 显式 `error: null` → **清空**（重试时必须能清掉上一次的失败原因，
  ///     否则界面上会挂着一条早已过期的错误）。
  IxDownloadTask copyWith({
    IxDownloadStatus? status,
    int? received,
    int? total,
    double? bytesPerSecond,
    Object? error = _kUnset,
    String? savePath,
    String? fileName,
    Object? verified = _kUnset,
    Object? fraction = _kUnset,
  }) =>
      IxDownloadTask(
        id: id,
        url: url,
        fileName: fileName ?? this.fileName,
        category: category,
        savePath: savePath ?? this.savePath,
        status: status ?? this.status,
        received: received ?? this.received,
        total: total ?? this.total,
        bytesPerSecond: bytesPerSecond ?? this.bytesPerSecond,
        createdAt: createdAt,
        accountId: accountId,
        error:
            identical(error, _kUnset) ? this.error : error as IxDownloadError?,
        // ★ 同样用哨兵：重试时要能把上一轮的 verified 清成 null
        //   （否则新下载在完成前会顶着旧结论）。
        verified:
            identical(verified, _kUnset) ? this.verified : verified as bool?,
        fraction:
            identical(fraction, _kUnset) ? this.fraction : fraction as double?,
      );
}

/// 下载管理器（展示层唯一入口；内部委托平台后端）。
class IxDownloadManager extends ChangeNotifier {
  /// 创建管理器。
  ///
  /// [diagnostics] 用于把"取不到文件大小"等**降级**情况按事件码上报
  /// （不允许静默）。
  /// [backend] 仅供测试注入；不传则按平台条件导入选定实现。
  IxDownloadManager({
    KernelDiagnostics? diagnostics,
    DownloadEngine? engine,
    StorageExporter? storageExporter,
    Future<String?> Function()? downloadDirProvider,
    IxDownloadBackend? backend,
    IxDownloadTaskStore? taskStore,
    this.notifications,
  })  : _diagnostics = diagnostics,
        _engine = engine,
        _exporter = storageExporter,
        _store = taskStore ?? createDownloadTaskStore(),
        _backend = backend ?? createDownloadBackend() {
    _subscription = _backend.events.listen(_onEvent);
    _backend.downloadDirProvider = downloadDirProvider;
    // ★ D-2：切号事件由管理器**自己**订阅（装配根不增接线；领域事件总线是
    //   kernel 契约，domain 可以直接听）。切号后列表按账号过滤。
    _accountSub = OgLDomainBus.instance
        .on(OgLDomainEvents.accountSwitched, _onAccountSwitched);
    // ★ D-1：启动即恢复上次落盘的任务表（异步，不阻塞构造）。
    unawaited(_restorePersisted());
  }

  final IxDownloadBackend _backend;
  final KernelDiagnostics? _diagnostics;

  /// 任务快照存储（`null` = 不持久化；单测环境没有 path_provider 通道）。
  final IxDownloadTaskStore? _store;

  /// 切号事件订阅。
  OgLEventSubscription? _accountSub;

  /// 当前账号 id（`null` = 游客 / 未知）：只显示归属它的任务（D-2）。
  String? _activeAccountId;

  /// 是否**已知**当前账号（收到过 `accountSwitched` 事件）。
  ///
  /// 启动时没人告诉我们当前是谁（账号恢复不发事件）→ 此时不做过滤，任务
  /// 一条不藏（否则重启后下载列表又变成空的，正是 D-1 要修的毛病）。
  /// 一旦收到切号事件就按账号隔离；`_activeAccountId` 会先用上次落盘的
  /// 值播一次种，所以「重启后仍是同一个账号」时不会误藏任何任务。
  bool _accountKnown = false;

  /// 成品导出能力（**契约层类型**，由装配根注入；为 `null` 时不导出）。
  final StorageExporter? _exporter;

  /// 多连接分片引擎（**契约层类型**，由装配根注入；为 `null` 时只用库）。
  final DownloadEngine? _engine;

  /// 走分片引擎的任务 → 取消令牌（暂停 / 取消 / 重试都靠它）。
  final Map<String, DownloadCancelToken> _rangeTokens =
      <String, DownloadCancelToken>{};

  /// 通知中心（由装配根注入；`null` = 不投递，仅诊断留痕）。
  ///
  /// F-1：下载完成 / 失败必须到达用户——此前只写诊断日志，
  /// 用户离开下载页后失败完全不可见（链路注释声称"不允许静默"，实际断了）。
  final IxNotificationCenter? notifications;

  /// 当前**用户设置**的连接数（由装配层在设置变化时同步进来；null=未接入）。
  ///
  /// 分层纪律：domain 不读 settings，由 SurfaceBridge 反向推送。
  int? preferredConnections;

  /// 每个分片任务的**回合号**：resume/retry 都会 +1。旧轮回调看到自己的
  /// 回合号不是当前值，就说明它已被取代——一切状态写入必须静默退出。
  final Map<String, int> _roundOf = <String, int>{};

  /// ★ 批2B #2：全管理器单调递增的回合号源。
  ///
  /// 此前新回合 = `(_roundOf[id] ?? 0) + 1`，而 [remove] / [clearFinished]
  /// 会把 `_roundOf[id]` 整条删掉 → 同一 id 重新入队后回合号又从 1 开始，
  /// 与仍在收尾的旧回合（也是 1）相等：旧回合的取消分支会把新任务打成
  /// 「已取消」并删掉新回合的取消令牌（之后暂停/取消变 no-op）。
  /// 改成全局单增号后回合号永不复用，守卫的单调性前提成立。
  int _roundSeq = 0;

  /// 走分片引擎的任务 → 并发数（重试用同一份参数）。
  final Map<String, int> _rangeConnections = <String, int>{};

  /// 每个任务**当前在途的分片 fetch Future**（审计 b4a #1）。
  ///
  /// 新一轮回合在写同一个目标文件之前先 `await` 它：旧回合的取消不是瞬时的
  /// （进程内还要关闭 socket / 删除临时分片），不等就可能两个 fetch
  /// 并发写同一个 `targetPath`。
  final Map<String, Future<void>> _roundFetches = <String, Future<void>>{};

  /// 每个任务当前**库入队代次**（= 后端 `roundOf`）：事件代次不符即丢弃。
  /// 重试/重新入队后库会补发上一代的 canceled/failed 事件——
  /// 没有这道闸门会把新一轮状态改掉（「刚点重试就变已取消」）。
  final Map<String, int> _libRound = <String, int>{};

  /// 每个任务的**候选地址（按优先级）**：首个是首选，其余用于**静默降级**。
  final Map<String, List<String>> _urlCandidates = <String, List<String>>{};

  /// 每个任务的执行描述（重试 / 分片降级时复用）。
  final Map<String, IxDownloadSpec> _specs = <String, IxDownloadSpec>{};

  /// ★ 重名裁决的「同 id 重试豁免」：**记住上一轮裁决后的落盘路径**。
  /// `remove()` 移除任务时登记 `id → savePath`；同一条任务再次入队时
  /// 直接复用该路径（覆盖自己上一轮的成品是正确语义），不再从原始
  /// 文件名重新推导 —— 否则「a.zip 已存在 → 裁决 a (1).zip → 移除 →
  /// 再下载」会退回 a.zip 覆盖用户原文件（数据无价，P0）。
  /// 别的任务撞上该路径仍会被后端自动改名。消费一次即删。
  final Map<String, String> _retrySavePaths = <String, String>{};

  /// 重试豁免表的上限：只有"可能被重入"的 id 才会登记，但用户反复点
  /// 下载/移除仍会让它只增不减 → 超过上限淘汰最旧条目（Map 迭代序即插入序）。
  static const int _kMaxRetrySavePaths = 64;

  /// 收尾尝试号（并发收尾守卫）。
  final Map<String, int> _attempt = <String, int>{};

  static String _taskId(
    String url,
    String fileName,
    IxDownloadCategory category,
  ) {
    // ★ D-12：旧 id 是 `分类:文件名#完整URL` —— 用户自填的加速通道地址可能是
    //   **预签名 URL / SAS 令牌**，于是签名参数原样进了通知中心与日志（id 被写进
    //   `KernelLogEntry.data['task']`）。改成稳定摘要：同 (分类, 文件名, 地址)
    //   仍得到同一个 id（幂等入队的语义不变），但 id 里看不见地址。
    final String digest =
        sha1.convert(utf8.encode('$category.name\n$fileName\n$url')).toString();
    return '${category.folder}:$fileName#${digest.substring(0, 16)}';
  }

  /// 取路径的最后一段（`/` 与 `\` 都算分隔符；空串安全）。
  ///
  /// 重名裁决用：后端返回的是**完整路径**，中枢只关心文件名。
  /// 文件级纯函数，便于单测。

  static String _lastSegmentOf(String path) {
    if (path.isEmpty) {
      return '';
    }
    final int slash = path.lastIndexOf('/');
    final int back = path.lastIndexOf('\\');
    final int cut = slash > back ? slash : back;
    return cut < 0 ? path : path.substring(cut + 1);
  }

  /// 加入一个下载任务。

  /// 已请求「暂停」的分片任务（取消令牌后据此标记 paused 而非 canceled）。
  final Set<String> _pausedIds = <String>{};

  /// 是否由分片引擎接管（页面据此显示"多线程"标记；Web 上恒为 `false`）。
  bool isRanged(String id) => _rangeTokens.containsKey(id);

  StreamSubscription<IxDownloadEvent>? _subscription;

  final Map<String, IxDownloadTask> _snapshots = <String, IxDownloadTask>{};

  /// ★ D-1：落盘节流定时器 / 恢复完成标记 / 是否有未落盘改动。
  ///
  /// 字段必须留在类里（extension 不能加字段）；读写在
  /// `ix/ix_download_persist_part.dart` 的私有方法里。
  Timer? _persistTimer;
  bool _restored = false;
  bool _persistDirty = false;

  /// 上次进度采样（用于估算速率；库本身只给进度、不给速度）。
  final Map<String, ({DateTime at, int received})> _lastSample =
      <String, ({DateTime at, int received})>{};

  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  /// 是否已 dispose（分片任务是 fire-and-forget，回收后可能仍有回调进来）。
  bool _disposed = false;

  /// 任务列表（新的在前；**只含当前账号的** —— 见 [IxDownloadTask.accountId]）。
  List<IxDownloadTask> get tasks {
    // 快照未变时复用上次排序：下载进行中每 200ms 一次通知，
    // 每次重建都重排全表（O(n log n) + 全量分配）纯属浪费。
    if (_tasksCacheVersion == _tasksCacheUsed) {
      return _tasksCache!;
    }
    final List<IxDownloadTask> list = _snapshots.values
        .where(
          (IxDownloadTask t) =>
              !_accountKnown || t.accountId == _activeAccountId,
        )
        .toList();
    list.sort(
      (IxDownloadTask a, IxDownloadTask b) =>
          b.createdAt.compareTo(a.createdAt),
    );
    _tasksCacheUsed = _tasksCacheVersion;
    _tasksCache = list;
    return list;
  }

  /// 快照变更计数：任何 `_snapshots` 写点后调用 [_touchTasksCache]。
  int _tasksCacheVersion = 0;
  int _tasksCacheUsed = -1;
  List<IxDownloadTask>? _tasksCache;

  /// 使 [tasks] 的排序缓存失效（快照内容或集合已变）。
  void _touchTasksCache() {
    _tasksCacheVersion++;
    // ★ D-1：任何快照写点都会走到这里（含进度事件）→ 统一在这里排一次落盘。
    _schedulePersist();
  }

  /// 是否有任务（只看当前账号可见的那些）。
  bool get isEmpty => tasks.isEmpty;

  /// 本平台后端是否支持**暂停 / 继续**（Web = `false`）。
  ///
  /// 页面据此隐藏暂停 / 继续按钮，而不是让用户点了之后收到"不支持"：
  /// 能力判定属于后端事实，UI 只做呈现（见 `SurfaceBridge.supportsPauseResume`）。
  bool get supportsPauseResume => _backend.supportsPauseResume;

  /// 进行中的任务数（只数当前账号可见的任务）。
  int get runningCount => tasks
      .where(
        (IxDownloadTask t) =>
            t.status == IxDownloadStatus.running ||
            t.status == IxDownloadStatus.queued,
      )
      .length;

  /// 任务 id：由「分类 + 文件名 + 源地址」派生。
  ///
  /// 旧实现直接用 `background_downloader` 的 `taskId`；现在由本层派生，
  /// 因为 **Web 上没有那个库**。语义保持一致：同一条附件重复下载命中同一个
  /// id，页面据此复用同一条记录。
  Future<IxDownloadTask> enqueue({
    required String url,
    required String fileName,
    IxDownloadCategory category = IxDownloadCategory.other,
    Map<String, String> headers = const <String, String>{},
    int connections = 1,
    List<String> fallbackUrls = const <String>[],
    String? expectedSha256,
  }) async {
    // 安全边界收口（详见两个函数的文档）：
    // · 协议白名单 —— 加速通道地址由用户填写，非 http(s) 一律拒绝；
    // · 文件名净化 —— Release 附件名由仓库所有者完全可控，不能直接落盘。
    ogLAssertDownloadUrl(url);
    for (final String alt in fallbackUrls) {
      if (alt.isNotEmpty && alt != url) {
        ogLAssertDownloadUrl(alt);
      }
    }
    final String safeName = ogLSafeDownloadFileName(fileName);
    final String id = _taskId(url, safeName, category);

    // ★ 幂等入队：id 由「分类 + 文件名 + 源地址」派生，同一条附件重复点「下载」
    //   必须命中**同一条记录**（页面据此复用进度 / 暂停 / 移除）。
    //   · 已存在且**未终结**（queued / running / paused）→ 原样返回，不再入队，
    //     否则后端会为同一个 id 建两次任务；
    //   · 已终结（completed / failed / canceled）→ 先按 remove() 的清理口径
    //     清干净，再走全新入队。
    final IxDownloadTask? previous = _snapshots[id];
    if (previous != null) {
      final IxDownloadStatus previousStatus = previous.status;
      final bool terminal = previousStatus == IxDownloadStatus.completed ||
          previousStatus == IxDownloadStatus.failed ||
          previousStatus == IxDownloadStatus.canceled;
      if (!terminal) {
        return previous;
      }
      await remove(id);
    }

    final IxDownloadSpec spec = IxDownloadSpec(
      id: id,
      url: url,
      fileName: safeName,
      folder: category.folder,
      headers: headers,
    );
    _specs[id] = spec;
    // 候选地址（按优先级去重）：分片路径会逐个探测，**静默降级**到可用者。
    _urlCandidates[id] = <String>[
      url,
      for (final String alt in fallbackUrls)
        if (alt.isNotEmpty && alt != url) alt,
    ];
    // ★ 先登记快照，再去做 async 的 `pathFor`。
    //   顺序很关键：`pathFor` 是 async 的，等它回来的这段时间里页面就该看到
    //   这条任务 —— 否则 await 窗口内到达的后端事件会被当成"未知 id"丢掉，
    //   `tasks` / `runningCount` 也是空的。
    //   （此前把 `!containsKey(id)` 当守卫放在登记**之前**：全新任务的 id
    //     本来就不在表里，于是必然提前 return —— 既不登记也不入队，
    //     下载完全不可用。已修正。）
    final IxDownloadTask queued = IxDownloadTask(
      id: id,
      url: url,
      fileName: safeName,
      category: category,
      savePath: '',
      status: IxDownloadStatus.queued,
      received: 0,
      total: 0,
      bytesPerSecond: 0,
      createdAt: DateTime.now(),
      // ★ D-2：任务归属 = 发起它的账号（切号后列表按它隔离）。
      accountId: _activeAccountId,
    );
    _snapshots[id] = queued;
    _bumpAttempt(id);
    _touchTasksCache();
    // 期望摘要（sha256）；为空表示该资源没有可比对的摘要（如实标记未校验）。
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      _expectedSha256[id] = expectedSha256;
    }
    _safeNotify();

    final String savePath;
    try {
      savePath = await _backend.pathFor(spec);
    } catch (error) {
      // ★ `pathFor` 是 async 的：抛异常会让任务永久停在 queued（不入队、
      //   也不报错）。按失败收口并留痕。
      _diagnostics?.error(
        'DL',
        '无法计算落盘路径：${spec.fileName}（$error）',
        code: 'OGL-DL-207',
        data: <String, Object?>{'taskId': id},
      );
      if (!_disposed && identical(_snapshots[id], queued)) {
        _snapshots[id] = queued.copyWith(
          status: IxDownloadStatus.failed,
          error: IxDownloadError(
            IxDownloadErrorKind.disk,
            '无法确定保存路径：$error',
          ),
        );
        _touchTasksCache();
        _safeNotify();
      }
      return _snapshots[id] ?? queued;
    }
    // ★ `pathFor` 是 async 的：这期间用户可能已把任务移除（`remove`）、
    //   或管理器已回收。此时**既不写回、也不入队** —— 写回会让被移除的任务
    //   "复活"。判据是"登记的那份快照还在原处"（同一个实例）：id 复用
    //   （同一条附件重复点下载）时实例会被换掉，那条旧 enqueue 同样应作废。
    if (_disposed || !identical(_snapshots[id], queued)) {
      return _snapshots[id] ?? queued;
    }
    // ★ 重名裁决（批 10）：同 id 重试保持原文件名（豁免已在 remove 时登记）；
    //   不同任务撞名 → 后端返回**完整的新路径**（`.../a (1).zip`）。
    //   页面、spec、快照、实际落盘必须用同一个名字和同一条路径：
    //   只改 fileName 而留着旧 savePath，会显示「a (1).zip」却把
    //   文件写进 a.zip —— 直接覆盖用户既有文件（数据无价）。
    String finalName = safeName;
    String finalPath = savePath;
    // 同 id 重试：直接沿用上一轮裁决后的路径与文件名，不再从原名推导。
    final String? retryPath = _retrySavePaths.remove(id);
    if (retryPath != null && retryPath.isNotEmpty) {
      finalPath = retryPath;
      finalName = _lastSegmentOf(retryPath);
    } else {
      // ★ 批 11 · C-03：裁决失败必须**闭合**——置 failed + 留痕，
      //   绝不回退到可覆盖的旧路径（数据无价）。
      String unique;
      try {
        unique = await _backend.resolveUniqueSavePath(
          spec,
          intendedPath: savePath,
        );
      } catch (error) {
        if (!_disposed) {
          _snapshots[id] = queued.copyWith(
            status: IxDownloadStatus.failed,
            error: IxDownloadError(
              IxDownloadErrorKind.disk,
              '重名裁决失败，拒绝覆盖既有文件：$error',
            ),
          );
          _touchTasksCache();
          _safeNotify();
        }
        throw StateError('重名裁决失败（任务已置 failed）：$error');
      }
      // ★ C-07：`resolveUniqueSavePath` 是 async 的，这期间用户可能
      //   remove / 切账号清空 —— 绝不写回、绝不复活，也不留空指针。
      if (_disposed || !identical(_snapshots[id], queued)) {
        return _snapshots[id] ?? queued;
      }
      final String uniqueName = _lastSegmentOf(unique);
      if (uniqueName.isNotEmpty && uniqueName != safeName) {
        finalName = uniqueName;
        finalPath = unique;
      }
    }
    _specs[id] = (_specs[id] ?? spec).copyWith(fileName: finalName);
    final IxDownloadSpec finalSpec = _specs[id]!;
    _snapshots[id] = queued.copyWith(savePath: finalPath, fileName: finalName);
    _touchTasksCache();
    _safeNotify();

    // 并发 > 1 且装配层给了分片引擎、且后端支持分片 → 走**多连接分片**；
    // 不支持 Range 时自动回退到单连接（同一 taskId，页面无感）。
    // Web 后端 `supportsRanged = false`，因此这里直接走浏览器下载。
    if (connections > 1 &&
        _engine != null &&
        _backend.supportsRanged &&
        finalPath.isNotEmpty) {
      _rangeConnections[id] = connections;
      unawaited(_runRanged(id: id, connections: connections));
      return _snapshots[id] ?? queued;
    }
    // ★ 下载可用性 P0：后端入队失败（库未初始化 / 权限 / 磁盘）
    //   不能让任务永远挂在 queued —— 置 failed + 留痕，页面如实可见。
    try {
      // ★ 必须用裁决后的 spec（finalSpec）：旧局部变量 spec 还是原名，
      //   传进去会写 a.zip 覆盖用户文件，而页面显示 a (1).zip。
      await _backend.enqueue(finalSpec);
      _libRound[id] = _backend.roundOf(id);
    } catch (error) {
      final IxDownloadTask? cur = _snapshots[id];
      if (cur != null && !_disposed) {
        _snapshots[id] = cur.copyWith(
          status: IxDownloadStatus.failed,
          error: IxDownloadError(
            IxDownloadErrorKind.unknown,
            '入队失败：$error',
          ),
        );
        _touchTasksCache();
        _safeNotify();
        _notifyFailure(id, cur, error);
      }
      rethrow;
    }
    return _snapshots[id] ?? queued;
  }

  /// ★ C-13：失败必须投递通知中心（离开下载页仍可见）。
  /// 集中一处，避免入队失败 / 库失败 / 分片失败三条路径各写一份。
  void _notifyFailure(String id, IxDownloadTask task, Object error) {
    notifications?.push(
      level: IxNotificationLevel.warning,
      title: '下载失败',
      message: '${_fileNameOf(task)}：$error',
      titleKey: 'downloadFailed',
      code: 'OGL-DL-202',
      source: 'download',
      subject: id,
    );
  }

  /// ★ 审计 b4c #1：终态（已完成 / 失败 / 已取消）任务不再接受
  ///   pause / resume / cancel —— 此前这些入口能把终态改写成
  ///   paused / running / canceled（完成记录被抹掉、失败被打成"下载中"）。
  ///   返回 true = 本次请求整体 no-op（已留 debug 痕）。
  bool _terminalBlocked(String id, String action) {
    final IxDownloadTask? snap = _snapshots[id];
    if (snap == null) {
      return false; // 未知 id 保持原有行为（交后端/上层自行判定）。
    }
    final IxDownloadStatus st = snap.status;
    if (st != IxDownloadStatus.completed &&
        st != IxDownloadStatus.failed &&
        st != IxDownloadStatus.canceled) {
      return false;
    }
    _diagnostics?.debug(
      'DL',
      '终态任务忽略$action请求（当前 ${st.name}）：${snap.fileName}',
      code: 'OGL-DL-412',
      data: <String, Object?>{'taskId': id},
    );
    return true;
  }

  /// 用分片引擎跑一个任务；不支持 / 失败则回退单连接。
  Future<void> pause(String id) async {
    if (_terminalBlocked(id, '暂停')) {
      return;
    }
    final DownloadCancelToken? token = _rangeTokens[id];
    if (token != null) {
      // 分片任务：取消当前分片连接即"暂停"（重试会重新分片拉取）。
      _pausedIds.add(id);
      token.cancel();
      // ★ 审计 b4a #2：收尾（完整性校验）有窗口——递增尝试号让在途的
      //   `_finishTask` 立刻变成"过期回合"，不能再把状态改回 completed。
      _bumpAttempt(id);
      _applyStatus(id, IxDownloadStatus.paused);
      return;
    }
    if (!_backend.supportsPauseResume) {
      _rejectUnsupported(id, '暂停');
      return;
    }
    await _backend.pause(id);
    // ★ 审计 b4a #2：同上，暂停即作废在途收尾。
    _bumpAttempt(id);
    _applyStatus(id, IxDownloadStatus.paused);
  }

  /// 继续。
  ///
  /// 分片任务没有"库队列"可恢复：重新起一次分片拉取（分片临时文件已在失败时清理，
  /// 因此是**从头发起**；换来的是不出现"假装在续传"的错位文件）。
  Future<void> resume(String id) async {
    if (_terminalBlocked(id, '继续')) {
      return;
    }
    // ★ 只有**本来就在跑分片**的任务才重启分片引擎。
    //   普通单连接库任务（_rangeConnections 里没有记录）必须走
    //   _backend.resume() 续传；此前只要 _specs 里有记录就抢跑
    //   _runRanged，会把库任务取消并从 0 重下（P1，发布后复查 C-06）。
    final bool wasRanged = _rangeConnections.containsKey(id);
    if (wasRanged && _specs.containsKey(id) && _engine != null) {
      // E-1：优先用当前设置的连接数——设置里改了并发，重试/继续就该按
      // 新值跑（此前沿用入队时快照的旧值）。
      final int connections =
          preferredConnections ?? _rangeConnections[id] ?? 1;
      _rangeConnections[id] = connections;
      _pausedIds.remove(id);
      // ★ resume 修复（1C P0）：分片任务暂停时快照是 paused，而 _runRanged
      //   探测后的状态闸门只放行 queued/running —— 不先拉回 queued，「继续」
      //   会静默中止、状态永久停在已暂停。先置 queued 再启动。
      final IxDownloadTask? cur = _snapshots[id];
      if (cur != null && cur.status == IxDownloadStatus.paused) {
        _snapshots[id] = cur.copyWith(
          status: IxDownloadStatus.queued,
          bytesPerSecond: 0,
        );
        _touchTasksCache();
        _safeNotify();
      }
      await _runRanged(id: id, connections: connections);
      return;
    }
    if (!_backend.supportsPauseResume) {
      _rejectUnsupported(id, '继续');
      return;
    }
    // ★ 库任务已不在队列（restoreTask 恢复的 / 库侧已终结）：
    //   `_backend.resume` 是空转，随后 _applyStatus(running) 会让界面
    //   永久停在「下载中」。改为重新入队。
    if (!_backend.hasLiveTask(id)) {
      final IxDownloadSpec? spec = _specs[id];
      if (spec == null) {
        return;
      }
      try {
        _bumpAttempt(id);
        await _backend.enqueue(spec);
        _libRound[id] = _backend.roundOf(id);
        _applyStatus(id, IxDownloadStatus.queued);
      } catch (error) {
        _diagnostics?.error(
          'DL',
          '继续失败，重新入队异常：${spec.fileName}（$error）',
          code: 'OGL-DL-206',
          data: <String, Object?>{'taskId': id},
        );
        _applyStatus(id, IxDownloadStatus.failed);
      }
      return;
    }
    await _backend.resume(id);
    _applyStatus(id, IxDownloadStatus.running);
  }

  /// 取消（不会保留未完成文件）。
  ///
  /// 分片任务：取消令牌 → 各分片退出 → 引擎负责删掉全部临时分片。
  /// Web：浏览器已经开始的那次下载**无法被页面中止**（如实告知），
  /// 这里只把任务标记为已取消，不再让它出现在"进行中"。
  Future<void> cancel(String id) async {
    if (_terminalBlocked(id, '取消')) {
      return;
    }
    final DownloadCancelToken? token = _rangeTokens[id];
    if (token != null) {
      _pausedIds.remove(id);
      token.cancel();
      // ★ 审计 b4a #2：取消即作废在途收尾（否则校验通过后会把 canceled
      //   覆盖成 completed 并把成品导出到 SAF）。
      _bumpAttempt(id);
      _applyStatus(id, IxDownloadStatus.canceled);
      return;
    }
    if (!_backend.supportsPauseResume) {
      _rejectUnsupported(id, '中止浏览器下载（仅标记为已取消）');
    }
    await _backend.cancel(id);
    // ★ 审计 b4a #2：同上。
    _bumpAttempt(id);
    _applyStatus(id, IxDownloadStatus.canceled);
  }

  /// 用系统默认应用打开该任务的成品文件。
  ///
  /// 返回 `false` = 打不开（文件不在 / 没有关联应用 / 平台不支持）——
  /// 调用方据此走「复制路径」兜底，不得谎报成功。
  Future<bool> openFile(String id) async {
    final IxDownloadTask? snap = _snapshots[id];
    final String path = snap?.savePath ?? '';
    if (path.isEmpty) {
      return false;
    }
    return _backend.openFile(path);
  }

  /// 该任务的分片连接数（未走分片 → 1）。
  ///
  /// 展示层据此显示「N 线程」；只读派生值，不引入新的可变状态。
  int connectionsOf(String id) => _rangeConnections[id] ?? 1;

  /// ★ 5批B P1-2：移除时保存有界 spec / 校验值 / 候选地址，供撤销恢复。
  final Map<String, IxDownloadSpec> _removedSpecs = <String, IxDownloadSpec>{};
  final Map<String, String> _removedSha = <String, String>{};
  final Map<String, List<String>> _removedCandidates = <String, List<String>>{};

  void _rememberRemoved(String id) {
    final IxDownloadSpec? s = _specs[id];
    if (s != null) {
      _removedSpecs[id] = s;
      while (_removedSpecs.length > 32) {
        _removedSpecs.remove(_removedSpecs.keys.first);
      }
    }
    final String? sha = _expectedSha256[id];
    if (sha != null) {
      _removedSha[id] = sha;
      while (_removedSha.length > 32) {
        _removedSha.remove(_removedSha.keys.first);
      }
    }
    final List<String>? cands = _urlCandidates[id];
    if (cands != null) {
      _removedCandidates[id] = cands;
      while (_removedCandidates.length > 32) {
        _removedCandidates.remove(_removedCandidates.keys.first);
      }
    }
  }

  /// ★ C-05：撤销「移除」——把 `_lastRemoved` 快照原样放回列表。
  ///
  /// `remove()` 已清 spec/快照，`retry(id)` 找不到记录是死路；
  /// 这里重建最小 spec 与快照（**不自动重新下载**，由用户显式点重试），
  /// 并消费该 id 的重名重试豁免，避免它被后续任意同 id 入队误消费。
  void restoreTask(IxDownloadTask task) {
    if (_disposed) {
      return;
    }
    if (_snapshots.containsKey(task.id)) {
      // ★ 同 id 已在列表（正在下/已完成）：撤销不得覆盖现有快照。
      return;
    }
    _bumpAttempt(task.id);
    _retrySavePaths.remove(task.id);
    _specs[task.id] = _removedSpecs.remove(task.id) ??
        IxDownloadSpec(
          id: task.id,
          url: task.url,
          fileName: task.fileName,
          folder: task.category.folder,
        );
    final String? sha = _removedSha.remove(task.id);
    if (sha != null) {
      _expectedSha256[task.id] = sha;
    }
    final List<String>? cands = _removedCandidates.remove(task.id);
    if (cands != null) {
      _urlCandidates[task.id] = cands;
    }
    _snapshots[task.id] = task.copyWith(
      // ★ 1C P1-2：已完成的任务原样放回（不能改成 paused 引导重下）；
      //   其余按后端能力恢复为 paused / failed，并清掉旧的校验结论。
      status: task.status == IxDownloadStatus.completed
          ? IxDownloadStatus.completed
          : (_backend.supportsPauseResume
              ? IxDownloadStatus.paused
              : IxDownloadStatus.failed),
      received: task.status == IxDownloadStatus.completed ? task.received : 0,
      total: task.status == IxDownloadStatus.completed ? task.total : 0,
      bytesPerSecond: 0,
      verified:
          task.status == IxDownloadStatus.completed ? task.verified : null,
      error: null,
    );
    _touchTasksCache();
    _safeNotify();
  }

  /// 重试（重新入队）。
  ///
  /// 返回 `true` = 这次重试**真的生效**（已重新入队 / 已发起分片回合）；
  /// `false` = 被忽略（spec 已清、任务仍在跑）——调用方（如「重试全部失败」）
  /// 据此按实际成功数汇总，不再一律宣称"已重试 n 项"（审计 b4c #9）。
  Future<bool> retry(String id) async {
    final IxDownloadSpec? spec = _specs[id];
    if (spec == null) {
      // ★ B4-A-05：静默 return 会让页面「撤销移除」点击毫无反馈。
      _diagnostics?.warn(
        'DL',
        '重试请求落在已不存在的任务上（spec 已清）：$id',
        code: 'OGL-DL-409',
      );
      return false;
    }
    final IxDownloadTask? snap = _snapshots[id];
    if (snap != null &&
        (snap.status == IxDownloadStatus.running ||
            snap.status == IxDownloadStatus.queued)) {
      // ★ 正在跑/排队的任务再点重试：此前会把 90% 的下载打断并从 0 重来。
      _diagnostics?.debug(
        'DL',
        '重试被忽略（任务仍在 ${snap.status.name}）：${snap.fileName}',
        code: 'OGL-DL-410',
        data: <String, Object?>{'taskId': id},
      );
      return false;
    }
    if (snap != null) {
      _lastSample.remove(id); // 新一轮从 0 开始：旧采样会让速率计算失真
      _bumpAttempt(id);
      _snapshots[id] = snap.copyWith(
        status: IxDownloadStatus.queued,
        received: 0,
        total: 0,
        bytesPerSecond: 0,
        // ★ D-5：新一轮从 0 开始，上一轮「总长未知时的比例」必须清掉。
        fraction: null,
        // ★ 显式清空上一次的失败原因（哨兵语义：只有显式 null 才清）。
        error: null,
        // ★ 审计 b4b #6（v28.14）：重试时也要清上一轮的完整性结论
        //   （verified），否则校验失败后重试成功的新任务仍挂着
        //   verified=false（无 sha256 的资源会永远显示「校验失败」）。
        verified: null,
      );
      _touchTasksCache();
      _safeNotify();
    }
    final int? connections = _rangeConnections[id];
    if (connections != null && _engine != null && _backend.supportsRanged) {
      _pausedIds.remove(id);
      // ★ 审计 b4c #9：这里**不再 await 整个分片回合**（那要等下载跑完才返回，
      //   页面「重试全部失败」会一直挂着）；只负责发起，返回"是否真的发起"。
      unawaited(_runRanged(id: id, connections: connections));
      return true;
    }
    try {
      await _backend.enqueue(spec);
      _libRound[id] = _backend.roundOf(id);
      return true;
    } catch (error) {
      // ★ C-15：重试时后端入队异常（库未初始化 / 权限 / 磁盘）不得让
      //   任务永远停在 queued —— 置 failed + 留痕，页面如实可见。
      final IxDownloadTask? current = _snapshots[id];
      if (!_disposed && current != null) {
        _snapshots[id] = current.copyWith(
          status: IxDownloadStatus.failed,
          error: IxDownloadError(
            IxDownloadErrorKind.unknown,
            '重试入队失败：$error',
          ),
        );
        _touchTasksCache();
        _safeNotify();
      }
      rethrow;
    }
  }

  /// 从列表移除（进行中的先取消）。
  Future<void> remove(String id) async {
    _rangeTokens[id]?.cancel();
    _rangeTokens.remove(id);
    _roundOf.remove(id);
    _rangeConnections.remove(id);
    _pausedIds.remove(id);
    // ★ 重名裁决豁免（批 10）：本次移除的记录若已有落盘路径，记住它——
    //   同一条任务（同 id）再次入队时**保持原文件名**（覆盖自己上一轮的
    //   成品是正确语义）；别的任务撞上该路径仍会被自动改名。
    final String? knownPath = _snapshots[id]?.savePath;
    if (knownPath != null && knownPath.isNotEmpty) {
      _retrySavePaths[id] = knownPath;
      while (_retrySavePaths.length > _kMaxRetrySavePaths) {
        _retrySavePaths.remove(_retrySavePaths.keys.first);
      }
    }
    await _backend.cancel(id);
    _rememberRemoved(id);
    _specs.remove(id);
    _snapshots.remove(id);
    _touchTasksCache();
    _lastSample.remove(id);
    _expectedSha256.remove(id);
    _urlCandidates.remove(id);
    _exportedToSaf.remove(id);
    _libRound.remove(id); // 库任务代次表（与 clearFinished 对齐，防 id 复用串代）
    // ★ 审计 b4c #7：逐表对齐一个都不能漏——此前 `_attempt` 只增不减，
    //   每个用过的 id 永久留一条，长会话里无界累积。
    _attempt.remove(id);
    _safeNotify();
  }

  /// 清空已完成 / 已取消 / 失败的条目（不动磁盘文件）。
  void clearFinished() {
    final Set<String> gone = <String>{};
    _snapshots.removeWhere((String id, IxDownloadTask t) {
      final bool finished = t.status == IxDownloadStatus.completed ||
          t.status == IxDownloadStatus.canceled ||
          t.status == IxDownloadStatus.failed;
      if (finished) {
        gone.add(id);
      }
      return finished;
    });
    // ★ 与 remove() **逐表对齐**：per-id 的辅助表一个都不能漏，否则随会话累积
    //   （旧实现只对"非 completed"清 `_specs`，已完成的条目会永久滞留）。
    for (final String id in gone) {
      _rangeTokens[id]?.cancel();
      _rangeTokens.remove(id);
      _rangeConnections.remove(id);
      _pausedIds.remove(id);
      _roundOf.remove(id); // ★ C-16：与 remove() 逐表对齐
      _libRound.remove(id); // 库任务代次表（与 remove() 对齐，防止 id 复用串代）
      _retrySavePaths.remove(id); // 撤销移除遗留的豁免不得跨任务误消费
      _specs.remove(id);
      _lastSample.remove(id);
      _expectedSha256.remove(id);
      _urlCandidates.remove(id);
      _exportedToSaf.remove(id);
      _attempt.remove(id); // ★ 审计 b4c #7：与 remove() 逐表对齐（此前漏清）
    }
    _touchTasksCache();
    _safeNotify();
  }

  bool _applyStatus(String id, IxDownloadStatus status) {
    final IxDownloadTask? snap = _snapshots[id];
    if (snap != null) {
      // ★ 审计 b4c #1：状态机只走白名单（终态不可被 pause/resume/cancel
      //   改写）。不合法者留 debug 痕并 no-op，绝不静默改状态。
      if (!_canDownloadTransition(snap.status, status)) {
        _diagnostics?.debug(
          'DL',
          '拒绝非法状态迁移：${snap.status.name} → ${status.name}'
              '（${snap.fileName}）',
          code: 'OGL-DL-411',
          data: <String, Object?>{'taskId': id},
        );
        return false;
      }
      _snapshots[id] = snap.copyWith(status: status);
      _touchTasksCache();
      _safeNotify();
      _emitState(id, status);
      if (status == IxDownloadStatus.completed) {
        unawaited(_maybeExportToSaf(id));
      }
      return true;
    }
    return false;
  }

  void _emitState(String id, IxDownloadStatus status) => OgLDomainBus.emit(
      OgLDomainEvents.downloadStateChanged,
      {'taskId': id, 'status': status.name});

  /// 已导出到 SAF 的任务（去重：进度/状态事件会反复到达）。
  final Set<String> _exportedToSaf = <String>{};

  /// 期望摘要（sha256 小写十六进制）→ 任务 id。
  final Map<String, String> _expectedSha256 = <String, String>{};

  final Set<String> _finishing = <String>{};

  /// ★ 1C P1-1：每次入队/重试/恢复递增的尝试号。收尾（完整性校验）期间任务
  ///   可能被移除并以同 id 重新入队（savePath 相同），仅比 savePath 挡不住
  ///   旧一轮的校验把新任务标成已完成。
  void _onEvent(IxDownloadEvent event) {
    final String id = event.id;
    final IxDownloadTask? snap = _snapshots[id];
    if (snap == null) {
      return;
    }
    // ★ 代次守卫：只认当前这一轮入队的事件。迟到的旧代事件
    //   （被 cancel 的旧库任务补发的 canceled/failed）直接丢弃。
    // ★ 审计 b4c #8：未标代次（round == 0）的事件不等于无效——已有 `_libRound`
    //   时按「不匹配」处理（此前 round == 0 整条跳过代次校验）。
    final int? curRound = _libRound[id];
    if (event.round > 0) {
      if (curRound != null && event.round != curRound) {
        return;
      }
    }
    // ★ 注意：round == 0 表示事件源未标代次（库单连接任务 / 测试假后端），
    //   不能当作「旧代」丢弃——早先版本这样写会吞掉全部库事件。
    final IxDownloadStatus? status = event.status;
    if (status != null) {
      if (status == IxDownloadStatus.completed) {
        // ★ 双入口去重：完成**不在这里直接改状态**，而是统一收口到
        //   `_finishTask`（先校验完整性，再宣告完成、导出 SAF）；
        //   它内部的幂等守卫保证只走一次。
        unawaited(_finishTask(id));
        return;
      }
      // ★ 审计 b4c #8：状态事件必须有终态守卫——已完成的任务不得被迟到 /
      //   未标代次的事件降回 failed / paused / canceled（还会推一条假失败
      //   通知）。只有 `completed` 这一种终态在这里值得放行（见上），其余
      //   一律丢弃并留 debug 痕。
      if (snap.status == IxDownloadStatus.completed) {
        _diagnostics?.debug(
          'DL',
          '已完成任务忽略迟到状态事件：${status.name}（${snap.fileName}）',
          code: 'OGL-DL-413',
          data: <String, Object?>{'taskId': id, 'round': event.round},
        );
        return;
      }
      final IxDownloadError? err = _errorOfDescription(event.error);
      _snapshots[id] = snap.copyWith(status: status, error: err);
      _touchTasksCache();
      _safeNotify();
      _emitState(id, status);
      // ★ C-13：库单连接任务失败只改状态、不投通知 → 离开下载页
      //   用户完全看不到。这里补上（与分片/入队失败同一出口）。
      if (status == IxDownloadStatus.failed) {
        _notifyFailure(
            id, _snapshots[id]!, err?.message ?? event.error ?? '下载失败');
      }
      return;
    }
    // 进度事件。
    final int total = event.total > 0 ? event.total : snap.total;
    final int received = event.received;
    // 库只给进度，不给速度：用两次采样的差分估算。
    final DateTime now = DateTime.now();
    final ({DateTime at, int received})? last = _lastSample[id];
    double speed = snap.bytesPerSecond;
    if (last != null) {
      final int ms = now.difference(last.at).inMilliseconds;
      final int delta = received - last.received;
      if (ms > 0 && delta >= 0) {
        speed = delta * 1000 / ms;
      }
    }
    _lastSample[id] = (at: now, received: received);
    // A-4：进度事件只更新数字，**不无条件改状态**——
    // 单连接库任务在库的重试退避窗口里被用户"暂停"后，后续仍可能到达
    // 一两条进度/running 事件；若这里强制写回 running，按钮就会在
    // 「暂停 / 进行中」之间闪烁，且暂停实际未生效。
    final bool statusLive = snap.status == IxDownloadStatus.running ||
        snap.status == IxDownloadStatus.queued;
    _snapshots[id] = snap.copyWith(
      received: received,
      total: total,
      bytesPerSecond: speed,
      // ★ D-5：总长未知时用后端补的比例（已知时清掉，避免两套口径混用）。
      fraction: total > 0 ? null : event.fraction,
      status: statusLive ? IxDownloadStatus.running : snap.status,
    );
    _touchTasksCache();
    _notifyThrottled();
  }

  /// 安全通知：`dispose()` 之后到达的回调（分片任务是 fire-and-forget、
  /// 后端的流事件也可能已在途）一律**静默丢弃** —— 绝不触碰已回收的
  /// `ChangeNotifier`（debug 下会直接断言失败）。
  void _safeNotify() {
    if (_disposed) {
      return;
    }
    notifyListeners();
  }

  void _notifyThrottled() {
    if (_disposed) {
      return;
    }
    final DateTime now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds < 200) {
      return;
    }
    _lastNotify = now;
    _safeNotify();
  }

  /// 完成后回填真实文件大小。
  ///
  /// 库对小文件可能一次进度事件都不发 → 界面会一直显示 "0 B"（截图实证）。
  /// Web：后端返回 `null`（拿不到），保持未知——**不编造**。
  @override
  void dispose() {
    // ★ 先把 `_disposed` 立起来（**最开头**）：从这一刻起所有通知都走
    //   `_safeNotify` 被拦下。分片任务是 fire-and-forget
    //   （`unawaited(_runRanged(...))`），管理器回收与它们的回调是赛跑关系；
    //   不先立旗，回调就可能触碰已回收的 `ChangeNotifier`（debug 直接断言失败）。
    _disposed = true;
    // ★ D-1：把还没落盘的最后一次改动写下去（尽力而为，fire-and-forget）。
    if (_persistDirty && _restored) {
      _persistDirty = false;
      unawaited(_persistNow());
    }
    _persistTimer?.cancel();
    _persistTimer = null;
    _accountSub?.cancel();
    _accountSub = null;
    for (final DownloadCancelToken token in _rangeTokens.values) {
      token.cancel();
    }
    _rangeTokens.clear();
    _roundFetches.clear();
    _subscription?.cancel();
    _backend.dispose();
    // ★ 审计 b4b #2：`DownloadEngine.close()` 是全仓零调用的契约方法——
    //   `OgLRangeDownloader` 自建的 `HttpClient` 连接池因此永不释放。管理器
    //   是引擎的所有者（装配根注入一个专用实例），回收时负责关闭。
    _engine?.close();
    super.dispose();
  }
}

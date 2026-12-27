/// L3 交互层 · 全局错误呈现层：**错误捕获 + 弹窗/横幅抛出**。
///
/// ## 它在兜什么
/// 商业级应用的基本底线：**任何错误都不允许无声消失**。
/// 本文件把三类错误统一收口到"用户可见"：
/// 1. Flutter 框架异常（构建/布局/绘制）→ `critical` 弹窗；
/// 2. 平台/异步未捕获异常 → `critical` 弹窗；
/// 3. 业务层主动上报的告警（网络降级、磁盘清理失败等）→ 横幅。
///
/// ## 为什么是"中心 + 宿主"两级
/// - [OgLNoticeCenter] 是**单例**：任何层（包括没有 `BuildContext` 的
///   底座/中枢代码）都能上报，不依赖 UI 树；
/// - [OgLNoticeHost] 挂在 `MaterialApp.builder` 里：只有它持有
///   `Navigator` / `ScaffoldMessenger`，负责把通知真正"抛"到屏幕上。
///
/// 弹窗用 `AlertDialog`（阻塞式、必须被阅读——适用于异常）；
/// 普通告警用 `SnackBar`（不打断操作）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kernel/boot/trust_warnings.dart';
import '../../kernel/diagnostics.dart';
import '../../kernel/log/og_l_log_file.dart';
import '../core/i18n/og_l_i18n.dart';
import '../view/tokens/og_l_icons.dart';
import './feedback/overlays.dart';
import './system_notifier.dart';
import 'og_l_diagnostics.dart';

/// 取 `shell` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'shell', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 通知严重级别。
enum OgLNoticeSeverity {
  /// 提示（横幅展示）。
  info,

  /// 告警（横幅展示）。
  warning,

  /// 严重（**弹窗**展示，必须被用户看到）。
  critical,
}

/// 通知的**投递方式**（用户要求：用参数决定走哪些通道）。
///
/// **接线状态**：`delivery` 参数目前**尚未接线** —— 所有调用点都使用默认值
/// [auto]，没有任何调用方传 [inAppOnly] / [allChannels]。枚举与参数保留，
/// 供将来对"后台系统通知"做显式控制时逐个改调用点；在接线之前，行为等同
/// [auto]（critical 后台投系统通知、其余按级别展示）。
///
/// - [auto]：按严重级别自动决定（critical → 弹窗；其余 → 横幅）；
/// - [inAppOnly]：**只在应用内**提示（前台横幅 / 弹窗），不尝试系统通知；
/// - [allChannels]：**三种方式全用** —— 前台弹窗/横幅 + 同时投系统通知，
///   保证用户切到后台也能看到（如"下载完成""长时间任务结束"）。
enum OgLNoticeDelivery {
  /// 按级别自动。
  auto,

  /// 仅应用内。
  inAppOnly,

  /// 全部通道（应用内 + 系统通知）。
  allChannels,
}

/// 一条用户可见的通知。
class OgLNotice {
  /// 创建通知。
  const OgLNotice({
    required this.title,
    this.detail,
    this.severity = OgLNoticeSeverity.warning,
    this.delivery = OgLNoticeDelivery.auto,
    this.createdAt,
    this.repeat = 1,
  });

  /// 标题（一行说清发生了什么）。
  final String title;

  /// 详情（可为空；弹窗里可选文本复制）。
  final String? detail;

  /// 严重级别。
  final OgLNoticeSeverity severity;

  /// 投递方式。
  final OgLNoticeDelivery delivery;

  /// 上报时间（[OgLNoticeCenter.report] 填入，历史列表显示 `HH:mm`；可空）。
  final DateTime? createdAt;

  /// 同一通知在去重窗口内重复上报的次数（首次为 1）。
  ///
  /// ★ 审计 b3a #4：重复命中不再「直接 return」丢事件 —— 计数 + 落盘留痕，
  /// 事后能回溯「同一件事发生了 N 次」。
  final int repeat;

  /// 复制一份并让 [repeat] + 1（其余字段不变）。
  OgLNotice repeated() => OgLNotice(
        title: title,
        detail: detail,
        severity: severity,
        delivery: delivery,
        createdAt: createdAt,
        repeat: repeat + 1,
      );
}

/// 全局通知中心（单例）。
///
/// 线程模型：全部在 UI 隔离区（Flutter 主 isolate）内使用；
/// 队列有上限，防止"异常风暴"把内存打满（保留最早与最新的可读性折中：
/// 超限时丢弃最旧的低级别通知）。
class OgLNoticeCenter extends ChangeNotifier {
  OgLNoticeCenter._();

  /// 单例。
  static final OgLNoticeCenter instance = OgLNoticeCenter._();

  /// 队列上限（超过时**优先**丢弃最旧的 info/warning；
  /// 极端情况（队列里全是 critical）下丢弃最旧的一条——保证内存有界）。
  static const int maxPending = 50;

  final List<OgLNotice> _pending = <OgLNotice>[];
  final List<OgLNotice> _history = <OgLNotice>[];

  /// 历史通知（最新在前，供通知中心页展示）。
  List<OgLNotice> get history => List<OgLNotice>.unmodifiable(_history);

  /// 待展示队列（只读视图）。
  List<OgLNotice> get pending => List<OgLNotice>.unmodifiable(_pending);

  /// 去重时间窗：只合并「正在展示 / 刚展示 N 秒内」的同一条通知。
  ///
  /// ★ 审计 b3a #4：此前无时间窗（只查最近 20 条历史），同一会话里第 2 次
  /// 真实发生的同名事件（两个文件下载失败等）被**既不展示也不落盘**地丢掉，
  /// 事后无法回溯「到底发生了 N 次」。
  // motion-allow: 去重时间窗（等待语义，不是动画时长）
  static const Duration _dedupeWindow = Duration(seconds: 5);

  /// 上报一条通知。
  ///
  /// 去重：相同的 `title + detail` 正在队列里 / 在 [_dedupeWindow] 内刚展示
  /// 过时**合并计数**（[OgLNotice.repeat] +1）并写一条「重复 N 次」的磁盘
  /// 日志，不再新增一条待展示项（避免同一个异常每帧上报刷屏）；超出时间窗
  /// 的同名事件按**一次新的真实事件**正常入队并落盘。
  ///
  /// [delivery]：投递方式；**当前所有调用点都走默认的 [OgLNoticeDelivery.auto]**
  /// （参数尚未接线，见该枚举的说明）。
  void report({
    required String title,
    String? detail,
    OgLNoticeSeverity severity = OgLNoticeSeverity.warning,
    OgLNoticeDelivery delivery = OgLNoticeDelivery.auto,
  }) {
    // ① 队列里已有同一条：合并计数 + 留痕（不再静默 return）。
    for (int i = 0; i < _pending.length; i++) {
      final OgLNotice existing = _pending[i];
      if (existing.title == title && existing.detail == detail) {
        _mergeRepeat(pendingIndex: i, merged: existing.repeated());
        return;
      }
    }
    // ② 最近展示过的同一条（时间窗内）：同样合并计数 + 留痕。
    //    只查最近 20 条，保持 O(20) 常数开销。
    final DateTime now = DateTime.now();
    final int window = _history.length > 20 ? 20 : _history.length;
    for (int i = 0; i < window; i++) {
      final OgLNotice recent = _history[i];
      if (recent.title != title || recent.detail != detail) {
        continue;
      }
      final DateTime? at = recent.createdAt;
      if (at != null && now.difference(at) > _dedupeWindow) {
        continue; // 超出时间窗：按一次新的真实事件处理（下面照常入队 + 落盘）。
      }
      _history[i] = recent.repeated();
      _logRepeat(_history[i]);
      return;
    }
    // 落盘在后：走到这里的都是**新的**通知；它可能因为"正在弹窗"而延后
    // 展示，但绝不允许丢失（磁盘留痕）。
    OgLLogFile.line(
      _t('notification'),
      detail == null || detail.isEmpty ? title : '$title：$detail',
      level: severity == OgLNoticeSeverity.critical
          ? 'ERR'
          : severity == OgLNoticeSeverity.warning
              ? 'WARN'
              : 'INFO',
    );
    if (_pending.length >= maxPending) {
      final dropIndex = _pending.indexWhere(
        (OgLNotice n) => n.severity != OgLNoticeSeverity.critical,
      );
      _pending.removeAt(dropIndex == -1 ? 0 : dropIndex);
    }
    final notice = OgLNotice(
      title: title,
      detail: detail,
      severity: severity,
      delivery: delivery,
      createdAt: DateTime.now(),
    );
    _pending.add(notice);
    _history.insert(0, notice);
    while (_history.length > 200) {
      _history.removeLast();
    }
    notifyListeners();
  }

  /// 队列里的同一条通知合并计数（并同步历史里的那一条）。
  void _mergeRepeat({required int pendingIndex, required OgLNotice merged}) {
    _pending[pendingIndex] = merged;
    // 历史里通常也存着同一条（同一时刻入队）：一并更新计数，保持两边一致。
    for (int i = 0; i < _history.length; i++) {
      final OgLNotice h = _history[i];
      if (h.title == merged.title && h.detail == merged.detail) {
        _history[i] = merged;
        break;
      }
    }
    _logRepeat(merged);
  }

  /// 重复命中时的磁盘留痕（只按 2 的幂次写盘，既留痕又不刷爆日志）。
  void _logRepeat(OgLNotice notice) {
    final int n = notice.repeat;
    if (n < 2 || (n & (n - 1)) != 0) {
      return;
    }
    final String text = notice.detail == null || notice.detail!.isEmpty
        ? notice.title
        : '${notice.title}：${notice.detail}';
    OgLLogFile.line(
      _t('notification'),
      '$text（重复 $n 次）', // i18n-allow: 日志正文
      level: notice.severity == OgLNoticeSeverity.critical ? 'ERR' : 'WARN',
    );
  }

  /// 取走最早的一条（宿主消费用）。
  OgLNotice? take() {
    if (_pending.isEmpty) {
      return null;
    }
    return _pending.removeAt(0);
  }

  /// 放回**队首**（后台暂存，回到前台时按原顺序补发）。
  ///
  /// 有意**不**触发 `notifyListeners`：否则会在宿主的 drain 里形成回环。
  void requeueFront(OgLNotice notice) {
    _pending.insert(0, notice);
  }

  /// 仅测试用：清空待展示与历史（避免用例之间互相污染）。
  @visibleForTesting
  void debugClear() {
    _pending.clear();
    _history.clear();
  }
}

/// 应用级日志环（surface 层）：记录用户操作与**原始错误**，供「关于页」展示。
///
/// 与内核日志（`KernelReport.logTail`）互补：
/// 内核管"启动与治理"，这里管"用户行为与网络/认证失败"。
class OgLAppLog extends ChangeNotifier {
  OgLAppLog._();

  /// 单例。
  static final OgLAppLog instance = OgLAppLog._();

  /// 条目上限（环形丢弃最旧）。
  static const int maxEntries = 2000;

  final List<OgLAppLogEntry> _entries = <OgLAppLogEntry>[];

  /// 通知合并（**微任务**，不引入计时器）。
  ///
  /// 批量写日志时不要逐条 notify —— 那会让通知中心整表重建；
  /// 用微任务把"同一事件循环内的连续写入"合并为一次通知：
  /// - **不延迟**：微任务在当前事件循环结束前执行，该看到的仍然看到；
  /// - **不留计时器**：遗留计时器在测试环境会被判为失败，也让退出更干净。
  ///
  /// 只合并"通知"，**数据仍然逐条立即入表**，不改变任何可见内容。
  bool _notifyScheduled = false;

  /// 非 info 级条目数（首页徽标用）。
  ///
  /// 徽标只关心"多少条警告/错误"，不需要整表。把它做成 ValueNotifier，
  /// 订阅方（首页 AppBar）只在数字变化时重建一次子树，而不是每条日志
  /// 都把 filter 跑一遍——与 [entries] 的缓存视图配合，把日志写入的
  /// 常驻成本从 O(n) 降到 O(1)。
  final ValueNotifier<int> alertCount = ValueNotifier<int>(0);

  void _recountAlerts() {
    // ★ 4批B P2-2：徽标 = 未读且非 info（读完/全部已读后应消失）。
    alertCount.value = _entries
        .where((OgLAppLogEntry e) =>
            e.severity != OgLNoticeSeverity.info &&
            !_readIds.contains(_idOf(e)))
        .length;
  }

  /// 全部条目（**最新在前**，方便直接看）。
  ///
  /// 缓存的反向视图：`add` 时才重建，读取零拷贝。此前每次 getter 都
  /// `reversed.toList()` 复制 2000 条——而首页徽标 / 设置页日志组都订阅
  /// 本类，下载进行中每 200ms 一次通知就会全壳重算这张表。
  List<OgLAppLogEntry> get entries => _reversedView;

  List<OgLAppLogEntry> _reversedView = const <OgLAppLogEntry>[];

  void _rebuildReversedView() {
    _reversedView = List<OgLAppLogEntry>.unmodifiable(
      _entries.reversed.toList(),
    );
  }

  /// 追加一条。
  ///
  /// **同时写入磁盘**（`OgLLogFile`）：内存只负责"关于页里能翻"，
  /// 磁盘负责"进程死了也还在"。
  void add(
    String area,
    String message, {
    OgLNoticeSeverity severity = OgLNoticeSeverity.info,
    String? logLevel,
  }) {
    _entries.add(OgLAppLogEntry(
      at: DateTime.now(),
      area: area,
      message: message,
      severity: severity,
    ));
    while (_entries.length > maxEntries) {
      // ★ 淘汰条目时同步清掉它的已读 id：否则 _readIds 单调增长永不释放
      //   （id 里内嵌整条 message，长时间运行是实打实的内存泄漏）。
      final OgLAppLogEntry gone = _entries.removeAt(0);
      _readIds.remove(_idOf(gone));
    }
    _rebuildReversedView();
    _recountAlerts();
    _notifyCoalesced();
    OgLLogFile.line(
      area,
      message,
      level: logLevel ??
          (severity == OgLNoticeSeverity.critical
              ? 'ERR'
              : severity == OgLNoticeSeverity.warning
                  ? 'WARN'
                  : 'INFO'),
    );
  }

  /// 合并后的通知（同一事件循环内只通知一次）。
  void _notifyCoalesced() {
    if (_notifyScheduled) {
      return;
    }
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      notifyListeners();
    });
  }

  /// 立即通知（已读状态等"用户刚点过"的操作，不该延迟）。
  void notifyNow() => notifyListeners();

  /// 记录**成功的结果**（用户明确要求：不要只记错误）。
  ///
  /// 5.0：**不再往文案里塞 `✔` / `▶` 这类符号字形**——它们在 Android 上会被
  /// 当成 emoji 呈现（不同字体大小不一致 → 用户说的“emoji 撕裂”）。
  /// 现在的约定：**结构化信息靠 `level`，可见性靠图标**，正文保持纯文本。
  /// 例：`result('仓库', '拉取议题', '30 条')` → 落盘 `[INFO] [仓库] 拉取议题：30 条`。
  void result(String area, String what, [String? detail]) {
    final String suffix = (detail == null || detail.isEmpty) ? '' : '：$detail';
    add(area, '$what$suffix');
  }

  /// 记录一次**失败**：结构化诊断 + 调用点进日志（人话留给 UI）。
  ///
  /// 与 UI 严格分层：用户看到 [ogLUserError] 返回的人话；日志用
  /// [ogLDiagnose] 提取**可定位字段**——认证状态码、限流重置时间、
  /// 404 的请求路径、冲突的期望/实际 SHA、解析异常的 offset/源码片段、
  /// 网络异常的类别/重试等待/响应体。只记 `toString()` 等于没记。
  ///
  /// 这正是 `QUALITY_STANDARD §38` 要求的「错误信息面向用户，细节留给日志」。
  /// 凭证片段（`Bearer …` / `ghp_…`）在落盘前脱敏（§39）。
  ///
  /// [action] 是动作名（如「读取目录」）；[context] 可带额外上下文。
  void failure(
    String area,
    String action,
    Object error, [
    StackTrace? stack,
    String? context,
  ]) {
    final String diagnose = ogLDiagnose(error);
    final StackTrace effectiveStack = stack ?? StackTrace.current;
    final String where = _firstFrame(effectiveStack);
    final String ctx =
        (context == null || context.isEmpty) ? '' : ' | $context';
    // action 没给（调用点约 100 处）时，用堆栈首个调用帧当动作标识：
    // 至少能定位到「哪个页面的哪一行」失败，而不是 100 条同名「操作失败」。
    final String effectiveAction = action.isEmpty ? where : action;
    final String message =
        '$effectiveAction失败 | $diagnose | at $where$ctx'; // i18n-allow: 日志正文
    // 同一处 catch 常同时「落日志 + 弹提示」，两次都会经过这里；
    // 连续完全相同的一条不重复写盘（保留首条即可）。
    if (_entries.isNotEmpty && _entries.last.message == message) {
      return;
    }
    add(
      area,
      message,
      severity: OgLNoticeSeverity.warning,
      logLevel: 'ERR',
    );
  }

  /// 取堆栈里第一个可定位帧（跳过本文件与 Flutter 框架帧）。
  static String _firstFrame(StackTrace stack) {
    for (final String line in stack.toString().split('\n')) {
      final String t = line.trim();
      if (t.isEmpty || t.startsWith('package:flutter/')) {
        continue;
      }
      if (t.contains('notice_center.dart') ||
          t.contains('error_presenter.dart')) {
        continue;
      }
      return t.length > 160 ? '${t.substring(0, 160)}…' : t;
    }
    return '-';
  }

  /// 记录**一个步骤的开始**（与 [result] 配对，形成"开始→结果"两行）。
  ///
  /// 用独立的 `STEP` 级别区分"开始"与"结果"，而不是在正文里加 `▶`。
  void step(String area, String what) {
    add(area, what, logLevel: 'STEP');
  }

  // ───────────────────────── 已读状态（通知中心）─────────────────────────

  /// 已读条目的稳定标识集合。
  final Set<String> _readIds = <String>{};

  /// 条目稳定标识（时间戳 + 区域 + 正文）。
  static String _idOf(OgLAppLogEntry entry) =>
      '${entry.at.microsecondsSinceEpoch}|${entry.area}|${entry.message}';

  /// 对外暴露的条目标识（通知中心页按标识去重展开状态）。
  static String idOf(OgLAppLogEntry entry) => _idOf(entry);

  /// 标记单条为未读（撤销误点「标记已读」）。
  void markUnread(OgLAppLogEntry entry) {
    if (_readIds.remove(_idOf(entry))) {
      _recountAlerts();
      notifyListeners();
    }
  }

  /// 是否已读。
  bool isRead(OgLAppLogEntry entry) => _readIds.contains(_idOf(entry));

  /// 未读条数（通知中心角标 / 标题用）。
  int get unreadCount =>
      _entries.where((OgLAppLogEntry e) => !_readIds.contains(_idOf(e))).length;

  /// 标记单条已读。
  void markRead(OgLAppLogEntry entry) {
    if (_readIds.add(_idOf(entry))) {
      _recountAlerts();
      notifyListeners();
    }
  }

  /// 全部标记已读。
  void markAllRead() {
    var changed = false;
    for (final OgLAppLogEntry entry in _entries) {
      changed = _readIds.add(_idOf(entry)) || changed;
    }
    if (changed) {
      _recountAlerts();
      notifyListeners();
    }
  }

  /// 清空全部条目与已读状态（"重置通知中心"；磁盘日志不受影响）。
  void clear() {
    if (_entries.isEmpty && _readIds.isEmpty) {
      return;
    }
    _entries.clear();
    _rebuildReversedView();
    _readIds.clear();
    _recountAlerts();
    notifyListeners();
  }
}

/// 一条应用日志。
class OgLAppLogEntry {
  /// 创建条目。
  const OgLAppLogEntry({
    required this.at,
    required this.area,
    required this.message,
    required this.severity,
  });

  /// 时间。
  final DateTime at;

  /// 区域（认证 / 仓库 / …）。
  final String area;

  /// 正文（含原始异常与堆栈）。
  final String message;

  /// 级别。
  final OgLNoticeSeverity severity;

  /// 展示格式：`[HH:mm:ss][区域] 正文`。
  String toDisplay() {
    final h = at.hour.toString().padLeft(2, '0');
    final m = at.minute.toString().padLeft(2, '0');
    final s = at.second.toString().padLeft(2, '0');
    return '[$h:$m:$s][$area] $message';
  }
}

/// 宿主：把通知中心里的条目渲染成弹窗 / 横幅。
///
/// 挂在 `MaterialApp.builder` —— 这样**整棵应用树**里的错误都能抛到这里。
///
/// **为什么需要 [navigatorKey]**：`builder` 层的 context 位于 Navigator
/// **之上**（Navigator 是 builder 的 child），`showDialog` 从该 context
/// 向上查找 Navigator 会直接报错。因此 critical 弹窗必须借应用根
/// Navigator 的 context 来完成；未提供（或尚未就绪）时降级为横幅，绝不静默。
class OgLNoticeHost extends StatefulWidget {
  /// 创建宿主。
  const OgLNoticeHost({
    required this.child,
    this.navigatorKey,
    super.key,
  });

  /// 被包裹的应用内容。
  final Widget child;

  /// 应用根 Navigator 的 key（可为 `null`：此时 critical 降级为横幅）。
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  State<OgLNoticeHost> createState() => _OgLNoticeHostState();
}

class _OgLNoticeHostState extends State<OgLNoticeHost>
    with WidgetsBindingObserver {
  bool _showing = false;

  /// 横幅自动收起计时器：必须持有并在下次展示 / dispose 时取消。
  Timer? _bannerTimer;

  /// 横幅通道暂不可用时的重试计数（有界，防每帧空转）。
  int _drainRetries = 0;

  /// 应用是否在前台（后台时**不弹应用内提示**——它们会丢失或异常）。
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    OgLNoticeCenter.instance.addListener(_scheduleDrain);
    WidgetsBinding.instance.addPostFrameCallback((_) => _drain());
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    OgLNoticeCenter.instance.removeListener(_scheduleDrain);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool nowForeground = state == AppLifecycleState.resumed;
    if (nowForeground == _foreground) {
      return;
    }
    _foreground = nowForeground;
    // 回到前台：把后台期间积压的通知补发出来（绝不静默丢弃）。
    if (nowForeground) {
      _drain();
    } else {
      // ★ 离开前台就把日志刷盘：写入是排队 flush 的异步落盘，生产侧此前
      //   没有任何 flush 调用点 —— 被系统杀后台 / native 崩溃时，尚未刷盘
      //   的行会静默丢失。
      unawaited(OgLLogFile.flush());
    }
  }

  bool _drainScheduled = false;

  /// 通知到达时**推迟到帧末**再弹（build 期同步 showDialog 会触发 setState
  /// 风暴；异常经 onError 又回灌通知，形成二次崩溃）。
  void _scheduleDrain() {
    if (_drainScheduled || !mounted) {
      return;
    }
    _drainScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _drainScheduled = false;
      _drain();
    });
  }

  void _drain() {
    if (!mounted || _showing) {
      return;
    }
    final notice = OgLNoticeCenter.instance.take();
    if (notice == null) {
      return;
    }
    if (!_foreground) {
      // 后台：应用内弹窗/横幅无法呈现。走**系统通道**（`allChannels` 必须；
      // `auto` 的 critical 也不能丢，因此同样投系统通知），其余保持排队，
      // 等回前台补发。
      // ★ v28.4（审计 B1#4）：`inAppOnly` 的语义是「只应用内」——后台也不能
      //   走系统通知（此前未判断该枚举值，critical 一律弹系统通知）。
      final bool inAppOnly = notice.delivery == OgLNoticeDelivery.inAppOnly;
      if (!inAppOnly &&
          (notice.delivery == OgLNoticeDelivery.allChannels ||
              notice.severity == OgLNoticeSeverity.critical)) {
        _emitSystemNotice(notice);
        // ★ 审计 b4b #11（v28.13）：后台此前发完一条就 return，第二条起
        //   一直积压到回前台（两个下载都失败时只看到一条系统通知）。
        //   继续在帧末 _drain，把队列里的可系统投递项全部排空。
        _scheduleDrain();
      } else {
        // 放回队首，回前台再展示（保持顺序）。
        OgLNoticeCenter.instance.requeueFront(notice);
      }
      return;
    }
    if (notice.delivery == OgLNoticeDelivery.allChannels) {
      // 前台也要求"三通道全用"：应用内提示的同时补一条系统通知。
      _emitSystemNotice(notice);
    }
    _showing = true;
    if (notice.severity == OgLNoticeSeverity.critical) {
      _presentCritical(notice);
    } else {
      _presentAmbient(notice);
    }
  }

  /// 系统通知通道（后台 / `allChannels` 时使用）。
  ///
  /// - 真正投递：`OgLSystemNotifier`（Android / Windows / Linux / macOS / iOS）；
  /// - 同时**落盘 + 记入应用日志**，即便系统通道不可用也不会丢消息；
  /// - 回到前台后，[_drain] 仍会把排队中的应用内提示补发出来。
  void _emitSystemNotice(OgLNotice notice) {
    final String text = notice.detail == null || notice.detail!.isEmpty
        ? notice.title
        : '${notice.title}：${notice.detail}';
    OgLLogFile.line(
      _t('notification'),
      _t('systemChannel', {'text': text}),
      level: notice.severity == OgLNoticeSeverity.critical ? 'ERR' : 'WARN',
    );
    OgLAppLog.instance.add(
      _t('notification'),
      _t('systemChannel', {'text': text}),
      severity: notice.severity,
    );
    unawaited(OgLSystemNotifier.instance.show(
      title: notice.title,
      body: notice.detail,
    ));
  }

  /// 严重：弹窗（必须被阅读）。
  ///
  /// 弹窗必须借**应用根 Navigator** 的 context——宿主自身所在的 `builder`
  /// 层在 Navigator 之上，直接就地 `showDialog` 会抛
  /// "does not include a Navigator"。根 Navigator 尚未就绪时
  /// 降级为横幅（仍然可见）并留盘，绝不静默。
  void _presentCritical(OgLNotice notice) {
    final BuildContext? navContext = widget.navigatorKey?.currentContext;
    if (navContext == null) {
      final String fallbackMsg =
          _t('navNotReadyFallback', {'title': notice.title});
      OgLLogFile.line(
        _t('notification'),
        fallbackMsg,
        level: 'WARN',
      );
      _presentAmbient(notice);
      return;
    }
    // ★ 3批B P1-2：同步抛错（navContext 失效等）也必须复位 _showing，
    //   否则后续所有通知永久停摆。
    try {
      ogLShowDialog<void>(
        context: navContext,
        // 严重告警**必须被阅读**：遮罩点击与系统返回键都不允许关掉，
        // 只留「知道了」这一个出口（避免误触把关键告警一扫而过）。
        barrierDismissible: false,
        builder: (BuildContext context) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text(notice.title),
            content: notice.detail == null || notice.detail!.isEmpty
                ? null
                : SelectableText(notice.detail!),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(_t('gotIt')),
              ),
            ],
          ),
        ),
      ).whenComplete(() {
        if (!mounted) {
          return;
        }
        _showing = false;
        // 继续消费队列（可能还有更多）。
        WidgetsBinding.instance.addPostFrameCallback((_) => _drain());
      });
    } catch (error) {
      OgLLogFile.line(
        _t('notification'),
        '严重通知弹窗失败，降级为横幅：$error',
        level: 'WARN',
      );
      _showing = false;
      _presentAmbient(notice);
      WidgetsBinding.instance.addPostFrameCallback((_) => _drain());
    }
  }

  /// 一般：横幅（不打断操作）。
  void _presentAmbient(OgLNotice notice) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final text = notice.detail == null || notice.detail!.isEmpty
        ? notice.title
        : '${notice.title}：${notice.detail}';
    if (messenger == null) {
      // 横幅通道不可用（尚未挂到 MaterialApp 树内）：放回队首，绝不静默丢弃。
      //
      // ★ 必须把 _showing 复位并调度下一次 drain：此前这里直接 return，
      //   _showing 永远停在 true —— 之后**所有通知**（含 critical）都不再
      //   展示。用有界重试（每帧一次、最多 N 次）避免通道长期不可用时空转。
      OgLNoticeCenter.instance.requeueFront(notice);
      _showing = false;
      if (_drainRetries < 60) {
        _drainRetries++;
        WidgetsBinding.instance.addPostFrameCallback((_) => _drain());
      }
      return;
    }
    _drainRetries = 0;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool severe = notice.severity == OgLNoticeSeverity.critical;
    // 横幅存活期间 `_showing` 必须保持 true：否则下一条在**下一帧**就被
    // `_drain` 取走并 clearMaterialBanners()，刚显示这条活不过一帧（审计
    // b3a #2：启动期多条告警实际只有最后一条被看到）。推进队列改挂到
    // 「4 秒计时器」与「手动关闭」两个出口上。
    void advance() {
      _bannerTimer?.cancel();
      _bannerTimer = null;
      if (!mounted) {
        return;
      }
      // ★ 审计 b3a #6：宿主/信使可能在横幅存活期内被卸载（主题/语言切换
      //   会重建 MaterialApp）—— 回调不得打在已 dispose 的 messenger 上。
      if (messenger.mounted) {
        messenger.clearMaterialBanners();
      }
      _showing = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _drain());
    }

    // 顶部小横条：MaterialBanner 天然贴 Scaffold 顶部（AppBar 下方），
    // 不遮挡底部导航与主操作；4 秒后自动收起，也可手动关闭。
    // 一次只留一条横幅：MaterialBanner 会排队/叠加，3 条同时显示时
    // hideCurrent 只收第一条，其余永久挂在顶部。
    messenger.clearMaterialBanners();
    messenger.showMaterialBanner(MaterialBanner(
      backgroundColor:
          severe ? scheme.errorContainer : scheme.secondaryContainer,
      leading: Icon(
        severe ? OgLIcons.errorOutline : OgLIcons.warningAmberRounded,
        color: severe ? scheme.onErrorContainer : scheme.onSecondaryContainer,
      ),
      content: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: severe ? scheme.onErrorContainer : scheme.onSecondaryContainer,
        ),
      ),
      actions: <Widget>[
        IconButton(
          tooltip: OgLI18n.instance.t('common', 'close'),
          icon: Icon(
            OgLIcons.close,
            color:
                severe ? scheme.onErrorContainer : scheme.onSecondaryContainer,
          ),
          // 手动关闭也要推进队列（下一条才不会被永久卡住）。
          onPressed: advance,
        ),
      ],
    ));
    // 先取消上一条的计时器：否则旧计时器会把新横幅提前收起。
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(seconds: 4), advance);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 把内核诊断的 **warn / error** 转发到通知中心。
///
/// 用户要求：**不允许静默降级** —— 任何降级 / 异常都必须以"带事件码"的通知
/// 形式可见（error → 严重级，走弹窗；warn → 告警级，走横幅）。
class OgLDiagnosticsNoticeSink implements KernelLogSink {
  /// 创建接收方。
  const OgLDiagnosticsNoticeSink();

  @override
  void onLog(KernelLogEntry entry) {
    final bool isError = entry.level == KernelLogLevel.error;
    final bool isWarn = entry.level == KernelLogLevel.warn;
    if (!isError && !isWarn) {
      return;
    }
    OgLNoticeCenter.instance.report(
      title: entry.message,
      detail: entry.code == null ? entry.tag : '${entry.tag} · ${entry.code}',
      severity:
          isError ? OgLNoticeSeverity.critical : OgLNoticeSeverity.warning,
    );
  }
}

/// 把引导层信任告警转发到通知中心（`docs/guides/BOOT_TRUST_CHAIN.md` 要求"必须 UI 触达"）。
class OgLTrustNoticeSink implements TrustWarningSink {
  /// 创建接收方。
  const OgLTrustNoticeSink();

  @override
  void onWarning(BootTrustWarning warning) {
    OgLNoticeCenter.instance.report(
      title: warning.message,
      detail: warning.subject,
      severity: warning.severity == TrustSeverity.danger
          ? OgLNoticeSeverity.critical
          : OgLNoticeSeverity.warning,
    );
  }
}

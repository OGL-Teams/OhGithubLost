/// L3 交互层 · 通用异步控制器（加载 / 刷新 / 重试，并发抑制、失败保留旧数据）。
///
/// 状态机归交互层；对应的四态**渲染**在 `view/async/async_view.dart`（视觉子层）。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/i18n/og_l_i18n.dart';
import '../../view/async/async_source.dart';
import '../feedback/error_presenter.dart';
import '../notice_center.dart';

/// 取 `shell` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'shell',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 通用异步控制器：加载 / 刷新 / 重试，并发抑制、失败保留旧数据。
class AsyncController<T> extends ChangeNotifier implements AsyncSource<T> {
  /// 创建控制器。
  AsyncController({
    required this.label,
    required this.loader,
    required this.isEmpty,
  });

  /// 中文名（进日志与错误文案）。
  final String label;

  /// 加载函数。
  final Future<T> Function() loader;

  /// 判定"空结果"的规则。
  final bool Function(T value) isEmpty;

  /// 批 1a：防抖收窄。此延迟只抑制连点/输入抖动带来的无意义请求，
  /// 不再作为"稳定加载起点"——那个职责已交给 [minLoadingDuration]
  /// （加载指示器出现后的最小显示时长）。原先 300ms 前置延迟会让每次
  /// 切页/刷新都强制空等 300ms（明明数据 50ms 就回来）。
  /// ui-allow: debounce；motion-allow: 等待/防抖时长（非动画）。
  static const Duration loadDebounce = Duration(milliseconds: 100);

  /// 加载态最小显示时长：快速返回时也让骨架展示足够时间，
  /// 避免"闪一下就没"的视觉抖动。
  ///
  /// ★ v29 b3-C：只补足**成功**路径。失败（错误面板 + 重试是稳定终态）
  /// 不补足，否则失败会被骨架再挡住 300ms，看起来像"还在加载"。
  /// ui-allow: debounce；motion-allow: 等待时长（非动画）。
  static const Duration minLoadingDuration = Duration(milliseconds: 300);

  T? _data;
  String? _error;
  bool _empty = false;
  bool _loadedOk = false;
  bool _loading = false;
  bool _everLoaded = false;

  /// 显式刷新请求在途时被再次触发 → 排队，在途请求结束后**重放**一次。
  ///
  /// 审计 audit15 b1c #3：此前 `load()` 在 `_loading` 为真时**直接 return**
  /// （不排队），于是「下拉刷新撞上首次加载 / 标记已读后的重载撞上在途请求」
  /// 会被静默丢弃 —— `RefreshIndicator` 的指示器一闪而过，界面仍停在旧数据。
  /// 现在：非首次的 `load()`（用户显式刷新 / 写后重载）在在途时排队重放；
  /// 首次 `loadIfNeeded()` 仍按"并发抑制"处理（已有在途请求就不必再来一次）。
  bool _reloadQueued = false;

  /// 排队中的一次重载是否忽略世代（`reset()` 换代后仍需重放）。
  bool _reloadQueuedAcrossReset = false;

  /// 每次真正发起请求时自增的「票据」：旧请求落地时**只有票据仍归自己**
  /// 才能改共享的 `_loading`（★ 审计 b3a #11）。
  int _loadTicket = 0;

  /// 排队等待者（★ 审计 b3c #4 / b3a #7）：`load()` 在在途期间被再次触发时
  /// 返回它的 future —— 调用方（`RefreshIndicator`）要等到**重放的那次**结束
  /// 才收起指示器（此前立刻返回 → 下拉圈一闪而过，用户以为刷新没反应）。
  Completer<void>? _reloadCompleter;

  /// 已释放标记：`dispose()` 之后**不再通知**。
  ///
  /// 消费方常在切换上下文时 `dispose()` 旧控制器（如搜索页换模式），
  /// 而在途请求回来仍会走到 `notifyListeners()` —— debug 下直接断言崩溃。
  /// 释放后静默丢弃即可：界面已经不认识这个控制器了。
  bool _disposed = false;

  /// 世代计数：`reset()` 换数据维度时自增；旧世代的在途回写一律丢弃。
  ///
  /// 没有它：切目录时旧请求返回会覆盖新目录的数据（撕裂），
  /// 且旧请求的 `finally` 会把 `_everLoaded` 重新置位，抑制新加载，
  /// 页面在「数据被旧数据覆盖」或「永久转圈」之间随机。
  int _generation = 0;

  /// 数据（可能为 `null`）。
  @override
  T? get data => _data;

  /// 最近一次错误（**不吞**）。
  @override
  String? get error => _error;

  /// 是否正在请求。
  @override
  bool get isLoading => _loading;

  /// 首次加载中（尚无任何可展示内容）。
  bool get isFirstLoading => _data == null && _error == null && !_empty;

  /// 是否已成功加载过（★ 3批A P1-1：可空 T 的空态判定基础）。
  @override
  bool get hasLoaded => _loadedOk;

  /// 加载成功但结果为空（与"加载中"严格区分）。
  @override
  bool get isEmptyResult => _loadedOk && _empty;

  /// 失败原因（无数据可展示时；**不允许只显示"出错了"**）。
  String? get failureMessage =>
      (!_loading && _data == null && _error != null && !_loadedOk)
          ? _error
          : null;

  /// 刷新失败（此时旧数据仍然可看）。
  @override
  String? get softError => _loadedOk ? _error : null;

  /// 释放：置位后所有在途回写不再通知（避免"dispose 后 notifyListeners"断言）。
  @override
  void dispose() {
    _disposed = true;
    // 排队等待者不能永远挂着（调用方 await 的 Future 必须有归宿）。
    _completeQueued(_reloadCompleter);
    super.dispose();
  }

  /// 释放后不再通知。
  void _notify() {
    if (_disposed) {
      return;
    }
    notifyListeners();
  }

  /// 首次进入时触发一次加载（已加载过则不重复）。
  Future<void> loadIfNeeded() async {
    if (_disposed || _everLoaded || _loading || _reloadQueued) {
      return;
    }
    await load();
  }

  /// 加载 / 刷新（**并发抑制 + 排队重放**）。
  ///
  /// 100ms 前置防抖（仅抑制连点抖动）+ 300ms 最小显示时长：快速返回时
  /// 骨架/转圈不会一闪而过，连续触发也不会发出无意义请求，但切页不再强制空等。
  ///
  /// 审计 audit15 b1c #3：在途期间的**显式刷新**（下拉刷新 / 写后重载）不再
  /// 被丢弃，而是排队重放一次（同一时刻只排一次，对齐 `PagedController.refresh`
  /// 的 `_refreshQueued`）。
  @override
  Future<void> load() async {
    if (_disposed) {
      return;
    }
    if (_loading) {
      _reloadQueued = true;
      _reloadQueuedAcrossReset = false;
      return (_reloadCompleter ??= Completer<void>()).future;
    }
    _loading = true;
    _reloadQueued = false;
    _reloadQueuedAcrossReset = false;
    _notify();

    final int gen = _generation;
    final int ticket = ++_loadTicket;
    final DateTime started = DateTime.now();
    // ★ v29 2批A D2：只有"这一屏本来是空的（要画骨架）"才需要最小显示时长。
    //   已有旧数据时旧内容一直可见（页面不闪），快路径再被强行拖到 300ms
    //   只会让更新后的内容凭空迟到。
    final bool hadData = _data != null;
    T? value;
    Object? loadError;
    bool superseded = false;
    try {
      await Future<void>.delayed(loadDebounce);
      if (_disposed || gen != _generation) {
        superseded = true;
      } else {
        value = await loader();
      }
    } catch (error) {
      loadError = error;
    } finally {
      // 保证加载态至少显示 minLoadingDuration：**仅当这一屏本来没有内容可看**
      //（`hadData == false`，页面正在画骨架 / 转圈）。有旧数据时不补足：
      // 旧内容一直在屏幕上，没有"闪一下"的问题，补足只会让新数据迟到。
      //
      // ★ v29 b3-C：**失败不补足**。错误态是稳定终态（错误面板 + 重试），
      //   不像"数据一闪而过"那样需要留白；把已经拿到的失败再按 300ms 藏进
      //   骨架里，只会让 404 / 断网在半秒内与"还在加载"长得一模一样——
      //   全页流程模拟里 AsyncController 驱动的页面因此在截图上全是骨架，
      //   错误态与重试入口等于不存在。失败即落态，成功才补足时长。
      final Duration shown = DateTime.now().difference(started);
      if (loadError == null && !hadData && shown < minLoadingDuration) {
        await Future<void>.delayed(minLoadingDuration - shown);
      }
    }
    if (_disposed) {
      return;
    }
    if (superseded || gen != _generation) {
      // 释放或已换数据维度：在途结果一律丢弃（连日志也不写）。
      // ★ 审计 b3a #11：**不得**无条件清 `_loading` —— `reset()` 之后紧接着
      //   发起的 new load 才是 `_loading` 的主人，只有票据仍归本次请求才清。
      // ★ 审计 b3a #12：旧世代也必须走同一条出口去重放排队中的刷新（此前
      //   防抖窗口内早退，`reset()` 搬过去的 `_reloadQueuedAcrossReset`
      //   永远不会被重放，页面停在空态）。
      if (ticket == _loadTicket) {
        _loading = false;
        _notify();
      }
      _replayQueuedReload();
      return;
    }
    try {
      if (loadError == null) {
        final T result = value as T;
        _data = result;
        _loadedOk = true;
        _empty = isEmpty(result);
        _error = null;
        OgLAppLog.instance.result(
          _t('loading'),
          _t('done', {'label': label}),
          _summarize(result),
        );
      } else {
        _error = _t('failedWith', {
          'label': label,
          'text': ogLUserError(loadError,
              area: '加载', action: label), // i18n-allow: 日志区域名
        });
      }
    } finally {
      if (ticket == _loadTicket) {
        _loading = false;
      }
      // ★ 审计 b3a #13：`_everLoaded` 只在**成功**时置位 —— 此前失败也置位，
      //   `loadIfNeeded()` 因此在首屏失败后永远不再重试（只能手点重试）。
      if (loadError == null) {
        _everLoaded = true;
      }
      _notify();
      // 在途期间的显式刷新：此刻重放一次（排队的不再丢）。
      _replayQueuedReload();
    }
  }

  /// 在途请求结束后重放排队中的刷新（同一时刻只排一次）。
  ///
  /// 排队等待者的 future 在**重放那次结束**后才完成（★ 审计 b3c #4）。
  void _replayQueuedReload() {
    if (_loading) {
      return; // 有在途请求：它结束时还会再调本方法重放
    }
    final Completer<void>? queued = _reloadCompleter;
    if (_disposed) {
      _completeQueued(queued);
      return;
    }
    if (_reloadQueued || _reloadQueuedAcrossReset) {
      _reloadQueued = false;
      _reloadQueuedAcrossReset = false;
      if (identical(_reloadCompleter, queued)) {
        _reloadCompleter = null;
      }
      unawaited(load().whenComplete(() => _completeQueued(queued)));
      return;
    }
    _completeQueued(queued);
  }

  /// 完成排队等待者（幂等；只清掉自己那一个 completer）。
  void _completeQueued(Completer<void>? queued) {
    if (queued == null) {
      return;
    }
    if (identical(_reloadCompleter, queued)) {
      _reloadCompleter = null;
    }
    if (!queued.isCompleted) {
      queued.complete();
    }
  }

  /// 清掉错误提示（用户已读）。
  @override
  void dismissError() {
    if (_error == null) {
      return;
    }
    // ★ 审计 b4c #18：**从未成功加载过**时错误态是唯一的恢复入口（错误页 +
    //   重试按钮）。清掉它会得到 `hasLoaded == false && error == null` →
    //   `AsyncView` 落进骨架分支（无错误、无重试、永远"加载中"）。
    //   首屏失败只能靠重试离开，这里直接 no-op。
    if (!_loadedOk && _data == null) {
      return;
    }
    _error = null;
    _notify();
  }

  /// 清空已加载数据与错误（**切换数据维度**时使用）。
  ///
  /// 典型场景：仓库浏览器切换目录。若不清空，网络还没返回时界面会继续展示
  /// **上一个目录**的文件——挂在新路径下看就是"撕裂"。清空后进入明确的
  /// 加载态，宁可转圈也不展示错误数据。
  void reset() {
    _generation++; // 作废所有在途请求的回写
    // 换代后**保留**排队中的刷新：调用方常写「reset()（换维度）→ load()（取
    // 新维度）」，若不保留，新维度的首次加载会被旧响应"吞掉"，永久停在空态。
    _reloadQueuedAcrossReset = _reloadQueued;
    _data = null;
    _loadedOk = false;
    _error = null;
    _empty = false;
    _loading = false;
    _everLoaded = false;
    _notify();
  }

  /// 把加载结果压成一句人话（列表给条数、文本给长度、其它给类型）。
  String _summarize(Object? value) {
    if (value == null) {
      return _t('empty');
    }
    if (value is List<Object?>) {
      return _t('countItems', {'count': value.length});
    }
    if (value is String) {
      return _t('countChars', {'count': value.length});
    }
    if (value is Map<Object?, Object?>) {
      return _t('countKeys', {'count': value.length});
    }
    return value.runtimeType.toString();
  }
}

/// 把 [AsyncController] 的四态渲染成 Material 组件（页面不再自己判状态）。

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
      return;
    }
    _loading = true;
    _reloadQueued = false;
    _reloadQueuedAcrossReset = false;
    _notify();

    final int gen = _generation;
    final DateTime started = DateTime.now();
    T? value;
    Object? loadError;
    try {
      await Future<void>.delayed(loadDebounce);
      if (_disposed || gen != _generation) {
        return;
      }
      value = await loader();
    } catch (error) {
      loadError = error;
    } finally {
      // 保证加载态至少显示 minLoadingDuration：与请求是否快速返回无关。
      final Duration shown = DateTime.now().difference(started);
      if (shown < minLoadingDuration) {
        await Future<void>.delayed(minLoadingDuration - shown);
      }
    }
    if (_disposed || gen != _generation) {
      // 释放或已换数据维度：在途结果一律丢弃（连日志也不写）。
      // 但排队中的刷新不能被这代"吞掉"（见 [_replayQueuedReload]）。
      _loading = false;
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
      _loading = false;
      _everLoaded = true;
      _notify();
      // 在途期间的显式刷新：此刻重放一次（排队的不再丢）。
      _replayQueuedReload();
    }
  }

  /// 在途请求结束后重放排队中的刷新（同一时刻只排一次）。
  void _replayQueuedReload() {
    if (_disposed) {
      return;
    }
    if (_reloadQueued || _reloadQueuedAcrossReset) {
      _reloadQueued = false;
      _reloadQueuedAcrossReset = false;
      unawaited(load());
    }
  }

  /// 清掉错误提示（用户已读）。
  @override
  void dismissError() {
    if (_error == null) {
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

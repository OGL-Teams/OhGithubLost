/// L2 中枢级 · OAuth 授权取消令牌。
///
/// 浏览器授权等待期间用户需要能「取消」（否则关掉浏览器标签就会把登录页
/// 锁住到超时）。令牌与具体平台实现解耦：`gh_oauth_webflow_io.dart` 在
/// 回环监听里注册监听，取消时立即结束等待并关闭本地服务。
library;

/// OAuth 授权取消令牌。
class GhOAuthCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  /// 是否已被取消。
  bool get isCancelled => _cancelled;

  /// 取消授权（幂等）。
  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    for (final void Function() listener
        in List<void Function()>.of(_listeners)) {
      try {
        listener();
      } catch (_) {
        // 监听回调异常不得影响其它监听者。
      }
    }
  }

  /// 注册取消监听；若已取消会立即触发一次。
  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  /// 移除取消监听。
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

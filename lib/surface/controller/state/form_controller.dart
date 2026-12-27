/// L3 交互层 · **表单控制器**（StateKit 三件套之一，见架构总纲 §5 / 协作协议 §2.5）。
///
/// 现状：6 个新建/编辑页各自手写 `_busy / _fieldError / _submitError / _dirty`
/// 与重复的校验，行为不一致（改一个字就把服务端失败原因清掉）。本控制器统一：
///
/// - [fieldErrors]：字段级校验错误（本地校验；随对应字段变化清除）；
/// - [submitError]：服务端提交失败（**保留到下次提交**，不因用户改字而消失）；
/// - [busy]：提交中（防重入；提交中 `update` 被忽略，避免提交内容与界面不一致）；
/// - [dirty]：与"基线"不同（基线初始为 [initialValue]，保存成功后可 [markClean]）。
///
/// 只依赖 `ChangeNotifier`，可用纯 Dart 测试驱动。
library;

import 'package:flutter/foundation.dart';

import '../../view/forms/form_source.dart';

/// 一次提交的结果。
sealed class FormSubmitResult {
  const FormSubmitResult();
}

/// 提交成功。
class FormSubmitOk extends FormSubmitResult {
  const FormSubmitOk();
}

/// 提交被服务端拒绝（面向用户的文案；可附字段错误）。
class FormSubmitRejected extends FormSubmitResult {
  const FormSubmitRejected(this.message,
      {this.fieldErrors = const <String, String>{}});

  /// 面向用户的文案（应为已本地化的人话）。
  final String message;

  /// 字段级错误（键为字段名）。
  final Map<String, String> fieldErrors;
}

/// 提交异常（网络/未知）：控制器已收口，页面用 `ogLUserError` 呈现。
class FormSubmitFailed extends FormSubmitResult {
  const FormSubmitFailed(this.error);

  /// 原始异常。
  final Object error;
}

/// 通用表单控制器（字段值 + 校验 + 提交状态）。
class FormController<T> extends ChangeNotifier implements FormSource {
  /// 创建表单控制器。
  ///
  /// - [initial]：初始值（基线）；
  /// - [validators]：字段校验器（返回 null 表示通过）；
  /// - [onSubmit]：提交函数；
  /// - [onChanged]：任意值变化回调（可选）；
  /// - [equals]：脏检查比较器（默认 `==`）。
  FormController({
    required T initial,
    Map<String, String? Function(T value)>? validators,
    required Future<FormSubmitResult> Function(T value) onSubmit,
    void Function(T value)? onChanged,
    bool Function(T a, T b)? equals,
  })  : _initial = initial,
        _value = initial,
        _base = initial,
        _validators = validators ?? <String, String? Function(T value)>{},
        _onSubmit = onSubmit,
        _onChanged = onChanged,
        _equals = equals ?? _defaultEquals;

  final T _initial;
  final Map<String, String? Function(T value)> _validators;
  final Future<FormSubmitResult> Function(T value) _onSubmit;
  final void Function(T value)? _onChanged;
  final bool Function(T a, T b) _equals;

  T _value;
  T _base;
  final Map<String, String> _fieldErrors = <String, String>{};
  String? _submitError;
  bool _busy = false;
  bool _disposed = false;
  int _submitGeneration = 0;

  /// 当前值。
  T get value => _value;

  /// 初始值（只读）。
  T get initialValue => _initial;

  /// 字段错误（不可变视图）。
  Map<String, String> get fieldErrors =>
      Map<String, String>.unmodifiable(_fieldErrors);

  /// 最近一次服务端提交失败文案（无则 null）。
  @override
  String? get submitError => _submitError;

  /// 是否正在提交。
  @override
  bool get busy => _busy;

  /// 是否有未保存改动（与基线比较）。
  bool get dirty => !_equals(_value, _base);

  /// 更新值；返回是否发生变化（提交中更新会被忽略并返回 false）。
  ///
  /// 服务端错误 [submitError] 不会因为这里更新而清除（只有下次提交或 [clearSubmitError] 才清）。
  bool update(T next) {
    if (_busy || _disposed) {
      return false;
    }
    if (_equals(_value, next)) {
      return false;
    }
    _value = next;
    _onChanged?.call(_value);
    _notify();
    return true;
  }

  /// 手动设置某字段错误（null/空串 = 清除）。
  void setFieldError(String field, String? message) {
    final String? cur = _fieldErrors[field];
    if (message == null || message.isEmpty) {
      if (cur == null) {
        return;
      }
      _fieldErrors.remove(field);
    } else {
      if (cur == message) {
        return;
      }
      _fieldErrors[field] = message;
    }
    _notify();
  }

  /// 清空字段错误。
  void clearFieldError(String field) => setFieldError(field, null);

  /// 清空服务端提交错误。
  void clearSubmitError() {
    if (_submitError == null) {
      return;
    }
    _submitError = null;
    _notify();
  }

  /// 本地校验：运行全部 [validators]，返回是否通过（并更新 [fieldErrors]）。
  bool validate() {
    final Map<String, String> next = <String, String>{};
    _validators.forEach((String field, String? Function(T value) fn) {
      final String? msg = fn(_value);
      if (msg != null && msg.isNotEmpty) {
        next[field] = msg;
      }
    });
    final bool ok = next.isEmpty;
    if (!_mapEquals(next, _fieldErrors)) {
      _fieldErrors
        ..clear()
        ..addAll(next);
      _notify();
    }
    return ok;
  }

  /// 契约实现：提交（忽略返回值；视图只关心状态变化）。
  @override
  Future<void> submit() async {
    await submitForResult();
  }

  /// 提交：本地校验 → [onSubmit]；提交中再次调用返回 `null`（被重入忽略）。
  ///
  /// 返回值：`null` = 被防重入忽略；`FormSubmitOk` / `FormSubmitRejected` / `FormSubmitFailed`。
  Future<FormSubmitResult?> submitForResult() async {
    if (_busy || _disposed) {
      return null;
    }
    if (!validate()) {
      // 本地校验未通过：用 FormSubmitRejected 表达（message 空串），不发请求
      return const FormSubmitRejected('');
    }
    final int gen = ++_submitGeneration;
    _busy = true;
    _notify();
    FormSubmitResult result;
    try {
      result = await _onSubmit(_value);
    } on Object catch (error) {
      result = FormSubmitFailed(error);
    }
    if (_disposed || gen != _submitGeneration) {
      return result;
    }
    _busy = false;
    switch (result) {
      case FormSubmitOk():
        _submitError = null;
        _fieldErrors.clear();
        // ★ 审计 b3a #14：提交成功即把当前值记为新基线（等价 markClean）——
        //   否则 `dirty` 永不复位，`PopScope(canPop: !dirty)` 会在**已保存**
        //   的页面上继续弹「放弃修改」确认（误判有未保存改动）。
        _base = _value;
      case FormSubmitRejected(
          :final String message,
          :final Map<String, String> fieldErrors
        ):
        _submitError = message.isEmpty ? null : message;
        _fieldErrors
          ..clear()
          ..addAll(fieldErrors);
      case FormSubmitFailed():
        // 异常不写进 submitError（由页面通知呈现）；保留旧文案避免丢失上下文
        break;
    }
    _notify();
    return result;
  }

  /// 重置到初始值并清空错误（也会作废在途提交的回写）。
  void reset() {
    _submitGeneration++;
    _value = _initial;
    _base = _initial;
    _fieldErrors.clear();
    _submitError = null;
    _busy = false;
    _notify();
  }

  /// 把当前值记为新的基线（保存成功后调用；`dirty` 变 false）。
  void markClean() {
    _base = _value;
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static bool _defaultEquals(Object? a, Object? b) => a == b;

  static bool _mapEquals(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) {
      return false;
    }
    for (final MapEntry<String, String> e in a.entries) {
      if (b[e.key] != e.value) {
        return false;
      }
    }
    return true;
  }
}

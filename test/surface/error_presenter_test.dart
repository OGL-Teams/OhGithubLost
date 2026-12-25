/// 展示层 · 错误文案映射单元测试。
///
/// 回归重点：**用户文案绝不泄露异常类名 / 堆栈 / 原始系统错误**，
/// 且未知异常也必须有可读兜底（不允许空串）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/feedback/error_presenter.dart';
import 'package:ohgithublost/surface/types.dart';

void main() {
  group('ogLUserError', () {
    test('认证失败 → 面向用户的原因，不含异常类名', () {
      final String msg = ogLUserError(
          const GhAuthException('Bad credentials', statusCode: 401),
          log: false);
      expect(msg, isNotEmpty);
      expect(msg.contains('GhAuthException'), isFalse);
      expect(msg.contains('401'), isFalse);
      expect(msg.contains('Bad credentials'), isFalse);
    });

    test('格式异常 → 不暴露 FormatException / 原始内容', () {
      final String msg = ogLUserError(
        const FormatException('Unexpected character at line 1'),
        log: false,
      );
      expect(msg.contains('FormatException'), isFalse);
      expect(msg.contains('Unexpected character'), isFalse);
    });

    // ★ 6批C P1-2：OAuth 取消/超时/打不开浏览器 的错误码映射。
    test('OAuth 499/408/490 分别映射为已取消/超时/浏览器错误', () {
      final String cancelled =
          ogLUserError(const GhAuthException('c', statusCode: 499), log: false);
      final String timeout =
          ogLUserError(const GhAuthException('t', statusCode: 408), log: false);
      final String browser =
          ogLUserError(const GhAuthException('b', statusCode: 490), log: false);
      expect(cancelled, isNotEmpty);
      expect(timeout, isNotEmpty);
      expect(browser, isNotEmpty);
      // 三者互不相同，且都不泄露异常类名 / 原始消息。
      expect(<String>{cancelled, timeout, browser}.length, 3);
      for (final String msg in <String>[cancelled, timeout, browser]) {
        expect(msg.contains('GhAuthException'), isFalse);
      }
    });

    test('未知异常 → 有可读兜底，不渲染类名', () {
      final String msg = ogLUserError(StateError('boom'), log: false);
      expect(msg, isNotEmpty);
      expect(msg.contains('StateError'), isFalse);
      expect(msg.contains('boom'), isFalse);
    });
  });
}

/// 展示层 · 错误文案映射单元测试。
///
/// 回归重点：**用户文案绝不泄露异常类名 / 堆栈 / 原始系统错误**，
/// 且未知异常也必须有可读兜底（不允许空串）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/error_presenter.dart';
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

    test('未知异常 → 有可读兜底，不渲染类名', () {
      final String msg = ogLUserError(StateError('boom'), log: false);
      expect(msg, isNotEmpty);
      expect(msg.contains('StateError'), isFalse);
      expect(msg.contains('boom'), isFalse);
    });
  });
}

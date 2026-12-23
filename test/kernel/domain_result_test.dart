/// DomainResult 契约测试（A3）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/kernel/contract/domain_result.dart';
import 'package:ohgithublost/kernel/contract/error_model.dart';

class _TestErr with OgLErrorMixin implements OgLError {
  @override
  final String code = 'OGL-GH-422';
  @override
  final OgLErrorDomain errorDomain = OgLErrorDomain.gh;
  @override
  final String userKey = 'errorRejected';
  @override
  final String message = 'rejected';
}

void main() {
  group('DomainResult', () {
    test('DomainOk / DomainConflict / DomainFailed 与 when 穷举', () {
      const DomainResult<int> ok = DomainOk<int>(7);
      expect(ok.isOk, isTrue);
      expect(ok.valueOrNull, 7);
      expect(ok.errorOrNull, isNull);
      expect(
          ok.when(ok: (int v) => v * 2, conflict: (_) => -1, failed: (_) => -2),
          14);

      final DomainResult<int> conflict = DomainConflict<int>(_TestErr());
      expect(conflict.isOk, isFalse);
      expect(conflict.valueOrNull, isNull);
      expect(conflict.errorOrNull?.userKey, 'errorRejected');
      expect(
          conflict.when(
              ok: (_) => 'ok', conflict: (_) => 'c', failed: (_) => 'f'),
          'c');
    });

    test('guardDomain：成功 / OgLError 透传 / 非契约异常转 OgLPlainError', () async {
      final DomainResult<int> ok = await guardDomain<int>(() async => 1);
      expect(ok.valueOrNull, 1);

      final DomainResult<int> err =
          await guardDomain<int>(() async => throw _TestErr());
      expect(err.errorOrNull?.userKey, 'errorRejected');

      final DomainResult<int> other = await guardDomain<int>(
        () async => throw StateError('boom'),
        fallbackDomain: 'gh',
      );
      final OgLError? e = other.errorOrNull;
      expect(e, isNotNull);
      expect(e!.errorDomain, OgLErrorDomain.gh);
      expect(e.code, 'OGL-GH-999');
      expect(e.userKey, '');
    });

    test('guardDomainSync', () {
      final DomainResult<String> ok = guardDomainSync<String>(() => 'x');
      expect(ok.valueOrNull, 'x');
      final DomainResult<String> bad =
          guardDomainSync<String>(() => throw ArgumentError('a'));
      expect(bad.errorOrNull?.errorDomain, OgLErrorDomain.kernel);
    });
  });
}

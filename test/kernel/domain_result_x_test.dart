/// `DomainResultX` 扩展测试（P1-03）：`onOk` / `onError` / `map` / `whenOrNull`。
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
  final _TestErr err = _TestErr();
  final DomainResult<int> ok = const DomainOk<int>(7);
  final DomainResult<int> conflict = DomainConflict<int>(err);
  final DomainResult<int> failed = DomainFailed<int>(err);

  group('DomainResultX', () {
    test('onOk 只在成功分支调用', () {
      final List<int> seen = <int>[];
      ok.onOk(seen.add);
      conflict.onOk(seen.add);
      failed.onOk(seen.add);
      expect(seen, <int>[7]);
    });

    test('onError 对业务拒绝与执行失败都调用', () {
      final List<String> keys = <String>[];
      ok.onError((OgLError e) => keys.add(e.userKey));
      conflict.onError((OgLError e) => keys.add(e.userKey));
      failed.onError((OgLError e) => keys.add(e.userKey));
      expect(keys, <String>['errorRejected', 'errorRejected']);
    });

    test('map 只对成功值调用；失败分支原样透传', () {
      int calls = 0;
      final DomainResult<String> mappedOk = ok.map((int v) {
        calls++;
        return 'v$v';
      });
      expect(mappedOk.valueOrNull, 'v7');
      expect(calls, 1);

      final DomainResult<String> mappedConflict =
          conflict.map((int v) => throw StateError('must not run'));
      expect(mappedConflict, isA<DomainConflict<String>>());
      expect(mappedConflict.errorOrNull?.userKey, 'errorRejected');

      final DomainResult<String> mappedFailed =
          failed.map((int v) => throw StateError('must not run'));
      expect(mappedFailed, isA<DomainFailed<String>>());
      expect(mappedFailed.isOk, isFalse);
      expect(calls, 1);
    });

    test('whenOrNull 与 okOrNull', () {
      expect(ok.whenOrNull<String>(ok: (int v) => 'ok:$v'), 'ok:7');
      expect(ok.whenOrNull<String>(failed: (_) => 'f'), isNull);
      expect(conflict.whenOrNull<String>(conflict: (_) => 'c'), 'c');
      expect(conflict.whenOrNull<String>(ok: (_) => 'o'), isNull);
      expect(failed.whenOrNull<String>(failed: (_) => 'f'), 'f');

      expect(ok.okOrNull, 7);
      expect(conflict.okOrNull, isNull);
      expect(failed.okOrNull, isNull);
    });

    test('when 仍可用（扩展不遮蔽既有穷举）', () {
      expect(
        failed.when(
          ok: (_) => 'ok',
          conflict: (_) => 'conflict',
          failed: (_) => 'failed',
        ),
        'failed',
      );
    });
  });
}

/// 追踪上下文测试（P4-02 前置）：`OgLTrace.newId` 唯一性与 `run` / `runAsync` 恢复语义。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/kernel/contract/trace.dart';

void main() {
  group('OgLTrace.newId', () {
    test('16 位小写十六进制', () {
      final String id = OgLTrace.newId();
      expect(id.length, 16);
      expect(RegExp(r'^[0-9a-f]{16}$').hasMatch(id), isTrue);
    });

    test('多次生成互不相同', () {
      final Set<String> ids = <String>{};
      for (int i = 0; i < 200; i++) {
        ids.add(OgLTrace.newId());
      }
      expect(ids.length, 200);
    });
  });

  group('OgLTrace.run', () {
    setUp(() => OgLTrace.current = null);

    test('设置上下文并在结束后恢复原值（含异常路径）', () {
      expect(OgLTrace.current, isNull);

      final String seen = OgLTrace.run<String>('trace-a', () {
        expect(OgLTrace.current, 'trace-a');
        return OgLTrace.current!;
      });
      expect(seen, 'trace-a');
      expect(OgLTrace.current, isNull);

      expect(
        () => OgLTrace.run<void>('trace-b', () => throw StateError('boom')),
        throwsA(isA<StateError>()),
      );
      expect(OgLTrace.current, isNull);
    });

    test('嵌套调用恢复为外层上下文；空 traceId 沿用当前值', () {
      OgLTrace.current = 'outer';
      OgLTrace.run<void>('inner', () {
        expect(OgLTrace.current, 'inner');
        OgLTrace.run<void>('', () {
          expect(OgLTrace.current, 'inner');
        });
        expect(OgLTrace.current, 'inner');
      });
      expect(OgLTrace.current, 'outer');
      OgLTrace.current = null;
    });

    test('currentOrNew：有上下文取原值，没有则现生成', () {
      expect(
        OgLTrace.run<String>('fixed', () => OgLTrace.currentOrNew()),
        'fixed',
      );
      expect(OgLTrace.currentOrNew().length, 16);
    });

    test('runAsync 在 await 期间保持上下文并恢复', () async {
      final String inner =
          await OgLTrace.runAsync<String>('async-id', () async {
        await Future<void>.delayed(Duration.zero);
        expect(OgLTrace.current, 'async-id');
        return OgLTrace.current!;
      });
      expect(inner, 'async-id');
      expect(OgLTrace.current, isNull);
    });
  });
}

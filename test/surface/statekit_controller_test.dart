/// StateKit 控制器测试：FormController（表单状态机）与 ActionRunner（写操作执行器）。
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/state/action_runner.dart';
import 'package:ohgithublost/surface/controller/state/form_controller.dart';

void main() {
  group('FormController', () {
    FormController<Map<String, String>> make({
      Future<FormSubmitResult> Function(Map<String, String>)? onSubmit,
      Map<String, String? Function(Map<String, String>)>? validators,
    }) {
      return FormController<Map<String, String>>(
        initial: <String, String>{'name': '', 'tag': ''},
        validators: validators ??
            <String, String? Function(Map<String, String>)>{
              'name': (Map<String, String> v) =>
                  v['name']!.trim().isEmpty ? '必填' : null,
            },
        onSubmit:
            onSubmit ?? (Map<String, String> v) async => const FormSubmitOk(),
        equals: (Map<String, String> a, Map<String, String> b) =>
            a['name'] == b['name'] && a['tag'] == b['tag'],
      );
    }

    test('update 变脏；markClean 后不脏；reset 回初始', () {
      final FormController<Map<String, String>> f = make();
      expect(f.dirty, isFalse);
      f.update(<String, String>{'name': 'a', 'tag': ''});
      expect(f.dirty, isTrue);
      f.markClean();
      expect(f.dirty, isFalse);
      f.reset();
      expect(f.value['name'], '');
    });

    test('本地校验失败不发请求，fieldErrors 记录；clearFieldError 清除', () async {
      int calls = 0;
      final FormController<Map<String, String>> f = make(
        onSubmit: (Map<String, String> v) async {
          calls++;
          return const FormSubmitOk();
        },
      );
      final FormSubmitResult? r = await f.submitForResult();
      expect(calls, 0);
      expect(r, isA<FormSubmitRejected>());
      expect(f.fieldErrors['name'], '必填');
      f.clearFieldError('name');
      expect(f.fieldErrors, isEmpty);
    });

    test('服务端拒绝写 submitError 且提交后 update 不会清掉它（差下次提交才清）', () async {
      int calls = 0;
      final FormController<Map<String, String>> f = make(
        onSubmit: (Map<String, String> v) async {
          calls++;
          return calls == 1
              ? const FormSubmitRejected('标签已存在')
              : const FormSubmitOk();
        },
      );
      f.update(<String, String>{'name': 'x', 'tag': 't'});
      await f.submit();
      expect(f.submitError, '标签已存在');
      f.update(<String, String>{'name': 'y', 'tag': 't'});
      expect(f.submitError, '标签已存在', reason: '改字不清服务端错误');
      await f.submit();
      expect(f.submitError, isNull);
    });

    test('提交中忽略重复 submit 与 update；busy 通知', () async {
      final Completer<FormSubmitResult> c = Completer<FormSubmitResult>();
      final FormController<Map<String, String>> f = make(
        onSubmit: (Map<String, String> v) => c.future,
      );
      f.update(<String, String>{'name': 'x', 'tag': ''});
      final Future<FormSubmitResult?> first = f.submitForResult();
      expect(f.busy, isTrue);
      expect(await f.submitForResult(), isNull, reason: '防重入');
      expect(f.update(<String, String>{'name': 'z', 'tag': ''}), isFalse);
      c.complete(const FormSubmitOk());
      expect(await first, isA<FormSubmitOk>());
      expect(f.busy, isFalse);
    });

    test('onSubmit 抛异常 → FormSubmitFailed，不写 submitError', () async {
      final FormController<Map<String, String>> f = make(
        onSubmit: (Map<String, String> v) async => throw StateError('net'),
      );
      f.update(<String, String>{'name': 'x', 'tag': ''});
      final FormSubmitResult? r = await f.submitForResult();
      expect(r, isA<FormSubmitFailed>());
      expect(f.submitError, isNull);
      expect(f.busy, isFalse);
    });
  });

  group('ActionRunner', () {
    test('成功 / 拒绝 / 超时 / 防重入', () async {
      final ActionRunner r = ActionRunner(
          label: 'merge', timeout: const Duration(milliseconds: 50));
      Object? err;
      final ActionOutcome ok = await r.run<int>(
        action: () async => 1,
        onSuccess: (int v) {},
      );
      expect(ok, ActionOutcome.success);
      expect(r.busy, isFalse);

      final ActionOutcome rejected = await r.run<int>(
        action: () async => -1,
        shouldFail: (int v) => v < 0,
        onError: (Object e) => err = e,
      );
      expect(rejected, ActionOutcome.rejected);
      expect(err, -1);

      final ActionOutcome timeout = await r.run<int>(
        action: () => Completer<int>().future,
      );
      expect(timeout, ActionOutcome.timeout);

      final Completer<int> gate = Completer<int>();
      final Future<ActionOutcome> first = r.run<int>(action: () => gate.future);
      expect(r.busy, isTrue);
      final ActionOutcome ignored = await r.run<int>(action: () async => 2);
      expect(ignored, ActionOutcome.ignored);
      gate.complete(3);
      expect(await first, ActionOutcome.success);
    });
  });
}

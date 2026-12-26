/// L2 领域级 · Mod 入口沙箱测试（真实 `Isolate.spawn` + 消息协议 + 网关裁决）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/mod/mod_host.dart';
import 'package:ohgithublost/mod/mod_manifest.dart';
import 'package:ohgithublost/mod/mod_permission.dart';
import 'package:ohgithublost/mod/mod_sandbox.dart';

const String _modId = 'com.test.sandbox';

ModManifest _manifest({
  String id = _modId,
  Set<String> capabilities = const <String>{},
  String? entry,
}) =>
    ModManifest(
      id: id,
      name: 'Sandbox',
      version: '1.0.0',
      author: 'tester',
      capabilities: capabilities,
      entry: entry,
    );

String _source(List<Map<String, Object?>> instructions) => jsonEncode(
      <String, Object?>{
        'protocol': ModSandbox.protocolVersion,
        'instructions': instructions,
      },
    );

ModPermGateway _gateway({
  String id = _modId,
  Set<String> capabilities = const <String>{},
  String? entry,
  List<ModPermAuditEvent>? audit,
}) {
  final ModPermGateway gateway = ModPermGateway(
    onAudit: (ModPermAuditEvent event) {
      audit?.add(event);
    },
  );
  gateway.register(_manifest(id: id, capabilities: capabilities, entry: entry));
  return gateway;
}

void main() {
  group('ModSandbox 入口解析', () {
    test('入口缺失：空内容 / 宿主未提供源码均拒绝', () async {
      final ModSandboxScript empty = ModSandboxScript.parse('   ');
      expect(empty.errors, isNotEmpty);
      expect(empty.errors.first, contains('OGL-MOD-530'));
      expect(empty.instructions, isEmpty);

      final ModPermGateway gateway = _gateway(
        capabilities: <String>{'log.write'},
        entry: 'entry.json',
      );
      final ModSandboxReport report = await ModSandbox().run(
        gateway: gateway,
        modId: _modId,
        entrySource: '',
      );
      expect(report.ok, isFalse);
      expect(report.errors, isNotEmpty);

      final ModHost host = ModHost();
      expect(
        host.registerManifest(
          _manifest(capabilities: <String>{'log.write'}, entry: 'entry.json'),
        ),
        isTrue,
      );
      // 宿主未提供入口源码（入口缺失）→ 不启用。
      final bool enabled = await host.enableWithSandbox(_modId);
      expect(enabled, isFalse);
      expect(host.entryOf(_modId)!.enabled, isFalse);
      host.dispose();
    });

    test('指令解析失败：非法 JSON 与结构错误收敛为错误列表', () async {
      final ModSandboxScript badJson = ModSandboxScript.parse('{not json');
      expect(badJson.errors, isNotEmpty);
      expect(badJson.errors.first, contains('OGL-MOD-531'));
      expect(badJson.instructions, isEmpty);

      final ModSandboxScript noMsg = ModSandboxScript.parse(
        _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'log'},
        ]),
      );
      expect(noMsg.errors, isNotEmpty);
      expect(noMsg.errors.first, contains('OGL-MOD-534'));

      final ModSandboxScript noInstructions = ModSandboxScript.parse(
        jsonEncode(<String, Object?>{'protocol': 1}),
      );
      expect(noInstructions.errors, isNotEmpty);
      expect(noInstructions.errors.first, contains('OGL-MOD-533'));

      final ModPermGateway gateway = _gateway();
      final ModSandboxReport report = await ModSandbox().run(
        gateway: gateway,
        modId: _modId,
        entrySource: _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'log'},
        ]),
      );
      expect(report.ok, isFalse);
      expect(report.errors, isNotEmpty);
      expect(report.outcomes, isEmpty);
    });

    test('未知指令交给宿主裁决：返回 not_allowed', () async {
      final ModPermGateway gateway = _gateway();
      final ModSandboxReport report = await ModSandbox().run(
        gateway: gateway,
        modId: _modId,
        entrySource: _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'rm-rf', 'msg': 'x'},
        ]),
      );
      expect(report.ok, isFalse);
      expect(report.outcomes.length, 1);
      expect(report.outcomes.first.allowed, isFalse);
      expect(report.outcomes.first.reason, ModSandboxReason.notAllowed);
    });
  });

  group('ModSandbox Isolate 执行', () {
    test('超时：挂起动作在 timeout 后被 kill 并返回 timedOut', () async {
      final ModPermGateway gateway = _gateway(
        capabilities: <String>{'log.write'},
      );
      expect(
          gateway.grant(_modId, <String>{'log.write'}), <String>{'log.write'});
      final ModSandbox sandbox = ModSandbox(
        timeout: const Duration(milliseconds: 250),
        onExecute: (ModSandboxInstruction instruction) =>
            Completer<void>().future,
      );
      final ModSandboxReport report = await sandbox
          .run(
            gateway: gateway,
            modId: _modId,
            entrySource: _source(<Map<String, Object?>>[
              <String, Object?>{'op': 'log', 'msg': 'never'},
            ]),
          )
          .timeout(const Duration(seconds: 5));
      expect(report.timedOut, isTrue);
      expect(report.ok, isFalse);
      expect(report.errors.join(), contains('OGL-MOD-540'));
      expect(report.logs, isEmpty);
    });

    test('权限拒绝：默认拒绝下 log 不执行且写 deny 审计', () async {
      final List<ModPermAuditEvent> audit = <ModPermAuditEvent>[];
      final ModPermGateway gateway = _gateway(
        capabilities: <String>{'log.write'},
        audit: audit,
      );
      final ModSandboxReport report = await ModSandbox().run(
        gateway: gateway,
        modId: _modId,
        entrySource: _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'log', 'msg': 'hello'},
          <String, Object?>{'op': 'probe', 'capability': 'storage.read'},
        ]),
      );
      expect(report.ok, isFalse);
      expect(report.logs, isEmpty);
      expect(report.outcomes.length, 2);
      expect(report.outcomes[0].allowed, isFalse);
      expect(report.outcomes[0].reason, ModPermReason.notGranted);
      expect(report.outcomes[0].executed, isFalse);
      expect(report.outcomes[1].allowed, isFalse);
      expect(report.outcomes[1].reason, ModPermReason.notDeclared);
      expect(
        audit.any(
          (ModPermAuditEvent e) =>
              e.allowed == false &&
              e.phase == ModAuditPhase.deny &&
              e.capability == ModCapability.logWrite,
        ),
        isTrue,
      );
    });

    test('成功回传：log / probe / emit 经网关裁决后执行并回传', () async {
      final List<ModPermAuditEvent> audit = <ModPermAuditEvent>[];
      final ModPermGateway gateway = _gateway(
        capabilities: <String>{'log.write', 'ui.slot', 'storage.read'},
        audit: audit,
      );
      expect(
        gateway.grant(
          _modId,
          <String>{'log.write', 'ui.slot', 'storage.read'},
        ),
        hasLength(3),
      );
      final ModSandboxReport report = await ModSandbox().run(
        gateway: gateway,
        modId: _modId,
        entrySource: _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'log', 'msg': 'hello from isolate'},
          <String, Object?>{'op': 'probe', 'capability': 'storage.read'},
          <String, Object?>{
            'op': 'emit',
            'event': 'mod.entry.ready',
            'payload': <String, Object?>{'v': 1},
          },
        ]),
      );
      expect(report.ok, isTrue, reason: report.toString());
      expect(report.logs, <String>['hello from isolate']);
      expect(report.emitted, <String>['mod.entry.ready']);
      expect(report.instructionCount, 3);
      expect(
        report.outcomes.every(
          (ModSandboxInstructionOutcome o) => o.allowed,
        ),
        isTrue,
      );
      expect(report.outcomes[0].executed, isTrue);
      expect(report.outcomes[1].executed, isFalse);
      expect(report.outcomes[2].executed, isTrue);
      // 写入类能力必须有写前审计。
      expect(
        audit.any(
          (ModPermAuditEvent e) =>
              e.phase == ModAuditPhase.pre &&
              e.allowed &&
              e.capability == ModCapability.logWrite,
        ),
        isTrue,
      );
      expect(
        audit.any(
          (ModPermAuditEvent e) =>
              e.phase == ModAuditPhase.post &&
              e.allowed &&
              e.capability == ModCapability.uiSlot,
        ),
        isTrue,
      );
    });

    test('取消：挂起动作被 cancel 后 kill 并返回 cancelled', () async {
      final ModPermGateway gateway = _gateway(
        capabilities: <String>{'log.write'},
      );
      gateway.grant(_modId, <String>{'log.write'});
      final Completer<void> entered = Completer<void>();
      final ModSandbox sandbox = ModSandbox(
        onExecute: (ModSandboxInstruction instruction) {
          if (!entered.isCompleted) {
            entered.complete();
          }
          return Completer<void>().future;
        },
      );
      final Future<ModSandboxReport> running = sandbox.run(
        gateway: gateway,
        modId: _modId,
        entrySource: _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'log', 'msg': 'hang'},
        ]),
      );
      await entered.future.timeout(const Duration(seconds: 3));
      expect(sandbox.isRunning, isTrue);
      sandbox.cancel();
      final ModSandboxReport report =
          await running.timeout(const Duration(seconds: 3));
      expect(report.cancelled, isTrue);
      expect(report.ok, isFalse);
      expect(report.errors.join(), contains('OGL-MOD-541'));
      expect(sandbox.isRunning, isFalse);
    });

    test('多次运行互不影响：同一实例顺序成功，失败不污染下一次', () async {
      final ModPermGateway gateway = _gateway(
        capabilities: <String>{'log.write'},
      );
      gateway.grant(_modId, <String>{'log.write'});
      final ModSandbox sandbox = ModSandbox();
      final ModSandboxReport first = await sandbox.run(
        gateway: gateway,
        modId: _modId,
        entrySource: _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'log', 'msg': 'first'},
        ]),
      );
      expect(first.ok, isTrue);
      expect(first.logs, <String>['first']);

      final ModSandboxReport failed = await sandbox.run(
        gateway: gateway,
        modId: _modId,
        entrySource: '{broken',
      );
      expect(failed.ok, isFalse);

      final ModSandboxReport second = await sandbox.run(
        gateway: gateway,
        modId: _modId,
        entrySource: _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'log', 'msg': 'second'},
        ]),
      );
      expect(second.ok, isTrue);
      expect(second.logs, <String>['second']);
      expect(first.logs, <String>['first']);
    });

    test('平台禁用（enabled: false）：不启动 Isolate，返回 disabled', () async {
      final ModPermGateway gateway = _gateway();
      final ModSandboxReport report = await ModSandbox(enabled: false).run(
        gateway: gateway,
        modId: _modId,
        entrySource: _source(<Map<String, Object?>>[
          <String, Object?>{'op': 'log', 'msg': 'x'},
        ]),
      );
      expect(report.disabled, isTrue);
      expect(report.ok, isFalse);
      expect(report.errors.join(), contains('OGL-MOD-542'));
    });
  });

  group('ModHost 入口沙箱接入', () {
    test('entry 清单必须经 enableWithSandbox 才能启用（失败不启用）', () async {
      final ModPermGateway gateway = ModPermGateway(
        onAudit: (ModPermAuditEvent event) {},
      );
      final ModHost host = ModHost(gateway: gateway);
      expect(
        host.registerManifest(
          _manifest(capabilities: <String>{'log.write'}, entry: 'entry.json'),
        ),
        isTrue,
      );
      // 同步 enable 对未验证入口 fail-closed。
      expect(host.enable(_modId), isFalse);
      expect(host.entryOf(_modId)!.enabled, isFalse);
      expect(gateway.grant(_modId, <String>{'log.write'}), hasLength(1));
      // 解析失败 → 不启用。
      expect(
        await host.enableWithSandbox(_modId, entrySource: '{bad'),
        isFalse,
      );
      expect(host.entryOf(_modId)!.enabled, isFalse);
      // 权限通过（已授予 log.write）+ 合法入口 → 启用。
      expect(
        await host.enableWithSandbox(
          _modId,
          entrySource: _source(<Map<String, Object?>>[
            <String, Object?>{'op': 'log', 'msg': 'ready'},
          ]),
        ),
        isTrue,
      );
      expect(host.entryOf(_modId)!.enabled, isTrue);
      // 停用后再次启用需重新过沙箱（同步 enable 被拒）。
      expect(host.disable(_modId), isTrue);
      expect(host.enable(_modId), isFalse);
      host.dispose();
    });
  });
}

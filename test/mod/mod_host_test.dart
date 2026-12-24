/// L2 领域级 · Mod 生态测试：清单校验 / 权限网关（默认拒绝 + 写前审计）/
/// 宿主生命周期与领域事件 / 模块装配。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/contract/capability.dart';
import 'package:ohgithublost/kernel/boot/trust_warnings.dart';
import 'package:ohgithublost/kernel/bridge_registry.dart';
import 'package:ohgithublost/kernel/contract/error_model.dart';
import 'package:ohgithublost/kernel/contract/event_bus.dart';
import 'package:ohgithublost/kernel/contract/module.dart';
import 'package:ohgithublost/kernel/di.dart';
import 'package:ohgithublost/kernel/diagnostics.dart';
import 'package:ohgithublost/mod/mod_host.dart';
import 'package:ohgithublost/mod/mod_manifest.dart';
import 'package:ohgithublost/mod/mod_module.dart';
import 'package:ohgithublost/mod/mod_permission.dart';

Map<String, Object?> _validJson({
  String id = 'com.example.depgraph',
  Object? capabilities = const <Object?>['storage.read', 'storage.write'],
}) =>
    <String, Object?>{
      'id': id,
      'name': '依赖图',
      'version': '1.0.2',
      'author': 'example',
      'capabilities': capabilities,
    };

ModManifest _manifest(String id, Set<String> caps) => ModManifest(
      id: id,
      name: 'M',
      version: '0.1.0',
      author: 'tester',
      capabilities: caps,
    );

void main() {
  group('ModManifest 解析与校验', () {
    test('合法清单解析成功；可选字段缺省', () {
      final ModManifest? m = ModManifest.tryParse(_validJson());
      expect(m, isNotNull);
      expect(m!.id, 'com.example.depgraph');
      expect(m.version, '1.0.2');
      expect(m.capabilities, <String>{'storage.read', 'storage.write'});
      expect(m.entry, isNull);
      expect(m.description, isNull);
      expect(m.isValid, isTrue);
      expect(m.toJson()['capabilities'],
          <String>['storage.read', 'storage.write']);

      final ModManifest? withOpt = ModManifest.tryParse(<String, Object?>{
        ..._validJson(),
        'entry': 'lib/main.dart',
        'description': '演示',
      });
      expect(withOpt?.entry, 'lib/main.dart');
      expect(withOpt?.description, '演示');
    });

    test('非法 id 拒绝：大写 / 空格 / 空串 / 非字符串', () {
      expect(ModManifest.tryParse(_validJson(id: 'Com.Example')), isNull);
      expect(ModManifest.tryParse(_validJson(id: 'bad id')), isNull);
      expect(ModManifest.tryParse(_validJson(id: '')), isNull);
      expect(ModManifest.tryParse(_validJson(id: 'a/b')), isNull);
      expect(ModManifest.isValidId('a.b_c-d9'), isTrue);
      expect(ModManifest.isValidId('../escape'), isFalse);
    });

    test('缺字段拒绝：缺 id / name / version / author 或类型错误', () {
      final Map<String, Object?> noId = _validJson()..remove('id');
      expect(ModManifest.tryParse(noId), isNull);
      final Map<String, Object?> noAuthor = _validJson()..remove('author');
      expect(ModManifest.tryParse(noAuthor), isNull);
      final Map<String, Object?> noVersion = _validJson()..remove('version');
      expect(ModManifest.tryParse(noVersion), isNull);
      expect(
          ModManifest.tryParse(<String, Object?>{..._validJson(), 'name': 7}),
          isNull);
      expect(
          ModManifest.tryParse(
              <String, Object?>{..._validJson(), 'name': '  '}),
          isNull);
    });

    test('畸形输入永不抛出：非 Map / 坏 capabilities / null', () {
      expect(ModManifest.tryParse(null), isNull);
      expect(ModManifest.tryParse('not-a-map'), isNull);
      expect(ModManifest.tryParse(<Object?>[1, 2]), isNull);
      expect(
          ModManifest.tryParse(<String, Object?>{
            ..._validJson(),
            'capabilities': 'storage.read'
          }),
          isNull);
      expect(
          ModManifest.tryParse(<String, Object?>{
            ..._validJson(),
            'capabilities': <Object?>[1]
          }),
          isNull);
    });

    test('批量解析拒绝重复 id 与任一非法项', () {
      final List<ModManifest>? ok = ModManifest.tryParseAll(<Object?>[
        _validJson(id: 'com.a.one'),
        _validJson(id: 'com.a.two'),
      ]);
      expect(ok, isNotNull);
      expect(
          ok!.map((ModManifest m) => m.id), <String>['com.a.one', 'com.a.two']);

      expect(
        ModManifest.tryParseAll(<Object?>[
          _validJson(id: 'com.a.one'),
          _validJson(id: 'com.a.one'),
        ]),
        isNull,
        reason: '重复 id 必须整体拒绝',
      );
      expect(
        ModManifest.tryParseAll(<Object?>[
          _validJson(id: 'com.a.one'),
          _validJson(id: 'BAD ID'),
        ]),
        isNull,
      );
      expect(ModManifest.tryParseAll('nope'), isNull);
    });
  });

  group('ModPermGateway 默认拒绝与授权生命周期', () {
    test('未登记 Mod / 未登记能力 / 未声明 / 未授予 全部拒绝', () {
      final ModPermGateway gateway = ModPermGateway(onAudit: (_) {});
      expect(
        gateway.check('ghost', ModCapability.storageRead).reason,
        ModPermReason.notRegistered,
      );

      gateway.register(
          _manifest('com.a.one', <String>{ModCapability.storageRead}));
      expect(
        gateway.check('com.a.one', ModCapability.storageRead).reason,
        ModPermReason.notGranted,
      );
      expect(
        gateway.check('com.a.one', 'evil.capability').reason,
        ModPermReason.unknownCapability,
      );
      expect(
        gateway.check('com.a.one', ModCapability.clipboardWrite).reason,
        ModPermReason.notDeclared,
      );
      // 授权只能授予「已登记 ∩ 已声明」的能力，未知/未声明的不会被接受。
      expect(
        gateway.grant('com.a.one', <String>{
          'evil.capability',
          ModCapability.clipboardWrite,
        }),
        isEmpty,
      );
      expect(gateway.check('com.a.one', ModCapability.storageRead).allowed,
          isFalse);
    });

    test('授权后允许；撤销后立即拒绝；isGranted 同步', () {
      final List<ModPermAuditEvent> audit = <ModPermAuditEvent>[];
      final ModPermGateway gateway = ModPermGateway(onAudit: audit.add);
      gateway.register(_manifest('com.a.one', <String>{
        ModCapability.storageRead,
        ModCapability.storageWrite,
      }));
      expect(
        gateway.grant('com.a.one', <String>{
          ModCapability.storageRead,
          'evil.capability',
        }),
        <String>{ModCapability.storageRead},
      );
      expect(gateway.isGranted('com.a.one', ModCapability.storageRead), isTrue);
      final ModPermDecision allow = gateway
          .check('com.a.one', ModCapability.storageRead, resource: 'kv/x');
      expect(allow.allowed, isTrue);
      expect(allow.reason, ModPermReason.allowed);
      expect(allow.resource, 'kv/x');

      gateway.revokeAll('com.a.one');
      expect(
          gateway.isGranted('com.a.one', ModCapability.storageRead), isFalse);
      expect(
        gateway.check('com.a.one', ModCapability.storageRead).reason,
        ModPermReason.notGranted,
      );

      // 注销后连清单也不再认识 → not_registered。
      expect(gateway.unregister('com.a.one'), isTrue);
      expect(
        gateway.check('com.a.one', ModCapability.storageRead).reason,
        ModPermReason.notRegistered,
      );
    });

    test('run：拒绝时抛 ModPermissionDenied 且不执行动作', () async {
      final List<ModPermAuditEvent> audit = <ModPermAuditEvent>[];
      final ModPermGateway gateway = ModPermGateway(onAudit: audit.add);
      gateway.register(
          _manifest('com.a.one', <String>{ModCapability.storageWrite}));
      bool ran = false;
      await expectLater(
        gateway.run<String>(
          'com.a.one',
          ModCapability.storageWrite,
          () async {
            ran = true;
            return 'written';
          },
        ),
        throwsA(
          isA<ModPermissionDenied>()
              .having((ModPermissionDenied e) => e.modId, 'modId', 'com.a.one')
              .having((ModPermissionDenied e) => e.capability, 'capability',
                  ModCapability.storageWrite)
              .having((ModPermissionDenied e) => e.reason, 'reason',
                  ModPermReason.notGranted),
        ),
      );
      expect(ran, isFalse, reason: '被拒绝的能力调用绝不能执行副作用');
      expect(audit.single.phase, ModAuditPhase.deny);
      expect(audit.single.allowed, isFalse);
    });

    test('ModPermissionDenied 接入统一错误模型（OgLError 契约）', () async {
      final ModPermGateway gateway = ModPermGateway(onAudit: (_) {});
      gateway.register(
          _manifest('com.a.one', <String>{ModCapability.storageRead}));
      ModPermissionDenied? denied;
      try {
        await gateway.run<String>(
          'com.a.one',
          ModCapability.storageRead,
          () async => 'should-not-happen',
        );
      } on ModPermissionDenied catch (error) {
        denied = error;
      }
      expect(denied, isNotNull, reason: '未授予能力必须抛 ModPermissionDenied');
      // 统一错误契约：是 OgLError（上层不需要 switch 具体异常类型）。
      expect(ogLIsOgLError(denied), isTrue);
      final OgLError err = denied!;
      expect(err.code, 'OGL-MOD-403');
      expect(err.errorDomain, OgLErrorDomain.mod);
      expect(err.codeTag, 'MOD');
      expect(err.userKey, 'errorRejected');
      expect(err.retryable, isFalse, reason: '业务拒绝不值得重试');
      expect(err.message, 'com.a.one:storage.read denied (not_granted)');
      expect(err.data?['modId'], 'com.a.one');
      expect(err.data?['capability'], ModCapability.storageRead);
      expect(err.data?['reason'], ModPermReason.notGranted);

      // 审计不可用 / 平台不可用各有专码；同样不可重试。
      const ModPermissionDenied auditDown = ModPermissionDenied(
        modId: 'com.a.one',
        capability: ModCapability.storageWrite,
        reason: ModPermReason.auditUnavailable,
      );
      const ModPermissionDenied platformDown = ModPermissionDenied(
        modId: 'com.a.one',
        capability: ModCapability.audioPlay,
        reason: ModPermReason.platformUnavailable,
      );
      expect(auditDown.code, 'OGL-MOD-500');
      expect(platformDown.code, 'OGL-MOD-501');
      expect(auditDown.errorDomain, OgLErrorDomain.mod);
      expect(platformDown.errorDomain, OgLErrorDomain.mod);
      expect(auditDown.retryable, isFalse);
      expect(platformDown.retryable, isFalse);
    });

    test('run：授权后执行并返回结果；写前审计先于动作、写后有结果审计', () async {
      final List<String> order = <String>[];
      final ModPermGateway gateway =
          ModPermGateway(onAudit: (ModPermAuditEvent e) {
        order.add('audit:${e.phase}:${e.capability}:${e.allowed}');
      });
      gateway.register(_manifest('com.a.one', <String>{
        ModCapability.storageRead,
        ModCapability.storageWrite,
      }));
      gateway.grant('com.a.one', <String>{
        ModCapability.storageRead,
        ModCapability.storageWrite,
      });

      final String read = await gateway.run<String>(
        'com.a.one',
        ModCapability.storageRead,
        () async => 'data',
      );
      expect(read, 'data');

      final String written = await gateway.run<String>(
        'com.a.one',
        ModCapability.storageWrite,
        () async {
          order.add('action');
          return 'ok';
        },
        resource: 'kv/key',
      );
      expect(written, 'ok');
      expect(order, <String>[
        'audit:${ModAuditPhase.pre}:${ModCapability.storageRead}:true',
        'audit:${ModAuditPhase.post}:${ModCapability.storageRead}:true',
        'audit:${ModAuditPhase.pre}:${ModCapability.storageWrite}:true',
        'action',
        'audit:${ModAuditPhase.post}:${ModCapability.storageWrite}:true',
      ]);
    });

    test('写入类能力：审计钩子抛错 → 拒绝执行（写前审计 fail-closed）', () async {
      final ModPermGateway gateway = ModPermGateway(
        onAudit: (ModPermAuditEvent e) => throw StateError('audit down'),
      );
      gateway.register(_manifest('com.a.one', <String>{
        ModCapability.storageRead,
        ModCapability.storageWrite,
      }));
      gateway.grant('com.a.one', <String>{
        ModCapability.storageRead,
        ModCapability.storageWrite,
      });

      bool wrote = false;
      await expectLater(
        gateway.run<String>(
          'com.a.one',
          ModCapability.storageWrite,
          () async {
            wrote = true;
            return 'should-not-happen';
          },
        ),
        throwsA(
          isA<ModPermissionDenied>().having((ModPermissionDenied e) => e.reason,
              'reason', ModPermReason.auditUnavailable),
        ),
      );
      expect(wrote, isFalse, reason: '写前审计失败时写入动作不得执行');

      // 只读能力不依赖审计成功（审计失败仅记录，不阻断读）。
      final String read = await gateway.run<String>(
        'com.a.one',
        ModCapability.storageRead,
        () async => 'read-ok',
      );
      expect(read, 'read-ok');
    });

    test('能力目录与契约描述符表对齐（审计 A #21：不得再出现 8 vs 22 的漂移）', () {
      final Set<String> contract =
          OgLCapabilities.all.map((OgLCapabilityDescriptor d) => d.id).toSet();
      expect(ModCapability.all.toSet(), contract,
          reason: 'ModCapability.all 必须与 OgLCapabilities.all 同集合');
      expect(ModCapability.all.length, contract.length,
          reason: '契约 22 项各自只应出现一次');
      for (final OgLCapabilityDescriptor d in OgLCapabilities.all) {
        expect(ModCapability.isKnown(d.id), isTrue, reason: d.id);
        // 写入类 = 非只读（write / dangerous）；只读能力不需要写前审计。
        expect(
          ModCapability.isWrite(d.id),
          d.risk != OgLCapabilityRisk.read,
          reason: d.id,
        );
      }
      expect(ModCapability.isKnown('evil.capability'), isFalse);
      // 既有 8 个常量名保持不变（引用方不受影响）。
      for (final String legacy in <String>[
        ModCapability.storageRead,
        ModCapability.storageWrite,
        ModCapability.netFetch,
        ModCapability.uiSlot,
        ModCapability.clipboardRead,
        ModCapability.clipboardWrite,
        ModCapability.logWrite,
        ModCapability.audioPlay,
      ]) {
        expect(ModCapability.all, contains(legacy));
      }
    });

    test('新增的 14 项能力不再以 unknown_capability 被拒（改为按声明/授权裁决）', () {
      final ModPermGateway gateway = ModPermGateway(
        onAudit: (ModPermAuditEvent event) {},
      );
      gateway.register(_manifest('com.a.two', <String>{'audio.record'}));
      expect(gateway.check('com.a.two', 'audio.record').reason,
          ModPermReason.notGranted,
          reason: '已登记且已声明 → 只差授权，不得再落到 unknown_capability');
      expect(gateway.grant('com.a.two', <String>{'audio.record'}),
          <String>{'audio.record'});
      expect(gateway.check('com.a.two', 'audio.record').allowed, isTrue);
      // 契约未登记的能力依然是未知能力（默认拒绝不松口）。
      expect(gateway.check('com.a.two', 'evil.capability').reason,
          ModPermReason.unknownCapability);
    });
  });

  group('ModHost 生命周期与领域事件', () {
    late ModHost host;
    late List<String> states;
    late OgLEventSubscription sub;
    late int notifications;

    setUp(() {
      host = ModHost(clock: () => DateTime.utc(2026, 12, 23));
      states = <String>[];
      notifications = 0;
      host.addListener(() => notifications++);
      sub = OgLDomainBus.instance.on(OgLDomainEvents.modStateChanged,
          (DomainEvent event) {
        final Object? modId = event.payload['modId'];
        if (modId == 'com.a.one') {
          states.add('${event.payload['state']}');
        }
      });
    });

    tearDown(() {
      sub.cancel();
      host.dispose();
    });

    test('登记校验：非法清单与重复 id 被拒绝，不改变状态也不发事件', () {
      final ModManifest valid =
          _manifest('com.a.one', <String>{ModCapability.storageRead});
      expect(host.registerManifest(valid), isTrue);
      expect(host.registerManifest(valid), isFalse, reason: '重复 id 必须拒绝');
      expect(
        host.registerManifest(
            _manifest('Bad.Id', <String>{ModCapability.storageRead})),
        isFalse,
        reason: '非法 id 清单必须拒绝',
      );

      expect(host.list.length, 1);
      final ModEntry entry = host.entryOf('com.a.one')!;
      expect(entry.enabled, isFalse);
      expect(entry.registeredAt, DateTime.utc(2026, 12, 23));
      expect(host.gateway.isRegistered('com.a.one'), isTrue);
      expect(states, <String>[ModHostState.registered]);
      expect(notifications, 1);
    });

    test('启用 → 授权 → 停用撤销 → 再启用 → 移除：状态事件与网关同步', () {
      final ModManifest manifest =
          _manifest('com.a.one', <String>{ModCapability.storageWrite});
      expect(host.registerManifest(manifest), isTrue);

      expect(host.enable('ghost'), isFalse);
      expect(host.enable('com.a.one'), isTrue);
      expect(host.enable('com.a.one'), isTrue, reason: '重复启用幂等');
      expect(states, <String>[ModHostState.registered, ModHostState.enabled]);

      expect(
        host.grant('com.a.one', <String>{ModCapability.storageWrite}),
        <String>{ModCapability.storageWrite},
      );
      expect(
          host.gateway.check('com.a.one', ModCapability.storageWrite).allowed,
          isTrue);

      expect(host.disable('com.a.one'), isTrue);
      expect(host.entryOf('com.a.one')!.enabled, isFalse);
      expect(
        host.gateway.check('com.a.one', ModCapability.storageWrite).reason,
        ModPermReason.notGranted,
        reason: '停用必须立即撤销运行期授权',
      );
      expect(host.grant('com.a.one', <String>{ModCapability.storageWrite}),
          isEmpty);

      expect(host.enable('com.a.one'), isTrue);
      expect(host.grant('com.a.one', <String>{ModCapability.storageWrite}),
          <String>{ModCapability.storageWrite});

      expect(host.remove('com.a.one'), isTrue);
      expect(host.remove('com.a.one'), isFalse, reason: '重复移除返回 false');
      expect(host.list, isEmpty);
      expect(host.gateway.isRegistered('com.a.one'), isFalse);

      expect(states, <String>[
        ModHostState.registered,
        ModHostState.enabled,
        ModHostState.disabled,
        ModHostState.enabled,
        ModHostState.removed,
      ]);
    });

    test('事件负载可 JSON 安全；dispose 幂等且销毁后不再发事件/通知', () {
      final List<Map<String, Object?>> payloads = <Map<String, Object?>>[];
      final OgLEventSubscription capture = OgLDomainBus.instance
          .on(OgLDomainEvents.modStateChanged, (DomainEvent event) {
        if (event.payload['modId'] == 'com.a.one') {
          payloads.add(Map<String, Object?>.of(event.payload));
        }
      });
      addTearDown(capture.cancel);

      final ModManifest manifest =
          _manifest('com.a.one', <String>{ModCapability.storageRead});
      host.registerManifest(manifest);
      host.enable('com.a.one');
      expect(payloads.first, <String, Object?>{
        'modId': 'com.a.one',
        'state': ModHostState.registered,
      });
      expect(payloads.last['state'], ModHostState.enabled);

      final int before = notifications;
      final int eventsBefore = states.length;
      host.dispose();
      host.dispose(); // 幂等：二次 dispose 不抛
      expect(host.isDisposed, isTrue);
      expect(host.disable('com.a.one'), isFalse);
      expect(
          host.registerManifest(_manifest('com.a.two', <String>{})), isFalse);
      expect(notifications, before);
      expect(states.length, eventsBefore);
    });
  });

  group('ModLayerModule 装配', () {
    test('描述符合法且提供 mod.host；onRegister 注册 host 与 gateway 到 DI', () async {
      final ModLayerModule module = ModLayerModule();
      final ModuleDescriptor descriptor = module.descriptor;
      expect(descriptor.isWellFormed, isTrue);
      expect(descriptor.id.startsWith('${descriptor.layer.key}.'), isTrue);
      expect(descriptor.id, 'mod.host');
      expect(descriptor.layer, ModuleLayer.mod);
      expect(descriptor.layer.key, 'mod');
      expect(ModuleLayer.fromKey('mod'), ModuleLayer.mod);
      expect(descriptor.provides, <String>['mod.host']);

      final KernelDi di = KernelDi();
      final KernelContext context = KernelContext(
        di: di,
        diagnostics: KernelDiagnostics(),
        bridges: KernelBridgeRegistry(),
        warnings: TrustWarningCollector(),
      );
      await module.onRegister(context);

      expect(di.resolve<ModHost>(), same(module.host));
      expect(di.resolve<ModPermGateway>(), same(module.gateway));
      expect(module.gateway.check('ghost', ModCapability.storageRead).allowed,
          isFalse,
          reason: '空宿主默认拒绝一切能力');
      expect(module.host.list, isEmpty);
    });
  });
}

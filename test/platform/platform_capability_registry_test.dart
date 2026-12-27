/// 平台实现层 · 平台能力登记表测试（默认登记 / 探针握手 / 异常收敛 / 描述）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/contract/capability.dart';
import 'package:ohgithublost/platform/platform_capability_registry.dart';

void main() {
  group('PlatformCapabilityRegistry 登记', () {
    test('registerDefaults 登记 8 条既有能力且可用', () {
      final PlatformCapabilityRegistry registry = PlatformCapabilityRegistry()
        ..registerDefaults();

      for (final String id in <String>[
        OgLCapabilities.storageRead,
        OgLCapabilities.storageWrite,
        OgLCapabilities.netFetch,
        OgLCapabilities.clipboardRead,
        OgLCapabilities.clipboardWrite,
        OgLCapabilities.logWrite,
        OgLCapabilities.uiSlot,
        OgLCapabilities.audioPlay,
      ]) {
        expect(registry.isAvailable(id), isTrue, reason: id);
        expect(registry.describe(id), 'true', reason: id);
      }
      expect(registry.sourceOf(OgLCapabilities.storageRead), 'app_dirs+kv');
      expect(registry.sourceOf(OgLCapabilities.audioPlay), 'platform_audio');
      // v3 新增的宿主能力（ui.page / task.background / account.read / search.read /
      // file.pick 等）按平台实际登记为可用；未实现的 8 条登记为不可用。
      expect(registry.availableIds.length, greaterThanOrEqualTo(8));
      for (final String id in PlatformHostCapabilities.unimplemented.keys) {
        expect(registry.isAvailable(id), isFalse, reason: id);
      }
    });

    test('registerKnown 忽略未登记能力（不凭空放行，describe 为 unknown）', () {
      final PlatformCapabilityRegistry registry = PlatformCapabilityRegistry()
        ..registerKnown('evil.capability', available: true);

      expect(registry.isAvailable('evil.capability'), isFalse);
      expect(registry.describe('evil.capability'), 'unknown');
      expect(registry.sourceOf('evil.capability'), isNull);
      expect(registry.availableIds, isEmpty);
    });

    test('登记为不可用 → describe 为 false；availableIds 不含它', () {
      final PlatformCapabilityRegistry registry = PlatformCapabilityRegistry()
        ..registerKnown(OgLCapabilities.audioRecord,
            available: false, source: 'probe_disabled');

      expect(registry.isAvailable(OgLCapabilities.audioRecord), isFalse);
      expect(registry.describe(OgLCapabilities.audioRecord), 'false');
      expect(registry.sourceOf(OgLCapabilities.audioRecord), 'probe_disabled');
      expect(registry.availableIds, isEmpty);
      expect(registry.describe(OgLCapabilities.storageRead), 'unknown');
    });
  });

  group('PlatformCapabilityRegistry 握手（probeAll）', () {
    test('探针结果写回可用性并记来源为 probe', () async {
      final PlatformCapabilityRegistry registry = PlatformCapabilityRegistry();
      int calls = 0;
      registry.registerProbe(OgLCapabilities.storageRead, () async {
        calls++;
        return true;
      });
      registry.registerProbe(OgLCapabilities.clipboardRead, () async => false);

      final Map<String, bool> probed = await registry.probeAll();

      expect(calls, 1);
      expect(probed, <String, bool>{
        OgLCapabilities.storageRead: true,
        OgLCapabilities.clipboardRead: false,
      });
      expect(registry.isAvailable(OgLCapabilities.storageRead), isTrue);
      expect(registry.isAvailable(OgLCapabilities.clipboardRead), isFalse);
      expect(registry.describe(OgLCapabilities.storageRead), 'true');
      expect(registry.describe(OgLCapabilities.clipboardRead), 'false');
      expect(registry.sourceOf(OgLCapabilities.storageRead), 'probe');
      expect(registry.availableIds, <String>[OgLCapabilities.storageRead]);
    });

    test('探针抛异常视为不可用（fail-closed）', () async {
      final PlatformCapabilityRegistry registry = PlatformCapabilityRegistry()
        ..register(OgLCapabilities.netFetch,
            available: true, source: 'default');
      registry.registerProbe(OgLCapabilities.netFetch, () async {
        throw StateError('platform channel missing');
      });

      final Map<String, bool> probed = await registry.probeAll();

      expect(probed, <String, bool>{OgLCapabilities.netFetch: false});
      expect(registry.isAvailable(OgLCapabilities.netFetch), isFalse);
      expect(registry.describe(OgLCapabilities.netFetch), 'false');
      expect(registry.sourceOf(OgLCapabilities.netFetch), 'probe');
    });

    test('未登记探针的能力不进入 probeAll 返回表', () async {
      final PlatformCapabilityRegistry registry = PlatformCapabilityRegistry()
        ..registerDefaults();
      registry.registerProbe(OgLCapabilities.audioPlay, () async => true);

      final Map<String, bool> probed = await registry.probeAll();

      expect(probed.keys.toList(), <String>[OgLCapabilities.audioPlay]);
      expect(registry.isAvailable(OgLCapabilities.storageRead), isTrue);
      expect(registry.describe(OgLCapabilities.clipboardWrite), 'true');
    });

    test('registerProbe 忽略未登记能力；clear 同时清掉探针', () async {
      final PlatformCapabilityRegistry registry = PlatformCapabilityRegistry();
      registry.registerProbe('evil.capability', () async => true);
      registry.registerProbe(OgLCapabilities.logWrite, () async => true);

      expect(await registry.probeAll(),
          <String, bool>{OgLCapabilities.logWrite: true});

      registry.clear();
      expect(registry.describe(OgLCapabilities.logWrite), 'unknown');
      expect(registry.isAvailable(OgLCapabilities.logWrite), isFalse);
      expect(await registry.probeAll(), isEmpty);
    });
  });
}

/// L0.5 契约层 · 能力目录与权限串目录测试（条数 / 唯一性 / 风险等级 / 校验）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/contract/capability.dart';
import 'package:ohgithublost/contract/permissions.dart';

void main() {
  group('OgLCapabilities 能力目录', () {
    test('能力表 ≥14 条，id 唯一且为 domain.action 形式', () {
      final RegExp pattern = RegExp(r'^[a-z]+(\.[A-Za-z]+)+$');
      final Set<String> seen = <String>{};

      expect(OgLCapabilities.all.length, greaterThanOrEqualTo(14));
      for (final OgLCapabilityDescriptor d in OgLCapabilities.all) {
        expect(pattern.hasMatch(d.id), isTrue, reason: d.id);
        expect(seen.add(d.id), isTrue, reason: '重复能力 id：${d.id}');
      }
      expect(seen.length, OgLCapabilities.all.length);
    });

    test('每条能力都有 summary 与风险等级，三档风险都被用到', () {
      final Set<OgLCapabilityRisk> risks = <OgLCapabilityRisk>{};
      for (final OgLCapabilityDescriptor d in OgLCapabilities.all) {
        expect(d.summary.trim().isNotEmpty, isTrue, reason: d.id);
        risks.add(d.risk);
      }
      expect(
          risks,
          containsAll(<OgLCapabilityRisk>[
            OgLCapabilityRisk.read,
            OgLCapabilityRisk.write,
            OgLCapabilityRisk.dangerous,
          ]));

      final int total =
          OgLCapabilities.withRisk(OgLCapabilityRisk.read).length +
              OgLCapabilities.withRisk(OgLCapabilityRisk.write).length +
              OgLCapabilities.withRisk(OgLCapabilityRisk.dangerous).length;
      expect(total, OgLCapabilities.all.length);
      for (final OgLCapabilityDescriptor d
          in OgLCapabilities.withRisk(OgLCapabilityRisk.dangerous)) {
        expect(d.risk, OgLCapabilityRisk.dangerous, reason: d.id);
      }
    });

    test('既有 8 条能力 id 不变，新增项可被 byId 查到', () {
      const List<String> legacy = <String>[
        'storage.read',
        'storage.write',
        'net.fetch',
        'clipboard.read',
        'clipboard.write',
        'log.write',
        'ui.slot',
        'audio.play',
      ];
      for (final String id in legacy) {
        expect(OgLCapabilities.isKnown(id), isTrue, reason: id);
        expect(OgLCapabilities.byId(id), isNotNull, reason: id);
      }
      const List<String> added = <String>[
        'audio.record',
        'window.setTitle',
        'file.pick',
        'share.text',
        'notify.show',
        'storage.delete',
      ];
      for (final String id in added) {
        expect(OgLCapabilities.byId(id)?.id, id, reason: id);
      }
      expect(OgLCapabilities.storageDelete, 'storage.delete');
      expect(OgLCapabilities.audioRecord, 'audio.record');
      expect(OgLCapabilities.byId('evil.capability'), isNull);
      expect(OgLCapabilities.isKnown('evil.capability'), isFalse);
    });
  });

  group('OgLPermissions 权限串目录', () {
    test('权限串 ≥6 条，均以 permission. 开头且唯一', () {
      final Set<String> seen = <String>{};

      expect(OgLPermissions.all.length, greaterThanOrEqualTo(6));
      for (final String id in OgLPermissions.all) {
        expect(id.startsWith(kOgLPermissionPrefix), isTrue, reason: id);
        expect(seen.add(id), isTrue, reason: '重复权限串：$id');
      }
      expect(OgLPermissions.modInstall, 'permission.mod.install');
    });

    test('isKnownPermission 认得全部已登记权限，未知串一律拒绝', () {
      for (final String id in OgLPermissions.all) {
        expect(OgLPermissions.isKnownPermission(id), isTrue, reason: id);
        expect(isKnownPermission(id), isTrue, reason: id);
      }
      expect(OgLPermissions.isKnownPermission('permission.evil.do'), isFalse);
      expect(isKnownPermission('storage.read'), isFalse);
      expect(isKnownPermission(''), isFalse);
    });

    test('domainOf 取域段；格式不合法返回 null', () {
      expect(OgLPermissions.domainOf(OgLPermissions.modInstall), 'mod');
      expect(OgLPermissions.domainOf(OgLPermissions.storageDelete), 'storage');
      expect(OgLPermissions.domainOf(OgLPermissions.shareText), 'share');
      expect(OgLPermissions.domainOf('storage.read'), isNull);
      expect(OgLPermissions.domainOf('permission.'), isNull);
      expect(OgLPermissions.domainOf('permission.mod'), isNull);
    });
  });
}

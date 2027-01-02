/// 展示层设置的一致性协议检查。
///
/// 关键纪律：
/// 1. 反序列化**永不抛**：坏数据回落默认值；
/// 2. 保存失败**不静默**：内存值仍生效但 lastError 必须可见；
/// 3. 存储键沿用 `ogl.settings`（老配置文件可平滑读取）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/guard/accel.dart';
import 'package:ohgithublost/surface/settings.dart';

/// 读取必抛（模拟磁盘故障）。
class _ThrowingReadPersistence implements OgLSettingsPersistence {
  @override
  Future<String?> read() async => throw StateError('磁盘故障');

  @override
  Future<void> write(String raw) async {}

  @override
  Future<void> clear() async {}
}

/// 写入必抛（模拟只读磁盘）。
class _ThrowingWritePersistence implements OgLSettingsPersistence {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String raw) async => throw StateError('只读磁盘');

  @override
  Future<void> clear() async {}
}

void main() {
  group('OgLSettings 容错反序列化', () {
    test('null / 非 Map → 默认值', () {
      expect(OgLSettings.fromJson(null).mode, OgLThemeMode.system);
      expect(OgLSettings.fromJson(42).dnsMode, 'system');
      expect(OgLSettings.fromJson(<Object?>[]).dnsServerId, 'alidns');
    });

    test('坏字段逐个回落（不抛）', () {
      final OgLSettings s = OgLSettings.fromJson(<String, Object?>{
        'mode': 'bogus',
        'dnsMode': 'weird',
        'dnsServerId': 5,
        'dnsPreferDoh': 'x',
      });
      expect(s.mode, OgLThemeMode.system);
      expect(s.dnsMode, 'system');
      expect(s.dnsServerId, 'alidns');
      expect(s.dnsPreferDoh, isTrue);
    });

    test('往返一致', () {
      const OgLSettings s = OgLSettings(
        mode: OgLThemeMode.dark,
        dnsMode: 'custom',
        dnsServerId: 'cloudflare',
        dnsPreferDoh: false,
      );
      final OgLSettings back = OgLSettings.fromJson(s.toJson());
      expect(back.mode, OgLThemeMode.dark);
      expect(back.dnsMode, 'custom');
      expect(back.dnsServerId, 'cloudflare');
      expect(back.dnsPreferDoh, isFalse);
      final OgLSettings encoded = OgLSettings.fromJson(jsonDecode(s.encode()));
      expect(encoded.dnsServerId, 'cloudflare');
    });

    test('新增字段：缺失时回落保守默认', () {
      final OgLSettings s = OgLSettings.fromJson(<String, Object?>{
        'mode': 'dark',
      });
      expect(s.seedColorId, 'github');
      expect(s.fontScale, 1.0);
      expect(s.density, 'comfortable');
      expect(s.reduceMotion, isFalse);
      expect(s.foldersFirst, isTrue);
      expect(s.codeHighlight, isTrue);
      expect(s.codeFontSize, 13);
      expect(s.codeWrap, isFalse);
      expect(s.codeThemePreset, 'theme');
      expect(s.codeColorKeyword, 0xFF569CD6);
      expect(s.releaseProxyEnabled, isFalse);
      // ★ 默认必须 false：一旦改成 true，等于替所有私有仓库用户默认同意
      //   把令牌交给第三方代理。这条断言就是防那次改动。
      expect(s.accelPrivateRepoAccepted, isFalse);
      expect(s.onboardingDone, isFalse);
    });

    test('没有任何内置加速通道（v6.4.3）', () {
      // 默认：没有通道、没有选中、没有生效前缀。
      final OgLSettings s = OgLSettings.defaults;
      expect(s.allAccelChannels, isEmpty);
      expect(s.releaseProxySelectedId, isEmpty);
      expect(s.activeAccelChannel, isNull);
      expect(s.activeAccelPrefixes, isEmpty);
      // 即便有人把开关打开，没有通道仍然不产生任何前缀。
      final OgLSettings on = s.copyWith(
        releaseProxyEnabled: true,
        releaseProxyConsentVersion: 99,
      );
      expect(on.activeAccelPrefixes, isEmpty);
    });

    test('适用范围：既有 4 类默认开，新增 5 类默认关', () {
      final OgLSettings s = OgLSettings.defaults;
      for (final String id in kOgLAccelDefaultScopeIds) {
        final OgLAccelScope scope = OgLAccelScope.values
            .firstWhere((OgLAccelScope item) => item.id == id);
        expect(s.accelScopeEnabled(scope), isTrue, reason: id);
      }
      for (final OgLAccelScope scope in OgLAccelScope.values) {
        if (kOgLAccelDefaultScopeIds.contains(scope.id)) {
          continue;
        }
        expect(s.accelScopeEnabled(scope), isFalse, reason: scope.id);
      }
      // 往返 JSON 不丢。
      final OgLSettings off = s.copyWith(
        accelScopes: <String>[OgLAccelScope.releaseAsset.id],
      );
      expect(OgLSettings.fromJson(off.toJson()).accelScopes,
          <String>['releaseAsset']);
      // 坏值被过滤；显式空列表保持为空（= 全都关了），不回落成全开。
      expect(
          OgLSettings.fromJson(<String, Object?>{
            'accelScopes': <String>['releaseAsset', 'bogus'],
          }).accelScopes,
          <String>['releaseAsset']);
      expect(
          OgLSettings.fromJson(<String, Object?>{'accelScopes': <String>[]})
              .accelScopes,
          isEmpty);
      // 字段缺失（老配置升级）→ 保守默认：只开既有 4 类，新增 5 类默认关
      //（绝不悄悄替用户打开"经过第三方"的新区域）。
      expect(OgLSettings.fromJson(<String, Object?>{}).accelScopes,
          kOgLAccelDefaultScopeIds);
    });

    test('按范围取前缀：关掉的范围拿不到前缀', () {
      const OgLAccelChannel channel =
          OgLAccelChannel(id: 'c1', name: '我的', baseUrl: 'https://a.example/');
      final OgLSettings s = OgLSettings.defaults.copyWith(
        releaseProxyEnabled: true,
        releaseProxyConsentVersion: 99,
        releaseProxyChannels: <OgLAccelChannel>[channel],
        releaseProxySelectedId: 'c1',
        accelScopes: <String>[OgLAccelScope.releaseAsset.id],
      );
      expect(s.accelPrefixesFor(OgLAccelScope.releaseAsset),
          <String>['https://a.example/']);
      // 其余三类没有开 → 空（调用方据此走直连）。
      for (final OgLAccelScope scope in <OgLAccelScope>[
        OgLAccelScope.actionArtifact,
        OgLAccelScope.repoFile,
        OgLAccelScope.readmeImage,
      ]) {
        expect(s.accelPrefixesFor(scope), isEmpty, reason: scope.id);
      }
    });

    test('自建通道：选中后才有前缀（单个，不是链）', () {
      const OgLAccelChannel channel =
          OgLAccelChannel(id: 'c1', name: '我的', baseUrl: 'https://a.example/');
      final OgLSettings s = OgLSettings.defaults.copyWith(
        releaseProxyEnabled: true,
        releaseProxyConsentVersion: 99,
        releaseProxyChannels: <OgLAccelChannel>[channel],
        releaseProxySelectedId: 'c1',
      );
      expect(s.activeAccelChannel?.id, 'c1');
      expect(s.activeAccelPrefixes, <String>['https://a.example/']);
    });

    test('私有仓库加速：知情开关往返 JSON 不丢失', () {
      final OgLSettings on =
          OgLSettings.defaults.copyWith(accelPrivateRepoAccepted: true);
      final OgLSettings back = OgLSettings.fromJson(on.toJson());
      expect(back.accelPrivateRepoAccepted, isTrue);
      // 坏值回落到默认（安全侧），而不是落到 true。
      final OgLSettings junk = OgLSettings.fromJson(<String, Object?>{
        'accelPrivateRepoAccepted': 'yes',
      });
      expect(junk.accelPrivateRepoAccepted, isFalse);
    });

    test('新增字段：坏值与越界被修正（不抛）', () {
      final OgLSettings s = OgLSettings.fromJson(<String, Object?>{
        'seedColorId': '',
        'fontScale': 99,
        'density': 'weird',
        'reduceMotion': 'x',
        'foldersFirst': 1,
        'codeHighlight': 'no',
        'codeFontSize': -5,
        'codeWrap': 'x',
        'onboardingDone': 0,
      });
      expect(s.seedColorId, 'github');
      expect(s.fontScale, OgLSettings.maxFontScale);
      expect(s.density, 'comfortable');
      expect(s.reduceMotion, isFalse);
      expect(s.foldersFirst, isTrue);
      expect(s.codeHighlight, isTrue);
      expect(s.codeFontSize, OgLSettings.minCodeFontSize);
      expect(s.codeWrap, isFalse);
      expect(s.onboardingDone, isFalse);
    });

    test('新增字段往返一致', () {
      const OgLSettings s = OgLSettings(
        seedColorId: 'grape',
        fontScale: 1.2,
        density: 'compact',
        reduceMotion: true,
        foldersFirst: false,
        codeHighlight: false,
        codeFontSize: 18,
        codeWrap: true,
        codeThemePreset: 'custom',
        codeColorKeyword: 0xFF112233,
        onboardingDone: true,
      );
      final OgLSettings back = OgLSettings.fromJson(jsonDecode(s.encode()));
      expect(back.seedColorId, 'grape');
      expect(back.fontScale, 1.2);
      expect(back.density, 'compact');
      expect(back.reduceMotion, isTrue);
      expect(back.foldersFirst, isFalse);
      expect(back.codeHighlight, isFalse);
      expect(back.codeFontSize, 18);
      expect(back.codeWrap, isTrue);
      expect(back.codeThemePreset, 'custom');
      expect(back.codeColorKeyword, 0xFF112233);
      expect(back.onboardingDone, isTrue);
    });
  });

  group('OgLSettingsController', () {
    test('加载 → 修改 → 再加载（持久化往返）', () async {
      final OgLInMemorySettingsPersistence store =
          OgLInMemorySettingsPersistence();
      final OgLSettingsController a = OgLSettingsController(persistence: store);
      await a.load();
      expect(a.isLoaded, isTrue);
      await a.setMode(OgLThemeMode.light);

      final OgLSettingsController b = OgLSettingsController(persistence: store);
      await b.load();
      expect(b.settings.mode, OgLThemeMode.light);
      expect(b.lastError, isNull);
    });

    test('读取失败：回落默认并记录原因', () async {
      final OgLSettingsController c =
          OgLSettingsController(persistence: _ThrowingReadPersistence());
      await c.load();
      expect(c.settings.mode, OgLThemeMode.system);
      expect(c.lastError, isNotNull);
    });

    test('保存失败：内存值仍生效，错误必须可见', () async {
      final OgLSettingsController c =
          OgLSettingsController(persistence: _ThrowingWritePersistence());
      await c.load();
      await c.setDnsMode('custom');
      expect(c.settings.dnsMode, 'custom', reason: '本次点击必须立刻生效');
      expect(c.lastError, isNotNull, reason: '保存失败不许静默');
    });

    // ★ v29 2批A A2/A3：加载态机 + 未成功加载前禁止整量写盘。
    group('加载态机（v29 2批A）', () {
      test('世代早退的 load 不得声称已加载（isLoaded 保持 false）', () async {
        final Completer<String?> gate = Completer<String?>();
        final _CountingPersistence p = _CountingPersistence(
          _GatedPersistence(
            gate,
            jsonEncode(<String, Object?>{'languageCode': 'en'}),
          ),
        );
        final OgLSettingsController c = OgLSettingsController(persistence: p);
        addTearDown(c.dispose);

        final Future<void> loading = c.load();
        expect(c.loadPending, isTrue, reason: 'load 在途 = 加载态可见');
        await c.apply(c.settings.copyWith(mode: OgLThemeMode.dark));
        gate.complete(null); // 迟到的结果（本已作废）
        await loading;

        expect(c.isLoaded, isFalse, reason: '被世代守卫丢掉的 load 不得把 _loaded 置真');
        expect(c.loadPending, isFalse, reason: 'apply 作废了在途 load，必须收尾');
        expect(c.settings.mode, OgLThemeMode.dark, reason: '内存里是用户刚改的值');
        expect(p.writes, 0, reason: '从未成功加载过 → 不得把 defaults 快照整量写盘（会丢用户偏好）');
      });

      test('loadPending：在途为真、成功后为假；正常 load 才会写盘', () async {
        final Completer<String?> gate = Completer<String?>();
        final _CountingPersistence p = _CountingPersistence(
          _GatedPersistence(
              gate, jsonEncode(<String, Object?>{'mode': 'dark'})),
        );
        final OgLSettingsController c = OgLSettingsController(persistence: p);
        addTearDown(c.dispose);

        final Future<void> loading = c.load();
        expect(c.loadPending, isTrue);
        gate.complete(null);
        await loading;
        expect(c.loadPending, isFalse);
        expect(c.isLoaded, isTrue);
        expect(c.loadFailed, isFalse);

        await c.apply(c.settings.copyWith(mode: OgLThemeMode.light));
        expect(p.writes, 1, reason: '成功加载过 → 正常落盘');
        expect(c.loadPending, isFalse, reason: 'apply 不影响 loadPending');
      });

      test('load 失败 → loadFailed 为真、回落默认，且此后 apply 不覆盖磁盘', () async {
        final _CountingPersistence p =
            _CountingPersistence(_ThrowingReadPersistence());
        final OgLSettingsController c = OgLSettingsController(persistence: p);
        addTearDown(c.dispose);

        await c.load();
        expect(c.loadFailed, isTrue);
        expect(c.isLoaded, isFalse, reason: '失败不是"已加载"');
        expect(c.lastError, isNotNull);
        expect(c.settings.mode, OgLThemeMode.system);

        await c.setDnsMode('custom');
        expect(c.settings.dnsMode, 'custom', reason: '本次会话乐观生效');
        expect(p.writes, 0, reason: '磁盘上那份没被成功读出的设置不得被默认值整量覆盖');
      });

      test('已成功加载后二次 load 失败：保留内存真值（不被 defaults 顶掉）', () async {
        final _CountingPersistence p = _CountingPersistence(
            OgLInMemorySettingsPersistence(
                jsonEncode(<String, Object?>{'mode': 'dark'})));
        final OgLSettingsController c = OgLSettingsController(persistence: p);
        addTearDown(c.dispose);

        await c.load();
        expect(c.settings.mode, OgLThemeMode.dark);
        p.failNextRead = true;
        await c.load();
        expect(c.settings.mode, OgLThemeMode.dark,
            reason: '重试失败不得把用户已加载的真值换成默认');
        expect(c.loadFailed, isTrue);
        expect(c.isLoaded, isTrue, reason: '此前已成功加载过');
      });
    });

    test('重置：回到默认值', () async {
      final OgLSettingsController c = OgLSettingsController();
      await c.load();
      await c.setMode(OgLThemeMode.dark);
      await c.reset();
      expect(c.settings.mode, OgLThemeMode.system);
    });
  });

  group('DNS 自定义服务器往返（9.1.0 新增）', () {
    test('自定义 IP 与 DoH 端点完整往返', () {
      const OgLSettings s = OgLSettings(
        dnsMode: 'custom',
        dnsServerId: 'custom',
        dnsPreferDoh: true,
        dnsCustomIp: '1.2.4.8',
        dnsCustomDohUrl: 'https://doh.example/dns-query',
      );
      final Map<String, Object?> json =
          jsonDecode(s.encode()) as Map<String, Object?>;
      // 字段必须真的进 JSON —— 漏写会让用户重启后自定义 DNS 悄悄失效。
      expect(json.containsKey('dnsCustomIp'), isTrue);
      expect(json.containsKey('dnsCustomDohUrl'), isTrue);

      final OgLSettings back = OgLSettings.fromJson(json);
      expect(back.dnsMode, 'custom');
      expect(back.dnsServerId, 'custom');
      expect(back.dnsCustomIp, '1.2.4.8');
      expect(back.dnsCustomDohUrl, 'https://doh.example/dns-query');
    });

    test('缺字段或类型不对 → 回落空串（不崩、不返回 null）', () {
      final OgLSettings back = OgLSettings.fromJson(<String, Object?>{
        'dnsCustomIp': 42,
        'dnsCustomDohUrl': <String>['bad'],
      });
      expect(back.dnsCustomIp, '');
      expect(back.dnsCustomDohUrl, '');
    });

    test('只填 IP 不填 DoH 端点也应保留', () {
      const OgLSettings s = OgLSettings(
        dnsMode: 'custom',
        dnsCustomIp: '9.9.9.9',
      );
      final OgLSettings back = OgLSettings.fromJson(jsonDecode(s.encode()));
      expect(back.dnsCustomIp, '9.9.9.9');
      expect(back.dnsCustomDohUrl, '');
    });
  });

  group('设置全字段往返', () {
    // 一份覆盖所有字段的设置（与构造器字段一一对应，新增字段须补进来）。
    const OgLSettings s = OgLSettings(
      mode: OgLThemeMode.dark,
      seedColorId: 'indigo',
      fontScale: 1.15,
      density: 'compact',
      reduceMotion: true,
      dnsMode: 'custom',
      dnsServerId: 'custom',
      dnsPreferDoh: false,
      dnsCustomIp: '1.1.1.1',
      dnsCustomDohUrl: 'https://dns.example/query',
      downloadConnections: 8,
      releaseProxyEnabled: true,
      accelPrivateRepoAccepted: true,
      accelScopes: <String>['releaseAsset', 'repoFile'],
      releaseProxyChannels: <OgLAccelChannel>[
        OgLAccelChannel(id: 'c1', name: '通道一', baseUrl: 'https://p.example/'),
      ],
      releaseProxySelectedId: 'ch1',
      releaseProxyConsentVersion: 2,
      releaseProxyConsentAt: '2026-10-17T00:00:00Z',
      foldersFirst: false,
      codeHighlight: false,
      codeFontSize: 15,
      codeWrap: true,
      codeThemePreset: 'custom',
      codeColorBackground: 0xFF101010,
      codeColorForeground: 0xFFEEEEEE,
      codeColorKeyword: 0xFF00FF00,
      codeColorTypeName: 0xFF00CCFF,
      codeColorString: 0xFFFFAA00,
      codeColorComment: 0xFF888888,
      codeColorNumber: 0xFFFF5555,
      onboardingDone: true,
      motionLevel: 2,
      languageCode: 'en',
    );

    test('全字段落盘→恢复逐项相等', () {
      final OgLSettings back = OgLSettings.fromJson(jsonDecode(s.encode()));
      expect(back.mode, s.mode);
      expect(back.seedColorId, s.seedColorId);
      expect(back.fontScale, s.fontScale);
      expect(back.density, s.density);
      expect(back.reduceMotion, s.reduceMotion);
      expect(back.dnsMode, s.dnsMode);
      expect(back.dnsServerId, s.dnsServerId);
      expect(back.dnsPreferDoh, s.dnsPreferDoh);
      expect(back.dnsCustomIp, s.dnsCustomIp);
      expect(back.dnsCustomDohUrl, s.dnsCustomDohUrl);
      expect(back.downloadConnections, s.downloadConnections);
      expect(back.releaseProxyEnabled, s.releaseProxyEnabled);
      expect(back.accelPrivateRepoAccepted, s.accelPrivateRepoAccepted);
      expect(back.accelScopes, s.accelScopes);
      expect(back.releaseProxyChannels, s.releaseProxyChannels);
      expect(back.releaseProxySelectedId, s.releaseProxySelectedId);
      expect(back.releaseProxyConsentVersion, s.releaseProxyConsentVersion);
      expect(back.releaseProxyConsentAt, s.releaseProxyConsentAt);
      expect(back.foldersFirst, s.foldersFirst);
      expect(back.codeHighlight, s.codeHighlight);
      expect(back.codeFontSize, s.codeFontSize);
      expect(back.codeWrap, s.codeWrap);
      expect(back.codeThemePreset, s.codeThemePreset);
      expect(back.codeColorBackground, s.codeColorBackground);
      expect(back.codeColorForeground, s.codeColorForeground);
      expect(back.codeColorKeyword, s.codeColorKeyword);
      expect(back.codeColorTypeName, s.codeColorTypeName);
      expect(back.codeColorString, s.codeColorString);
      expect(back.codeColorComment, s.codeColorComment);
      expect(back.codeColorNumber, s.codeColorNumber);
      expect(back.onboardingDone, s.onboardingDone);
      expect(back.motionLevel, s.motionLevel);
      expect(back.languageCode, s.languageCode);
    });

    test('控制器经内存持久化保存→重载，设置完整恢复', () async {
      final OgLInMemorySettingsPersistence p = OgLInMemorySettingsPersistence();
      final OgLSettingsController c1 = OgLSettingsController(persistence: p);
      addTearDown(c1.dispose);

      await c1.apply(c1.settings.copyWith(
        mode: OgLThemeMode.light,
        dnsCustomIp: '8.8.4.4',
        onboardingDone: true,
        languageCode: 'en',
      ));

      // 新控制器模拟重启：从同一持久化重新 load。
      final OgLSettingsController c2 = OgLSettingsController(persistence: p);
      addTearDown(c2.dispose);
      await c2.load();

      expect(c2.settings.mode, OgLThemeMode.light);
      expect(c2.settings.dnsCustomIp, '8.8.4.4');
      expect(c2.settings.onboardingDone, isTrue);
      expect(c2.settings.languageCode, 'en');
    });
  });

  group('动效档位 7 档 · 存取往返不丢档', () {
    test('0..6 每一档都能存下去并原样读回', () {
      // ★ 曾出错：解析与 setter 都把上限写死成 3，于是设置页能选
      //   high / xhigh / max / ultra，实际一存就被静默压回 3。
      for (final int level in OgLSettings.motionLevelIds) {
        final OgLSettings back =
            OgLSettings.fromJson(<String, Object?>{'motionLevel': level});
        expect(back.motionLevel, level,
            reason: '档位 $level 读回应保持 $level（不被上限压回）');
      }
    });

    test('越界档位夹紧到最后一档（不越界、也不静默回落到 0）', () {
      final int last = OgLSettings.motionLevelIds.last;
      expect(
        OgLSettings.fromJson(<String, Object?>{'motionLevel': last + 5})
            .motionLevel,
        last,
      );
      expect(
        OgLSettings.fromJson(<String, Object?>{'motionLevel': -3}).motionLevel,
        0,
      );
    });
  });

  group('P1 回归 · fromJson 永不抛', () {
    test('Infinity/NaN 数字 → 回落默认，不抛（S1）', () {
      // 1e999 经 jsonDecode 得 double.infinity；num.toInt() 对它抛
      // UnsupportedError——历史上会击穿「一处坏值丢全部设置」。
      final OgLSettings back = OgLSettings.fromJson(<String, Object?>{
        'motionLevel': 1e999,
        'releaseProxyConsentVersion': double.infinity,
        'codeColorKeyword': double.nan,
        'codeColorBackground': double.infinity,
      });
      expect(back.motionLevel, 1); // 回落默认档位
      expect(back.releaseProxyConsentVersion, 0);
      expect(back.codeColorKeyword, 0xFF569CD6); // 构造器默认
      expect(back.codeColorBackground, 0xFF1E1E1E);
    });

    test('load 世代守卫：apply 先落、load 后到不覆盖内存（S3）', () async {
      final OgLInMemorySettingsPersistence p = OgLInMemorySettingsPersistence(
        jsonEncode(<String, Object?>{'languageCode': 'en'}),
      );
      final OgLSettingsController c = OgLSettingsController(persistence: p);
      addTearDown(c.dispose);

      // 挂起 read：让 load 的 await 悬着，此时用户改设置。
      final Completer<String?> gate = Completer<String?>();
      final OgLSettingsController c2 = OgLSettingsController(
        persistence: _GatedPersistence(
            gate,
            jsonEncode(<String, Object?>{
              'languageCode': 'en',
            })),
      );
      addTearDown(c2.dispose);
      final Future<void> loading = c2.load();
      await c2.apply(c2.settings.copyWith(mode: OgLThemeMode.dark));
      gate.complete(null); // 迟到的 load 结果（空）
      await loading;
      // apply 的 dark 不被迟到的 load 覆盖。
      expect(c2.settings.mode, OgLThemeMode.dark);
    });
  });

  group('v30 批8-B · 启动音量 / 字体白名单 / 字号下限', () {
    test('启动音量：默认 1.0，往返一致，越界与 NaN 夹紧/回落', () {
      expect(OgLSettings.defaults.startupSoundVolume, 1.0);
      final OgLSettings back = OgLSettings.fromJson(
          const OgLSettings(startupSoundVolume: 0.4).toJson());
      expect(back.startupSoundVolume, 0.4);
      expect(
        OgLSettings.fromJson(<String, Object?>{'startupSoundVolume': -3})
            .startupSoundVolume,
        0.0,
      );
      expect(
        OgLSettings.fromJson(<String, Object?>{'startupSoundVolume': 9})
            .startupSoundVolume,
        1.0,
      );
      expect(
        OgLSettings.fromJson(
                <String, Object?>{'startupSoundVolume': double.nan})
            .startupSoundVolume,
        1.0,
      );
    });

    test('uiFontId：悬空 id 回落 system，内置 / 私有字体保留', () {
      expect(
        OgLSettings.fromJson(<String, Object?>{'uiFontId': 'custom:ghost'})
            .uiFontId,
        'system',
      );
      expect(
        OgLSettings.fromJson(<String, Object?>{'uiFontId': 'mixed'}).uiFontId,
        'mixed',
      );
      final OgLSettings withCustom = OgLSettings.fromJson(<String, Object?>{
        'uiFontId': 'f1',
        'customFonts': <Object?>[
          <String, Object?>{
            'id': 'f1',
            'name': 'MyFont',
            'source': '/sdcard/MyFont.ttf',
            'filePath': '/sdcard/MyFont.ttf',
          },
        ],
      });
      expect(withCustom.uiFontId, 'f1');
    });

    test('customFonts：同 id 只保留先出现的那条', () {
      final OgLSettings s = OgLSettings.fromJson(<String, Object?>{
        'customFonts': <Object?>[
          <String, Object?>{
            'id': 'f1',
            'name': 'A',
            'source': 'a',
            'filePath': 'a',
          },
          <String, Object?>{
            'id': 'f1',
            'name': 'B',
            'source': 'b',
            'filePath': 'b',
          },
        ],
      });
      expect(s.customFonts.length, 1);
      expect(s.customFonts.first.name, 'A');
    });

    test('setUiFont / setStartupSoundVolume：白名单与夹紧', () async {
      final OgLSettingsController c = OgLSettingsController(
        persistence: OgLInMemorySettingsPersistence(),
      );
      addTearDown(c.dispose);
      await c.load();
      await c.setUiFont('custom:nope');
      expect(c.settings.uiFontId, 'system');
      await c.setUiFont('ubuntu-mono');
      expect(c.settings.uiFontId, 'ubuntu-mono');
      await c.setStartupSoundVolume(0.3);
      expect(c.settings.startupSoundVolume, 0.3);
      await c.setStartupSoundVolume(5);
      expect(c.settings.startupSoundVolume, 1.0);
    });

    test('字号缩放下限统一为 0.85（滑杆最底档不再被抬升）', () {
      expect(OgLSettings.minFontScale, 0.85);
      expect(
        OgLSettings.fromJson(<String, Object?>{'fontScale': 0.1}).fontScale,
        0.85,
      );
    });
  });
}

/// 记录写盘次数的持久化包装（测"未成功加载前禁止整量写盘"）。
class _CountingPersistence implements OgLSettingsPersistence {
  _CountingPersistence(this._inner);

  final OgLSettingsPersistence _inner;

  /// 成功写入的次数。
  int writes = 0;

  /// 置真后下一次 `read()` 抛错一次（模拟"二次 load 偶发失败"）。
  bool failNextRead = false;

  @override
  Future<String?> read() async {
    if (failNextRead) {
      failNextRead = false;
      throw StateError('模拟读取失败');
    }
    return _inner.read();
  }

  @override
  Future<void> write(String raw) async {
    writes++;
    await _inner.write(raw);
  }

  @override
  Future<void> clear() => _inner.clear();
}

/// read 挂在外部门上的持久化（测 load/apply 交错）。
class _GatedPersistence implements OgLSettingsPersistence {
  _GatedPersistence(this._gate, this._raw);

  final Completer<String?> _gate;
  final String _raw;

  @override
  Future<String?> read() => _gate.future.then((_) => _raw);

  @override
  Future<void> write(String raw) async {}

  @override
  Future<void> clear() async {}
}

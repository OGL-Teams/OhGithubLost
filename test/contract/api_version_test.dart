/// 契约版本测试（P1-04 / ADR-V3-04）：`OgLModApi` 常量 ↔ `CONTRACT_CHANGELOG.md` ↔ `pubspec`。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/contract/api_version.dart';

/// 解析 `major.minor.patch`（忽略 `+build` 后缀）；非法返回 null。
List<int>? _semver(String raw) {
  final String core = raw.split('+').first.trim();
  final List<String> parts = core.split('.');
  if (parts.length != 3) {
    return null;
  }
  final List<int> out = <int>[];
  for (final String p in parts) {
    final int? v = int.tryParse(p);
    if (v == null) {
      return null;
    }
    out.add(v);
  }
  return out;
}

/// a < b 返回负数，相等 0，a > b 正数；入参必须同长度。
int _cmp(List<int> a, List<int> b) {
  for (int i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) {
      return a[i] - b[i];
    }
  }
  return 0;
}

/// `CONTRACT_CHANGELOG.md` 中最新（最上面）的 `## vN` 条目编号。
int? _latestChangelogVersion(String text) {
  final RegExpMatch? m =
      RegExp(r'^##\s+v(\d+)\b', multiLine: true).firstMatch(text);
  return m == null ? null : int.tryParse(m.group(1) ?? '');
}

/// `pubspec.yaml` 的 `version:` 值（去掉 `+build`）。
String? _pubspecVersion(String text) {
  final RegExpMatch? m =
      RegExp(r'^version:\s*([^\s#]+)', multiLine: true).firstMatch(text);
  return m?.group(1);
}

void main() {
  group('OgLModApi', () {
    test('版本号常量是正整数，最低版本是合法 semver', () {
      expect(OgLModApi.version, greaterThan(0));
      expect(OgLModApi.minAppVersion, isNotEmpty);
      expect(_semver(OgLModApi.minAppVersion), isNotNull);
    });

    test('version 等于 CONTRACT_CHANGELOG.md 最新 ## vN 条目', () {
      final String changelog =
          File('lib/contract/CONTRACT_CHANGELOG.md').readAsStringSync();
      final int? latest = _latestChangelogVersion(changelog);
      expect(latest, isNotNull, reason: 'changelog 缺 ## vN 条目');
      expect(OgLModApi.version, latest);
    });

    test('minAppVersion 不高于 pubspec 版本', () {
      final String pubspec = File('pubspec.yaml').readAsStringSync();
      final String? raw = _pubspecVersion(pubspec);
      expect(raw, isNotNull, reason: 'pubspec 缺 version 行');
      final List<int>? app = _semver(raw!);
      final List<int>? min = _semver(OgLModApi.minAppVersion);
      expect(app, isNotNull);
      expect(min, isNotNull);
      expect(_cmp(min!, app!), lessThanOrEqualTo(0));
    });
  });
}

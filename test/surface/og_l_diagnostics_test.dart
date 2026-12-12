/// 展示层 · 日志结构化诊断单测（人话归 UI，细节归日志）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/gh/gh_client.dart';
import 'package:ohgithublost/kernel/contract/disk_types.dart';
import 'package:ohgithublost/kernel/contract/net_types.dart';
import 'package:ohgithublost/surface/controller/og_l_diagnostics.dart';

void main() {
  group('ogLDiagnose', () {
    test('认证异常带状态码和服务端摘要', () {
      final String log = ogLDiagnose(
        const GhAuthException('Bad credentials HTTP 401', statusCode: 401),
      );
      expect(log, contains('status=401'));
      expect(log, contains('Bad credentials'));
      expect(log, isNot(contains('Bearer ghp_')));
    });

    test('404 带请求路径', () {
      final String log = ogLDiagnose(
        const GhNotFoundException('/repos/o/r/contents/x'),
      );
      expect(log, contains('/repos/o/r/contents/x'));
    });

    test('写冲突带期望基线与远端 sha', () {
      final String log = ogLDiagnose(
        const RemoteConflictException(
          statusCode: 409,
          currentSha: 'abcdef1234567890',
          message: '远端版本已变化',
        ),
      );
      expect(log, contains('status=409'));
      expect(log, contains('abcdef12'));
      expect(log, contains('基线过期'));
    });

    test('网络异常带类别与响应体', () {
      final String log = ogLDiagnose(
        const NetException(
          NetErrorKind.server,
          'upstream failure',
          statusCode: 503,
          body: 'Bearer ghp_SECRETLEAK should be masked',
        ),
      );
      expect(log, contains('status=503'));
      expect(log, contains('Bearer ***'));
      expect(log, isNot(contains('SECRETLEAK')));
    });

    test('解析异常带 offset 与源码片段', () {
      final String log = ogLDiagnose(
        const FormatException('bad char', '{"a":??}', 6),
      );
      expect(log, contains('offset=6'));
      expect(log, contains('{"a":??}'));
    });
  });
}

/// L2 · `RepoPorts` / `GhRepoPorts` 测试（`DomainResult` 领域接入，v28.3）。
///
/// 不触网：三个回调全部用内存替身注入。
/// 覆盖：成功 → `DomainOk`；`GhAuthException` → `DomainFailed(userKey=errorAuth)`；
/// 非契约异常 → `DomainFailed(OGL-GH-999 / gh)`；以及 `DomainResultX.whenOrNull` 语义。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/gh/gh_client.dart';
import 'package:ohgithublost/domain/gh/gh_models.dart';
import 'package:ohgithublost/domain/gh/ports/gh_repo_ports.dart';
import 'package:ohgithublost/domain/gh/ports/repo_ports.dart';
import 'package:ohgithublost/kernel/contract/domain_result.dart';
import 'package:ohgithublost/kernel/contract/error_model.dart';

GhRelease _release(String tag) => GhRelease(
      id: 7,
      tagName: tag,
      name: 'Release $tag',
    );

GhRepo _repo(String name) => GhRepo(
      fullName: 'owner/$name',
      owner: const GhUser(login: 'owner', id: 1),
      name: name,
    );

void main() {
  group('GhRepoPorts.createRelease', () {
    test('成功返回 DomainOk 且值正确（并透传默认/可选参数）', () async {
      String? gotTag;
      String? gotName;
      String? gotBody;
      String? gotTarget;
      bool? gotPrerelease;
      bool? gotDraft;
      final RepoPorts ports = GhRepoPorts(
        createRelease: (
          String fullName, {
          required String tagName,
          String? name,
          String? body,
          bool? prerelease,
          bool? draft,
          String? targetCommitish,
        }) async {
          gotTag = '$fullName#$tagName';
          gotName = name;
          gotBody = body;
          gotPrerelease = prerelease;
          gotDraft = draft;
          gotTarget = targetCommitish;
          return _release(tagName);
        },
        createRepo: ({
          required String name,
          String? description,
          bool? private,
          bool? autoInit,
        }) async =>
            _repo(name),
        updateTopics: (String fullName, List<String> topics) async => topics,
      );

      final DomainResult<GhRelease> result = await ports.createRelease(
        'owner/repo',
        tagName: 'v1.2.3',
        name: 'First',
        body: 'notes',
        targetCommitish: 'main',
      );

      expect(result, isA<DomainOk<GhRelease>>());
      expect(result.isOk, isTrue);
      expect(result.valueOrNull?.tagName, 'v1.2.3');
      expect(result.valueOrNull?.name, 'Release v1.2.3');
      expect(result.errorOrNull, isNull);
      expect(gotTag, 'owner/repo#v1.2.3');
      expect(gotName, 'First');
      expect(gotBody, 'notes');
      expect(gotTarget, 'main');
      expect(gotPrerelease, isFalse);
      expect(gotDraft, isFalse);
    });

    test('回调抛 GhAuthException → DomainFailed 且 errorOrNull.userKey 为 errorAuth',
        () async {
      final RepoPorts ports = GhRepoPorts(
        createRelease: (
          String fullName, {
          required String tagName,
          String? name,
          String? body,
          bool? prerelease,
          bool? draft,
          String? targetCommitish,
        }) async =>
            throw const GhAuthException('Bad credentials'),
        createRepo: ({
          required String name,
          String? description,
          bool? private,
          bool? autoInit,
        }) async =>
            _repo(name),
        updateTopics: (String fullName, List<String> topics) async => topics,
      );

      final DomainResult<GhRelease> result = await ports.createRelease(
        'owner/repo',
        tagName: 'v1.0.0',
      );

      expect(result, isA<DomainFailed<GhRelease>>());
      expect(result.isOk, isFalse);
      expect(result.valueOrNull, isNull);
      expect(result.errorOrNull, isA<GhAuthException>());
      expect(result.errorOrNull?.userKey, 'errorAuth');
    });

    test('回调抛 StateError → DomainFailed（OGL-GH-999，域 gh）', () async {
      final RepoPorts ports = GhRepoPorts(
        createRelease: (
          String fullName, {
          required String tagName,
          String? name,
          String? body,
          bool? prerelease,
          bool? draft,
          String? targetCommitish,
        }) async =>
            throw StateError('boom'),
        createRepo: ({
          required String name,
          String? description,
          bool? private,
          bool? autoInit,
        }) async =>
            _repo(name),
        updateTopics: (String fullName, List<String> topics) async => topics,
      );

      final DomainResult<GhRelease> result = await ports.createRelease(
        'owner/repo',
        tagName: 'v1.0.0',
      );

      expect(result, isA<DomainFailed<GhRelease>>());
      final OgLError? error = result.errorOrNull;
      expect(error, isNotNull);
      expect(error?.code, 'OGL-GH-999');
      expect(error?.errorDomain, OgLErrorDomain.gh);
      expect(error?.message, contains('boom'));
    });
  });

  group('GhRepoPorts 其它方法', () {
    test('createRepo 成功返回 DomainOk（GhRepo）', () async {
      final RepoPorts ports = GhRepoPorts(
        createRelease: (
          String fullName, {
          required String tagName,
          String? name,
          String? body,
          bool? prerelease,
          bool? draft,
          String? targetCommitish,
        }) async =>
            _release(tagName),
        createRepo: ({
          required String name,
          String? description,
          bool? private,
          bool? autoInit,
        }) async {
          expect(description, 'desc');
          expect(private, isTrue);
          expect(autoInit, isFalse);
          return _repo(name);
        },
        updateTopics: (String fullName, List<String> topics) async => topics,
      );

      final DomainResult<GhRepo> result = await ports.createRepo(
        name: 'demo',
        description: 'desc',
        private: true,
        autoInit: false,
      );

      expect(result.valueOrNull?.fullName, 'owner/demo');
      expect(result.isOk, isTrue);
    });

    test('updateTopics 成功返回值；抛异常收口为 DomainFailed', () async {
      final RepoPorts okPorts = GhRepoPorts(
        createRelease: (
          String fullName, {
          required String tagName,
          String? name,
          String? body,
          bool? prerelease,
          bool? draft,
          String? targetCommitish,
        }) async =>
            _release(tagName),
        createRepo: ({
          required String name,
          String? description,
          bool? private,
          bool? autoInit,
        }) async =>
            _repo(name),
        updateTopics: (String fullName, List<String> topics) async =>
            topics.map((String t) => t.toUpperCase()).toList(),
      );
      final DomainResult<List<String>> ok =
          await okPorts.updateTopics('owner/repo', <String>['dart', 'flutter']);
      expect(ok.valueOrNull, <String>['DART', 'FLUTTER']);

      final RepoPorts badPorts = GhRepoPorts(
        createRelease: (
          String fullName, {
          required String tagName,
          String? name,
          String? body,
          bool? prerelease,
          bool? draft,
          String? targetCommitish,
        }) async =>
            _release(tagName),
        createRepo: ({
          required String name,
          String? description,
          bool? private,
          bool? autoInit,
        }) async =>
            _repo(name),
        updateTopics: (String fullName, List<String> topics) async =>
            throw const GhAuthException('forbidden', statusCode: 403),
      );
      final DomainResult<List<String>> bad =
          await badPorts.updateTopics('owner/repo', <String>['dart']);
      expect(bad, isA<DomainFailed<List<String>>>());
      expect(bad.errorOrNull?.userKey, 'errorAuth');
      expect(bad.valueOrNull, isNull);
    });

    test('DomainResultX.whenOrNull：失败分支不调 ok，成功分支不调 failed', () async {
      final RepoPorts ports = GhRepoPorts(
        createRelease: (
          String fullName, {
          required String tagName,
          String? name,
          String? body,
          bool? prerelease,
          bool? draft,
          String? targetCommitish,
        }) async =>
            throw const GhAuthException('nope', statusCode: 401),
        createRepo: ({
          required String name,
          String? description,
          bool? private,
          bool? autoInit,
        }) async =>
            _repo(name),
        updateTopics: (String fullName, List<String> topics) async => topics,
      );

      final DomainResult<GhRelease> failed = await ports.createRelease(
        'owner/repo',
        tagName: 'v1.0.0',
      );
      bool okCalled = false;
      final String? fromOk = failed.whenOrNull<String>(
        ok: (GhRelease value) {
          okCalled = true;
          return value.tagName;
        },
      );
      expect(okCalled, isFalse);
      expect(fromOk, isNull);
      final String? fromFailed = failed.whenOrNull<String>(
        failed: (OgLError error) => error.userKey,
      );
      expect(fromFailed, 'errorAuth');

      const DomainResult<String> succeeded = DomainOk<String>('ok');
      bool failedCalled = false;
      final String? okValue = succeeded.whenOrNull<String>(
        ok: (String value) => value,
        failed: (OgLError error) {
          failedCalled = true;
          return error.userKey;
        },
      );
      expect(okValue, 'ok');
      expect(failedCalled, isFalse);
    });
  });
}

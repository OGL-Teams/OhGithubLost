/// L2 中枢级 · **RepoPorts 的真实实现**（v3 P2：`DomainResult` 领域接入）。
///
/// 两种构造方式：
/// - [GhRepoPorts.fromApi]：绑定真实 [GhApi] 方法（装配层 / `DomainBridge` 用）；
/// - [GhRepoPorts]：注入 3 个回调（测试用内存替身，不触网）。
///
/// 每个方法都用 [guardDomain] 包成 [DomainResult]：成功 → `DomainOk`；
/// 抛出的异常（`GhAuthException`、`StateError` …）由 [guardDomain] 统一收口为
/// `DomainFailed`，并按 `fallbackDomain: 'gh'` 生成 `OGL-GH-999` 兜底错误码。
library;

import '../../../kernel/contract/domain_result.dart';
import '../gh_api.dart';
import '../gh_models.dart';
import 'repo_ports.dart';

/// 创建发布回调（与 [GhApi.createRelease] 同形；可空布尔由实现归一为默认值）。
typedef GhCreateReleaseFn = Future<GhRelease> Function(
  String fullName, {
  required String tagName,
  String? name,
  String? body,
  bool? prerelease,
  bool? draft,
  String? targetCommitish,
});

/// 新建仓库回调（与 [GhApi.createRepo] 同形）。
typedef GhCreateRepoFn = Future<GhRepo> Function({
  required String name,
  String? description,
  bool? private,
  bool? autoInit,
});

/// 设置 topics 回调（与 [GhApi.updateTopics] 同形）。
typedef GhUpdateTopicsFn = Future<List<String>> Function(
  String fullName,
  List<String> topics,
);

/// [RepoPorts] 的实现：`GhApi` 适配 + 可注入回调（测试）。
class GhRepoPorts implements RepoPorts {
  /// 注入 3 个回调（测试用内存替身）。
  GhRepoPorts({
    required GhCreateReleaseFn createRelease,
    required GhCreateRepoFn createRepo,
    required GhUpdateTopicsFn updateTopics,
  })  : _createRelease = createRelease,
        _createRepo = createRepo,
        _updateTopics = updateTopics;

  /// 绑定真实 [GhApi]（装配层 / `DomainBridge` 用）。
  factory GhRepoPorts.fromApi(GhApi api) => GhRepoPorts(
        createRelease: (
          String fullName, {
          required String tagName,
          String? name,
          String? body,
          bool? prerelease,
          bool? draft,
          String? targetCommitish,
        }) =>
            api.createRelease(
          fullName,
          tagName: tagName,
          name: name,
          body: body,
          prerelease: prerelease ?? false,
          draft: draft ?? false,
          targetCommitish: targetCommitish,
        ),
        createRepo: ({
          required String name,
          String? description,
          bool? private,
          bool? autoInit,
        }) =>
            api.createRepo(
          name: name,
          description: description,
          private: private ?? false,
          autoInit: autoInit ?? true,
        ),
        updateTopics: api.updateTopics,
      );

  final GhCreateReleaseFn _createRelease;
  final GhCreateRepoFn _createRepo;
  final GhUpdateTopicsFn _updateTopics;

  @override
  Future<DomainResult<GhRelease>> createRelease(
    String fullName, {
    required String tagName,
    String? name,
    String? body,
    bool prerelease = false,
    bool draft = false,
    String? targetCommitish,
  }) =>
      guardDomain<GhRelease>(
        () => _createRelease(
          fullName,
          tagName: tagName,
          name: name,
          body: body,
          prerelease: prerelease,
          draft: draft,
          targetCommitish: targetCommitish,
        ),
        fallbackDomain: 'gh',
      );

  @override
  Future<DomainResult<GhRepo>> createRepo({
    required String name,
    String? description,
    bool private = false,
    bool autoInit = true,
  }) =>
      guardDomain<GhRepo>(
        () => _createRepo(
          name: name,
          description: description,
          private: private,
          autoInit: autoInit,
        ),
        fallbackDomain: 'gh',
      );

  @override
  Future<DomainResult<List<String>>> updateTopics(
    String fullName,
    List<String> topics,
  ) =>
      guardDomain<List<String>>(
        () => _updateTopics(fullName, topics),
        fallbackDomain: 'gh',
      );
}

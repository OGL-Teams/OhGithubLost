/// L2 中枢级 · **仓库写操作 Port 契约**（v3 P2：`DomainResult` 领域接入）。
///
/// 上层（surface / Mod）只依赖本接口：所有方法返回 [DomainResult]，把
/// "成功值 / 业务拒绝 / 执行失败"收敛成一种结果形状，不再用 `null` / 抛异常混用。
/// 方法签名与 `gh_api_releases.dart` / `gh_api_repos.dart` 的真实 `GhApi`
/// 方法保持参数名与默认值一致（迁移期零语义漂移）。
library;

import '../../../kernel/contract/domain_result.dart';
import '../gh_models.dart';

/// 仓库写操作 Port（新建发布 / 新建仓库 / 设置 topics）。
abstract interface class RepoPorts {
  /// 创建发布（`POST /repos/{fullName}/releases`）。
  Future<DomainResult<GhRelease>> createRelease(
    String fullName, {
    required String tagName,
    String? name,
    String? body,
    bool prerelease = false,
    bool draft = false,
    String? targetCommitish,
  });

  /// 新建仓库（`POST /user/repos`）。
  Future<DomainResult<GhRepo>> createRepo({
    required String name,
    String? description,
    bool private = false,
    bool autoInit = true,
  });

  /// 设置仓库 topics（`PUT /repos/{fullName}/topics`）。
  Future<DomainResult<List<String>>> updateTopics(
    String fullName,
    List<String> topics,
  );
}

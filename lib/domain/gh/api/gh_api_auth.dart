/// L2 中枢级 · GhApi 端点域：Auth
///
/// 与本库 `gh_api.dart` 同一 library（`part`），因此可直接使用
/// [GhApiBase] 的保护字段（client / 缓存 / 辅助），不破坏封装。
part of '../gh_api.dart';

/// Auth 端点。
mixin GhApiAuthMixin on GhApiBase {
  /// 当前用户。
  Future<GhUser> currentUser() async {
    final object = await client.getObject('/user', label: 'GET /user');
    return GhUser.fromJson(object ?? const <String, dynamic>{});
  }

  /// 额度。
  Future<GhRateLimit?> rateLimit() async {
    final object =
        await client.getObject('/rate_limit', label: 'GET /rate_limit');
    final core = object?['resources'];
    if (core is Map && core['core'] is Map) {
      final coreMap = Map<String, dynamic>.from(core['core'] as Map);
      return GhRateLimit(
        limit: GhJson.integer(coreMap, 'limit'),
        remaining: GhJson.integer(coreMap, 'remaining'),
        resetAt: DateTime.fromMillisecondsSinceEpoch(
          GhJson.integer(coreMap, 'reset') * 1000,
          isUtc: true,
        ),
      );
    }
    return client.lastRateLimit;
  }
}

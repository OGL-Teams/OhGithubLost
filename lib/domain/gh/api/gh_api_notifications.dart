/// L2 中枢级 · GhApi 端点域：Notifications（GitHub 通知）
///
/// 从 `gh_api_search.dart` 迁出（原处只有只读列表），补齐已读/订阅/过滤。
/// 注意：`/notifications` 只返回登录用户自己的通知，游客 401。
part of '../gh_api.dart';

/// Notifications 端点。
mixin GhApiNotificationsMixin on GhApiBase {
  /// **官方动态聚合**：`/notifications`（GitHub 自己的通知流）。
  ///
  /// 一次请求拿到"你关注 / 参与 / star 的仓库里发生的新事项"
  /// （Release、Issue、PR、Discussion…），**无需自己逐仓轮询**——这正是
  /// 用户要求的"动态走官方 API，不用自己实现信息获取"。
  ///
  /// 返回原始 JSON（subject.type / reason / updated_at / repository.full_name）。
  /// 401（游客）由调用方如实展示为空/登录提示，不假装成功。
  Future<List<Map<String, dynamic>>> notifications({
    bool participating = false,
    bool all = false,
    int perPage = 30,
    int page = 1,
    String? since,
  }) async {
    final response = await client.send(GhRequest(
      path: '/notifications',
      query: <String, String>{
        'per_page': '$perPage',
        'page': '$page',
        if (participating) 'participating': 'true',
        if (all) 'all': 'true',
        if (since != null && since.isNotEmpty) 'since': since,
      },
      label: 'GET notifications',
    ));
    final List<Map<String, dynamic>> items = response.jsonAsList;
    // 单对象响应不是通知列表（如错误体），不当作动态数据。
    return items.length == 1 && items.first.containsKey('message')
        ? const <Map<String, dynamic>>[]
        : items;
  }

  /// 标记单个通知线程为已读（`PUT /notifications/threads/{id}`）。
  Future<void> markNotificationThreadRead(String threadId) =>
      client.send(GhRequest(
        path: '/notifications/threads/$threadId',
        method: NetMethod.put,
        label: 'PUT notifications/threads/$threadId',
      ));

  /// 标记所有通知为已读（`PUT /notifications`；`lastReadAt` ISO-8601 可选）。
  Future<void> markAllNotificationsRead({String? lastReadAt}) =>
      client.send(GhRequest(
        path: '/notifications',
        method: NetMethod.put,
        body: <String, Object?>{
          if (lastReadAt != null && lastReadAt.isNotEmpty)
            'last_read_at': lastReadAt,
        },
        label: 'PUT notifications',
      ));

  /// 某线程的订阅状态（`GET /notifications/threads/{id}/subscription`）。
  Future<Map<String, dynamic>?> notificationThreadSubscription(
          String threadId) =>
      client.getObject(
        '/notifications/threads/$threadId/subscription',
        label: 'GET notifications/threads/$threadId/subscription',
      );

  /// 订阅某线程（`PUT /notifications/threads/{id}/subscription`）。
  Future<void> subscribeNotificationThread(
    String threadId, {
    bool ignored = false,
  }) =>
      client.send(GhRequest(
        path: '/notifications/threads/$threadId/subscription',
        method: NetMethod.put,
        body: <String, Object?>{'ignored': ignored},
        label: 'PUT notifications/threads/$threadId/subscription',
      ));

  /// 取消订阅某线程（`DELETE /notifications/threads/{id}/subscription`）。
  Future<void> unsubscribeNotificationThread(String threadId) =>
      client.send(GhRequest(
        path: '/notifications/threads/$threadId/subscription',
        method: NetMethod.delete,
        label: 'DELETE notifications/threads/$threadId/subscription',
      ));
}

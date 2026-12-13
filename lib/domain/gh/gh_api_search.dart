/// L2 中枢级 · GhApi 端点域：Search
///
/// 与本库 `gh_api.dart` 同一 library（`part`），因此可直接使用
/// [GhApiBase] 的保护字段（client / 缓存 / 辅助），不破坏封装。
part of 'gh_api.dart';

/// Search 端点。
mixin GhApiSearchMixin on GhApiBase {
  /// 搜仓库。
  Future<List<GhRepo>> searchRepos(
    String query, {
    int perPage = 30,
    int page = 1,
  }) async {
    final object = await client.getObject(
      '/search/repositories',
      query: <String, String>{
        'q': query,
        'per_page': '$perPage',
        'page': '$page',
      },
      label: 'GET /search/repositories',
    );
    final items = object?['items'];
    if (items is! List) {
      return const <GhRepo>[];
    }
    return items
        .whereType<Map<Object?, Object?>>()
        .map((Map<Object?, Object?> item) => GhRepo.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .toList();
  }

  /// 搜议题（服务端，Search 配额）。
  ///
  /// [query] 应已含 `is:issue` 等限定；本方法只做传输与解析。
  /// `items[].repository_url` 可还原所属仓库（`repos/{o}/{r}`）。
  Future<List<Map<String, dynamic>>> searchIssues(
    String query, {
    String? sort,
    int perPage = 30,
    int page = 1,
  }) async {
    final object = await client.getObject(
      '/search/issues',
      query: <String, String>{
        'q': query,
        'per_page': '$perPage',
        'page': '$page',
        if (sort != null && sort.isNotEmpty) 'sort': sort,
      },
      label: 'GET /search/issues',
    );
    final items = object?['items'];
    if (items is! List) {
      return const <Map<String, dynamic>>[];
    }
    return items
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .toList();
  }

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
  }) async {
    final response = await client.send(GhRequest(
      path: '/notifications',
      query: <String, String>{
        'per_page': '$perPage',
        'page': '$page',
        if (participating) 'participating': 'true',
        if (all) 'all': 'true',
      },
      label: 'GET notifications',
    ));
    final List<Map<String, dynamic>> items = response.jsonAsList;
    // 单对象响应不是通知列表（如错误体），不当作动态数据。
    return items.length == 1 && items.first.containsKey('message')
        ? const <Map<String, dynamic>>[]
        : items;
  }

  /// 仓库 README 的**文本切片**（官方 `/readme` 端点，Accept: raw）。
  ///
  /// 用于推荐卡片的"README 切片"；失败留痕并返回空串（卡片仍可展示）。
  ///
  /// ★ B3-A-02：raw 文本与仓库页的 JSON README 走同一 `/readme` 路径，
  ///   而只读缓存键不含请求头——必须 bypass，否则 60s 内会把 JSON 当正文
  ///   渲染（或反向让仓库页 README 空白）。
  Future<String> readmeExcerpt(String fullName, {int maxChars = 260}) async {
    try {
      final response = await client.send(GhRequest(
        path: '/repos/$fullName/readme',
        headers: const <String, String>{
          'accept': 'application/vnd.github.raw',
        },
        cacheBypass: true,
        label: 'GET readme',
      ));
      final List<String> lines = response.body
          .split('\n')
          .map((String l) => l.trim())
          .where((String l) =>
              l.isNotEmpty &&
              !l.startsWith('#') &&
              !l.startsWith('![') &&
              !l.startsWith('[![') &&
              !l.startsWith('<') &&
              !l.startsWith('---'))
          .toList();
      final String text =
          lines.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.length <= maxChars) {
        return text;
      }
      final int cut = text.lastIndexOf(' ', maxChars);
      return '${text.substring(0, cut > 0 ? cut : maxChars).trim()}…';
    } on Object catch (error) {
      // ★ B3-A-07 / B3-C-18：失败不得静默"没有 README"。
      OgLLogFile.line('GH', 'README 切片读取失败：$error', level: 'ERR');
      return '';
    }
  }

  /// 仓库最新版本号（官方 `/releases/latest`，无 Release 回退 `/tags`）。
  ///
  /// 返回 `null` = 从未发布过；供推荐卡片的"微粒子小字"展示。
  Future<String?> latestVersionOf(String fullName) async {
    try {
      final response = await client.send(GhRequest(
        path: '/repos/$fullName/releases/latest',
        label: 'GET releases/latest',
      ));
      final Map<String, dynamic>? decoded = _decodeObject(response.body);
      if (decoded != null) {
        final String tag = GhJson.str(decoded, 'tag_name');
        if (tag.isNotEmpty) {
          return tag;
        }
      }
    } on GhNotFoundException {
      // 没有 Release：回退 tag（合法的"没有"）。
    } on Object catch (error) {
      // ★ B3-A-07 / B3-C-18：限流/截断/认证失败不是"没有 Release"。
      OgLLogFile.line('GH', '最新 Release 读取失败：$error', level: 'ERR');
      return null;
    }
    try {
      final response = await client.send(GhRequest(
        path: '/repos/$fullName/tags',
        query: const <String, String>{'per_page': '1'},
        label: 'GET tags',
      ));
      final List<Map<String, dynamic>> items = response.jsonAsList;
      return items.isEmpty ? null : GhJson.str(items.first, 'name');
    } on Object catch (error) {
      OgLLogFile.line('GH', 'Tag 回退读取失败：$error', level: 'ERR');
      return null;
    }
  }

  static Map<String, dynamic>? _decodeObject(String body) {
    try {
      final Object? decoded = jsonDecode(body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on Object {
      return null;
    }
  }

  /// 搜代码（**服务端**，消耗 Search 配额）。
  ///
  /// **必须带 `text-match` 媒体类型**：GitHub 只在 Accept 头声明后才会
  /// 返回 `text_matches`（命中上下文）——没有它，搜索结果只能显示路径，
  /// "命中上下文"功能形同虚设。
  Future<List<Map<String, dynamic>>> searchCode(
    String query, {
    int perPage = 30,
    int page = 1,
  }) async {
    final response = await client.send(GhRequest(
      path: '/search/code',
      query: <String, String>{
        'q': query,
        'per_page': '$perPage',
        'page': '$page',
      },
      headers: const <String, String>{
        'accept': 'application/vnd.github.text-match+json',
      },
      label: 'GET /search/code',
    ));
    final object = response.jsonObject;
    final items = object?['items'];
    if (items is! List) {
      return const <Map<String, dynamic>>[];
    }
    return items
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .toList();
  }
}

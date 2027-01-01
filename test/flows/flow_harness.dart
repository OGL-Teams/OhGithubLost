/// 测试夹具：用内存存储 + 脚本化传输组装**真实**的 DomainBridge/SurfaceBridge，
/// 并铺开 30 个页面（与 `test/screenshots/screenshot_matrix_test.dart` 同源）。
///
/// 本文件是 `test/flows/*` 的共享夹具（从截图矩阵复制而来，去掉截屏专用逻辑）。
/// 为什么复制而不是 import：截图文件里的夹具函数是私有的，跨库不可见。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/base/disk/disk_store.dart';
import 'package:ohgithublost/base/net/net_bridge.dart';
import 'package:ohgithublost/base/net/net_types.dart';
import 'package:ohgithublost/base/net/transport/io_net_transport.dart';
import 'package:ohgithublost/domain/domain_bridge.dart';
import 'package:ohgithublost/domain/gh/gh_api.dart';
import 'package:ohgithublost/domain/gh/gh_auth.dart';
import 'package:ohgithublost/domain/gh/gh_client.dart';
import 'package:ohgithublost/domain/gh/gh_models.dart';
import 'package:ohgithublost/domain/ix/ix_download.dart';
import 'package:ohgithublost/domain/ix/ix_notify.dart';
import 'package:ohgithublost/domain/ix/ix_session.dart';
import 'package:ohgithublost/domain/ix/ix_task.dart';
import 'package:ohgithublost/domain/sys/sys_access.dart';
import 'package:ohgithublost/domain/sys/sys_info.dart';
import 'package:ohgithublost/kernel/boot/boot_loader.dart';
import 'package:ohgithublost/kernel/boot/trust_warnings.dart';
import 'package:ohgithublost/kernel/diagnostics.dart';
import 'package:ohgithublost/kernel/kernel.dart';
import 'package:ohgithublost/surface/controller/feedback/file_preview.dart';
import 'package:ohgithublost/surface/pages/about_page.dart';
import 'package:ohgithublost/surface/pages/action_log_page.dart';
import 'package:ohgithublost/surface/pages/action_run_page.dart';
import 'package:ohgithublost/surface/pages/code_editor_page.dart';
import 'package:ohgithublost/surface/pages/commit_page.dart';
import 'package:ohgithublost/surface/pages/dashboard_page.dart';
import 'package:ohgithublost/surface/pages/download_manager_page.dart';
import 'package:ohgithublost/surface/pages/drafts_page.dart';
import 'package:ohgithublost/surface/pages/file_preview_page.dart';
import 'package:ohgithublost/surface/pages/gist_detail_page.dart';
import 'package:ohgithublost/surface/pages/gists_page.dart';
import 'package:ohgithublost/surface/pages/issue_page.dart';
import 'package:ohgithublost/surface/pages/legal_text_page.dart';
import 'package:ohgithublost/surface/pages/login_page.dart';
import 'package:ohgithublost/surface/pages/network_page.dart';
import 'package:ohgithublost/surface/pages/new_gist_page.dart';
import 'package:ohgithublost/surface/pages/new_issue_page.dart';
import 'package:ohgithublost/surface/pages/new_release_page.dart';
import 'package:ohgithublost/surface/pages/new_repo_page.dart';
import 'package:ohgithublost/surface/pages/notifications_page.dart';
import 'package:ohgithublost/surface/pages/onboarding_page.dart';
import 'package:ohgithublost/surface/pages/profile_page.dart';
import 'package:ohgithublost/surface/pages/pull_page.dart';
import 'package:ohgithublost/surface/pages/release_detail_page.dart';
import 'package:ohgithublost/surface/pages/repo_page.dart';
import 'package:ohgithublost/surface/pages/repo_tags_page.dart';
import 'package:ohgithublost/surface/pages/search_page.dart';
import 'package:ohgithublost/surface/pages/settings_page.dart';
import 'package:ohgithublost/surface/pages/settings_section_page.dart';
import 'package:ohgithublost/surface/pages/workflow_dispatch_page.dart';
import 'package:ohgithublost/surface/settings.dart';
import 'package:ohgithublost/surface/surface_bridge.dart';
import 'package:ohgithublost/surface/view/theme.dart';
import 'package:ohgithublost/surface/view/widgets/settings/settings_group.dart';

Future<void> loadRealFonts() async {
  final String? root = Platform.environment['FLUTTER_ROOT'];
  if (root == null || root.isEmpty) {
    debugPrint('[截屏] 未发现 FLUTTER_ROOT，跳过真字体加载（字形可能为占位）');
    return;
  }
  final String fontDir = '$root/bin/cache/artifacts/material_fonts';
  if (!Directory(fontDir).existsSync()) {
    debugPrint('[截屏] 未发现字体缓存目录：$fontDir（字形可能为占位）');
    return;
  }
  await loadFamily(
    'Roboto',
    <String>['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
    fontDir,
  );
  await loadFamily(
    'MaterialIcons',
    <String>['MaterialIcons-Regular.otf'],
    fontDir,
  );
  // 仓库自带等宽字体（文件名 / 代码块用 OgLMono）：不加载就退化成测试默认
  // 的 Ahem 字体 —— 截图里全变成实心黑块，看不出 UI 细节。
  final FontLoader mono = FontLoader('OgLMono');
  for (final String asset in <String>[
    'assets/fonts/UbuntuMono-Regular.ttf',
    'assets/fonts/UbuntuMono-Bold.ttf',
  ]) {
    mono.addFont(rootBundle.load(asset));
  }
  await mono.load();
  debugPrint('[截屏] 真字体已加载：Roboto + MaterialIcons ($fontDir)');
}

Future<void> loadFamily(
  String family,
  List<String> names,
  String dir,
) async {
  final FontLoader loader = FontLoader(family);
  bool any = false;
  for (final String name in names) {
    final File file = File('$dir/$name');
    if (!file.existsSync()) {
      continue;
    }
    final Uint8List bytes = file.readAsBytesSync();
    loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    any = true;
  }
  if (any) {
    await loader.load();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 离线假件（脚本化传输 + 内存存储 → 真实桥）
// ─────────────────────────────────────────────────────────────────────────────

Map<String, Object?> repoJson({
  required String fullName,
  required String description,
  required bool isPrivate,
  required int stars,
}) {
  final List<String> parts = fullName.split('/');
  return <String, Object?>{
    'id': fullName.hashCode.abs(),
    'name': parts.last,
    'full_name': fullName,
    'private': isPrivate,
    'owner': <String, Object?>{'login': parts.first, 'id': 1},
    'description': description,
    'default_branch': 'main',
    'stargazers_count': stars,
    'forks_count': 42,
    'watchers_count': stars,
    'open_issues_count': 7,
    'language': 'Dart',
    'size': 1024,
    'updated_at': '2026-10-02T00:00:00Z',
    'fork': false,
    'archived': false,
    'html_url': 'https://github.com/$fullName',
    'has_pages': true,
  };
}

/// 脚本化传输：只认少数路由，其余 404（页面不会去碰）。
class ScriptedTransport implements NetTransport {
  @override
  Future<NetResponse> send(NetRequest request) async {
    final String path = Uri.parse(request.url).path;
    Object? body;
    if (path == '/user/repos') {
      body = <Map<String, Object?>>[
        repoJson(
          fullName: 'octocat/Hello-World',
          description: 'Demo repository (UI flow fixture)',
          isPrivate: false,
          stars: 1234,
        ),
        repoJson(
          fullName: 'octocat/ogl-private',
          description: 'Private repository demo',
          isPrivate: true,
          stars: 3,
        ),
        repoJson(
          fullName: 'OGL-Teams/OhGithubLost',
          description: 'GitHub repository manager (Flutter, all platforms)',
          isPrivate: false,
          stars: 88,
        ),
      ];
    } else if (path == '/repos/octocat/Hello-World/contents/' ||
        path == '/repos/octocat/Hello-World/contents') {
      body = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'lib',
          'path': 'lib',
          'type': 'dir',
          'sha': 'dir-sha-1',
          'size': 0,
        },
        <String, Object?>{
          'name': 'test',
          'path': 'test',
          'type': 'dir',
          'sha': 'dir-sha-2',
          'size': 0,
        },
        <String, Object?>{
          'name': 'README.md',
          'path': 'README.md',
          'type': 'file',
          'sha': 'file-sha-1',
          'size': 320,
        },
        <String, Object?>{
          'name': 'pubspec.yaml',
          'path': 'pubspec.yaml',
          'type': 'file',
          'sha': 'file-sha-2',
          'size': 240,
        },
      ];
    } else if (path == '/repos/octocat/Hello-World/contents/README.md') {
      const String markdown = '# OhGithubLost\n\n'
          'Demo README (UI flow fixture).\n\n'
          '- 全平台构建\n'
          '- Material 3 界面\n\n'
          '```dart\nvoid main() => runApp(const OgLApp());\n```\n';
      body = <String, Object?>{
        'name': 'README.md',
        'path': 'README.md',
        'type': 'file',
        'sha': 'file-sha-1',
        'size': markdown.length,
        'content': base64Encode(utf8.encode(markdown)),
        'encoding': 'base64',
        'html_url':
            'https://github.com/octocat/Hello-World/blob/main/README.md',
      };
    } else {
      return const NetResponse(
        statusCode: 404,
        body: '{"message":"Not Found"}',
        duration: Duration(milliseconds: 1),
      );
    }
    return NetResponse(
      statusCode: 200,
      body: jsonEncode(body),
      duration: const Duration(milliseconds: 6),
      headers: const <String, String>{'content-type': 'application/json'},
    );
  }
}

/// 组装真实桥（脚本化网络；不依赖任何平台插件）。
///
/// [token] 非空时改用真实 [IoNetTransport]（Bearer 由 GhClient 从保险库注入
/// authorization 头），走真实 GitHub API；为空时回落脚本化假件。
/// 返回：[bridge] 与本次使用的存储（供调用方在结束时擦除令牌）。
Future<({SurfaceBridge bridge, InMemoryVault vault, InMemoryKv kv})>
    buildFakeBridge([
  String? token,
]) async {
  final InMemoryVault vault = InMemoryVault();
  final InMemoryKv kv = InMemoryKv();
  final GhAuthService auth = GhAuthService(vault: vault, store: kv);
  await auth.saveAccount(
    const GhAccount(id: 'user-1', login: 'octocat', name: 'Octo Cat'),
    GhToken(token ?? 'ghp_demo_demo_demo_demo'),
  );
  await auth.switchTo('user-1');
  final NetTransport transport =
      token == null ? ScriptedTransport() : IoNetTransport();
  final GhClient client = GhClient(
    net: NetBridge(transport: transport, observer: NetObserver()),
    auth: auth,
  );
  final GhApi api = GhApi(client: client);
  final IxSession session = IxSession(auth: auth, store: kv);
  final IxTaskRunner tasks = IxTaskRunner();
  final IxNotificationCenter notifications = IxNotificationCenter();
  final SysInfoService sysInfo = SysInfoService();
  final SysAccessGuard sysAccess = SysAccessGuard(store: kv);
  final DomainBridge domain = DomainBridge(
    auth: auth,
    api: api,
    client: client,
    session: session,
    tasks: tasks,
    notifications: notifications,
    sysInfo: sysInfo,
    sysAccess: sysAccess,
    // ★ 空下载后端：默认 IxDownloadManager() 会构造 background_downloader
    //   的 FileDownloader，它在 flutter test 里会订阅 connectivity 平台通道
    //   → MissingPluginException 在测试收尾时冒出。截图不需要下载能力。
    downloads: IxDownloadManager(backend: NoopDownloadBackend()),
  );
  final OgLSettingsController settings = OgLSettingsController(
    persistence: OgLInMemorySettingsPersistence(),
  );
  await settings.load();
  return (
    bridge: SurfaceBridge(settings: settings, domain: domain, net: null),
    vault: vault,
    kv: kv,
  );
}

/// 截图测试专用的空下载后端：不发网络、不碰平台通道。
class NoopDownloadBackend implements IxDownloadBackend {
  @override
  Stream<IxDownloadEvent> get events => const Stream<IxDownloadEvent>.empty();

  @override
  bool get canReadLocalFile => false;

  @override
  bool get supportsRanged => false;

  @override
  bool get supportsPauseResume => false;

  @override
  bool hasLiveTask(String id) => false;

  @override
  int roundOf(String id) => 0;

  @override
  Future<bool> openFile(String path) async => false;

  @override
  Future<String> pathFor(IxDownloadSpec spec) async => '/tmp/${spec.fileName}';

  @override
  Future<String> resolveUniqueSavePath(IxDownloadSpec spec,
          {String? intendedPath}) async =>
      intendedPath ?? await pathFor(spec);

  @override
  Future<void> enqueue(IxDownloadSpec spec) async {}

  @override
  Future<void> pause(String id) async {}

  @override
  Future<void> resume(String id) async {}

  @override
  Future<void> cancel(String id) async {}

  @override
  Future<int?> completedSize(String id, {String? path}) async => null;

  @override
  Future<String?> fileSha256(String id, {String? path}) async => null;

  @override
  Future<void> deleteFile(String id, {String? path}) async {}

  @override
  void dispose() {}

  @override
  set downloadDirProvider(Future<String?> Function()? provider) {}
}

/// 每页所需的最小真实数据；空列表字段表示取数失败 → 该页标 skip。
class ScreenshotData {
  const ScreenshotData({
    required this.repo,
    required this.commits,
    required this.releases,
    required this.issues,
    required this.pulls,
    required this.gists,
    required this.workflowRuns,
    required this.runId,
  });

  final GhRepo repo;
  final List<GhCommit> commits;
  final List<GhRelease> releases;
  final List<Map<String, dynamic>> issues;
  final List<Map<String, dynamic>> pulls;
  final List<Map<String, dynamic>> gists;
  final List<Map<String, dynamic>> workflowRuns;
  final int runId;

  /// 页面 → 是否缺它专属的数据（缺则该页跳过并留 TODO）。
  bool missingFor(String screen) => switch (screen) {
        'commit' => commits.isEmpty,
        'release_detail' => releases.isEmpty,
        'issue' => issues.isEmpty,
        'pull' => pulls.isEmpty,
        'gist_detail' => gists.isEmpty,
        'action_run' || 'action_log' => workflowRuns.isEmpty || runId <= 0,
        _ => false,
      };
}

/// 离线样例数据（fallback）：每个依赖参数的页面都有可渲染对象。
ScreenshotData demoData() {
  final GhRepo repo = GhRepo.fromJson(repoJson(
    fullName: 'octocat/Hello-World',
    description: 'Demo repository (UI flow fixture)',
    isPrivate: false,
    stars: 1234,
  ));
  final GhCommit commit = GhCommit.fromJson(<String, dynamic>{
    'sha': 'demo-sha-0001',
    'commit': <String, dynamic>{
      'message': 'chore: demo commit',
      'author': <String, dynamic>{
        'name': 'Octo Cat',
        'date': '2026-10-01T00:00:00Z',
      },
    },
    'parents': <dynamic>[],
  });
  final GhRelease release = GhRelease.fromJson(<String, dynamic>{
    'id': 1,
    'tag_name': 'v1.0.0',
    'name': 'Demo release',
    'body': 'Demo release body',
    'draft': false,
    'prerelease': false,
    'created_at': '2026-10-01T00:00:00Z',
    'published_at': '2026-10-02T00:00:00Z',
  });
  return ScreenshotData(
    repo: repo,
    commits: <GhCommit>[commit],
    releases: <GhRelease>[release],
    issues: <Map<String, dynamic>>[
      <String, dynamic>{
        'number': 1,
        'title': 'Demo issue',
        'state': 'open',
        'user': <String, dynamic>{'login': 'octocat'},
        'created_at': '2026-10-01T00:00:00Z',
        'body': 'Demo issue body',
        'comments': 0,
      },
    ],
    pulls: <Map<String, dynamic>>[
      <String, dynamic>{
        'number': 2,
        'title': 'Demo pull request',
        'state': 'open',
        'user': <String, dynamic>{'login': 'octocat'},
        'created_at': '2026-10-01T00:00:00Z',
        'body': 'Demo pull request body',
        'head': <String, dynamic>{'ref': 'feature'},
        'base': <String, dynamic>{'ref': 'main'},
      },
    ],
    gists: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'demo-gist-0001',
        'description': 'Demo gist',
        'public': true,
        'updated_at': '2026-10-01T00:00:00Z',
        'files': <String, dynamic>{
          'main.dart': <String, dynamic>{
            'filename': 'main.dart',
            'language': 'Dart',
            'content': 'void main() => print("demo");',
          },
        },
      },
    ],
    workflowRuns: <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 123456,
        'name': 'CI',
        'status': 'completed',
        'conclusion': 'success',
        'created_at': '2026-10-01T00:00:00Z',
        'html_url':
            'https://github.com/octocat/Hello-World/actions/runs/123456',
      },
    ],
    runId: 123456,
  );
}

/// 真实取数：所有网络异常都吞掉并记成「未取到」，绝不打印异常文本
/// （响应体可能回显令牌片段）；缺的数据由调用方标 skip + fallback。

/// 演示用启动报告（关于页需要）。
KernelReport fakeReport() => KernelReport(
      generatedAt: DateTime(2026, 10, 2),
      appVersion: '1.1.0',
      safeMode: false,
      bootSummary: 'Kernel boot complete (demo data)',
      stages: const <BootStage>[],
      moduleStates: const <String, String>{
        'kernel': 'ok',
        'base': 'ok',
        'domain': 'ok',
        'surface': 'ok',
      },
      moduleGraph: 'kernel → base → domain → surface',
      bridges: const <String>['base', 'domain', 'surface'],
      services: const <String>['gh.auth', 'gh.client', 'gh.api', 'ix.session'],
      trustWarnings: const <BootTrustWarning>[],
      logTail: const <KernelLogEntry>[],
    );

// 渲染与捕获
// ─────────────────────────────────────────────────────────────────────────────

Future<void> _noop() async {}

/// 全部 30 页（对照 lib/surface/pages/*.dart）→ 构造各自页面所需参数。
/// 需要参数的页在 [data] 缺数据时返回 null，调用方标 skip + TODO。
Widget? pageOf(
  String screen,
  SurfaceBridge bridge,
  KernelReport report,
  ScreenshotData data,
) {
  final GhRepo repo = data.repo;
  final String fullName =
      repo.fullName.isEmpty ? 'octocat/Hello-World' : repo.fullName;
  final String branch =
      repo.defaultBranch.isEmpty ? 'main' : repo.defaultBranch;
  final Map<String, dynamic> firstIssue =
      data.issues.isEmpty ? <String, dynamic>{} : data.issues.first;
  final Map<String, dynamic> firstPull =
      data.pulls.isEmpty ? <String, dynamic>{} : data.pulls.first;
  final Map<String, dynamic> firstRun =
      data.workflowRuns.isEmpty ? <String, dynamic>{} : data.workflowRuns.first;
  final String gistId =
      data.gists.isEmpty ? '' : '${data.gists.first['id'] ?? ''}';
  switch (screen) {
    case 'login':
      return LoginPage(surface: bridge, onLoggedIn: _noop);
    case 'home':
    case 'dashboard':
      return DashboardPage(surface: bridge);
    case 'repo':
      return RepoPage(surface: bridge, repo: repo);
    case 'settings':
      return SettingsPage(surface: bridge, report: report);
    case 'about':
      return AboutPage(report: report);
    // 30 页矩阵余下 25 页（含 search_page 的两页 / network_page）。
    case 'search':
      return DiscoverPage(surface: bridge);
    case 'search_results':
      return SearchResultsPage(surface: bridge, query: 'github', mode: 0);
    case 'notifications':
      return const NotificationsPage();
    case 'profile':
      return ProfilePage(surface: bridge, onAccountsChanged: _noop);
    case 'onboarding':
      return OnboardingPage(surface: bridge, onFinished: () {});
    case 'gists':
      return GistsPage(surface: bridge);
    case 'new_gist':
      return NewGistPage(surface: bridge);
    case 'drafts':
      return DraftsPage(surface: bridge);
    case 'download_manager':
      return DownloadManagerPage(surface: bridge);
    case 'legal_text':
      return LegalTextPage(surface: bridge);
    case 'new_repo':
      return NewRepoPage(surface: bridge);
    case 'network':
      return NetworkSettingsPage(
        surface: bridge,
        builder: (BuildContext context, OgLSettings value) => OgLSettingsGroup(
          children: <Widget>[
            Text(
                'DNS: ${value.dnsServerId} / 并发: ${value.downloadConnections}'),
          ],
        ),
      );
    case 'settings_section':
      return SettingsSectionPage(
        title: 'Settings Section',
        // 子页已改为「监听 + 构建回调」：截图用常量控制器即可。
        listenable: ValueNotifier<int>(0),
        buildSections: (BuildContext _) =>
            <Widget>[const Text('Section placeholder')],
      );
    case 'repo_tags':
      return RepoTagsPage(surface: bridge, fullName: fullName);
    case 'new_release':
      return NewReleasePage(
        surface: bridge,
        fullName: fullName,
        defaultBranch: branch,
      );
    case 'workflow_dispatch':
      return WorkflowDispatchPage(
        surface: bridge,
        fullName: fullName,
        defaultBranch: branch,
      );
    case 'new_issue':
      return NewIssuePage(surface: bridge, fullName: fullName);
    case 'gist_detail':
      if (data.missingFor(screen)) return null;
      return GistDetailPage(surface: bridge, gistId: gistId);
    case 'issue':
      if (data.missingFor(screen)) return null;
      return IssuePage(
        surface: bridge,
        fullName: fullName,
        issue: firstIssue,
      );
    case 'pull':
      if (data.missingFor(screen)) return null;
      return PullPage(
        surface: bridge,
        fullName: fullName,
        pull: firstPull,
        number: int.tryParse('${firstPull['number'] ?? 0}') ?? 1,
      );
    case 'commit':
      if (data.missingFor(screen)) return null;
      return CommitPage(
        surface: bridge,
        fullName: fullName,
        commit: data.commits.first,
      );
    case 'release_detail':
      if (data.missingFor(screen)) return null;
      return ReleaseDetailPage(
        surface: bridge,
        fullName: fullName,
        release: data.releases.first,
      );
    case 'action_run':
      if (data.missingFor(screen)) return null;
      return ActionRunPage(
        surface: bridge,
        fullName: fullName,
        run: firstRun,
      );
    case 'action_log':
      if (data.missingFor(screen)) return null;
      return ActionLogPage(
        surface: bridge,
        fullName: fullName,
        runId: data.runId,
      );
    case 'file_preview':
      return FilePreviewPage(
        surface: bridge,
        fullName: fullName,
        path: 'README.md',
        branch: branch,
        kind: OgLPreviewKind.unknown,
      );
    case 'code_editor':
      return CodeEditorPage(
        surface: bridge,
        fullName: fullName,
        path: 'README.md',
        initialText: '# OhGithubLost',
        baseSha: 'demo-base-sha',
        branch: branch,
      );
    default:
      return null;
  }
}

/// 渲染一屏并返回捕获锚点。
Future<GlobalKey> pumpScreen(
  WidgetTester tester, {
  required String screen,
  required SurfaceBridge bridge,
  required KernelReport report,
  required ScreenshotData data,
  required TargetPlatform platform,
  required Brightness brightness,
  required Size size,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  final GlobalKey key = GlobalKey();
  final ThemeData base = buildOgLTheme(brightness);
  final ThemeData theme = base.copyWith(
    platform: platform,
    textTheme: base.textTheme.apply(fontFamily: 'Roboto'),
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        // ★ Q5：大字号档（3.2×）必须在全页面矩阵里真正跑过一遍。
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: pageOf(screen, bridge, report, data)!,
      ),
    ),
  );
  // 让 initState 里的异步加载（假件网络/内存存储）完成。
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 40)),
  );
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 200));
  return key;
}

double pixelRatioFor(Size logical) => logical.width >= 1000 ? 1.0 : 2.0;

/// 捕获当前帧为 PNG 字节；给了 [writePath] 则落盘。返回字节数。
Future<int> capturePng(
  WidgetTester tester,
  GlobalKey key, {
  required Size logical,
  String? writePath,
}) async {
  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  int bytes = 0;
  await tester.runAsync(() async {
    final ui.Image image =
        await boundary.toImage(pixelRatio: pixelRatioFor(logical));
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final Uint8List png = data!.buffer.asUint8List();
    bytes = png.length;
    if (writePath != null) {
      final File file = File(writePath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(png);
    }
  });
  return bytes;
}

// ─────────────────────────────────────────────────────────────────────────────
// 测试入口
// ─────────────────────────────────────────────────────────────────────────────

/// 全部 30 页页面清单（lib/surface/pages/*.dart，含 search_page 的 2 页）。
/// 截图文件名直接取这里的页面名（保证与源码一一对应）。
const List<String> kAllScreens = <String>[
  'about',
  'action_log',
  'action_run',
  'code_editor',
  'commit',
  'dashboard',
  'download_manager',
  'drafts',
  'file_preview',
  'gist_detail',
  'gists',
  'issue',
  'legal_text',
  'login',
  'network',
  'new_gist',
  'new_issue',
  'new_release',
  'new_repo',
  'notifications',
  'onboarding',
  'profile',
  'pull',
  'release_detail',
  'repo',
  'repo_tags',
  'search',
  'search_results',
  'settings',
  'workflow_dispatch',
];

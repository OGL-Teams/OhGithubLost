/// L3 展示级 · 仓库页「代码」标签（目录列表 / README / 文件查看 / 导航）。
///
/// 从 `repo_page.dart` 的 `_CodeTab` 拆出：本文件只留 **widget + State 骨架 +
/// 列表 / README / 打开与导航**；文件写操作在 `repo_code_ops.dart`（[RepoCodeOps]），
/// 文件头 / 内联查看器 / README 面板 / 图片取法在 `repo_code_viewer.dart`。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../controller/feedback/clipboard_x.dart';
import '../../../controller/feedback/error_presenter.dart';
import '../../../controller/feedback/file_preview.dart';
import '../../../controller/feedback/link_opener.dart';
import '../../../controller/feedback/notifier.dart';
import '../../../controller/feedback/overlays.dart';
import '../../../controller/format/gh_format.dart';
import '../../../controller/state/paged_controller.dart';
import '../../../core/i18n/og_l_i18n.dart';
import '../../../surface_bridge.dart';
import '../../../types.dart';
import '../../../view/async/async_view.dart';
import '../../../view/async/progress_ring.dart';
import '../../../view/motion/animations.dart';
import '../../../view/refresh_indicator.dart';
import '../../../view/theme.dart';
import '../../../view/tokens/file_icons.dart';
import '../../../view/tokens/og_l_font.dart';
import '../../../view/tokens/og_l_icons.dart';
import '../../../view/tokens/og_l_radius.dart';
import '../../../view/tokens/og_l_space.dart';
import '../../../view/widgets/actions/scroll_aware_action.dart';
import '../../../view/widgets/anim/anim_preload.dart';
import '../../../view/widgets/content/readme_view.dart';
import '../../../view/widgets/editor/code_editor_field.dart';
import '../../../view/widgets/rows/og_l_list.dart';
import '../../../view/widgets/rows/og_l_md3_row.dart';
import '../../code_editor_page.dart';
import '../../file_preview_page.dart';
import '../repo_shared.dart';
import 'repo_code_ops.dart';
import 'repo_code_viewer.dart';

// ── 分级预加载（标签内 README 图片）───────────────────────────────────────
/// README 图片的**估算**内存：渲染侧把它压到 320 高，但解码出来的是原图，
/// 按截图量级估 512 KiB。
const int _kReadmeImageBytes = 512 * 1024;

/// **子层级**预登记的 README 图片张数。
///
/// 一篇 README 动辄几十张图：整篇登记会瞬间打满数量 / 内存额度，所以只取头两张。
const int _kReadmeImageLeads = 2;

/// 行入场错峰只给首屏前几行：其后（含长目录）`delay: null` = 静态上屏。
const int _kStaggerRows = 8;

/// README 图片地址的提取正则（形状与渲染层解析 `![alt](url "title")` 一致）。
final RegExp _kReadmeImageSource =
    RegExp(r'!\[[^\]]*\]\(([^)\s]*)(?:\s+"[^"]*")?\)');

// ─────────────────────────────────────────────────────────────────────────────
// 代码标签
// ─────────────────────────────────────────────────────────────────────────────

class RepoCodeTab extends StatefulWidget {
  const RepoCodeTab({
    required this.surface,
    required this.fullName,
    required this.branch,
    required this.canWrite,
    required this.repoPrivate,
    required this.path,
    required this.onPathChanged,
    required this.onInitialPathConsumed,
    this.initialPath,
    super.key,
  });

  final SurfaceBridge surface;
  final String fullName;
  final String branch;

  /// 仓库是否私有 —— 决定仓库文件的取法：私有只能走 API 带认证
  /// （raw 没有签名机制，交给代理等于送令牌）。
  final bool repoPrivate;

  /// 当前用户是否对该仓库有写权限（`permissions.push`，不允许降级猜测）。
  final bool canWrite;

  /// 当前目录（**由 `RepoPage` 持有**，标签页被销毁重建后不丢）。
  final String path;

  /// 目录变化回调（把新目录写回 `RepoPage`）。
  final ValueChanged<String> onPathChanged;

  /// 直达路径（代码搜索）已消费回调（只跳一次，不反复跳回）。
  final VoidCallback onInitialPathConsumed;

  final String? initialPath;

  @override
  State<RepoCodeTab> createState() => _RepoCodeTabState();
}

class _RepoCodeTabState extends State<RepoCodeTab> {
  /// 当前目录：由页面（[RepoPage]）持有 —— 标签页会随 `TabBarView`
  /// 销毁重建，目录必须活在页面级，切走再切回才不会回到根目录。
  String get _path => widget.path;
  late final PagedController<GhContent> _entries = PagedController<GhContent>(
    loader: _loadPage,
    cacheKey: _keyFor(''),
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );
  final TextEditingController _filter = TextEditingController();
  final TextEditingController _newPath = TextEditingController();

  /// 排序缓存：[PagedController] 复用**同一个 List 对象**（clear + addAll
  /// 原地改写），因此 `identical` 恒为真，单靠身份无法判断内容已变。
  /// 必须同时比较长度与首尾指纹，否则换目录后仍会显示上一目录的排序结果
  /// （典型表现：code 页「切目录不刷新 / 看起来是空的」）。
  List<GhContent>? _sortedCache;
  List<GhContent>? _sortedSource;
  int _sortedSourceLength = -1;
  Object? _sortedSourceFirst;
  Object? _sortedSourceLast;

  /// 缓存签名里的「文件夹优先」值：开关切换后必须重排（items 身份没变）。
  bool? _sortedCacheDirFirst;

  /// 目录排序视图（目录在前，其余按名称），带内容指纹缓存。
  List<GhContent> _sortedItems() {
    final List<GhContent> source = _entries.items;
    final bool dirFirstNow = widget.surface.settings.settings.foldersFirst;
    final int lengthNow = source.length;
    final Object? firstNow = source.isEmpty ? null : source.first;
    final Object? lastNow = source.isEmpty ? null : source.last;
    if (identical(_sortedSource, source) &&
        _sortedCache != null &&
        _sortedCacheDirFirst == dirFirstNow &&
        _sortedSourceLength == lengthNow &&
        identical(_sortedSourceFirst, firstNow) &&
        identical(_sortedSourceLast, lastNow)) {
      return _sortedCache!;
    }
    // 「文件夹优先」是**真实开关**：此前排序无条件把目录排在前面，
    // 设置里的 foldersFirst 存了却从没被读——关掉它没有任何效果。
    final List<GhContent> sorted = List<GhContent>.of(source)
      ..sort((GhContent a, GhContent b) {
        if (dirFirstNow && a.isDirectory != b.isDirectory) {
          return a.isDirectory ? -1 : 1;
        }
        return ghPathName(a.path)
            .toLowerCase()
            .compareTo(ghPathName(b.path).toLowerCase());
      });
    _sortedSource = source;
    _sortedCache = sorted;
    _sortedCacheDirFirst = dirFirstNow;
    _sortedSourceLength = lengthNow;
    _sortedSourceFirst = firstNow;
    _sortedSourceLast = lastNow;
    return sorted;
  }

  /// 文件列表滚动位置：`ScrollAwareAction` 读它判定「收边 / 弹回 / 近底部」。
  final ScrollController _scroll = ScrollController();

  GhContent? _file;
  bool _busy = false;

  /// 写操作进行中的状态行（列表顶部显示；空串 = 不显示）。
  ///
  /// 由 [RepoFileService] 的进度回调 [RepoCodeOps.onRepoProgress] 更新；只在
  /// [_busy] 为真且非空时渲染（见 [build]）。
  String _operationStatus = '';
  String? _readme;
  bool _readmeTried = false;

  /// 目录列表"是否强制回源"（下拉刷新 / 写操作后置真；平时走缓存）。
  bool _forceList = false;

  String _keyFor(String path) =>
      'code:${widget.fullName}:${widget.branch}:$path';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_bootstrap()));
  }

  @override
  void dispose() {
    _entries.dispose();
    _filter.dispose();
    _newPath.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (!mounted) {
      return;
    }
    final String? initial = widget.initialPath;
    if (initial != null && initial.isNotEmpty) {
      // 直达路径只消费一次（否则每次标签页重建都会跳回初始文件）。
      widget.onInitialPathConsumed();
      final bool ok = await _openPath(initial);
      // ★ 3批C P1-3：直达路径未命中时不能停在「目录为空」死胡同。
      if (!ok && mounted && _entries.items.isEmpty && !_entries.loading) {
        _entries.cacheKey = _keyFor('');
        await _entries.refresh();
      }
      return;
    }
    if (widget.path.isNotEmpty) {
      // 标签页被切走后重建：回到页面持有的目录（不重置到根目录），
      // 快照键跟随目录，避免拿到"上一个目录"的快照。
      _entries.cacheKey = _keyFor(widget.path);
      await _entries.refresh();
      return;
    }
    await _entries.refresh();
    unawaited(_loadReadme());
  }

  /// 目录内容一次性返回（Contents API 不分页），因此第 2 页起即结束。
  ///
  /// 缓存交给底座：默认走缓存（目录 TTL 1 分钟），仅下拉刷新 / 写操作后
  /// （[_forceList]）才强制回源——此前这里恒为 `true`，导致缓存永不命中、
  /// 每次切目录 / 切标签都重新下载。
  Future<List<GhContent>> _loadPage(int page) async {
    if (page > 1) {
      return const <GhContent>[];
    }
    final bool force = _forceList;
    _forceList = false;
    return widget.surface.domain.api.listDirectory(
      widget.fullName,
      _path,
      branch: widget.branch,
      refresh: force,
    );
  }

  /// 重新拉取当前目录（[force] 为真时绕过 HTTP 缓存）。
  Future<void> _reload({bool force = true}) async {
    _forceList = force;
    await _entries.refresh();
  }

  /// 统一提示入口（Phase 5 后半收敛）：**提示长什么样、什么语气只有一处定义**
  /// （见 [OgLNotifier]）—— 本页不再自造 SnackBar。
  ///
  /// 语气分工：[OgLNotifier.success] 操作已生效 / [OgLNotifier.info] 普通说明 /
  /// [OgLNotifier.warning] 失败与"被拦下"（权限不足、目标不存在、写回失败…）。
  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

  /// 媒体取法上下文（README 图片参数 / 图片字节 / raw 直链）。
  RepoCodeMedia get _media => RepoCodeMedia(
        surface: widget.surface,
        fullName: widget.fullName,
        branch: widget.branch,
        repoPrivate: widget.repoPrivate,
      );

  /// 文件操作集合（新建 / 删除 / 重命名 / 下载 / 详情 / 长按菜单）。
  ///
  /// 每次访问新建一个轻薄实例，回调直接读当前 State，故 `widget.*` 变化
  /// （权限 / 分支 / 是否私有）立即生效。
  RepoCodeOps get _ops => RepoCodeOps(
        surface: widget.surface,
        fullName: widget.fullName,
        branch: widget.branch,
        repoPrivate: widget.repoPrivate,
        canWrite: widget.canWrite,
        contextNow: () => mounted ? context : null,
        mountedNow: () => mounted,
        notifierNow: () => mounted ? _notifier : null,
        entriesNow: () => _entries.items,
        dirNow: () => _path,
        isBusyNow: () => _busy,
        setOpState: (bool busy, String status) {
          if (!mounted) {
            return;
          }
          setState(() {
            _busy = busy;
            _operationStatus = status;
          });
        },
        setStatus: (String status) {
          if (!mounted) {
            return;
          }
          setState(() => _operationStatus = status);
        },
        clearFileIf: (String path) {
          // ★ audit15 b1c #22：删除**目录**时传进来的是目录路径（`a`），而打开
          //   的文件路径是 `a/b.md` —— 此前用 `==` 判，永远不匹配，删完目录后
          //   查看器里还留着已被删的文件。这里同时认「就是它」与「在它下面」。
          final String? open = _file?.path;
          if (open == null) {
            return;
          }
          final String prefix = path.endsWith('/') ? path : '$path/';
          if (open == path || open.startsWith(prefix)) {
            setState(() => _file = null);
          }
        },
        reload: _reload,
        rawUrlOf: _rawUrlOf,
        onShowOpenWith: _showOpenWith,
        newPath: _newPath,
      );

  Future<void> _loadReadme() async {
    if (_readmeTried) {
      return;
    }
    _readmeTried = true;
    try {
      final String? text = await widget.surface.domain.api
          .readme(widget.fullName, branch: widget.branch);
      if (mounted) {
        setState(() => _readme = text);
      }
      if (mounted && text != null && text.isNotEmpty) {
        // README 正文到手才知道里面有哪些图 —— 于是就在这里做**子层级**登记。
        unawaited(_preloadReadmeImages(text));
      }
    } catch (_) {
      // README 缺失不是错误。
    }
  }

  /// **子层级**预登记：README 面板（`ExpansionTile`，**展开前不构建**子项）里的
  /// 头几张图。
  ///
  /// 为什么按 [OgLAnimPreloadKind.childLevel] 登记：这块内容要用户点开 README 才
  /// 出现 —— 正是库文档里"即将展开的**子层级**"的口径（**仅档位 3** 准入；
  /// 档位 1 / 2 会被策略表拒收，不在这里判档位）。
  ///
  /// 只登记**渲染路径真的会走 `Image.network` 的地址**：
  /// - 第三方绝对地址（`https://…`）本来就直连；
  /// - 仓库内相对路径**只有在加速通道给出代理前缀时**才走 `raw + 代理`
  ///  （见 [RepoCodeMedia.readmeImagePlan]）；否则渲染层退回"API 取字节"（`Image.memory`），
  ///   那条路预加载**命中不了** —— 登记它只是白花钱，所以这里跳过。
  Future<void> _preloadReadmeImages(String markdown) async {
    final List<String> sources = _readmeImageSources(markdown);
    if (sources.isEmpty) {
      return;
    }
    // 与渲染层**同一套**取法参数（基址 / 代理前缀 / 认证头）。
    final RepoReadmeImagePlan plan = _media.readmeImagePlan('');
    final String proxy = plan.proxy ?? '';
    final Uri? base = plan.base;
    Map<String, String> headers = const <String, String>{};
    final Future<Map<String, String>>? headerFuture = plan.headers;
    if (headerFuture != null) {
      try {
        headers = await headerFuture;
      } catch (_) {
        headers = const <String, String>{};
      }
    }
    if (!mounted) {
      // 页面已经离开：不为"人已经走了"的页面占额度。
      return;
    }
    bool registered = false;
    int taken = 0;
    for (final String src in sources) {
      if (taken >= _kReadmeImageLeads) {
        break;
      }
      final Uri? direct = Uri.tryParse(src);
      Uri? url;
      if (direct != null && direct.hasScheme) {
        url = resolveReadmeImageUri(src);
      } else if (proxy.isNotEmpty) {
        final Uri? raw = resolveReadmeImageUri(src, base: base);
        if (raw != null) {
          url = Uri.parse('$proxy$raw');
        }
      }
      if (url == null) {
        continue;
      }
      taken++;
      registered = OgLAnimPreload.register(
            OgLAnimPreloadJob.image(
              // 幂等键 = 真正要取的那张图：同一个地址（同一资源）只会登记一次。
              id: 'readme-img:${widget.fullName}:$url',
              group: repoPreloadGroupOf(widget.fullName),
              kind: OgLAnimPreloadKind.childLevel,
              image: NetworkImage(
                url.toString(),
                // 与渲染层同一口径：**空 map 等同不带任何头**，空就传 null
                //（`NetworkImage` 的相等性含 headers —— 传空 map 会变成另一个
                //  缓存条目，等于白解一遍）。
                headers: headers.isEmpty ? null : headers,
              ),
              weightBytes: _kReadmeImageBytes,
            ),
          ) ||
          registered;
    }
    if (registered) {
      OgLAnimPreload.schedule();
    }
  }

  /// 从 README 原文里取头几个图片地址。
  ///
  /// 先跑一次与渲染层**完全相同**的净化 [simplifyReadme]：HTML `<img>` 会被规范成
  /// Markdown 图、**徽章行整行删除**（shields.io 之类的装饰图不该占预加载额度）、
  /// 超长按行截断 —— 于是这里取到的地址就是渲染层真会加载的那些。
  List<String> _readmeImageSources(String markdown) {
    final List<String> out = <String>[];
    for (final RegExpMatch match
        in _kReadmeImageSource.allMatches(simplifyReadme(markdown))) {
      final String src = (match.group(1) ?? '').trim();
      if (src.isEmpty || out.contains(src)) {
        continue;
      }
      out.add(src);
      // 多取几个候选：头几个可能落在"API 取字节"那条路上（见上文的跳过规则）。
      if (out.length >= _kReadmeImageLeads * 2) {
        break;
      }
    }
    return out;
  }

  /// 页面级路径变化（目录导航 / 搜索直达文件回写父目录）后的统一处理。
  ///
  /// 此前把「改 cacheKey + refresh」写在 `_goTo` 里，而此时 `widget.path`
  /// 还是旧值 → 「新键拉旧目录」的竞态快照。现在在 didUpdateWidget 里做
  /// （此时 widget.path 已是新值），`_loadPage` 读到的路径与 cacheKey 一致。
  @override
  void didUpdateWidget(covariant RepoCodeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _entries.cacheKey = _keyFor(widget.path);
      unawaited(_entries.refresh());
      if (widget.path.isEmpty) {
        _readmeTried = false;
        unawaited(_loadReadme());
      }
    }
  }

  Future<void> _goTo(String path) async {
    // ★ 4A P2-6：换目录时清掉目录筛选词，否则新目录被旧关键词筛成「无匹配」。
    if (path != widget.path) {
      _filter.clear();
    }
    setState(() => _file = null);
    if (path == widget.path) {
      // 同一目录（例如重复点当前目录）：didUpdateWidget 不会触发，这里自己刷。
      _entries.cacheKey = _keyFor(path);
      await _entries.refresh();
      return;
    }
    // 目录写回页面（标签页重建后仍是这个目录）；刷新由 didUpdateWidget 统一做。
    widget.onPathChanged(path);
  }

  Future<bool> _openPath(String path) async {
    if (!mounted || _busy) {
      return false;
    }
    setState(() => _busy = true);
    var ok = false;
    try {
      // 走缓存（30 秒 TTL）：同一文件短时间内重复打开不再回源。
      final GhContent? content = await widget.surface.domain.api.content(
        widget.fullName,
        path,
        branch: widget.branch,
      );
      if (!mounted) {
        return false;
      }
      if (content == null) {
        _notifier.warning(repoT('pathNotFound', {'path': path}));
        return false;
      }
      ok = true;
      if (content.isDirectory) {
        await _goTo(content.path);
      } else {
        setState(() => _file = content);
        // P2：打开**文件**也把其父目录写回页面级路径——
        // 此前只有目录才写回：从搜索直达 `a/b/c.dart` 后切到别的标签再回来，
        // `_codePath` 仍是空串，用户被丢回仓库根目录（路径"割裂"）。
        final String parent = repoCodeDirOf(content.path);
        if (parent != widget.path) {
          // 父目录变了 → didUpdateWidget 会刷新目录列表。
          widget.onPathChanged(parent);
        } else if (_entries.items.isEmpty && !_entries.loading) {
          // 父目录没变（如搜索直达根目录文件）：目录列表从未加载过，
          // 现在补一次——否则按返回会显示「目录为空」。
          _entries.cacheKey = _keyFor(parent);
          unawaited(_entries.refresh());
        }
      }
    } catch (error) {
      if (mounted) {
        _notifier.warning(repoT('readFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    return ok;
  }

  /// 点击文件的**默认行为**。
  ///
  /// 位图与音频「当文本看」毫无意义（二进制是乱码），所以直接进预览；
  /// SVG / XML / 其它文本仍走既有的内联查看 —— 源码本身是有意义的内容，
  /// 想渲染的话从「打开方式」里选。
  void _openEntryDefault(GhContent entry) {
    final OgLPreviewKind kind = ogLPreviewKindOf(entry.path);
    if (ogLPreviewFirst(kind)) {
      unawaited(_openPreview(entry, kind));
      return;
    }
    unawaited(_openFile(entry));
  }

  /// 打开预览页。
  Future<void> _openPreview(GhContent entry, OgLPreviewKind kind) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (BuildContext context) => FilePreviewPage(
          surface: widget.surface,
          fullName: widget.fullName,
          path: entry.path,
          branch: widget.branch,
          kind: kind,
          repoPrivate: widget.repoPrivate,
          size: entry.size,
        ),
      ));

  /// 「打开方式」：同一份文件在不同场景下要用不同方式看。
  ///
  /// 默认项排在最前并标出 —— 图片默认就是渲染出来看，SVG 默认看源码。
  Future<void> _showOpenWith(GhContent entry) async {
    final OgLPreviewKind kind = ogLPreviewKindOf(entry.path);
    await ogLShowSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            OgLMd3Row(
              leading: const Icon(OgLIcons.openExternal),
              title: OgLI18n.instance.t('common', 'openWith'),
              subtitle: ghPathName(entry.path),
            ),
            const Divider(height: 1, thickness: 1),
            // ① 内置预览（默认项）
            OgLMd3Row(
              leading: Icon(
                ogLCanRenderInline(kind)
                    ? OgLIcons.imageOutlined
                    : OgLIcons.previewOutlined,
              ),
              title: OgLI18n.instance.t('common', ogLPreviewKindKey(kind)),
              trailing: Chip(label: Text(repoT('defaultAction'))),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_openPreview(entry, kind));
              },
            ),
            // ② 编辑器：**仅文本类**可进。位图 / 音频等二进制按文本解码
            //（`allowMalformed`）会产出乱码，保存后就是"用乱码覆盖原文件" ——
            // 这是数据损坏路径，必须拦在入口。
            OgLMd3Row(
              // ★ 审计 b3a #1：文本可编辑性按**扩展名白名单**判定（`unknown`
              //   里的 .zip/.pdf 等二进制不得进编辑器 —— 保存会用乱码覆盖原文件）。
              enabled: ogLCanEditAsText(kind, path: entry.path),
              leading: const Icon(OgLIcons.editOutlined),
              title: OgLI18n.instance.t('common', 'openInEditor'),
              subtitle: ogLCanEditAsText(kind, path: entry.path)
                  ? null
                  : repoT('binaryNoEdit'),
              onTap: ogLCanEditAsText(kind, path: entry.path)
                  ? () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_openEditor(entry));
                    }
                  : null,
            ),
            // ③ 浏览器
            OgLMd3Row(
              leading: const Icon(OgLIcons.public),
              title: repoT('openInBrowser'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _openFileInBrowser(entry);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFile(GhContent entry) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      // 走缓存（30 秒 TTL）。
      final GhContent? content = await widget.surface.domain.api.content(
        widget.fullName,
        entry.path,
        branch: widget.branch,
      );
      if (!mounted) {
        return;
      }
      if (content == null) {
        _notifier.warning(repoT('readFailedFileGone'));
        return;
      }
      setState(() => _file = content);
    } catch (error) {
      if (mounted) {
        _notifier.warning(repoT('readFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openEditor(GhContent file) async {
    if (_busy) {
      return;
    }
    // ★ 审计 b2c #25（v28.13，P0）：此前 `_busy = true` 不 setState，
    //   早退分支只改字段不触重建 → build 里 `_busy && _operationStatus.isEmpty`
    //   仍按旧值渲染全屏 CircularProgressIndicator，code tab 永久转圈。
    //   改为：进入/退出都用 setState，并在 finally 兜底复位。
    setState(() {
      _busy = true;
      _operationStatus = '';
    });
    GhContent? latest;
    try {
      latest = await widget.surface.domain.api.content(
        widget.fullName,
        file.path,
        branch: widget.branch,
        refresh: true,
      );
    } catch (error) {
      if (mounted) {
        // ★ 4A P1-4：编辑前的回源此前没有 try/catch（unawaited 调用点），
        //   断网/限流时点「编辑」什么都没发生，异常也不留痕。
        _notifier.warning(repoT('readFailed', {'error': ogLUserError(error)}));
      }
      return;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    if (!mounted) return;
    final String? latestText = latest?.text;
    if (latest == null ||
        latest.isDirectory ||
        latest.isTooLarge ||
        latestText == null) {
      _notifier.warning(repoT('readFailedEditor'));
      return;
    }
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => CodeEditorPage(
          surface: widget.surface,
          fullName: widget.fullName,
          path: file.path,
          initialText: latestText,
          baseSha: latest!.sha,
          branch: widget.branch,
          repoPrivate: widget.repoPrivate,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _refreshFile(file.path);
      await _reload();
    }
  }

  Future<void> _refreshFile(String path) async {
    try {
      // 刚从编辑器写回：必须回源（写路径已失效本地缓存，这里是双保险）。
      final GhContent? fresh = await widget.surface.domain.api.content(
        widget.fullName,
        path,
        branch: widget.branch,
        refresh: true,
      );
      if (mounted && fresh != null) {
        setState(() => _file = fresh);
      }
    } catch (_) {
      // 刷新失败不阻塞（旧内容仍在）。
    }
  }

  Widget _breadcrumb(BuildContext context) {
    final List<String> parts =
        _path.split('/').where((String p) => p.isNotEmpty).toList();
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding:
          const EdgeInsets.fromLTRB(OgLSpace.md, OgLSpace.sm, OgLSpace.md, 0),
      child: Row(
        children: <Widget>[
          TextButton(onPressed: () => _goTo(''), child: Text(repoT('rootDir'))),
          for (int i = 0; i < parts.length; i++) ...<Widget>[
            Icon(OgLIcons.chevronRight,
                size: OgLIconSize.sm, color: scheme.outline),
            TextButton(
              onPressed: i == parts.length - 1
                  ? null
                  : () => _goTo(parts.sublist(0, i + 1).join('/')),
              child: Text(parts[i]),
            ),
          ],
        ],
      ),
    );
  }

  /// README / Markdown 里图片的**仓库内相对路径** → 字节。
  ///
  /// 走 **GitHub Contents API**（同一套 DoH / 镜像传输层），
  /// 因此不碰 `raw.githubusercontent.com`，避开 DNS 污染。

  /// 仓库文件的 **raw 直链**（仅用于**展示**：详情弹窗里的"直链"、内联图片兜底）。
  ///
  /// ⚠️ 它**不是**下载用的地址：私有仓库的 raw 直链取不到内容（必须带令牌），
  /// 真正的下载取法一律走 [SurfaceBridge.planRepoFileDownload]（见 [RepoCodeMedia.rawUrlOf]）。
  String? _rawUrlOf(GhContent entry) => _media.rawUrlOf(entry);

  /// README 面板（展开前不构建子项）。
  Widget _readmeTile() => repoCodeReadmeTile(
        context: context,
        markdown: _readme ?? '',
        media: _media,
      );

  /// 文件顶栏（返回 / 路径 / 编辑 / 更多菜单）。
  Widget _buildFileHeader(GhContent file) => repoCodeFileHeader(
        context: context,
        file: file,
        canWrite: widget.canWrite,
        onBack: () => setState(() => _file = null),
        onEdit: (GhContent target) => unawaited(_openEditor(target)),
        onCopyPath: _copyPath,
        onDelete: (GhContent target) => unawaited(_ops.deleteEntry(target)),
        onOpenInBrowser: _openFileInBrowser,
      );

  Future<void> _copyPath(String path) async {
    await ogLCopyText(path, tag: '路径');
    if (mounted) {
      _notifier.success(repoT('pathCopied'));
    }
  }

  void _openFileInBrowser(GhContent file) {
    final String? url = file.htmlUrl;
    if (url == null || url.isEmpty) {
      _notifier.warning(repoT('noOpenLink'));
      return;
    }
    unawaited(openLinkOrCopy(context, url, tag: repoT('file')));
  }

  /// 文件内联查看器（图片 / 过大 / 无文本 / Markdown / 代码）。
  Widget _buildViewer(
          GhContent file, TextStyle codeStyle, OgLCodeTheme theme) =>
      repoCodeFileViewer(
        context: context,
        file: file,
        codeStyle: codeStyle,
        theme: theme,
        media: _media,
        onOpenInBrowser: _openFileInBrowser,
      );

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final GhContent? file = _file;
    // ★ v30 批5-C（AC-16）：忙态 / 文件查看 / 目录列表三态走统一淡入切换。
    //   此前 `_busy` 直接把整区（含筛选框 / FAB）换成环形指示器再整片重建。
    final bool busy = _busy && _operationStatus.isEmpty;
    final Widget content = busy
        // 其余忙态（打开文件 / 新建）没有可读进度：维持转圈；
        // 带进度状态的写操作在下方列表顶部显示状态行，不遮住内容。
        ? const Center(child: OgLProgressRing())
        : file != null
            ? _fileBody(file, theme)
            : _browserBody(context, theme);
    if (!OgLAnim.enabled(context)) {
      return content;
    }
    return OgLSurfaceSwitch(
      child: KeyedSubtree(
        key: ValueKey<String>(busy ? 'busy' : (file != null ? 'file' : 'dir')),
        child: content,
      ),
    );
  }

  /// 文件内联查看（文件头 + 查看器）。
  Widget _fileBody(GhContent file, ThemeData theme) => Column(
        children: <Widget>[
          _buildFileHeader(file),
          Expanded(
            child: _buildViewer(
              file,
              const TextStyle(
                  fontFamily: kOglMonoFamily, fontSize: OgLFont.monoMd),
              OgLCodeTheme.fromScheme(theme.colorScheme),
            ),
          ),
        ],
      );

  /// 目录浏览（面包屑 + 筛选 + 列表 + 新建 FAB）。
  Widget _browserBody(BuildContext context, ThemeData theme) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      // 「新建文件 / 目录」悬浮按钮：下滑收边（只露 1/4，点击弹出）、上滑弹回、近底部收起。
      floatingActionButton: widget.canWrite
          ? ScrollAwareAction(
              controller: _scroll,
              child: FloatingActionButton.extended(
                onPressed: _ops.createFile,
                icon: const Icon(OgLIcons.add),
                label: Text(repoT('newFileOrDir')),
              ),
            )
          : null,
      body: Column(
        children: <Widget>[
          // 写操作进行中：列表顶部摊开进度状态（`_operationStatus`）。
          if (_busy && _operationStatus.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.md, OgLSpace.sm, OgLSpace.md, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  _operationStatus,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          if (_path.isNotEmpty) _breadcrumb(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.sm, OgLSpace.lg, OgLSpace.xxs),
            child: TextFormField(
              controller: _filter,
              onChanged: (String value) => setState(() {}),
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: repoT('filterCurrentDir'),
                prefixIcon: const Icon(OgLIcons.search, size: OgLIconSize.sm),
                isDense: true,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHigh,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: OgLSpace.md,
                  vertical: OgLSpace.md,
                ),
                border: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide(
                    color: theme.colorScheme.primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _entries,
              builder: (BuildContext context, Widget? _) {
                final String q = _filter.text.trim().toLowerCase();
                // 排序结果按列表身份缓存：过滤框每敲一个字符只重跑过滤，
                // 不再对整目录做 O(n log n) 拷贝 + 排序（大目录逐字卡顿）。
                final List<GhContent> sorted = _sortedItems();
                final List<GhContent> shown = q.isEmpty
                    ? sorted
                    : sorted
                        .where((GhContent e) =>
                            ghPathName(e.path).toLowerCase().contains(q))
                        .toList();
                if (_entries.items.isEmpty && _entries.loading) {
                  // 批 1b：目录列表加载骨架化。
                  return const Align(
                    alignment: Alignment.topCenter,
                    // 真实行 = OgLListRow（音调图标 40 + 等宽标题 + 大小副标题）。
                    child: OgLAsyncSkeleton(rows: 4, showLeading: true),
                  );
                }
                if (_entries.items.isEmpty && _entries.error != null) {
                  return OgLAsyncErrorPane(
                    message: _entries.error!,
                    onRetry: _entries.refresh,
                  );
                }
                if (sorted.isEmpty) {
                  return OgLAsyncEmptyPane(
                    icon: OgLIcons.folderOpen,
                    text: repoT('dirEmpty'),
                    action: widget.canWrite
                        ? FilledButton.tonal(
                            onPressed: _ops.createFile,
                            child: Text(repoT('newFile')))
                        : null,
                  );
                }
                return OgLRefreshIndicator(
                  onRefresh: () => _reload(),
                  child: CustomScrollView(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: <Widget>[
                      // 头部（常量级）：父目录 / README / 空态提示。
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (_path.isNotEmpty)
                              OgLMd3Row(
                                leading: const Icon(OgLIcons.arrowUpward),
                                title: repoT('parentDir'),
                                onTap: () {
                                  final int cut = _path.lastIndexOf('/');
                                  unawaited(_goTo(
                                      cut <= 0 ? '' : _path.substring(0, cut)));
                                },
                              ),
                            if (_path.isEmpty) _readmeTile(),
                            if (shown.isEmpty)
                              Padding(
                                padding: EdgeInsets.all(OgLSpace.xl),
                                child: Center(
                                    child: Text(repoT('noMatchingEntries'))),
                              )
                          ],
                        ),
                      ),
                      // 数据行：按需构建（长目录不再一次性构建）。
                      SliverList.builder(
                        itemCount: shown.length,
                        itemBuilder: (BuildContext context, int index) {
                          final GhContent entry = shown[index];
                          final OgLFileVisual visual = ogLFileVisualFor(
                            entry.path,
                            isDirectory: entry.isDirectory,
                          );
                          return OgLReveal(
                            // ★ AC-19：只有首屏前几行错峰（目录长列表其余静态上屏）。
                            delay: index < _kStaggerRows
                                ? OgLAnim.staggerOf(context, index)
                                : null,
                            allowBlur: index < 6,
                            child: OgLListRow(
                              leading: OgLTonalIcon(
                                visual.icon,
                                color: visual.color,
                              ),
                              title: ghPathName(entry.path),
                              titleMono: true,
                              subtitle: entry.isDirectory
                                  ? null
                                  : ghSizeText(entry.size),
                              trailing: entry.isDirectory
                                  ? Icon(
                                      OgLIcons.chevronRight,
                                      size: OgLIconSize.sm,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    )
                                  : null,
                              onTap: () {
                                if (entry.isDirectory) {
                                  unawaited(_goTo(entry.path));
                                } else {
                                  _openEntryDefault(entry);
                                }
                              },
                              onLongPress: () =>
                                  unawaited(_ops.showEntryMenu(entry)),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

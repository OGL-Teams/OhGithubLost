/// L3 展示级 · 通知中心（运行事件与错误）。
///
/// 汇总应用运行期的事件：成功结果、告警与错误。
/// 数据来自 [OgLAppLog]（同时落盘），可展开看**完整详情**、标记已读、复制单条。
///
/// R1 修复：此前条目只能看到一行被截断的摘要，也没有"已读"概念。
/// 现在：
/// - 点击条目 → 展开完整详情（时间 / 区域 / 正文）；
/// - 未读条目标题加粗，行尾提供"标记已读"；
/// - 顶栏提供"全部已读"与"重置通知中心"（清空内存条目，不动磁盘日志）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/notice_center.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/anim/anim_preload.dart';
import '../view/widgets/rows/discover_rows.dart';
import '../view/widgets/rows/og_l_list.dart';
import './github_notifications_page.dart';

/// 取 `notifications_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'notifications_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// ★ v29 P0（V2-13/V2-14）：通知中心的 `area` / `message` 来自**开发者日志**
/// （写入侧按 i18n 政策保留中文，属合法日志上下文），但它们是**上屏标签** ——
/// 英文界面下会把中文糊上去，缺 CJK 字形的环境还会变豆腐块。显示侧因此判一次
/// 「能不能本地化」：认识的映射到**既有**键（不新增键），其余含 CJK 的不上屏。
final RegExp _kCjk = RegExp('[\u4e00-\u9fff]');

/// 已知日志区域名 → 既有 i18n `(分片, 键)`（表里的中文是**写入侧区域名**，
/// 只在显示侧做匹配用、不是界面文案；写错/新增的中文区域名不在表里 → 不上屏）。
const Map<String, (String, String)> _kAreaKeys = <String, (String, String)>{
  // i18n-allow: 日志区域名（写入侧中文，仅匹配用）
  '发现': ('search_page', 'discover'),
  '登录': ('login', 'title'),
  '网络': ('settings', 'network'),
  // i18n-allow: 日志区域名（写入侧中文，仅匹配用）
  '工作流': ('workflow_dispatch_page', 'title'),
  '星标名录': ('repo', 'starred'),
  '启动': ('about_page', 'bootDiagnostics'),
  // i18n-allow: 日志区域名（写入侧中文，仅匹配用）
  '加载': ('common', 'loading'),
};

/// 区域名 → 界面标签（`null` = 这个区域名不宜直接上屏，调用方省略它）。
String? _areaLabel(String area) {
  final OgLI18n i18n = OgLI18n.instance;
  final (String, String)? key = _kAreaKeys[area];
  if (key != null) {
    final String label = i18n.t(key.$1, key.$2);
    if (label.isNotEmpty && label != key.$2) {
      return label;
    }
  }
  // 未登记的区域名：ASCII（已是可见语言或技术名，如 "OAuth" / "Sign In"）原样；
  // 含 CJK 的一律不上屏（没把握就别把看不懂的字糊到英文界面上）。
  return _kCjk.hasMatch(area) ? null : area;
}

/// 条目上屏标题：含 CJK 的开发者日志正文不当标题（★ V2-13）—— 回落成已本地化的
/// 区域名，区域名也没有时用页面标题；原始正文仍在展开详情与复制内容里。
String _entryTitle(OgLAppLogEntry entry) {
  if (!_kCjk.hasMatch(entry.message)) {
    return entry.message;
  }
  return _areaLabel(entry.area) ?? _t('title');
}

// ── 分级预加载（页面级登记）─────────────────────────────────────────────
// 本页是**push 出来的路由**（首页右上角铃铛），因此作用域用 `route:<id>`，
// 由 push 方（`dashboard_page`）用同名的 `OgLAnimPreloadBoundary` 包起来：
// pop 即整组取消、归还额度。

/// 本页的路由作用域。
///
/// ★ 跨文件约定：`dashboard_page._openNotifications` 用的是**同一条**字符串 ——
/// 只有逐字一致，父子两层才是同一个作用域。
const String _kPreloadGroup = 'route:notifications';

/// 字形预热的**估算**内存（三个段落对象，量级很小）。
const int _kGlyphBytes = 32 * 1024;

/// 本页列表行要画的三枚级别图标（与 `_iconOf` 一一对应）。
const List<IconData> _kSeverityIcons = <IconData>[
  OgLIcons.errorOutline,
  OgLIcons.warningAmberRounded,
  OgLIcons.checkCircleOutline,
];

/// 预热级别图标的字形（MaterialIcons 的某个字形**首次**排版时要装配字体 / 走一次
/// shaping）。
///
/// 本页**没有任何网络图片**（列表 = 纯文本 + 图标），字形是这页唯一属于它自己的
/// 一次性成本 —— 收益有限（字体多半已被壳层图标装好），所以只登记一条、权重按实际
/// 量级给（32 KiB），不去占别的页面的额度。
///
/// `TextPainter` 只碰 `dart:ui` 段落：**不持有 context / Element**，因此符合
/// 库文档对 `task` 类预加载的要求（"回调里不要持有 `BuildContext`"）。
void _warmSeverityGlyphs() {
  for (final IconData icon in _kSeverityIcons) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: OgLIconSize.lg,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.dispose();
  }
}

/// 通知中心页。
class NotificationsPage extends StatefulWidget {
  /// 创建页面。
  ///
  /// [surface] 为 null 时只显示「运行日志」一段（截图/无桥场景）。
  const NotificationsPage({this.surface, super.key});

  /// 表面桥（「站内通知」一段需要它拉 GitHub 通知）。
  final SurfaceBridge? surface;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  /// 过滤：0 全部 / 1 告警 / 2 错误。
  int _filter = 0;

  /// 顶部分段：0 运行日志（本机）/ 1 站内通知（GitHub）。
  int _tab = 0;

  /// 已展开详情的条目（按标识去重）。
  final Set<String> _expanded = <String>{};

  /// 事件搜索词（匹配正文 / 区域）。
  final TextEditingController _search = TextEditingController();

  /// 区域筛选（`null` = 全部）。
  String? _areaFilter;

  /// 列表入场「只播一次」账本（★ v29 B10 批2-A · P1-10）：切段 / 切筛选会带新
  /// Key 重建子树（`OgLReveal` 的"已播"标记清零），不设账本就会整表重播错峰入场。
  bool _entranceDone = false;

  void _onSearchChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _search.removeListener(_onSearchChanged);
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearchChanged);
    // 分级预加载：本页登记的唯一一项是 `currentPage`（档位 ≥1 准入）。
    // 档位 0 / 系统"减少动效"时策略表直接拒收 —— 这里不需要判断档位。
    if (OgLAnimPreload.register(
      OgLAnimPreloadJob.task(
        id: 'notifications:severity-glyphs',
        group: _kPreloadGroup,
        kind: OgLAnimPreloadKind.currentPage,
        weightBytes: _kGlyphBytes,
        run: _warmSeverityGlyphs,
      ),
    )) {
      OgLAnimPreload.schedule();
    }
  }

  static String _idOf(OgLAppLogEntry entry) =>
      '${entry.at.microsecondsSinceEpoch}|${entry.area}|${entry.message}';

  static String _fmt(DateTime time) {
    final DateTime t = time.toLocal();
    final DateTime now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final String hms = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return hms;
    }
    return '${two(t.month)}-${two(t.day)} $hms';
  }

  bool _match(OgLAppLogEntry entry) {
    final String q = _search.text.trim().toLowerCase();
    if (q.isNotEmpty &&
        !entry.message.toLowerCase().contains(q) &&
        !entry.area.toLowerCase().contains(q)) {
      return false;
    }
    if (_areaFilter != null && entry.area != _areaFilter) {
      return false;
    }
    switch (_filter) {
      case 1: // 仅未读
        return !OgLAppLog.instance.isRead(entry);
      case 2: // 仅告警
        return entry.severity == OgLNoticeSeverity.warning ||
            entry.severity == OgLNoticeSeverity.critical;
      case 3: // 仅错误
        return entry.severity == OgLNoticeSeverity.critical;
      default:
        return true;
    }
  }

  /// 当前筛选条件下的可见条目（与 build 的过滤口径一致）。
  List<OgLAppLogEntry> _visibleEntries() {
    final List<OgLAppLogEntry> all = OgLAppLog.instance.entries;
    if (_areaFilter != null &&
        !all.any((OgLAppLogEntry e) => e.area == _areaFilter)) {
      // 区域在刷新后被清掉（重置 / 淘汰）：自动解除该筛选。
      _areaFilter = null;
    }
    return all.where(_match).toList();
  }

  /// 列表此刻是否还要播错峰入场（**只在首个有内容的帧**，见 [_entranceDone]）。
  bool _entranceActive(List<OgLAppLogEntry> entries) {
    if (_entranceDone || entries.isEmpty) {
      return false;
    }
    // 本帧照常播；本帧后置位（不 setState，下一次 rebuild 自然读到；在播的项
    // 见 `delay == null` 会直接落位，不重播）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _entranceDone = true;
    });
    return true;
  }

  /// 运行日志段（筛选 + 搜索 + 区域芯片 + 列表 + 历史块，P0-4：由 [build]
  /// 包在 `OgLSurfaceSwitch` 里做换段过渡；筛选结果区另见 [_filterPane]）。
  Widget _logTab() => Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.md,
              OgLSpace.lg,
              OgLSpace.sm,
            ),
            child: SegmentedButton<int>(
              segments: <ButtonSegment<int>>[
                ButtonSegment<int>(value: 0, label: Text(_t('filterAll'))),
                // 「只有未读」是最常用的一种看法（通知中心的本职），此前没有。
                ButtonSegment<int>(value: 1, label: Text(_t('filterUnread'))),
                ButtonSegment<int>(value: 2, label: Text(_t('filterWarning'))),
                ButtonSegment<int>(value: 3, label: Text(_t('filterError'))),
              ],
              selected: <int>{_filter},
              showSelectedIcon: false,
              onSelectionChanged: (Set<int> selection) {
                if (selection.isNotEmpty) {
                  setState(() => _filter = selection.first);
                }
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              0,
              OgLSpace.lg,
              OgLSpace.sm,
            ),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: _t('searchHint'),
                prefixIcon: const Icon(OgLIcons.search, size: OgLIconSize.md),
                // ★ v30 批5-B（AB-07）：清空按钮此前随输入首字符硬出现 /
                //   末字符硬消失（输入框右侧控件凭空长出来）。固定槽位 +
                //   档位化淡入 / 收拢（档位 0 瞬时）。
                suffixIcon: AnimatedSwitcher(
                  duration: OgLAnim.fast(context),
                  switchInCurve: OgLAnim.curve(context),
                  switchOutCurve: OgLAnim.curve(context),
                  transitionBuilder:
                      (Widget child, Animation<double> animation) =>
                          SizeTransition(
                    sizeFactor: animation,
                    axis: Axis.horizontal,
                    alignment: Alignment.centerRight,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  layoutBuilder: (Widget? current, List<Widget> previous) =>
                      Stack(
                    alignment: Alignment.centerRight,
                    children: <Widget>[
                      ...previous,
                      if (current != null) current,
                    ],
                  ),
                  child: _search.text.isEmpty
                      ? const SizedBox(
                          key: ValueKey<String>('search-clear-none'),
                          width: OgLSpace.huge,
                          height: OgLSpace.huge,
                        )
                      : IconButton(
                          key: const ValueKey<String>('search-clear'),
                          tooltip: OgLI18n.instance.t('common', 'close'),
                          icon: const Icon(
                            OgLIcons.close,
                            size: OgLIconSize.md,
                          ),
                          onPressed: _search.clear,
                        ),
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: OgLAppLog.instance,
            builder: (BuildContext context, Widget? _) {
              final List<String> areas = <String>[];
              for (final OgLAppLogEntry e in OgLAppLog.instance.entries) {
                // ★ v29 P0（V2-14）：只有能上屏（能本地化 / 本来就是 ASCII）的
                //   区域名才进筛选芯片，未登记的中文区域名不再当芯片标签。
                if (e.area.isNotEmpty &&
                    _areaLabel(e.area) != null &&
                    !areas.contains(e.area)) {
                  areas.add(e.area);
                }
              }
              if (areas.length <= 1) {
                return const SizedBox.shrink();
              }
              final int selectedIndex =
                  _areaFilter == null ? 0 : areas.indexOf(_areaFilter!) + 1;
              return OgLIssuesFilterChips(
                selected: selectedIndex < 0 ? 0 : selectedIndex,
                labels: <String>[
                  _t('filterAll'),
                  for (final String area in areas) _areaLabel(area) ?? area,
                ],
                onSelect: (int index) => setState(() {
                  _areaFilter = index == 0 ? null : areas[index - 1];
                }),
              );
            },
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: OgLAppLog.instance,
              builder: (BuildContext context, Widget? _) {
                final List<OgLAppLogEntry> entries = _visibleEntries();
                // 错峰入场只在首个有内容的帧播一次（见 [_entranceDone]）。
                final bool animateEntry = _entranceActive(entries);
                if (entries.isEmpty) {
                  return _filterPane(
                    '$_filter|${_areaFilter ?? ''}|empty',
                    OgLAsyncEmptyPane(
                      icon: _filter == 1
                          ? OgLIcons.markEmailReadOutlined
                          : OgLIcons.notificationsNone,
                      text: _filter == 1 ? _t('emptyUnread') : _t('empty'),
                      action: _filter == 0
                          ? null
                          : TextButton(
                              // ★ 5B P2-9：筛选为「全部」时不给（点了没用的）清除按钮。
                              onPressed: () => setState(() => _filter = 0),
                              child: Text(
                                OgLI18n.instance
                                    .t('common', 'emptyActionClearFilter'),
                              ),
                            ),
                    ),
                  );
                }
                return _filterPane(
                  '$_filter|${_areaFilter ?? ''}|list',
                  ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (BuildContext context, int index) =>
                        const OgLDivider(height: 1),
                    itemBuilder: (BuildContext context, int index) {
                      final OgLAppLogEntry entry = entries[index];
                      final String id = _idOf(entry);
                      final bool read = OgLAppLog.instance.isRead(entry);
                      final bool expanded = _expanded.contains(id);
                      return OgLReveal(
                        delay: animateEntry
                            ? OgLAnim.staggerOf(context, index)
                            : null,
                        allowBlur: index < 6,
                        child: _NotificationTile(
                          entry: entry,
                          read: read,
                          expanded: expanded,
                          timeText: _fmt(entry.at),
                          icon: _iconOf(entry.severity),
                          color: _colorOf(context, entry.severity),
                          onToggle: () => setState(() {
                            if (expanded) {
                              _expanded.remove(id);
                            } else {
                              _expanded.add(id);
                              OgLAppLog.instance.markRead(entry);
                            }
                          }),
                          onMarkRead: () => OgLAppLog.instance.markRead(entry),
                          onMarkUnread: read
                              ? () => OgLAppLog.instance.markUnread(entry)
                              : null,
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
          const _NoticeHistoryBlock(),
        ],
      );

  /// 筛选结果区（空态 / 列表）的内容切换包装（档位化，P0-4）。
  ///
  /// ★ v30 批5-B（AB-01）：key 此前只有 `filter` 一个维度，空态与列表**共用**
  ///   同一个 key ⇒ 「筛选后变空 / 清除筛选回到列表」这次最常触发的切换根本没有
  ///   过渡（`AnimatedSwitcher` 认为 key 未变）。现在 key = 筛选 × 区域 × 空/列表
  ///   三段拼接，三条维度里任一变化都会触发档位化的状态互换。
  ///   搜索词**不进** key：每敲一键都换 key 会让整表重建 + 丢滚动位 + 新旧两份
  ///   行同时在树里，长日志下明显掉帧（审计 AB-01 风险栏）；搜索导致的
  ///   「有结果 ↔ 空结果」仍由 `empty` / `list` 维度覆盖。
  Widget _filterPane(String filterKey, Widget child) => OgLSurfaceSwitch(
        child: KeyedSubtree(
          key: ValueKey<String>('filter-$filterKey'),
          child: child,
        ),
      );

  /// 复制当前列表的全部可见条目。
  Future<void> _copyVisible() async {
    final List<OgLAppLogEntry> visible = _visibleEntries();
    if (visible.isEmpty) {
      return;
    }
    final String text =
        visible.map((OgLAppLogEntry e) => e.toDisplay()).join('\n\n');
    final bool ok = await ogLCopyText(text, tag: _t('copyAllVisible'));
    if (mounted && ok) {
      OgLNotifier.of(context).info(_t('copiedAll'));
    }
  }

  Future<void> _confirmReset() async {
    final bool? ok = await ogLDangerConfirm(
      context: context,
      title: _t('resetTitle'),
      body: _t('resetDesc'),
      actionText: _t('reset'),
    );
    if (ok == true) {
      OgLAppLog.instance.clear();
      if (mounted) {
        setState(_expanded.clear);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool showInbox = _tab == 1 && widget.surface != null;
    return Scaffold(
      appBar: OgLAppBar(
        // ★ v30 批5-B（AB-06）：换段时标题以前是「换 Widget 类型」硬切（
        //   `Text` ↔ `ListenableBuilder`），右侧三个动作也在 `null` ↔ 3 键之间
        //   凭空长出来/消失。两处都套档位化淡入（`OgLAnim.fast`，档位 0 瞬时）。
        title: AnimatedSwitcher(
          duration: OgLAnim.fast(context),
          switchInCurve: OgLAnim.curve(context),
          switchOutCurve: OgLAnim.curve(context),
          layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
            alignment: Alignment.centerLeft,
            children: <Widget>[
              ...previous,
              if (current != null) current,
            ],
          ),
          child: KeyedSubtree(
            key: ValueKey<bool>(showInbox),
            child: showInbox
                ? Text(OgLI18n.instance.t(
                    'github_notifications_page',
                    'title',
                  ))
                : ListenableBuilder(
                    listenable: OgLAppLog.instance,
                    builder: (BuildContext context, Widget? _) {
                      final int n = OgLAppLog.instance.unreadCount;
                      return Text(n > 0 ? '${_t('title')} ($n)' : _t('title'));
                    },
                  ),
          ),
        ),
        // 换段时动作区整组淡入淡出（放进 `actions` 里作为**一个**动作项 →
        // `Stack` 取最大子尺寸，不会让标题栏右侧控件左右跳）。
        actions: <Widget>[
          AnimatedSwitcher(
            duration: OgLAnim.fast(context),
            switchInCurve: OgLAnim.curve(context),
            switchOutCurve: OgLAnim.curve(context),
            child: showInbox
                ? const SizedBox.shrink(key: ValueKey<String>('no-actions'))
                : Row(
                    key: const ValueKey<String>('log-actions'),
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: _t('copyAllVisible'),
                        icon: const Icon(OgLIcons.copyAll),
                        onPressed: () => unawaited(_copyVisible()),
                      ),
                      IconButton(
                        tooltip: _t('markAllRead'),
                        icon: const Icon(OgLIcons.doneAll),
                        onPressed: OgLAppLog.instance.markAllRead,
                      ),
                      IconButton(
                        tooltip: _t('resetTitle'),
                        icon: const Icon(OgLIcons.deleteSweepOutlined),
                        onPressed: () => unawaited(_confirmReset()),
                      ),
                    ],
                  ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          // ★ F15：铃铛入口合并两段——「站内通知」（GitHub）与「运行日志」（本机）。
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.md,
              OgLSpace.lg,
              OgLSpace.sm,
            ),
            child: SegmentedButton<int>(
              segments: <ButtonSegment<int>>[
                ButtonSegment<int>(
                  value: 0,
                  label: Text(_t('activityLog')),
                ),
                if (widget.surface != null)
                  ButtonSegment<int>(
                    value: 1,
                    label: Text(
                      OgLI18n.instance.t('github_notifications_page', 'title'),
                    ),
                  ),
              ],
              selected: <int>{_tab},
              showSelectedIcon: false,
              onSelectionChanged: (Set<int> selection) {
                if (selection.isNotEmpty) {
                  setState(() => _tab = selection.first);
                }
              },
            ),
          ),
          // ★ v29 B10 批2-A（P0-4）：站内通知 ↔ 运行日志两段此前是硬切（setState
          //   直接换掉子树）；改走档位化的 `OgLSurfaceSwitch`（档位 0 瞬时切换）。
          Expanded(
            child: OgLSurfaceSwitch(
              child: KeyedSubtree(
                key: ValueKey<String>('tab-$_tab'),
                child: showInbox
                    ? GithubNotificationsPage(surface: widget.surface!)
                    : _logTab(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static IconData _iconOf(OgLNoticeSeverity severity) => switch (severity) {
        OgLNoticeSeverity.critical => OgLIcons.errorOutline,
        OgLNoticeSeverity.warning => OgLIcons.warningAmberRounded,
        OgLNoticeSeverity.info => OgLIcons.checkCircleOutline,
      };

  static Color _colorOf(BuildContext context, OgLNoticeSeverity severity) {
    final ThemeData theme = Theme.of(context);
    return switch (severity) {
      OgLNoticeSeverity.critical => theme.colorScheme.error,
      // ★ 5B P2-10：warning 与 critical 不再同色（对齐 notifier/语义色体系）。
      OgLNoticeSeverity.warning =>
        theme.extension<OgLSemanticColors>()?.warning ??
            theme.colorScheme.tertiary,
      OgLNoticeSeverity.info => theme.colorScheme.primary,
    };
  }
}

/// 单条通知（可展开详情）。
class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.entry,
    required this.read,
    required this.expanded,
    required this.timeText,
    required this.icon,
    required this.color,
    required this.onToggle,
    required this.onMarkRead,
    this.onMarkUnread,
  });

  final OgLAppLogEntry entry;
  final bool read;
  final bool expanded;
  final String timeText;
  final IconData icon;
  final Color color;
  final VoidCallback onToggle;
  final VoidCallback onMarkRead;
  final VoidCallback? onMarkUnread;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // ★ V29 P0（V2-14）：副标题里的区域名走本地化标签；未登记的中文区域名
    //   直接省略（只留时间），不让看不懂的字上屏。
    final String? areaLabel = _areaLabel(entry.area);
    final String meta = '${areaLabel == null ? '' : '$areaLabel · '}$timeText'
        '${read ? '' : ' · ${_t('unread')}'}';
    return Semantics(
      // 通知开关是「可切换项」：屏幕阅读器要能念出标题与开关状态，
      // 否则用户只能看到一行文字，不知道点了会发生什么。
      toggled: OgLAppLog.instance.isRead(entry),
      button: true,
      // 与可见标题一致（★ V2-13）：中文开发者日志正文不上屏时，读屏也别念中文。
      label: _entryTitle(entry),
      child: InkWell(
        onTap: onToggle,
        // 未读行给一层极淡的主色底：不靠加粗字重也能一眼扫出未读。
        // ★ v30 批5-B（AB-05）：底色 / 副标题 / 行尾按钮此前在「标记已读」
        //   那一刻同时瞬变（整行三处硬切）；现在各自走档位化过渡（档位 0 瞬时）。
        child: AnimatedContainer(
          duration: OgLAnim.fast(context),
          curve: OgLAnim.curve(context),
          color: read
              ? Colors.transparent
              : theme.colorScheme.primaryContainer.withAlpha(16),
          child: Padding(
            // v30 批6-B V-22：左右内边距一致（lg / lg）—— 此前右 8 与
            // 另一个通知页（OgLListRow 左右 16）并排看像歪的。
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.md,
              OgLSpace.lg,
              OgLSpace.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                OgLTonalIcon(
                  icon,
                  color: color,
                  size: OgLIconSize.avatar,
                  iconSize: OgLIconSize.lg,
                ),
                const SizedBox(width: OgLSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _entryTitle(entry),
                        maxLines: expanded ? null : 3,
                        overflow: expanded ? null : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight:
                              read ? FontWeight.normal : FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: OgLSpace.xxs),
                      // ★ v30 批5-B（AB-05）：副标题（`… · 未读`）此前随已读态
                      //   整串硬换；现在两态淡入淡出（档位 0 瞬时）。
                      AnimatedSwitcher(
                        duration: OgLAnim.fast(context),
                        switchInCurve: OgLAnim.curve(context),
                        switchOutCurve: OgLAnim.curve(context),
                        layoutBuilder:
                            (Widget? current, List<Widget> previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: <Widget>[
                            ...previous,
                            if (current != null) current,
                          ],
                        ),
                        child: Text(
                          meta,
                          key: ValueKey<bool>(read),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: read
                                ? theme.colorScheme.onSurfaceVariant
                                : theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      // 5.0：详情展开带动画（此前是「啪」地出现）。
                      // 用 AnimatedSize 让高度平滑变化；关闭动画时直接跳变。
                      AnimatedSize(
                        duration: OgLAnim.fast(context),
                        curve: OgLAnim.curve(context),
                        alignment: Alignment.topCenter,
                        child: expanded
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  const SizedBox(height: OgLSpace.sm),
                                  // 完整详情：不截断，可选中复制。
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(OgLSpace.md),
                                    decoration: BoxDecoration(
                                      color: theme
                                          .colorScheme.surfaceContainerHighest,
                                      borderRadius: OgLRadius.cSm,
                                    ),
                                    child: SelectableText(
                                      entry.toDisplay(),
                                      style: const TextStyle(
                                        fontFamily: kOglMonoFamily,
                                        fontSize: OgLFont.monoSm,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: OgLSpace.sm),
                                  Wrap(
                                    spacing: OgLSpace.sm,
                                    children: <Widget>[
                                      TextButton(
                                        onPressed: () {
                                          unawaited(
                                            ogLCopyText(
                                              entry.toDisplay(),
                                              tag: '日志条目',
                                            ),
                                          );
                                          if (context.mounted) {
                                            OgLNotifier.of(context)
                                                .info(_t('copiedEvent'));
                                          }
                                        },
                                        child: Text(_t('copy')),
                                      ),
                                      if (onMarkUnread != null)
                                        TextButton(
                                          onPressed: onMarkUnread,
                                          child: Text(_t('markUnread')),
                                        ),
                                    ],
                                  ),
                                ],
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                    ],
                  ),
                ),
                // ★ v30 批5-B（AB-05）：标记已读后行尾按钮此前凭空消失；
                //   现在随行宽收拢 + 淡出（档位 0 瞬时）。
                AnimatedSwitcher(
                  duration: OgLAnim.fast(context),
                  switchInCurve: OgLAnim.curve(context),
                  switchOutCurve: OgLAnim.curve(context),
                  transitionBuilder:
                      (Widget child, Animation<double> animation) =>
                          SizeTransition(
                    sizeFactor: animation,
                    axis: Axis.horizontal,
                    alignment: Alignment.centerRight,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  layoutBuilder: (Widget? current, List<Widget> previous) =>
                      Stack(
                    alignment: Alignment.centerRight,
                    children: <Widget>[
                      ...previous,
                      if (current != null) current,
                    ],
                  ),
                  child: read
                      ? const SizedBox.shrink(
                          key: ValueKey<String>('read-none'))
                      : IconButton(
                          key: const ValueKey<String>('read-mark'),
                          tooltip: _t('markRead'),
                          icon: const Icon(
                            OgLIcons.done,
                            size: OgLIconSize.md,
                          ),
                          onPressed: onMarkRead,
                        ),
                ),
                // 展开指示：图标旋转（不用任何 emoji / 符号字形）。
                IgnorePointer(
                  child: AnimatedRotation(
                    duration: OgLAnim.fast(context),
                    turns: expanded ? 0.5 : 0,
                    child: Icon(
                      OgLIcons.expandMore,
                      size: OgLIconSize.md,
                      color: theme.colorScheme.outlineVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 最近的通知历史（`OgLNoticeCenter.instance.history`）。
///
/// 审计 B1#5：通知中心页此前只展示「运行日志」（`OgLAppLog`），而
/// `OgLNoticeCenter` 上报过的用户可见通知（存储不可用、OAuth 未配置…）在
/// 页面上毫无痕迹。这里把最近 [maxItems] 条渲染成本页末尾的区块：
/// 每条显示正文（最多两行）与时间（`HH:mm`）；空历史零占位。
///
/// ★ 不新增 i18n 键：文案分片里没有「历史」这一条，标题行就**只放图标**。
class _NoticeHistoryBlock extends StatelessWidget {
  const _NoticeHistoryBlock();

  /// 最多展示条数（更早的仍留在 `OgLNoticeCenter` 的历史里）。
  static const int maxItems = 20;

  static String _hhmm(DateTime time) {
    final DateTime t = time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    // ★ v30 批5-B（AB-04）：历史块此前在「空 ↔ 非空」之间用 `SizedBox.shrink`
    //   硬切（第一条通知到达时列表下方整块凭空出现）。外层套档位化
    //   `AnimatedSize`（档位 0 瞬时）；空态用定宽占位保住宽度。
    return AnimatedSize(
      duration: OgLAnim.medium(context),
      curve: OgLAnim.curve(context),
      alignment: Alignment.topCenter,
      child: ListenableBuilder(
        listenable: OgLNoticeCenter.instance,
        builder: (BuildContext context, Widget? _) {
          final List<OgLNotice> history = OgLNoticeCenter.instance.history;
          if (history.isEmpty) {
            return const SizedBox(width: double.infinity);
          }
          final ThemeData theme = Theme.of(context);
          final List<OgLNotice> shown =
              history.take(maxItems).toList(growable: false);
          return ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 176),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OgLSpace.lg,
                    OgLSpace.sm,
                    OgLSpace.lg,
                    OgLSpace.xxs,
                  ),
                  child: ExcludeSemantics(
                    child: Icon(
                      OgLIcons.history,
                      size: OgLIconSize.sm,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Flexible(
                  // ★ 条数有界（[maxItems] = 20），不用 `shrinkWrap` 的 ListView
                  //   （在可滚动父级里会被测量两遍）；Column 一次建完即可。
                  child: SingleChildScrollView(
                    padding: EdgeInsets.zero,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (int i = 0; i < shown.length; i++) ...<Widget>[
                          if (i > 0) const OgLDivider(height: 1),
                          _tile(context, theme, shown[i]),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, ThemeData theme, OgLNotice notice) {
    final String? detail = notice.detail;
    final String text = (detail == null || detail.isEmpty)
        ? notice.title
        : '$detail · ${notice.title}';
    final DateTime? at = notice.createdAt;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
      leading: Icon(
        _NotificationsPageState._iconOf(notice.severity),
        size: OgLIconSize.md,
        color: _NotificationsPageState._colorOf(context, notice.severity),
      ),
      title: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall,
      ),
      trailing: at == null
          ? null
          : Text(_hhmm(at), style: theme.textTheme.labelSmall),
    );
  }
}

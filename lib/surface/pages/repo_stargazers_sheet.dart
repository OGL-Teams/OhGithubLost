/// L3 展示级 · 仓库「星标详情」弹层（谁 star 了这个仓库）。
///
/// 从仓库页元信息栏的星标计数点开：分页列出 stargazers（GitHub 返回
/// `starred_at`，方便展示「何时点的星」），支持下拉刷新与触底加载。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/og_l_list.dart';
import './repo/repo_shared.dart';

String _t(String shard, String key, [Map<String, Object?>? args]) =>
    OgLI18n.instance.t(
      shard,
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 展示星标详情弹层。
///
/// ★ v29 B10 批2-A（P0-5）：此前是裸 `showModalBottomSheet`，进出场时长由框架
///   自己的控制器决定（约 250ms）——M0 下仍会动、低档也不缩时。改走
///   [ogLShowSheet]（`sheetAnimationStyle` 按动效档位给时长，档位 0 为 0）。
Future<void> showRepoStargazersSheet(
  BuildContext context, {
  required SurfaceBridge surface,
  required String fullName,
  required int totalStars,
  required void Function(String login) onOpenUser,
}) =>
    ogLShowSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext sheetContext) => _StargazersSheet(
        surface: surface,
        fullName: fullName,
        totalStars: totalStars,
        onOpenUser: onOpenUser,
      ),
    );

class _StargazersSheet extends StatefulWidget {
  const _StargazersSheet({
    required this.surface,
    required this.fullName,
    required this.totalStars,
    required this.onOpenUser,
  });

  final SurfaceBridge surface;
  final String fullName;
  final int totalStars;
  final void Function(String login) onOpenUser;

  @override
  State<_StargazersSheet> createState() => _StargazersSheetState();
}

class _StargazersSheetState extends State<_StargazersSheet> {
  static const int _pageSize = 30;

  final List<Map<String, dynamic>> _users = <Map<String, dynamic>>[];
  bool _loading = false;
  bool _more = true;
  bool _failed = false;
  int _page = 0;

  /// 在途期间的**刷新**被再次触发 → 排队，本次收尾后重放一次。
  ///
  /// 审计 audit15 b1c #4：此前 `_load` 开头 `if (_loading) return;` 会把
  /// 「加载中下拉刷新 / 触底加载时又拉一次刷新」直接丢弃 —— 下拉指示器
  /// 立刻收起，实际没有重新请求。刷新（reset）优先于排队中的翻页。
  bool _queuedRefresh = false;

  /// 在途期间被压住的**翻页**请求（只在没有刷新排队时才重放）。
  bool _queuedMore = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({required bool reset}) async {
    if (_loading) {
      // 在途请求尚未结束：刷新排队（优先于翻页），本次收尾后重放。
      if (reset) {
        _queuedRefresh = true;
      } else {
        _queuedMore = true;
      }
      return;
    }
    if (!reset && !_more) {
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final List<Map<String, dynamic>> page =
          await widget.surface.domain.api.repoStargazers(
        widget.fullName,
        perPage: _pageSize,
        page: reset ? 1 : _page + 1,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        if (reset) {
          _users
            ..clear()
            ..addAll(page);
          _page = 1;
        } else {
          _users.addAll(page);
          _page++;
        }
        _more = page.length >= _pageSize;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _failed = true;
      });
      // 审计 audit15 b1c #4：有旧数据时失败不能静默（此前只置 `_failed`，
      // 列表照旧、没有任何提示）。错误面板仍是"无数据可看"的兜底。
      // 原始异常先经 ogLUserError 落日志并翻成人话（不外泄技术细节）。
      final String reason = ogLUserError(
        error,
        area: '星标名录', // i18n-allow: 日志区域名
        action: '加载星标者', // i18n-allow: 日志动作名
      );
      if (_users.isNotEmpty) {
        OgLNotifier.of(context).warning(
          _t('shell', 'failedWith', <String, Object?>{
            'label': _t('repo', 'starred'),
            'text': reason,
          }),
        );
      }
    } finally {
      // 收尾：重放排队请求（刷新优先；没有刷新才轮到翻页）。
      if (mounted) {
        if (_queuedRefresh) {
          _queuedRefresh = false;
          _queuedMore = false;
          unawaited(_load(reset: true));
        } else if (_queuedMore) {
          _queuedMore = false;
          unawaited(_load(reset: false));
        }
      } else {
        _queuedRefresh = false;
        _queuedMore = false;
      }
    }
  }

  String _dateOf(Map<String, dynamic> item) {
    final String raw = (item['starred_at'] ?? '').toString();
    if (raw.isEmpty) {
      return '';
    }
    // ★ v30 批8-C（RP-19）：`starred_at` 是 UTC（`…Z`），此前直接截前 10 位
    //   → 东八区会差一天。这里解析后转本地时区再格式化。
    final DateTime? parsed = DateTime.tryParse(raw);
    if (parsed == null) {
      return raw.length >= 10 ? raw.substring(0, 10) : raw;
    }
    final DateTime local = parsed.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double height = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: height,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: OgLSpace.sm),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: OgLRadius.cPill,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.md,
                OgLSpace.sm,
                OgLSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  const OgLTonalIcon(OgLIcons.star, tone: OgLTone.primary),
                  const SizedBox(width: OgLSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _t('repo', 'starred'),
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          _t('search_page', 'starsCount', <String, Object?>{
                            'count': '${widget.totalStars}',
                          }),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: _t('common', 'close'),
                    icon: const Icon(OgLIcons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const OgLDivider(animate: false),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_users.isEmpty && _loading) {
      return const OgLAsyncSkeleton(
        rows: 6,
        showLeading: true,
        // 真实行 = OgLListRow + OgLRepoGitAvatar（圆形 leading）、行高 72。
        leadingRadius: OgLRadius.cPill,
      );
    }
    if (_users.isEmpty && _failed) {
      return OgLAsyncErrorPane(
        // ★ audit15 b1c #7：此前这里是 `common.empty`（"这里还没有内容"）——
        //   把「加载失败」伪装成「空」（旁边就是「0 个星标」的空态），用户
        //   分不清是失败还是真没人 star。改为既有错误文案键。
        message: _t('shell', 'errorUnknown'),
        onRetry: () => _load(reset: true),
      );
    }
    if (_users.isEmpty) {
      return OgLAsyncEmptyPane(
        icon: OgLIcons.starBorder,
        text: _t('search_page', 'starsCount', <String, Object?>{'count': '0'}),
      );
    }
    return OgLRefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: OgLSpace.xl),
        itemCount: _users.length + 1,
        separatorBuilder: (BuildContext context, int index) =>
            const OgLDivider.inset(animate: false),
        itemBuilder: (BuildContext context, int index) {
          if (index >= _users.length) {
            if (_loading) {
              return const Padding(
                padding: EdgeInsets.all(OgLSpace.lg),
                child: Center(child: OgLInlineSpinner()),
              );
            }
            if (_more) {
              return Padding(
                padding: const EdgeInsets.all(OgLSpace.md),
                child: Center(
                  child: OutlinedButton(
                    onPressed: () => unawaited(_load(reset: false)),
                    // ★ v30 批8-C（RP-17）：行为是**追加下一页**，此前误用
                    //   `common.emptyActionRetry`（"Reload"）→ 语义反了。
                    //   改用仓库页其它标签同款的 `repo.loadMore`。
                    child: Text(_t('repo', 'loadMore',
                        <String, Object?>{'count': '${_users.length}'})),
                  ),
                ),
              );
            }
            return const SizedBox(height: OgLSpace.lg);
          }
          final Map<String, dynamic> item = _users[index];
          final String login = (item['login'] ?? '').toString();
          final String avatar = (item['avatar_url'] ?? '').toString();
          final String date = _dateOf(item);
          // ★ v29 B10 批2-A（P2-6）：列表行错峰入场（同 notifications_page 同形）。
          // 档位 0 / 超限项 `staggerOf` 返回 `null` → 静态渲染。
          return OgLReveal(
            delay: OgLAnim.staggerOf(context, index),
            allowBlur: index < 6,
            // ★ v30 批8-C（RP-18）：裸 `ListTile` + 裸 `NetworkImage`（无
            //   `cacheWidth` / 无 `errorBuilder`）与全站不同族 → 改 `OgLListRow`
            //   + `OgLRepoGitAvatar`（按显示直径 × 3 解码 + 失败兜底人形图标）。
            child: OgLListRow(
              title: login,
              subtitle: date.isEmpty
                  ? null
                  : _t('repo', 'releasePublishedAt', <String, Object?>{
                      'date': date,
                    }),
              leading: OgLRepoGitAvatar(login: login, avatarUrl: avatar),
              trailing: const Icon(OgLIcons.chevronRight),
              onTap: login.isEmpty ? null : () => widget.onOpenUser(login),
            ),
          );
        },
      ),
    );
  }
}

/// L3 展示级 · 仓库页 Feature Slice 共享件（`lib/surface/pages/repo/`）。
///
/// 仓库页正按 Feature Slice 拆分（`archive/plans/ARCHITECTURE_REORG_PLAN.md`）：
/// 各标签页（代码 / 议题 / PR / 发布 / 分支 / 提交 / Actions / 设置）各自成文件，
/// 本文件只放**多个切片共用**的少量件：
///
/// - 文案与常量：[repoT]、[kRepoPageSize]、[kRepoHeavyPageSize]、[repoPreloadGroupOf]；
/// - 分页列表体：[repoPagedBody]（骨架 / 错 / 空 / 加载更多 / 下拉刷新 / 自动翻页）；
/// - 头像与菜单：[OgLRepoGitAvatar]、[repoAvatarUrlOfUserField]、[repoAvatarUrlOfCommit]、
///   [repoPushUserPage]、[OgLRepoMenuAction]。
///
/// 约定：切片文件不得再互相 import；只依赖本文件与公共层。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/format/gh_format.dart';
import '../../controller/state/paged_controller.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../surface_bridge.dart';
import '../../types.dart';
import '../../view/async/async_view.dart';
import '../../view/motion/animations.dart';
import '../../view/refresh_indicator.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../user_page.dart';

/// 取 `repo` 分片文案。
String repoT(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'repo', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 分支选择器里「默认分支」这一项的哨兵值（避免与真实分支名冲突）。
const String kRepoDefaultBranchMark = '\u0000default';

/// 每页条数（统一）。
const int kRepoPageSize = 30;

/// 重负载端点（发布 / Actions）每页条数。
///
/// 这两类响应**单条就很大**（发布含全部附件、Actions 含全部作业），
/// 按 30 条一次拉取会产出数百 KB 到数 MB 的响应体——既慢，又容易在弱网下中断。
const int kRepoHeavyPageSize = 10;

/// 本页的路由作用域（`route:repo:<fullName>`）。
///
/// ★ 跨文件约定：`dashboard_page` / `search_page` 的 push 侧用**同一条**字符串 ——
/// 只有逐字一致，父子两层才是同一个作用域。
String repoPreloadGroupOf(String fullName) => 'route:repo:$fullName';

/// 菜单项（label + onSelected；onSelected 为 null 表示禁用）。
typedef Md3MenuItem = ({String label, VoidCallback? onSelected});

/// 顶栏「更多」菜单（MD3 PopupMenu 薄封装）。
class OgLRepoMenuAction extends StatelessWidget {
  /// 创建菜单。
  const OgLRepoMenuAction({required this.items, super.key});

  /// 菜单项。
  final List<Md3MenuItem> items;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      icon: const Icon(OgLIcons.moreVert),
      tooltip: repoT('more'),
      onSelected: (int index) => items[index].onSelected?.call(),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<int>>[
        for (int i = 0; i < items.length; i++)
          PopupMenuItem<int>(
            value: i,
            enabled: items[i].onSelected != null,
            child: Text(items[i].label),
          ),
      ],
    );
  }
}

/// 议题 / PR 条目里的作者头像地址（`item.user.avatar_url`，缺省为空串）。
String repoAvatarUrlOfUserField(Map<String, dynamic> item) {
  final Object? user = item['user'];
  if (user is Map<Object?, Object?>) {
    return ghStr(Map<String, dynamic>.from(user), 'avatar_url');
  }
  return '';
}

/// 提交作者头像地址（`commit.author.avatar_url`，无关联账号时为空串）。
String repoAvatarUrlOfCommit(GhCommit commit) {
  final Object? author = commit.raw['author'];
  if (author is Map<Object?, Object?>) {
    return ghStr(Map<String, dynamic>.from(author), 'avatar_url');
  }
  return '';
}

/// 打开用户主页（登录名为空时不动作）。
Future<void> repoPushUserPage(
  BuildContext context,
  SurfaceBridge surface,
  String login,
) async {
  final String name = login.trim();
  if (name.isEmpty) {
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) =>
          UserPage(surface: surface, username: name),
    ),
  );
}

/// 仓库列表行里的圆形用户头像：加载失败 / 没有头像时回落为轮廓图标。
class OgLRepoGitAvatar extends StatelessWidget {
  /// 创建头像。
  const OgLRepoGitAvatar({
    required this.login,
    this.avatarUrl,
    this.size = OgLIconSize.avatar,
    this.onTap,
    super.key,
  });

  /// 登录名（语义标签）。
  final String login;

  /// 头像地址（可空）。
  final String? avatarUrl;

  /// 直径。
  final double size;

  /// 点击回调。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String url = avatarUrl ?? '';
    final Widget avatar = ClipOval(
      child: url.isNotEmpty
          ? Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              // 按显示直径 × 3 倍屏解码（`OgLAvatarDecode.of`）。
              cacheWidth: OgLAvatarDecode.of(size),
              semanticLabel: login,
              errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                  Icon(
                OgLIcons.personOutline,
                size: size,
                color: scheme.onSurfaceVariant,
              ),
            )
          : Icon(
              OgLIcons.personOutline,
              size: size,
              color: scheme.onSurfaceVariant,
            ),
    );
    if (onTap == null) {
      return avatar;
    }
    // ★ v29 B6（可达性 P0）：头像链接是**纯图标可点件**——此前命中区只有
    //   `size`（调用点多传 24dp，手指点不中），读屏也只有一个无名字的按钮。
    //   视觉尺寸不变（`avatar` 仍严格按 `size` 绘制），外层撑出 48×48 命中区
    //   并把 `@login` 作为 label 交给 TalkBack。
    return Semantics(
      button: true,
      label: login,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: size,
        child: SizedBox(
          width: OgLSpace.huge,
          height: OgLSpace.huge,
          child: Center(child: avatar),
        ),
      ),
    );
  }
}

/// 行入场错峰只给**首屏**前几行：其后（含分页追加）`delay: null` = 静态上屏。
///
/// 档位 ≥2 时 `OgLAnim.staggerOf` 会把超出上限的序号**钳到最大错峰**，
/// 追加行因此整批"迟到"（v30 批5-C AC-19）。
const int kRepoStaggerRows = 8;

/// 骨架 / 错误 / 空态三态走统一的淡入切换（与 `AsyncView._animatedState`
/// 同口径）；数据态**不**经过它（避免 `Stack` 与无界高度打架）。
///
/// 档位 0 / 系统「减少动效」时直接返回子控件（零时长）。
Widget _pagedStateSwitch(BuildContext context, String state, Widget child) {
  if (!OgLAnim.enabled(context)) {
    return child;
  }
  return OgLSurfaceSwitch(
    child: KeyedSubtree(key: ValueKey<String>(state), child: child),
  );
}

/// 分页列表体：骨架 / 错误 / 空态 / 加载更多 / 下拉刷新 / 自动翻页。
Widget repoPagedBody<T>(
  BuildContext context,
  PagedController<T> paged,
  Widget Function(BuildContext context, T item, int index) itemBuilder, {
  required String emptyText,
  IconData emptyIcon = OgLIcons.inboxOutlined,
  Widget? emptyAction,
  List<T>? items,
  ScrollController? controller,
}) {
  final List<T> list = items ?? paged.items;
  if (paged.items.isEmpty && paged.loading) {
    // 批 1b：列表首屏加载骨架化（与最终行同形）。
    // 真实行 = OgLListRow（头像 40 圆 + 标题 + 副标题 + 箭头），行高 72。
    return _pagedStateSwitch(
      context,
      'loading',
      const Align(
        alignment: Alignment.topCenter,
        child: OgLAsyncSkeleton(
          rows: 4,
          showLeading: true,
          leadingRadius: OgLRadius.cPill,
        ),
      ),
    );
  }
  // 错误优先于一切：**没有数据可看时**显示错误面板（可重试）。
  // 此前只判 `items.isEmpty && error != null` —— 若上一页成功、本页失败，
  // items 里还留着旧数据，错误会被"吃掉"，用户看到的是旧列表而不知请求已失败。
  //
  // ★ audit15 b1c #49：翻页 / 下拉刷新失败时 `PagedController` **保留**了已加载
  //   的 items；此前不看 items 直接把整页换成错误面板，用户已看的内容一屏消失。
  //   现在：有数据 → 保留列表并在顶部给一条 soft error（可关闭）；没数据 →
  //   仍是整页错误面板。
  final bool hasRows = paged.items.isNotEmpty;
  if (paged.error != null && !hasRows) {
    return _pagedStateSwitch(
      context,
      'error',
      OgLAsyncErrorPane(message: paged.error!, onRetry: paged.refresh),
    );
  }
  if (!hasRows) {
    return _pagedStateSwitch(
      context,
      'empty',
      OgLAsyncEmptyPane(
        icon: emptyIcon,
        text: emptyText,
        action: emptyAction,
      ),
    );
  }
  final Widget listView = ListView.separated(
    controller: controller,
    physics: const AlwaysScrollableScrollPhysics(),
    itemCount: list.length + (paged.done ? 0 : 1),
    separatorBuilder: (BuildContext context, int index) =>
        // 分隔线被回收：必须 animate: false（v30 批6-B V-57）。
        const OgLDivider(animate: false),
    itemBuilder: (BuildContext context, int index) {
      if (index == list.length) {
        return Padding(
          padding: const EdgeInsets.all(OgLSpace.md),
          child: Center(
            child: paged.loading
                ? const Center(child: OgLInlineSpinner())
                : OutlinedButton(
                    onPressed: paged.loadMore,
                    child:
                        Text(repoT('loadMore', {'count': paged.items.length})),
                  ),
          ),
        );
      }
      return OgLReveal(
        delay:
            index < kRepoStaggerRows ? OgLAnim.staggerOf(context, index) : null,
        allowBlur: index < 6,
        child: itemBuilder(context, list[index], index),
      );
    },
  );
  // 移动端国际惯例：滚动到距底部约一屏 1/3 时自动取下一页；
  // 仍保留下拉刷新与"加载更多"按钮（失败/手动兜底）。
  // 顶部 soft error（#49）：有数据时刷新 / 翻页失败只提示，不夺走内容。
  // 「关闭」走 controller.dismissError()（只清错误、不重发请求）。
  final Widget body = paged.error == null
      ? listView
      : Column(
          children: <Widget>[
            OgLAsyncSoftErrorBar(
              message: paged.error!,
              onDismiss: paged.dismissError,
            ),
            Expanded(child: listView),
          ],
        );
  return OgLRefreshIndicator(
    onRefresh: paged.refresh,
    child: NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification notification) {
        // ★ audit15 b1c #48：翻页失败（error 非空、done 仍为 false）时此前的
        //   自动翻页会在每次滚动里反复触发 loadMore（限流 / 断网场景持续
        //   打请求）。有错就停手，交给尾行「加载更多」按钮显式重试。
        if (paged.error == null &&
            notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 300 &&
            !paged.loading &&
            !paged.done) {
          unawaited(paged.loadMore());
        }
        return false;
      },
      child: body,
    ),
  );
}

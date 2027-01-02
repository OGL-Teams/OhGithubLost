/// L3 展示级 · 议题页（issue_page）的评论区构件：单条评论卡片（作者 /
/// 时间 / 自己的标记 / 编辑标记 / 操作入口 + 超长正文折叠展开）。
///
/// 从 `pages/issue_page.dart` 拆出，只依赖公共层与同目录 [issue_meta]；
/// 操作入口只发回调，不改删除 / 编辑逻辑（仍由页面 State 持有）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/feedback/link_opener.dart';
import '../../controller/feedback/notifier.dart';
import '../../controller/format/gh_format.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/content/readme_view.dart';
import '../readme_image_viewer_page.dart';
import './issue_meta.dart';

/// 评论正文超过该长度时默认折叠（点「展开全文」才完整渲染）。
const int kOgLCommentFoldChars = 1200;

/// 单条评论卡片：作者 / 时间 / 自己的标记 / 编辑标记 / 操作入口 +
/// 超长正文折叠展开。
///
/// 与「作者本人」的区分用主题色容器 + 头像底色，避免只靠文字提示；
/// 折叠态按**块边界**（围栏外 / 空行）取前 `kOgLCommentFoldChars` 字符渲染
/// 摘要（`foldReadme`：绝不切在语法中间），展开后走
/// 与正文同一条 `ReadmeView` 渲染管线（Markdown 不丢失）。
class OgLIssueCommentCard extends StatefulWidget {
  /// 创建评论卡片。
  const OgLIssueCommentCard({
    required this.comment,
    required this.isMine,
    required this.canManage,
    required this.onMenu,
    this.imageBase,
    super.key,
  });

  /// 评论原始对象（GitHub 评论 JSON）。
  final Map<String, dynamic> comment;

  /// 是否当前登录者本人的评论。
  final bool isMine;

  /// 是否显示操作入口（编辑 / 删除）。
  final bool canManage;

  /// 点操作入口的回调。
  final VoidCallback onMenu;

  /// README / 正文相对图片的基址（仓库 `raw` 基址；为空则只认绝对地址）。
  final Uri? imageBase;

  @override
  State<OgLIssueCommentCard> createState() => _OgLIssueCommentCardState();
}

class _OgLIssueCommentCardState extends State<OgLIssueCommentCard> {
  bool _expanded = false;

  String _initialOf(String name) {
    final String trimmed = name.trim();
    return trimmed.isEmpty ? '?' : trimmed.substring(0, 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String login = ghLogin(widget.comment);
    final String author =
        login.isEmpty ? OgLI18n.instance.t('common', 'unknown') : login;
    final String createdAt = ghStr(widget.comment, 'created_at');
    final String? updatedAt = ghStrOrNull(widget.comment, 'updated_at');
    final bool edited =
        updatedAt != null && updatedAt.isNotEmpty && updatedAt != createdAt;
    final String body = ghStr(widget.comment, 'body');
    final bool foldable = !_expanded && body.length > kOgLCommentFoldChars;
    final Widget markdown = ReadmeView(
      // 折叠走「块边界」切分（此前是字符硬切：会把代码围栏 / 链接 / 表格
      // 切成残缺语法，产物再过一次净化会连带吞掉后续内容）。
      markdown:
          foldable ? foldReadme(body, maxChars: kOgLCommentFoldChars) : body,
      imageBase: widget.imageBase,
      onInvalidLink: (String m) => OgLNotifier.of(context).warning(m),
      onOpenLink: (Uri uri) {
        unawaited(openExternalLink(uri, tag: ogLIssueT('comments')));
      },
      onOpenImage: (BuildContext ctx, ReadmeImageSource source, String alt,
              String? tag) =>
          showReadmeImageViewer(ctx, source: source, alt: alt, heroTag: tag),
    );
    // 圆角走 `cardTheme`；底色仅"我的评论"给 primaryContainer 淡染
    // （语义覆盖，非冗余覆写 —— v30 批6-B V-18）。
    return Card(
      color: widget.isMine
          ? theme.colorScheme.primaryContainer.withAlpha(40)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.md,
              OgLSpace.sm,
              OgLSpace.sm,
              OgLSpace.sm,
            ),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 13,
                  backgroundColor:
                      widget.isMine ? theme.colorScheme.primaryContainer : null,
                  child: Text(
                    _initialOf(author),
                    style: theme.textTheme.labelSmall,
                  ),
                ),
                const SizedBox(width: OgLSpace.sm),
                Expanded(
                  child: Text(
                    '$author${widget.isMine ? ' · ${ogLIssueT('you')}' : ''}'
                    '${edited ? ' · ${ogLIssueT('edited')}' : ''}'
                    ' · ${ogLIssueRelativeTime(createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                // 评论操作入口：有权限才出现，服务端决定能否改删。
                if (widget.canManage)
                  IconButton(
                    icon: const Icon(OgLIcons.moreHoriz),
                    tooltip: ogLIssueT('commentMenu'),
                    onPressed: widget.onMenu,
                  ),
              ],
            ),
          ),
          const OgLDivider(height: 1),
          Padding(
            padding: const EdgeInsets.all(OgLSpace.md),
            child: AnimatedSize(
              duration: OgLAnim.fast(context),
              curve: OgLAnim.curve(context),
              alignment: Alignment.topCenter,
              child: markdown,
            ),
          ),
          if (body.length > kOgLCommentFoldChars)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded
                    ? ogLIssueT('collapseComment')
                    : ogLIssueT('expandComment')),
              ),
            ),
        ],
      ),
    );
  }
}

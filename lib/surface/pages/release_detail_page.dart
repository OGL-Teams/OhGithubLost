/// L3 展示级 · 发布详情（说明 / 资产下载 / 编辑 / 删除）。
///
/// 补齐原"发布页只能看说明 + 删除"的缺口：
/// - **资产**：逐个列出（文件名 / 大小 / 下载次数），可**下载**
///   （交给内建下载器；Release 附件走内置代理加速，落盘到 `<ogl>/download/release/`）；
/// - **编辑**：标签 / 标题 / 说明 / 草稿 / 预发布，`PATCH` 后即时刷新；
/// - **删除**：二次确认；
/// - 返回时把"是否发生变更"带回列表页，列表据此刷新。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/download_proxy.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/link_opener.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/format/gh_format.dart';
import '../controller/guard/accel.dart';
import '../controller/guard/token_exit_warning.dart';
import '../controller/notice_center.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
// TOKEN-EXIT-01: 下载令牌出设备警告弹窗（不可关闭）。
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/content/readme_view.dart';
import '../view/widgets/forms/og_l_form_error.dart';
import '../view/widgets/rows/flat_list.dart';
import '../view/widgets/rows/og_l_list.dart';
import './download_manager_page.dart';
import 'readme_image_viewer_page.dart';

/// 取 `release_detail_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'release_detail_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 发布详情页。
class ReleaseDetailPage extends StatefulWidget {
  /// 创建页面。
  const ReleaseDetailPage({
    required this.surface,
    required this.fullName,
    required this.release,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名。
  final String fullName;

  /// 发布对象。
  final GhRelease release;

  @override
  State<ReleaseDetailPage> createState() => _ReleaseDetailPageState();
}

class _ReleaseDetailPageState extends State<ReleaseDetailPage> {
  late GhRelease _release = widget.release;
  bool _busy = false;

  /// 编辑对话框的控制器：随 State 释放，避免 pop 同帧 dispose（P2-7）。
  List<TextEditingController>? _editControllers;

  /// 编辑成功后置位，返回列表页时带回，列表据此刷新（P1-4）。
  bool _changed = false;

  @override
  void dispose() {
    // 编辑对话框控制器随 State 释放（P2-7），避免 pop 同帧 dispose。
    for (final TextEditingController controller
        in _editControllers ?? <TextEditingController>[]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// 下拉刷新：重取当前 tag 的发布数据（找不到就保留当前内容）。
  ///
  /// ★ 批2C #3：此前只取列表第 1 页（per_page=30）再按 tag 找 —— 不属于前
  ///   30 条的发布刷新永远无效且没有任何提示。改用单 tag 端点
  ///   `GET /repos/{o}/{r}/releases/tags/{tag}`，并按 release id 回填。
  Future<void> _refresh() async {
    try {
      final GhRelease? fresh = await widget.surface.domain.api
          .releaseByTag(widget.fullName, _release.tagName);
      if (fresh == null) {
        if (mounted) {
          _notifier.warning(
            _t('updateFailed', {'error': _t('viewFileDetail')}),
          );
        }
        return;
      }
      if (!mounted) {
        return;
      }
      setState(() => _release = fresh);
    } catch (error) {
      // ★ 4批C P2-3：刷新失败如实提示，保留当前内容。
      if (mounted) {
        _notifier.warning(_t('updateFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  Future<void> _edit() async {
    // P1-3：请求放进对话框内，校验失败/写入失败时保留输入；成功才 pop。
    // 控制器随 State 释放（P2-7），避免 pop 同帧 dispose 掐断退场动画。
    final TextEditingController tag = TextEditingController(
      text: _release.tagName,
    );
    final TextEditingController name = TextEditingController(
      text: _release.name ?? '',
    );
    final TextEditingController body = TextEditingController(
      text: _release.body ?? '',
    );
    // 每次打开先释放上一轮编辑的控制器（多次编辑不泄漏）。
    for (final TextEditingController old
        in _editControllers ?? <TextEditingController>[]) {
      old.dispose();
    }
    _editControllers = <TextEditingController>[tag, name, body];
    bool draft = _release.isDraft;
    bool prerelease = _release.isPrerelease;
    bool saving = false;
    String? err;

    final GhRelease? updated = await ogLShowDialog<GhRelease>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        // ★ 4批C P1-3：保存中禁止系统返回关闭对话框。
        builder: (BuildContext ctx, StateSetter setLocal) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: Text(_t('editTitle')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TextField(
                    controller: tag,
                    enabled: !saving,
                    decoration: InputDecoration(labelText: _t('tagLabel')),
                  ),
                  const SizedBox(height: OgLSpace.md),
                  TextField(
                    controller: name,
                    enabled: !saving,
                    decoration: InputDecoration(labelText: _t('titleLabel')),
                  ),
                  const SizedBox(height: OgLSpace.md),
                  TextField(
                    controller: body,
                    enabled: !saving,
                    minLines: 5,
                    maxLines: 12,
                    decoration: InputDecoration(
                      labelText: _t('bodyLabel'),
                      alignLabelWithHint: true,
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_t('draft')),
                    value: draft,
                    onChanged:
                        saving ? null : (bool v) => setLocal(() => draft = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_t('prerelease')),
                    value: prerelease,
                    onChanged: saving
                        ? null
                        : (bool v) => setLocal(() => prerelease = v),
                  ),
                  if (err != null) ...<Widget>[
                    const SizedBox(height: OgLSpace.sm),
                    OgLFormErrorCard(err!),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed:
                    saving ? null : () => Navigator.of(dialogContext).pop(),
                child: Text(_t('cancel')),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final String tagText = tag.text.trim();
                        if (tagText.isEmpty) {
                          setLocal(() => err = _t('tagRequired'));
                          return;
                        }
                        setLocal(() {
                          saving = true;
                          err = null;
                        });
                        try {
                          final GhRelease result =
                              await widget.surface.domain.api.updateRelease(
                            widget.fullName,
                            _release.id,
                            tagName: tagText,
                            name: name.text.trim(),
                            body: body.text,
                            draft: draft,
                            prerelease: prerelease,
                          );
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop(result);
                          }
                        } catch (error) {
                          OgLAppLog.instance.add(
                            _t('publish'),
                            _t(
                              'updateFailed',
                              {'error': ogLUserError(error)},
                            ),
                            severity: OgLNoticeSeverity.critical,
                          );
                          if (ctx.mounted) {
                            setLocal(() {
                              saving = false;
                              err = _t(
                                'saveFailed',
                                {'error': ogLUserError(error)},
                              );
                            });
                          }
                        }
                      },
                child: Text(_t('save')),
              ),
            ],
          ),
        ),
      ),
    );
    if (updated == null || !mounted) {
      return;
    }
    OgLAppLog.instance.result(_t('publish'), _t('updated'), updated.tagName);
    setState(() {
      _release = updated;
      _changed = true;
    });
    _notifier.success(_t('saved'));
  }

  Future<void> _delete() async {
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('deleteTitle')),
        content: Text(_t('deleteDesc', {'tag': _release.tagName})),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api
          .deleteRelease(widget.fullName, _release.id);
      OgLAppLog.instance.result(_t('publish'), _t('deleted'), _release.tagName);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      OgLAppLog.instance.add(
        _t('publish'),
        _t('deleteFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        _notifier.warning(_t('deleteFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _download(GhAsset asset) async {
    final String? url = asset.downloadUrl;
    if (url == null || url.isEmpty) {
      _notifier.warning(_t('assetNoUrl'));
      return;
    }
    try {
      // ① 本地解 302：把需认证的第一跳换成**短期签名地址**（令牌不出设备）。
      //    之后即便把地址交给加速通道，也不需要携带任何令牌。
      final String direct = await widget.surface.resolveDownloadUrl(url);
      final bool presigned = direct != url;
      // ② 路由判定：签名族 + 超过阈值才加速；候选地址末尾永远带直连兜底。
      //
      //    ⚠️ **预解析失败时必须放弃加速**：此时手上仍是「需要 Authorization 的
      //    第一跳」，把它交给代理等于把令牌送给第三方。此时改为直连 + 认证头。
      // 适用范围：Release 附件。用户可单独关掉这一类。
      final List<String> prefixes = presigned
          ? widget.surface.settings.settings
              .accelPrefixesFor(OgLAccelScope.releaseAsset)
          : const <String>[];
      final List<String> urls = ogLAccelCandidates(
        url: direct,
        prefixes: prefixes,
        family: OgLAccelFamily.signed,
        bytes: asset.size,
      );
      // ③ 认证头只在「没拿到签名地址」时用，且此时**必定是直连**。
      final Map<String, String> headers = presigned
          ? const <String, String>{}
          : await widget.surface.downloadAuthHeaders();
      // TOKEN-EXIT-01: 未预签名（直连）时认证头若发往非 GitHub 主机，先警告。
      if (!mounted) {
        return;
      }
      final bool allowed = await ogLGuardTokenExitDownload(
        context,
        url: urls.first,
        headers: headers,
        targetSummary: asset.name,
      );
      if (!allowed) {
        if (mounted) {
          _notifier.warning(_t('tokenExitCancelled', <String, Object?>{
            'host': Uri.tryParse(urls.first)?.host ?? urls.first,
          }));
        }
        return;
      }
      await widget.surface.domain.downloads.enqueue(
        url: urls.first,
        fallbackUrls: urls.skip(1).toList(),
        headers: headers,
        fileName: asset.name,
        category: IxDownloadCategory.release,
        // 大附件优先多连接：服务端不支持 Range 时中枢层自动回退。
        connections: widget.surface.settings.settings.downloadConnections,
        // GitHub 提供的 sha256；有则下载后校验，没有则如实标记「未校验」。
        expectedSha256: IxPresign.normalizeDigest(asset.raw['digest']),
      );
      if (mounted) {
        OgLDownloadNotice.instance.show(context, widget.surface,
            message: _t('addedToDownload', {'name': asset.name}));
      }
    } catch (error) {
      if (mounted) {
        _notifier
            .warning(_t('addDownloadFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// R5：附件详情（点击触发）。展示文件名 / 大小 / 类型 / 下载次数 / 直链，
  /// 并提供「下载」「复制链接」两个动作——**不再点一下就下载**。
  Future<void> _showAssetDetail(GhAsset asset) async {
    if (!mounted) {
      return;
    }
    await ogLShowSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              OgLSpace.xl, OgLSpace.xxs, OgLSpace.xl, OgLSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                asset.name,
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
              const SizedBox(height: OgLSpace.md),
              _assetKeyRow(sheetContext, _t('size'), ghSizeText(asset.size)),
              _assetKeyRow(
                  context, _t('downloadCount'), '${asset.downloadCount}'),
              if (asset.contentType != null && asset.contentType!.isNotEmpty)
                _assetKeyRow(sheetContext, _t('type'), asset.contentType!),
              if (asset.downloadUrl != null && asset.downloadUrl!.isNotEmpty)
                _assetKeyRow(
                    sheetContext, _t('directLink'), asset.downloadUrl!),
              const SizedBox(height: OgLSpace.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_download(asset));
                      },
                      icon: const Icon(OgLIcons.downloadOutlined),
                      label: Text(_t('download')),
                    ),
                  ),
                  const SizedBox(width: OgLSpace.md),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_copyAssetLink(asset));
                      },
                      icon: const Icon(OgLIcons.copy),
                      label: Text(_t('copyLink')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// R5：长按附件的快捷操作（下载 / 复制链接 / 查看详情）。
  Future<void> _showAssetActions(GhAsset asset) async {
    if (!mounted) {
      return;
    }
    await ogLShowSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(OgLIcons.downloadOutlined),
              title: Text(_t('download')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_download(asset));
              },
            ),
            ListTile(
              leading: const Icon(OgLIcons.copy),
              title: Text(_t('copyDownloadLink')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_copyAssetLink(asset));
              },
            ),
            ListTile(
              leading: const Icon(OgLIcons.infoOutline),
              title: Text(_t('viewFileDetail')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_showAssetDetail(asset));
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 复制附件的下载直链（**不**经加速通道，避免把通道地址暴露给用户）。
  Future<void> _copyAssetLink(GhAsset asset) async {
    final String? url = asset.downloadUrl;
    if (url == null || url.isEmpty) {
      _notifier.warning(_t('assetNoUrl'));
      return;
    }
    final bool copied = await ogLCopyText(url, tag: '资产链接');
    if (mounted) {
      if (copied) {
        _notifier.success(_t('copiedDownloadLink'));
      } else {
        _notifier
            .warning(_t('updateFailed', {'error': _t('copyDownloadLink')}));
      }
    }
  }

  Widget _assetKeyRow(BuildContext context, String key, String value) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: OgLSpace.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 键列弹性收缩（长语言标签省略），值列拿更多宽度。
          Flexible(
            flex: 2,
            child: Text(
              key,
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: OgLSpace.md),
          Expanded(
            flex: 3,
            child: SelectableText(value, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }

  Future<void> _copyNotes() async {
    final String text = _release.body ?? '';
    if (text.trim().isEmpty) {
      if (mounted) _notifier.info(_t('noNotes'));
      return;
    }
    final bool copied = await ogLCopyText(text, tag: '发布说明');
    if (mounted) {
      if (copied) {
        _notifier.success(_t('copiedNotes'));
      } else {
        _notifier.warning(_t('updateFailed', {'error': _t('copyNotes')}));
      }
    }
  }

  /// 统一提示入口（Phase 5 后半收敛）：**提示长什么样、什么语气只有一处定义**
  /// （见 [OgLNotifier]，即 `surface/app/notifier.dart`）—— 本页不再自造 SnackBar。
  ///
  /// 语气分工：[OgLNotifier.success] 操作已生效 / [OgLNotifier.info] 普通说明 /
  /// [OgLNotifier.warning] 失败与"被拦下"（权限不足、目标不存在、写回失败…）。
  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<String> marks = <String>[
      if (_release.isDraft) _t('draft'),
      if (_release.isPrerelease) _t('prerelease'),
    ];
    // ★ v30 批3-B（P1-1）：共享标题文案与仓库发布行同源
    //   （`ogLSharedReleaseTitle` = `tagName` + 可选 ` · name`）。
    //   原来这里只有 `tagName`，源侧多一个后缀 → Hero 起飞瞬间换字。
    final String relTitle =
        ogLSharedReleaseTitle(_release.tagName, _release.name);
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        // ★ 批2C #11：删除 / 编辑在途时不得返回——否则页面 pop 出旧
        //   `_changed=false`，刚删掉的发布仍留在列表里（点击即 404）。
        if (_busy) {
          if (mounted) {
            _notifier.info(_t('delete'));
          }
          return;
        }
        if (!didPop && mounted) {
          Navigator.of(context).pop(_changed);
        }
      },
      child: Scaffold(
        appBar: OgLAppBar(
          title: OgLSharedTitle(
            tag: ogLSharedTagReleaseTitle(widget.fullName, _release.tagName),
            child: Text(
              relTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          actions: <Widget>[
            IconButton(
              icon: const Icon(OgLIcons.editOutlined),
              tooltip: _t('edit'),
              onPressed: _busy ? null : _edit,
            ),
            IconButton(
              icon: const Icon(OgLIcons.copyAll),
              tooltip: _t('copyNotes'),
              onPressed: _release.body == null || _release.body!.trim().isEmpty
                  ? null
                  : _copyNotes,
            ),
            IconButton(
              icon: const Icon(OgLIcons.delete),
              tooltip: _t('delete'),
              onPressed: _busy ? null : _delete,
            ),
          ],
        ),
        body: OgLRefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(OgLSpace.lg),
            // ★ v30 批6-C（V-56）：详情页首屏补错峰入场（与首页 / 用户页 /
            //   发现页同一动效语言）；档位 0 / 减少动效时自动直接渲染。
            children: OgLRevealList.of(context, <Widget>[
              Text(
                _release.name == null || _release.name!.isEmpty
                    ? _release.tagName
                    : _release.name!,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: OgLSpace.sm),
              Row(
                children: <Widget>[
                  if (marks.isNotEmpty) ...<Widget>[
                    for (final String mark in marks) ...<Widget>[
                      // ★ v30 批6-C（V-46）：预发布不再占用 `primary`
                      //   （primary 只表示 进行中 / 成功 / 公开）；草稿与预发布
                      //   同归 `neutral`（结束 / 非正式）。
                      OgLStatusPill(mark, tone: OgLTone.neutral),
                      const SizedBox(width: OgLSpace.sm),
                    ],
                  ],
                  Expanded(
                    child: Text(
                      <String>[
                        if (_release.publishedAt != null)
                          _t('publishedAt', {
                            'date': _release.publishedAt!
                                .toIso8601String()
                                .split('T')
                                .first,
                          }),
                        _t('assetsCount', {'count': _release.assets.length}),
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (_release.body != null &&
                  _release.body!.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: OgLSpace.lg),
                Card(
                  elevation: 0,
                  color: theme.colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: OgLRadius.cMd,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(OgLSpace.lg),
                    child: ReadmeView(
                      markdown: _release.body!,
                      // 相对链接 / 锚点基址（HEAD → 默认分支）。
                      linkBase: githubBlobBase(widget.fullName),
                      // 相对图（`![](docs/a.png)`）按仓库 raw 取。
                      imageBase: githubRawBase(widget.fullName),
                      onInvalidLink: (String m) =>
                          OgLNotifier.of(context).warning(m),
                      onOpenLink: (Uri uri) {
                        unawaited(openExternalLink(uri, tag: _t('publish')));
                      },
                      onOpenImage: (BuildContext ctx, ReadmeImageSource source,
                              String alt, String? tag) =>
                          showReadmeImageViewer(ctx,
                              source: source, alt: alt, heroTag: tag),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: OgLSpace.lg),
              const OgLDivider(height: 1),
              OgLSectionHeader(_t('assets'), inset: true),
              if (_release.assets.isEmpty)
                // ★ v30 批6-C（V-41）：内嵌空态走 `compact` 变体（图标 + T2
                //   文案），不再是一句灰字。
                OgLAsyncEmptyPane(
                  icon: OgLIcons.inventory2Outlined,
                  text: _t('noAssets'),
                  compact: true,
                )
              else
                for (final GhAsset asset in _release.assets)
                  Card(
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: OgLRadius.cMd,
                    ),
                    child: ListTile(
                      leading: const OgLTonalIcon(
                        OgLIcons.inventory2Outlined,
                      ),
                      title: Text(
                        asset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        _t('assetMeta', {
                          'size': ghSizeText(asset.size),
                          'count': asset.downloadCount
                        }),
                      ),
                      // ★ v29 B6：去掉 `VisualDensity.compact`（命中区 40 → 48dp，
                      //   由 iconButtonTheme 的 minTouch 兜底）。
                      trailing: IconButton(
                        icon: const Icon(OgLIcons.moreHoriz,
                            size: OgLIconSize.md),
                        tooltip: _t('assetActions'),
                        onPressed: () => unawaited(_showAssetActions(asset)),
                      ),
                      // R5：点击**先看详情**（不再直接触发下载）；长按弹出快捷操作。
                      // ★ IN-02：快捷操作另给可见按钮（桌面无长按习惯）。
                      onTap: () => unawaited(_showAssetDetail(asset)),
                      onLongPress: () => unawaited(_showAssetActions(asset)),
                    ),
                  ),
              const SizedBox(height: OgLSpace.xl),
            ]),
          ),
        ),
      ),
    );
  }
}

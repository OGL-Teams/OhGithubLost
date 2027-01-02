/// L3 展示级 · Gist 详情（查看 / 编辑 / 删除文件）。
///
/// 单文件内容可能被服务端截断（`truncated: true`）；此时回退用
/// `raw_url` 拉全文，**绝不把"被截断的内容"当成完整内容展示**。
/// 拉全文失败时如实降级：卡片上标注「内容可能被截断」
/// （见 `_GistFile.truncated`），而不是静默展示残缺内容。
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
import '../controller/notice_center.dart';
import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/editor/code_editor_field.dart';
import '../view/widgets/forms/og_l_form_error.dart';
import '../view/widgets/rows/og_l_list.dart';
import './download_manager_page.dart';
import './og_l_app.dart';

/// 取 `gist_detail_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'gist_detail_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 一个 Gist 文件（内容已解析）。
class _GistFile {
  const _GistFile({
    required this.name,
    required this.language,
    required this.content,
    required this.size,
    required this.truncated,
    required this.rawUrl,
  });

  final String name;
  final String language;
  final String content;
  final int size;

  /// raw 附件地址（`raw_url`；Gist 的 raw 是**匿名可取**的公开地址）。
  final String rawUrl;

  /// 内容**可能被截断**：服务端标了 `truncated` 且 raw 拉全文失败。
  /// 界面据此在卡片上标注，绝不把它当完整内容展示。
  final bool truncated;
}

/// 一个 Gist（文件已解析）。
class _GistDetail {
  const _GistDetail({
    required this.description,
    required this.isPublic,
    required this.htmlUrl,
    required this.files,
  });

  final String description;
  final bool isPublic;
  final String htmlUrl;
  final List<_GistFile> files;
}

/// Gist 详情页。
class GistDetailPage extends StatefulWidget {
  /// 创建页面。
  const GistDetailPage({
    required this.surface,
    required this.gistId,
    super.key,
    this.sharedGistId,
  });

  /// 与列表行共享的 gist id（给 Hero tag 用；可空）。
  final String? sharedGistId;

  /// 表面桥。
  final SurfaceBridge surface;

  /// Gist ID。
  final String gistId;

  @override
  State<GistDetailPage> createState() => _GistDetailPageState();
}

class _GistDetailPageState extends State<GistDetailPage> {
  AsyncController<_GistDetail>? _detail;
  bool _busy = false;

  /// 编辑对话框控制器随 State 释放，避免 pop 同帧 dispose（P2-7）。
  TextEditingController? _editFileController;

  /// 编辑成功置位，返回列表时带回，列表据此刷新（P2-2）。
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _detailC().loadIfNeeded();
  }

  @override
  void dispose() {
    _detail?.dispose();
    _editFileController?.dispose();
    super.dispose();
  }

  AsyncController<_GistDetail> _detailC() {
    final existing = _detail;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<_GistDetail>(
      label: _t('title'),
      isEmpty: (_GistDetail value) => value.files.isEmpty,
      loader: () async {
        final Map<String, dynamic>? gist = await widget.surface.domain.api.gist(
          widget.gistId,
        );
        if (gist == null) {
          // 抛 presentation 层可识别的类型：否则 ogLUserError 会兜成
          // 「操作未完成，请稍后重试」，用户会反复重试必然失败的 404。
          throw GhNotFoundException('/gists/${widget.gistId}');
        }
        final Object? filesRaw = gist['files'];
        final List<_GistFile> files = <_GistFile>[];
        if (filesRaw is Map<Object?, Object?>) {
          for (final Object? value in filesRaw.values) {
            if (value is! Map<Object?, Object?>) {
              continue;
            }
            final Map<String, dynamic> f = Map<String, dynamic>.from(value);
            final String name = ghStr(f, 'filename');
            String content = ghStr(f, 'content');
            final bool truncated = f['truncated'] == true;
            final String rawUrl = ghStr(f, 'raw_url');
            // 服务端标了截断（或内容为空）→ 回退 raw 拉全文。
            // 拉不到就把"可能被截断"如实带进 `_GistFile`：卡片会标注
            // 「内容可能被截断」，**绝不把被截断的内容当完整展示**。
            bool truncatedUnresolved = truncated;
            if (truncated || content.isEmpty) {
              if (rawUrl.isNotEmpty) {
                try {
                  content = await widget.surface.domain.api.rawText(rawUrl);
                  truncatedUnresolved = false; // 拿到全文：解除标注。
                } catch (_) {
                  // raw 拉全文失败：**显式**置位（不看服务端 flag）——
                  // 回退失败本身就意味着手上这份内容不能保证完整，
                  // 由卡片标注「内容可能被截断」，绝不冒充完整内容。
                  truncatedUnresolved = true;
                }
              }
            }
            files.add(
              _GistFile(
                name: name,
                language: ghStr(f, 'language'),
                content: content,
                size: ghInt(f, 'size'),
                truncated: truncatedUnresolved,
                rawUrl: rawUrl,
              ),
            );
          }
        }
        return _GistDetail(
          description: ghStr(gist, 'description'),
          isPublic: gist['public'] == true,
          htmlUrl: ghStr(gist, 'html_url'),
          files: files,
        );
      },
    );
    _detail = controller;
    return controller;
  }

  Future<void> _editFile(_GistFile file) async {
    // ★ 批2C #2：截断文件（内容可能只是前半截）**不得编辑**——保存会把
    //   截断文本整份写回远端、永久覆盖原文件。入口再拦一次（按钮也已禁用）。
    if (file.truncated) {
      if (mounted) {
        OgLNotifier.of(context).warning(_t('truncatedWarning'));
      }
      return;
    }
    // P1-3：请求放进对话框内，失败保留输入；成功才 pop。
    final TextEditingController controller = TextEditingController(
      text: file.content,
    );
    _editFileController?.dispose(); // 多次编辑：先释放上一轮控制器
    _editFileController = controller;
    bool saving = false;
    bool savedOk = false;
    String? err;

    final bool? updated = await ogLShowDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          // ★ 5A P2-2：保存中拦系统返回，避免对话框关闭后 setLocal 倒台。
          builder: (BuildContext ctx, StateSetter setLocal) => PopScope(
            canPop: !saving,
            child: AlertDialog(
              title: Text(_t('editFileName', {'name': file.name})),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextField(
                      controller: controller,
                      enabled: !saving,
                      minLines: 10,
                      maxLines: 20,
                      style: const TextStyle(
                        fontFamily: kOglMonoFamily,
                        fontSize: OgLFont.monoMd,
                      ),
                      // ★ v30 批6-A（V-10）：此前是**裸 `OutlineInputBorder()`**
                      //   = MD3 默认 4dp 直角描边，与主题的「cSm(8) 无描边填充」
                      //   正面冲突（全站唯一方框带边的输入框）。现在不写 `border`
                      //   —— 继承 `inputDecorationTheme`（填充 + cSm + 聚焦描边）。
                      decoration: const InputDecoration(),
                    ),
                    // ★ 批5-A（AA-26）：校验错误条此前凭空插入 → 弹层高度
                    //   瞬跳。`AnimatedSize` 让错误槽高度走档位表（档位 0 即
                    //   今天的瞬时表现）。
                    AnimatedSize(
                      duration: OgLAnim.fast(context),
                      curve: OgLAnim.curve(context),
                      alignment: Alignment.topCenter,
                      child: err == null
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(
                                top: OgLSpace.sm,
                              ),
                              child: OgLFormErrorCard(err!),
                            ),
                    ),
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
                          setLocal(() {
                            saving = true;
                            err = null;
                          });
                          try {
                            await widget.surface.domain.api.updateGist(
                              widget.gistId,
                              files: <String, String?>{
                                file.name: controller.text
                              },
                            );
                            savedOk = true;
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop(true);
                            }
                          } catch (error) {
                            OgLAppLog.instance.add(
                              'Gist',
                              _t('updateFailed', {
                                'error': ogLUserError(error),
                              }),
                              severity: OgLNoticeSeverity.critical,
                            );
                            if (ctx.mounted) {
                              setLocal(() {
                                saving = false;
                                err = _t('saveFailed', {
                                  'error': ogLUserError(error),
                                });
                              });
                            }
                          }
                        },
                  child: Text(_t('save')),
                ),
              ],
            ),
          ),
        );
      },
    );
    // savedOk：保存已成功但对话框被系统返回关掉时仍要刷新与提示。
    if ((updated != true && !savedOk) || !mounted) {
      return;
    }
    OgLAppLog.instance.result('Gist', _t('updated'), file.name);
    OgLNotifier.of(context).success(_t('saved'));
    setState(() => _changed = true);
    await _detailC().load();
  }

  Future<void> _deleteGist() async {
    final bool? confirmed = await ogLDangerConfirm(
      context: context,
      title: _t('deleteTitle'),
      body: _t('deleteDesc'),
      actionText: _t('delete'),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.deleteGist(widget.gistId);
      OgLAppLog.instance.result('Gist', _t('deleted'), widget.gistId);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      OgLAppLog.instance.add(
        'Gist',
        _t('deleteFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('deleteFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 下载 Gist 文件（raw 附件）。
  ///
  /// Gist 的 raw 地址匿名可取（无令牌参与），所以这里的加速**不涉及令牌出口**；
  /// 是否走通道由 `OgLAccelScope.gistFile`（默认关）与 `ogLAccelCandidates`
  /// 统一判定：命中就只给 `前缀 + raw` 这一项 —— **没有降级、没有兜底**，
  /// 失败如实报错。
  Future<void> _downloadFile(BuildContext context, _GistFile file) async {
    final List<String> prefixes = widget.surface.settings.settings
        .accelPrefixesFor(OgLAccelScope.gistFile);
    final List<String> candidates = ogLAccelCandidates(
      url: file.rawUrl,
      prefixes: prefixes,
      family: OgLAccelFamily.raw,
      bytes: file.size <= 0 ? null : file.size,
      // Gist raw 是公开地址：repoPrivate 恒 false，不涉及私有令牌。
      repoPrivate: false,
    );
    try {
      await widget.surface.domain.downloads.enqueue(
        url: candidates.first,
        fallbackUrls: candidates.skip(1).toList(),
        fileName: file.name,
        category: IxDownloadCategory.gist,
        connections: widget.surface.settings.settings.downloadConnections,
      );
      if (!context.mounted) {
        return;
      }
      // ★ C-17：与 Release / 仓库文件 / Action 产物统一——用
      //   OgLDownloadNotice 发「已入队」提示，自带「查看下载」动作。
      //   旧实现只用 OgLNotifier.info，用户没有一键进入下载管理页的入口。
      OgLDownloadNotice.instance.show(
        context,
        widget.surface,
        message: _t('downloadQueued', {'name': file.name}),
        kind: DownloadNoticeKind.queued,
        rootContext: OgLApp.navigatorKey.currentContext,
      );
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      OgLNotifier.of(
        context,
      ).warning(_t(
          'downloadFailed', {'name': file.name, 'error': ogLUserError(error)}));
    }
  }

  Future<void> _copy(_GistFile file) async {
    final bool ok =
        await ogLCopyText(file.content, tag: 'Gist 文件'); // i18n-allow: 日志/复制标签
    if (!mounted) {
      return;
    }
    if (ok) {
      OgLNotifier.of(context).success(_t('copiedFile', {'name': file.name}));
    } else {
      OgLNotifier.of(context)
          .warning(OgLI18n.instance.t('common', 'copyFailed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        // ★ 5A P2-3：删除在途时不返回——否则成功后列表仍是旧数据。
        if (_busy) {
          return;
        }
        if (!didPop && mounted) {
          Navigator.of(context).pop(_changed);
        }
      },
      child: Scaffold(
        // MD3 统一应用栏：OgLAppBar（PreferredSizeWidget），返回/删除动作
        // 收进 leading/actions（对齐 settings_page 批 7A 模式）。
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            OgLAppBar(
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  OgLSharedElement(
                    tag: ogLSharedTagGistIcon(widget.sharedGistId ?? ''),
                    material: false,
                    child: Icon(
                      OgLIcons.articleOutlined,
                      size: OgLIconSize.md,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: OgLSpace.sm),
                  Flexible(
                    // ★ v29 2批A C1：此前这里是 `OgLSharedTitle(tag: …)`，
                    //   tag 由 gist 标题共享函数生成 —— 但列表页（gists_page）
                    //   从来没有同 tag 的源侧节点（只共享了图标），共享标题是
                    //   单向死代码；而且目标侧文案是静态页面标题「Gist 详情」，
                    //   与源侧的 gist 描述文字**内容不一致**，就算补上也会让
                    //   文字在飞行中被换掉。因此保留图标共享、标题改回普通
                    //   Text（截图与文案完全不变，只是不再做无意义的 Hero）。
                    child: Text(_t('title')),
                  ),
                ],
              ),
              leading: Builder(
                builder: (BuildContext barContext) {
                  // 返回键只在"确实能 pop"时出现——根路由上摆一个会把
                  // 整个应用退掉的箭头是错的（对齐 code_editor_page）。
                  if (!Navigator.of(barContext).canPop()) {
                    return const SizedBox(width: OgLSpace.lg);
                  }
                  return IconButton(
                    icon: const Icon(OgLIcons.arrowBack),
                    tooltip: OgLI18n.instance.t('common', 'close'),
                    onPressed: () => Navigator.of(barContext).maybePop(),
                  );
                },
              ),
              actions: <Widget>[
                IconButton(
                  // ★ 批5-A（AA-25）：删除要两跳网络请求，此前 `_busy` 只把
                  //   按钮置灰、零反馈；忙碌时图标位换成行内 spinner
                  //   （两子项同尺寸，应用栏不会跳）。
                  icon: OgLSurfaceSwitch(
                    child: KeyedSubtree(
                      key: ValueKey<String>(
                        _busy ? 'gist-del-busy' : 'gist-del-idle',
                      ),
                      child: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: OgLInlineSpinner(),
                            )
                          : const Icon(OgLIcons.delete),
                    ),
                  ),
                  tooltip: _t('deleteTitle'),
                  onPressed: _busy ? null : _deleteGist,
                ),
              ],
            ),
            Expanded(
              child: AsyncView<_GistDetail>(
                controller: _detailC(),
                emptyIcon: OgLIcons.articleOutlined,
                emptyText: _t('noFiles'),
                emptyAction: FilledButton.tonal(
                  onPressed: () => unawaited(_detailC().load()),
                  child:
                      Text(OgLI18n.instance.t('common', 'emptyActionRefresh')),
                ),
                builder: (BuildContext context, _GistDetail detail) =>
                    OgLRefreshIndicator(
                  onRefresh: () => _detailC().load(),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(OgLSpace.lg),
                    children: OgLRevealList.of(context, <Widget>[
                      Text(
                        detail.description.isEmpty
                            ? _t('noDescription')
                            : detail.description,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: OgLSpace.xxs),
                      Row(
                        children: <Widget>[
                          OgLStatusPill(
                            detail.isPublic ? _t('public') : _t('private'),
                            tone: detail.isPublic
                                ? OgLTone.primary
                                : OgLTone.neutral,
                          ),
                          const SizedBox(width: OgLSpace.sm),
                          Text(
                            _t('fileCount', <String, Object?>{
                              'count': detail.files.length,
                            }),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                      if (detail.htmlUrl.isNotEmpty) ...<Widget>[
                        const SizedBox(height: OgLSpace.sm),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: () {
                              unawaited(
                                openLinkOrCopy(
                                  context,
                                  detail.htmlUrl,
                                  tag: 'Gist',
                                ),
                              );
                            },
                            icon: const Icon(OgLIcons.openExternal),
                            label: Text(_t('openInBrowser')),
                          ),
                        ),
                      ],
                      const SizedBox(height: OgLSpace.lg),
                      const Divider(),
                      for (final _GistFile file in detail.files)
                        Card(
                          elevation: 0,
                          color: theme.colorScheme.surfaceContainerLow,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: OgLRadius.cMd,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  OgLSpace.md,
                                  OgLSpace.sm,
                                  OgLSpace.xxs,
                                  OgLSpace.sm,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    const OgLTonalIcon(
                                      OgLIcons.descriptionOutlined,
                                      size: OgLIconSize.avatar,
                                      iconSize: OgLIconSize.lg,
                                    ),
                                    const SizedBox(width: OgLSpace.sm),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            file.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: kOglMonoFamily,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            ghSizeText(file.size),
                                            style: theme.textTheme.bodySmall,
                                          ),
                                          // 内容可能被截断（服务端截断 + raw 回退失败）：
                                          // 在卡片上如实标注，绝不冒充完整内容。
                                          if (file.truncated)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: OgLSpace.xxs,
                                              ),
                                              child: Row(
                                                children: <Widget>[
                                                  Icon(
                                                    OgLIcons
                                                        .warningAmberRounded,
                                                    size: OgLIconSize.xs,
                                                    color:
                                                        theme.colorScheme.error,
                                                  ),
                                                  const SizedBox(
                                                    width: OgLSpace.xxs,
                                                  ),
                                                  Flexible(
                                                    child: Text(
                                                      _t('truncatedWarning'),
                                                      style: theme
                                                          .textTheme.bodySmall
                                                          ?.copyWith(
                                                        color: theme
                                                            .colorScheme.error,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(OgLIcons.copyAll),
                                      tooltip: _t('copyContent'),
                                      onPressed: () => unawaited(_copy(file)),
                                    ),
                                    // 下载 raw 附件：加速与否由 `OgLAccelScope.gistFile`
                                    // 决定（默认关；没有 raw_url 时按钮不出现）。
                                    if (file.rawUrl.isNotEmpty)
                                      IconButton(
                                        icon: const Icon(
                                            OgLIcons.downloadOutlined),
                                        tooltip: _t('downloadFile'),
                                        onPressed: () => unawaited(
                                            _downloadFile(context, file)),
                                      ),
                                    IconButton(
                                      icon: const Icon(OgLIcons.editOutlined),
                                      // ★ 批2C #2：截断文件禁用编辑（提示语见
                                      //   卡片上的 truncatedWarning）。
                                      tooltip: file.truncated
                                          ? _t('truncatedWarning')
                                          : _t('edit'),
                                      onPressed: _busy || file.truncated
                                          ? null
                                          : () => unawaited(_editFile(file)),
                                    ),
                                  ],
                                ),
                              ),
                              if (file.content.isEmpty)
                                Padding(
                                  padding: EdgeInsets.all(OgLSpace.lg),
                                  child: Text(_t('emptyOrUnreadable')),
                                )
                              else
                                // 每个文件给定**确定高度**：re_editor 的 `_CodeField`
                                // 在无界高度（ListView 直接子项）里会触发布局断言。
                                // 半屏高兼顾「一屏内能看到内容」与「多个文件不会一次撑爆」。
                                SizedBox(
                                  height:
                                      MediaQuery.sizeOf(context).height * 0.5,
                                  child: OgLCodeViewer(
                                    code: file.content,
                                    path: file.name,
                                    language: file.language,
                                    showLineNumbers: false,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: OgLSpace.xl),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

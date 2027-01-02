/// L3 展示级 · 下载管理（列表 + 进度 + 控制）。
///
/// - 逐条展示：文件名、分类、状态、大小 / 进度、速率；
/// - 控制：暂停 / 继续 / 取消 / 重试 / 移除 / 打开 / 复制路径；
/// - 数据来自中枢层的 [IxDownloadManager]（进度节流广播）。
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../kernel/diagnostics.dart';
import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/notice_center.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/og_l_list.dart';
import './download_task_parts.dart';
import './ix_notice_strip.dart';
import './og_l_app.dart';

/// 取 `download_manager_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'download_manager_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 提示样式枚举：4 种通知共用一个入口（避免页面内 SnackBar 风格不统一）。
enum DownloadNoticeKind { queued, success, warning, info }

/// 下载相关提示（**整个项目统一通过这一处**）。
///
/// ## 设计要点
/// 1. **风格一致**：所有下载提示用同一种 SnackBar（floating + 8s + accent color + 关闭按钮），
///    不再让调用方选位置/时长/颜色；
/// 2. **不堆 5 个第三方包**：仅依赖 `ScaffoldMessenger`（Flutter 内建）；
/// 3. **幂等**：`force=false`（默认）时若 600ms 内出现同 message 不再弹第二个，
///    避免「连点下载」刷屏；
/// 4. **i18n 优先**：`message` 接受已翻译字符串或 i18n key（自动 `OgLI18n.t` 兜底）；
/// 5. **不重复顶部 `ogLShowDownloadQueued` 与页面内 `OgLNotifier.of` 两套实现**：
///    5 个历史调用点全部迁到 [SurfaceBridge.notifyDownload] 同一处。
class OgLDownloadNotice {
  /// 单例（全局一根 SnackBar 总线，无跨 surface 状态）。
  OgLDownloadNotice._();
  static final OgLDownloadNotice instance = OgLDownloadNotice._();

  /// 上次弹出时间戳（毫秒）—— 幂等保护。
  int _lastShownMs = 0;

  /// 上次 message 签名（哈希字符串去重）。
  String _lastSignature = '';

  /// 在 root 上下文弹一条下载相关提示（不要求调用方传 ScaffoldMessenger）。
  ///
  /// [surface] 仅用于「查看下载」动作跳转。
  /// [message] 已翻译文本，调用方负责传 i18n 后的串。
  /// [kind] 决定 SnackBar 颜色（queued/info=accent、success=正、warning=错误色）。
  /// [rootContext] 可选：跳转「查看下载」用的**应用根 context**（旧页面
  ///   context 在 SnackBar 驻留 8s 内可能已被弹出——用它 push 不可靠）。
  ///   不传时用全局 [OgLApp.navigatorKey]；两者都不可用则降级为
  ///   「复制管理页路径 + 提示」，**绝不静默失败**。
  void show(
    BuildContext context,
    SurfaceBridge surface, {
    required String message,
    DownloadNoticeKind kind = DownloadNoticeKind.queued,
    String? actionLabel,
    VoidCallback? onAction,
    bool force = false,
    BuildContext? rootContext,
  }) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final String signature = '$kind|$message';
    if (!force && signature == _lastSignature && now - _lastShownMs < 600) {
      return; // 同 600ms 内的同内容提示：跳过避免刷屏
    }
    _lastSignature = signature;
    _lastShownMs = now;

    // 三色映射 / 图标 / 时长 / 悬浮留隙全部收编到 OgLNotifier 统一出口：
    // 下载页不再自建 SnackBar（queued/info → info，success/warning 原样）。
    final OgLNoticeTone tone = switch (kind) {
      DownloadNoticeKind.queued ||
      DownloadNoticeKind.info =>
        OgLNoticeTone.info,
      DownloadNoticeKind.success => OgLNoticeTone.success,
      DownloadNoticeKind.warning => OgLNoticeTone.warning,
    };
    final String? label = actionLabel ??
        ((kind == DownloadNoticeKind.queued)
            ? OgLI18n.instance.t('common', 'viewDownloads')
            : null);
    final VoidCallback? handler = onAction ??
        ((kind == DownloadNoticeKind.queued)
            ? () => _jumpToManager(
                  context,
                  surface,
                  rootContext: rootContext,
                )
            : null);
    OgLNotifier.of(context).notice(
      message,
      tone: tone,
      actionLabel: label,
      onAction: handler,
      replace: true, // 替代原先 hideCurrentSnackBar 的强拆。
    );
  }

  /// 跳到下载管理页（「查看下载」动作）。
  ///
  /// ★ 跳转一律走**应用根 Navigator**：SnackBar 常驻 8s，期间用户可能已离开
  ///   发起页 —— 用旧页面的 context push 不可靠（Navigator 不在它的祖先链里
  ///   时直接抛错）。优先级：
  ///   1. [rootContext]（调用方显式给的根 context，可测试注入）；
  ///   2. `OgLApp.navigatorKey`（应用根，与 `OgLNoticeHost` 同一机制）；
  ///   3. 都不可用 → 降级为「复制管理页路径 + 明确提示」，**绝不静默失败**。
  void _jumpToManager(
    BuildContext context,
    SurfaceBridge surface, {
    BuildContext? rootContext,
  }) {
    if (rootContext != null) {
      Navigator.of(rootContext).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => DownloadManagerPage(surface: surface),
        ),
      );
      return;
    }
    final BuildContext? rootCtx = OgLApp.navigatorKey.currentContext;
    if (rootCtx != null) {
      Navigator.of(rootCtx).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => DownloadManagerPage(surface: surface),
        ),
      );
      return;
    }
    // 降级：根 Navigator 未就绪（极端时序）。给用户一条明确出路。
    // ★ C-18：不得再用发起页 context 弹提示——SnackBar 常驻 8s，
    //   此时该页可能已 dispose，用旧 context 会抛错。改为纯剪贴板 +
    //   只在根 context 可用时给一条明确提示；根也没有就仅复制并留日志。
    unawaited(ogLCopyText('/download', tag: '下载管理页'));
    final BuildContext? fallbackCtx =
        rootContext ?? OgLApp.navigatorKey.currentContext;
    if (fallbackCtx != null) {
      OgLDownloadNotice.instance.show(
        fallbackCtx,
        surface,
        message: _t('viewDownloadsFallback'),
        kind: DownloadNoticeKind.info,
        actionLabel: null,
        onAction: null,
        force: true,
      );
    }
  }
}

/// 下载管理页。
class DownloadManagerPage extends StatefulWidget {
  /// 创建页面。
  const DownloadManagerPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<DownloadManagerPage> createState() => _DownloadManagerPageState();
}

class _DownloadManagerPageState extends State<DownloadManagerPage> {
  /// 上次被移除的任务（供「撤销移除」恢复列表位置）。
  ///
  /// 只保留一条：移除是高频误触操作，但撤销多步会变成"历史管理"，
  /// 超出本页职责。移除后立即出现撤销入口，下一次移除覆盖它。
  IxDownloadTask? _lastRemoved;

  /// 撤销条自动收起定时器（等待语义，复用通知带动作的驻留时长 `kNotifierActionDuration`）。
  Timer? _undoTimer;

  @override
  void initState() {
    super.initState();
    _ingestDownloadDiagnostics();
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    super.dispose();
  }

  /// ★ 审计 A#7 / C1：`IxNotificationCenter.ingestDiagnostics` 全仓 0 调用点
  /// （能力是死代码）——进入下载管理页时把**当前失败任务**的诊断导入一次，
  /// 让通知中心（告警条 / 通知中心页）看得见进入本页之前就已失败的下载。
  ///
  /// 内核诊断快照不经桥暴露（不为此新增桥方法），所以从 `domain.downloads`
  /// 的现存任务按其 `error`（含事件码）构造 [KernelLogEntry]；只在
  /// warn/error 级别（`ingestDiagnostics` 自身也按此过滤）。**绝不抛出**：
  /// 导入失败只影响历史回填，不影响下载页。
  void _ingestDownloadDiagnostics() {
    try {
      final List<KernelLogEntry> entries = <KernelLogEntry>[];
      for (final IxDownloadTask task in widget.surface.domain.downloads.tasks) {
        final IxDownloadError? error = task.error;
        if (error == null) {
          continue;
        }
        entries.add(
          KernelLogEntry(
            timestamp: task.createdAt,
            level: error.kind == IxDownloadErrorKind.integrity
                ? KernelLogLevel.error
                : KernelLogLevel.warn,
            tag: 'DL',
            message: error.message,
            code: error.code,
            data: <String, Object?>{'task': task.id, 'file': task.fileName},
          ),
        );
      }
      if (entries.isEmpty) {
        return;
      }
      widget.surface.domain.notifications.ingestDiagnostics(entries);
    } catch (_) {
      // 诊断导入是旁路：任何异常都不该让下载页打不开。
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SurfaceBridge surface = widget.surface;
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('title')),
        // 两个批量动作都**依赖任务状态**：没有失败项 / 没有已结束项时禁用
        // （点了什么也不发生且无反馈，比禁用更糟）；因此要跟着下载广播重建。
        actions: <Widget>[
          ListenableBuilder(
            listenable: surface.downloadsListenable,
            builder: (BuildContext context, Widget? _) {
              final List<IxDownloadTask> tasks = surface.downloadTasks;
              final bool hasFailed = tasks.any(
                (IxDownloadTask t) =>
                    t.status == IxDownloadStatus.failed ||
                    t.status == IxDownloadStatus.canceled,
              );
              final bool hasFinished = tasks.any(
                (IxDownloadTask t) =>
                    t.status == IxDownloadStatus.completed ||
                    t.status == IxDownloadStatus.failed ||
                    t.status == IxDownloadStatus.canceled,
              );
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // 失败/取消的任务逐个点「重试」太累：一键重来全部失败项。
                  IconButton(
                    tooltip: _t('retryAllFailed'),
                    icon: const Icon(OgLIcons.retryAll),
                    onPressed:
                        hasFailed ? () => _retryAllFailed(surface) : null,
                  ),
                  IconButton(
                    tooltip: _t('clearFinished'),
                    icon: const Icon(OgLIcons.cleaningServicesOutlined),
                    onPressed: hasFinished
                        ? () => _confirmClearFinished(surface)
                        : null,
                  ),
                ],
              );
            },
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          // 运行告警条（审计 A #7）：`IxNotificationCenter` 的唯一渲染者，
          // 下载失败 / 校验未完成 / 完成都经它落地；空时零高度。
          IxNoticeStrip.of(surface),
          // 撤销条：移除后立刻出现，点一下把任务放回列表。
          // ★ 批5-A（AA-15）：出现时此前是凭空插入（零过渡）。用 `OgLReveal`
          //   按「被移除的任务 id」为键淡入一次；同一任务的条重建不重播。
          //   注意：本文件被 `test/surface/download_page_enhancements_test.dart`
          //   明禁隐式尺寸动效组件（与 motion_audit 同源纪律），因此**不做高度
          //   收拢** —— 收拢需尺寸过渡组件，留待下一批裁决。
          if (_lastRemoved != null)
            OgLReveal(
              key: ValueKey<String>('dl-undo-${_lastRemoved!.id}'),
              delay: Duration.zero,
              child: Material(
                color: theme.colorScheme.secondaryContainer,
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    OgLIcons.undo,
                    size: OgLIconSize.md,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                  title: Text(
                    _t('removedItem', {'name': _lastRemoved!.fileName}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                  trailing: TextButton(
                    onPressed: _undoRemove,
                    child: Text(
                      _t('undoRemove'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: ListenableBuilder(
              listenable: surface.downloadsListenable,
              builder: (BuildContext context, Widget? _) {
                // ★ 注意：`ListenableBuilder.builder` 的第二参是 `Widget?`
                //   （子节点槽位），**不是** listenable 的当前值 —— 后者是
                //   `ValueListenableBuilder` 的行为。这里必须自己从桥读快照。
                final List<IxDownloadTask> tasks = surface.downloadTasks;
                // ★ 批5-A（AA-16）：注释一直写着「带切换淡入」，但代码是
                //   裸 return —— 空态 ↔ 列表之间是硬切。两态包进
                //   `OgLSurfaceSwitch`（键只区分两态；本页 5Hz 重建时键
                //   不变 → 不重播、不丢滚动位置）。
                if (tasks.isEmpty) {
                  // 统一空态组件（与其它页面同结构/同字阶/带切换淡入）。
                  return OgLSurfaceSwitch(
                    child: KeyedSubtree(
                      key: const ValueKey<String>('dl-empty'),
                      child: OgLAsyncEmptyPane(
                        icon: OgLIcons.downloadOutlined,
                        text: _t('empty'),
                        subtitle: _t('emptyHint'),
                        // 列表类页面：空态置顶（下方留白不再"悬空居中"）。
                        // 不挂 CTA：本页没有可用的「去发现」现成文案键（本轮不新增 i18n 键）。
                        topAligned: true,
                      ),
                    ),
                  );
                }
                return OgLSurfaceSwitch(
                  child: KeyedSubtree(
                    key: const ValueKey<String>('dl-list'),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(OgLSpace.lg),
                      itemCount: tasks.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const SizedBox(height: OgLSpace.sm),
                      itemBuilder: (BuildContext context, int index) {
                        // 重建期间 tasks 可能已变短，越界兜底。
                        if (index < 0 || index >= tasks.length) {
                          return const SizedBox.shrink();
                        }
                        final IxDownloadTask task = tasks[index];
                        // ★ B1：稳定 Key —— 新任务永远插在索引 0、旧行整体后移；
                        //   没有 Key 时 Flutter 按位置复用 Element，行的
                        //   `_shown/_settled` 与进度条 Tween 会挂到别人的任务上
                        //   （新下载一出来就"80%"）。Key 绑任务 id 即可根治。
                        return OgLReveal(
                          key: ValueKey<String>('dl-${task.id}'),
                          delay: OgLAnim.staggerOf(context, index),
                          allowBlur: index < 6,
                          // ★ B13：每 200ms 全列表重建，单卡重绘隔离在自有图层内。
                          child: RepaintBoundary(
                            child: _taskCard(context, theme, task),
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 一键重试**全部**失败 / 已取消的任务（逐个点太累）。
  Future<void> _retryAllFailed(SurfaceBridge surface) async {
    final List<IxDownloadTask> failed = surface.downloadTasks
        .where(
          (IxDownloadTask t) =>
              t.status == IxDownloadStatus.failed ||
              t.status == IxDownloadStatus.canceled,
        )
        .toList();
    if (failed.isEmpty) {
      OgLDownloadNotice.instance.show(
        context,
        surface,
        message: _t('noFailedToRetry'),
        kind: DownloadNoticeKind.info,
        actionLabel: null,
        onAction: null,
      );
      return;
    }
    // ★ 审计 b4c #9：retry 返回是否**真的**重新入队；按实际成功数汇总，
    //   不再无条件宣称"已重试 n 项"（spec 已清 / 被忽略时应如实减少）。
    int retried = 0;
    for (final IxDownloadTask task in failed) {
      try {
        if (await surface.retryDownload(task.id)) {
          retried++;
        }
      } on Object catch (_) {
        // 单条重试失败不能让整批中断；落日志由中枢层处理。
        OgLAppLog.instance.add('下载', '重试失败，继续处理下一项：${task.fileName}',
            severity: OgLNoticeSeverity.warning);
      }
    }
    if (mounted) {
      OgLDownloadNotice.instance.show(
        context,
        surface,
        message: retried > 0
            ? _t('retriedCount', {'n': retried})
            : _t('noFailedToRetry'),
        kind:
            retried > 0 ? DownloadNoticeKind.success : DownloadNoticeKind.info,
      );
    }
  }

  /// 记录被移除的任务（供撤销条显示）。
  void _noteRemoved(IxDownloadTask task) {
    // ★ B11：撤销窗口自动收起（与通知带动作的驻留时长同一个令牌，
    //   不私造时长——`motion_audit` 也要求时长只能来自档位表/令牌）。
    _undoTimer?.cancel();
    _undoTimer = Timer(kNotifierActionDuration, () {
      if (mounted) {
        setState(() => _lastRemoved = null);
      }
    });
    setState(() => _lastRemoved = task);
  }

  /// 「清理已结束」：先确认再执行（`clearFinished` 不可撤销）。
  Future<void> _confirmClearFinished(SurfaceBridge surface) async {
    final bool? confirmed = await confirmClearFinishedDialog(context);
    if (confirmed != true || !mounted) {
      return;
    }
    surface.clearFinishedDownloads();
  }

  /// 撤销上次移除：把任务重新入列（重新走一遍下载）。
  ///
  /// 说明：本页只保存**元数据**（id / 文件名 / 地址），真正重新下载由
  /// 中枢层 `retry` 完成——所以撤销 = 重新入队，不是"恢复已完成的文件"。
  Future<void> _undoRemove() async {
    final IxDownloadTask? task = _lastRemoved;
    if (task == null) {
      return;
    }
    setState(() => _lastRemoved = null);
    // ★ C-05：撤销移除必须真正把任务放回列表（旧实现调 retry(id)，
    //   但 remove 已清 spec/快照 → 死路）。
    await widget.surface.restoreDownload(task);
  }

  Widget _taskCard(BuildContext context, ThemeData theme, IxDownloadTask task) {
    // 失败原因按结构化分类映射本地化文案（不回显域层中文 message）。
    final String? errorLine = downloadErrorLineOf(task);
    final bool active = task.status == IxDownloadStatus.running;
    final bool paused = task.status == IxDownloadStatus.paused;
    final bool done = task.status == IxDownloadStatus.completed;
    final bool failed = task.status == IxDownloadStatus.failed;
    final OgLTone tone =
        failed ? OgLTone.error : (active ? OgLTone.primary : OgLTone.neutral);
    return Card(
      shape: const RoundedRectangleBorder(borderRadius: OgLRadius.cMd),
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(OgLSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                OgLTonalIcon(_iconFor(task.category), tone: tone),
                const SizedBox(width: OgLSpace.md),
                Expanded(
                  child: Text(
                    task.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: OgLSpace.sm),
                // ★ B7：完整性校验三态（通过 / 不匹配 / 未校验）；
                //   未校验（null）不显示 —— 绝不谎称验过。
                DownloadVerifiedBadge(verified: task.verified),
                const SizedBox(width: OgLSpace.xxs),
                OgLStatusPill(downloadStatusLabel(task.status), tone: tone),
              ],
            ),
            const SizedBox(height: OgLSpace.sm),
            // ★ C-11：`begin` 锚定**当前进度**而非 0 —— 库的进度事件
            //   每 200ms 一跳，旧写法每次 build 都从 0 重新插值，
            //   看到的是"进度条反复从头涨"，不是连续推进。
            // ★ D-5：总长未知但后端给了比例（`fraction`）也要画进度条 ——
            //   否则不响应 Content-Length 的资源永远只有一行「总大小未知」，
            //   用户分不清是在下还是卡住。
            if (task.total > 0 || task.fraction != null)
              TweenAnimationBuilder<double>(
                key: ValueKey<String>('progress-${task.id}'),
                // TweenAnimationBuilder 会自动从**上一次的 value** 插值到
                // 新的 end；显式 begin:0 才会强制每次从头重跑（C-11）。
                tween: Tween<double>(end: task.progress),
                duration: OgLAnim.fast(context),
                curve: OgLAnim.curve(context),
                builder: (BuildContext context, double value, Widget? child) =>
                    LinearProgressIndicator(
                  value: value.clamp(0.0, 1.0),
                  // ★ B8：高度 / 圆角走令牌；读屏补上「哪个任务 + 百分之几」
                  //   （副标题被省略号截断时，百分比仍能被读出来）。
                  minHeight: OgLSpace.xxs,
                  borderRadius: OgLRadius.cXs,
                  semanticsLabel: '${_t('title')} · ${task.fileName}',
                  semanticsValue: '${task.percent}%',
                ),
              )
            else
              // ★ C-10：原生端也可能拿不到 Content-Length（服务端未给）；
              //   此时是"总大小未知"，不是"已交给浏览器"（那是 Web 专属）。
              Text(
                kIsWeb ? _t('handedToBrowser') : _t('sizeUnknown'),
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: OgLSpace.sm),
            Row(
              children: <Widget>[
                if (widget.surface.isRangedDownload(task.id))
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: OgLSpace.sm),
                    child: Tooltip(
                      message: _t('multiConnection'),
                      child: Icon(
                        OgLIcons.multipleStop,
                        size: OgLIconSize.xs,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: OgLAnim.enabled(context)
                        ? OgLAnim.fast(context)
                        : Duration.zero,
                    // ★ B3：显示速率与 key 取**同一个量化值**（此前只量化了
                    //   key，数字仍每 200ms 原样跳动）；等宽数字防左右抖动。
                    child: Text(
                      downloadSubtitleOf(
                        task,
                        connections: widget.surface.downloadConnectionsOf(
                          task.id,
                        ),
                      ),
                      key: ValueKey<String>(
                        '${downloadQuantizeBps(task.bytesPerSecond)}',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (errorLine != null)
              // ★ B10：错误行加图标（不只靠颜色）+ 放开到 3 行，
              //   3.2× 字号下「需要登录后才能下载」也读得全。
              Padding(
                padding: const EdgeInsets.only(top: OgLSpace.xxs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: OgLSpace.xxs),
                      child: Icon(
                        OgLIcons.errorOutline,
                        size: OgLIconSize.sm,
                        color: theme.colorScheme.error,
                      ),
                    ),
                    const SizedBox(width: OgLSpace.xxs),
                    Expanded(
                      child: Text(
                        errorLine,
                        maxLines: 3,
                        // ★ v29 B6：此前 `maxLines: 3` 无 overflow → 第 4 行起
                        //   被静默裁掉，看不出还有后文；补 ellipsis。
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: OgLSpace.xxs,
              runSpacing: OgLSpace.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (widget.surface.supportsPauseResume &&
                    (active || task.status == IxDownloadStatus.queued))
                  IconButton(
                    tooltip: _t('pause'),
                    icon: const Icon(OgLIcons.pause),
                    onPressed: () =>
                        unawaited(widget.surface.pauseDownload(task.id)),
                  ),
                if (widget.surface.supportsPauseResume && paused)
                  IconButton(
                    tooltip: _t('resume'),
                    icon: const Icon(OgLIcons.playArrow),
                    onPressed: () =>
                        unawaited(widget.surface.resumeDownload(task.id)),
                  ),
                // ★ B10：失败现场唯一的「出路」是从纯图标升级为带文字的
                //   tonal 按钮（鼠标/触屏都能看清"这是重试"）。
                if (task.status == IxDownloadStatus.failed ||
                    task.status == IxDownloadStatus.canceled)
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      await widget.surface.retryDownload(task.id);
                    },
                    icon: const Icon(OgLIcons.refresh, size: OgLIconSize.md),
                    label: Text(
                      _t('retry'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (active || task.status == IxDownloadStatus.queued || paused)
                  IconButton(
                    tooltip: _t('cancel'),
                    icon: const Icon(OgLIcons.close),
                    onPressed: () =>
                        unawaited(widget.surface.cancelDownload(task.id)),
                  ),
                if (done) ...<Widget>[
                  IconButton(
                    tooltip: _t('open'),
                    icon: const Icon(OgLIcons.openExternal),
                    onPressed: () => unawaited(_openLocal(context, task)),
                  ),
                  IconButton(
                    tooltip: _t('copyPath'),
                    icon: const Icon(OgLIcons.copy),
                    onPressed: () => unawaited(_copyPath(context, task)),
                  ),
                ],
                IconButton(
                  tooltip: _t('remove'),
                  icon: const Icon(OgLIcons.delete),
                  onPressed: () async {
                    // ★ 5B P2-13：成功后才弹撤销条；失败留痕并可见。
                    try {
                      await widget.surface.removeDownload(task.id);
                    } catch (error) {
                      OgLAppLog.instance.add('Download', ogLUserError(error),
                          severity: OgLNoticeSeverity.critical);
                      if (context.mounted) {
                        OgLNotifier.of(context).warning(ogLUserError(error));
                      }
                      return;
                    }
                    if (!mounted) {
                      return;
                    }
                    _noteRemoved(task);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static IconData _iconFor(IxDownloadCategory category) => switch (category) {
        IxDownloadCategory.release => OgLIcons.newReleasesOutlined,
        IxDownloadCategory.repo => OgLIcons.folderZipOutlined,
        IxDownloadCategory.gist => OgLIcons.articleOutlined,
        IxDownloadCategory.artifact => OgLIcons.inventory2Outlined,
        IxDownloadCategory.other => OgLIcons.downloadOutlined,
      };

  Future<void> _openLocal(BuildContext context, IxDownloadTask task) async {
    try {
      // ★ 原生先走后端打开：Android 7+ 禁止把 file:// URI 跨应用共享
      //   （FileUriExposedException），`url_launcher` 的 `Uri.file(...)` 在
      //   Android 上必然失败 → 用户永远看到「无法直接打开，已复制文件路径」。
      //   后端用 FileProvider 生成 content:// URI（background_downloader
      //   的 openFile 已内置）。
      if (!kIsWeb) {
        final bool opened =
            await widget.surface.domain.downloads.openFile(task.id);
        if (opened) {
          return;
        }
      }
      // Web 上 `savePath` 是**下载地址**（http/https URL），不是文件路径：
      // 此前一律 `Uri.file()` 会拼出一个打不开的伪路径。
      // 原生上 `savePath` 是真实文件路径（可能无 scheme / 带 Windows 盘符），
      // 仍走 `Uri.file()` 规范化；已是 `file://` 形式的则原样使用。
      final Uri? parsed = Uri.tryParse(task.savePath);
      final Uri uri;
      if (parsed != null &&
          (parsed.scheme == 'http' || parsed.scheme == 'https')) {
        uri = parsed;
      } else if (parsed != null && parsed.scheme == 'file') {
        uri = parsed;
      } else {
        uri = Uri.file(task.savePath);
      }
      final bool ok = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!ok) {
        throw StateError(_t('noAppForFile'));
      }
    } on Object catch (error) {
      // 打不开就走"复制路径"兜底；保留异常对象供日志排查。
      OgLAppLog.instance.failure('下载', '打开本地文件失败，回退复制路径', error);
      await ogLCopyText(task.savePath, tag: '下载路径');
      if (context.mounted) {
        OgLDownloadNotice.instance.show(
          context,
          widget.surface,
          message: _t('cannotOpenCopied'),
          kind: DownloadNoticeKind.warning,
        );
      }
    }
  }

  Future<void> _copyPath(BuildContext context, IxDownloadTask task) async {
    await ogLCopyText(task.savePath, tag: '下载路径');
    if (context.mounted) {
      OgLDownloadNotice.instance.show(
        context,
        widget.surface,
        message: _t('pathCopied'),
        kind: DownloadNoticeKind.success,
      );
    }
  }
}

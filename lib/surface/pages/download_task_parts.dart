/// L3 页面级 · 下载管理页的**纯展示片段**（本地化文案 / 速率量化 / 校验徽标 / 确认框）。
///
/// 拆出页面的理由：页面本体已接近 `size_audit` 的 800 行上限，而这些块都
/// 与页面状态无关（无 State、只吃 DTO），放这里既不增加跨层依赖
/// （只碰 `surface/types.dart` 的类型门面），也方便后续加行态夹具时单独验。
///
/// 放 `pages/` 而非 `view/`：`surface_audit` 规定 `view/**` 不得依赖
/// `controller/`（`ghSizeText`）与类型门面，也不得调 `showDialog` ——
/// 这些都是页面子层的权限。
library;

import 'package:flutter/material.dart';

import '../controller/feedback/overlays.dart';
import '../controller/format/gh_format.dart';
import '../core/i18n/og_l_i18n.dart';
import '../types.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';

/// 取 `download_manager_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'download_manager_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 下载失败的**本地化**说明：按结构化分类 [IxDownloadErrorKind] 映射到当前语言。
///
/// 域层 `IxDownloadError.message` 是中文硬编码，只用于日志 / 详情（不进界面）；
/// 拿不到分类或分类为 `unknown` 时回退到通用「失败」文案。
String? downloadErrorLineOf(IxDownloadTask task) {
  final IxDownloadError? error = task.error;
  if (error == null) {
    return null;
  }
  switch (error.kind) {
    case IxDownloadErrorKind.network:
      return _t('errorNetwork');
    case IxDownloadErrorKind.disk:
      return _t('errorDisk');
    case IxDownloadErrorKind.integrity:
      return _t('errorIntegrity');
    case IxDownloadErrorKind.canceled:
      return _t('statusCanceled');
    case IxDownloadErrorKind.unsupported:
      return _t('errorUnsupported');
    case IxDownloadErrorKind.needsAuth:
      return _t('errorNeedsAuth');
    case IxDownloadErrorKind.unknown:
      return _t('statusFailed');
  }
}

/// 分类展示名（**走 i18n**）。
///
/// 注意：`IxDownloadCategory.label` 是域层的开发者可读串（中文），**不能直接
/// 显示在界面上** —— 那会让非中文用户在下载管理页看到中文。域层不参与 i18n
/// 扫描（`i18n_scan` 只看 `lib/surface/`），所以这类问题门禁抓不到，只能靠
/// 「界面文案一律经 `_t`」这条纪律守住。
String downloadCategoryLabel(IxDownloadCategory category) => switch (category) {
      IxDownloadCategory.release => _t('categoryRelease'),
      IxDownloadCategory.repo => _t('categoryRepo'),
      IxDownloadCategory.gist => _t('categoryGist'),
      IxDownloadCategory.artifact => _t('categoryArtifact'),
      IxDownloadCategory.other => _t('categoryOther'),
    };

/// 状态展示名（**走 i18n**，理由同上）。
String downloadStatusLabel(IxDownloadStatus status) => switch (status) {
      IxDownloadStatus.queued => _t('statusQueued'),
      IxDownloadStatus.running => _t('statusRunning'),
      IxDownloadStatus.paused => _t('statusPaused'),
      IxDownloadStatus.completed => _t('statusCompleted'),
      IxDownloadStatus.failed => _t('statusFailed'),
      IxDownloadStatus.canceled => _t('statusCanceled'),
    };

/// 速率量化：**显示值与 `AnimatedSwitcher` 的 key 共用同一个量化结果**。
///
/// 域层的速率是「两次采样的瞬时差分」（无平滑），200ms 一跳就会在
/// 850 KB/s ↔ 1.1 MB/s 之间抖动。此前只有 key 量化了、显示仍用原始字节，
/// 结果是「不淡入但数字照跳」。统一量化后：<1 MB/s 以 10 KB/s 为档，
/// ≥1 MB/s 以 0.1 MB/s 为档（0 = 不显示速率，不留 `0 B/s` 误导）。
int downloadQuantizeBps(double bytesPerSecond) {
  if (bytesPerSecond <= 0) {
    return 0;
  }
  // ★ D-7：低速档加一档 1 KB/s。旧实现 <1 MB/s 一律按 10 KB/s 取整 →
  //   1–5 KB/s（国内直连 GitHub 很常见）被量化成 0 → 界面**完全不显示速率**，
  //   用户以为下载挂了。0 仍然表示「不显示速率」（< 0.5 KB/s）。
  final int step;
  if (bytesPerSecond < 100 * 1024) {
    step = 1024;
  } else if (bytesPerSecond < 1024 * 1024) {
    step = 10 * 1024;
  } else {
    step = 100 * 1024;
  }
  return (bytesPerSecond / step).round() * step;
}

/// 副标题（分类 · 大小 / 总量 · 百分比 · 速率 · N 线程）。
///
/// 速率段取 [downloadQuantizeBps] 的量化值（与 key 同源）。
String downloadSubtitleOf(IxDownloadTask task, {required int connections}) {
  // ★ D-5：服务端没给 Content-Length 时 `total == 0`、`received` 恒 0 ——
  //   旧实现在这里打出「0 B」，看起来像卡死。现在三态：
  //   ① 总长已知 → `已收 / 总长 · x%`；
  //   ② 总长未知但有后端给的比例（`fraction`）→ `x%`（在动，且在跑）；
  //   ③ 两样都没有 → 已收 > 0 时给字节数，否则如实说「总大小未知」。
  final bool known = task.total > 0;
  final bool hasFraction = !known && task.fraction != null;
  final String size = known
      ? '${ghSizeText(task.received)} / ${ghSizeText(task.total)}'
      : hasFraction
          ? '${task.percent}%'
          : task.received > 0
              ? ghSizeText(task.received)
              : _t('sizeUnknown');
  final String percent = known ? ' · ${task.percent}%' : '';
  final int qps = downloadQuantizeBps(task.bytesPerSecond);
  final String speed = task.status == IxDownloadStatus.running && qps > 0
      ? ' · ${ghSizeText(qps)}/s'
      : '';
  final String threads =
      connections > 1 ? ' · ${_t('threads', {'n': connections})}' : '';
  return '${downloadCategoryLabel(task.category)} · $size$percent$speed$threads';
}

/// 完整性校验标志（三态）：
/// - `true` → 校验通过（语义色 success）；
/// - `false` → 校验不匹配（error 色）；
/// - `null` → **未校验**（无摘要可比对 / Web 拿不到字节）→ 不显示，绝不谎称验过。
///
/// 用图标 + `Tooltip` 而非文字：320dp 窄屏 + 3.2× 字号下文字徽标会把
/// 文件名挤没；`Tooltip.message` 同时充当读屏标签。
class DownloadVerifiedBadge extends StatelessWidget {
  /// 创建徽标。
  const DownloadVerifiedBadge({required this.verified, super.key});

  /// 三态校验结果。
  final bool? verified;

  @override
  Widget build(BuildContext context) {
    final bool? state = verified;
    if (state == null) {
      return const SizedBox.shrink();
    }
    final ThemeData theme = Theme.of(context);
    final Color? success = theme.extension<OgLSemanticColors>()?.success;
    final Color tone = state
        ? (success ?? theme.colorScheme.primary)
        : theme.colorScheme.error;
    return Tooltip(
      message: state ? _t('verified') : _t('verifyFailed'),
      child: Icon(
        state ? OgLIcons.verifiedOutlined : OgLIcons.errorOutline,
        size: OgLIconSize.sm,
        color: tone,
      ),
    );
  }
}

/// 「清理已结束」确认框：返回 `true` 表示用户确认。
///
/// 域层 `clearFinished` 会清掉重试所需的 spec / 摘要，**不可撤销**，
/// 所以这里必须有确认（按钮文案用 `common` 分片的既有键，标题复用
/// `clearFinished`；没有合适的正文键，故不写正文）。
Future<bool?> confirmClearFinishedDialog(BuildContext context) {
  final String cancelLabel = OgLI18n.instance.t('common', 'cancel');
  final String confirmLabel = OgLI18n.instance.t('common', 'confirm');
  // 走 `ogLShowDialog`（动效档位统一，档位 0 时无过渡帧），不用裸 showDialog。
  return ogLShowDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(_t('clearFinished')),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelLabel),
        ),
        // 不可撤销的批量清理：确认钮走 error 打底（与其它危险确认一致）。
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}

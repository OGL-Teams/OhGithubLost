/// L3 展示级 · **Actions 运行状态 / 议题-PR 状态 → 语义的唯一映射**。
///
/// ## 为什么需要它（★ v30 批6-C · V-44 / V-46 / V-47）
/// 1. **tone 映射分头实现**：`action_run_page`、`action_log_page`、`pull_page`、
///    `download_manager_page` 各写一份「状态 → [OgLTone]」分支 —— 下次 GitHub
///    加一个结论枚举，必然漏改其中一处。
/// 2. **原始小写枚举上屏**：`action_run_page` / `action_log_page` 直接把
///    `success` / `failure` / `cancelled` 当胶囊文案（全站唯一未本地化的状态），
///    空结论还兜底成 `—`。
///
/// 因此本文件是**唯一**的状态语义表：
/// - tone：`primary` = 进行中 / 成功 / 打开 / 已合并；`error` = 失败；
///   `neutral` = 结束 / 关闭 / 草稿 / 跳过（**预发布也归 neutral**，V-46 ——
///   `primary` 不再兼任「预发布」）；
/// - 文案：一律**本地化 Title Case**，只复用既有 i18n 键（不新增键）；
///   没有对应键的枚举做「去下划线 + 首字母大写」规范化（`timed_out` →
///   `Timed out`），**不再把裸枚举与 `—` 送上屏**。
library;

import 'package:flutter/material.dart';

import '../../../core/i18n/og_l_i18n.dart';
import '../../theme.dart';
import '../../tokens/og_l_icons.dart';
import '../rows/og_l_list.dart';

/// 失败结论集合（与 `controller/format/gh_format.dart#ogLIsFailedConclusion`
/// 同口径；view 层不得 import `controller/`，故此处保留一份常量）。
const Set<String> _kFailedConclusions = <String>{
  'failure',
  'timed_out',
  'startup_failure',
};

/// 结论是否表示失败。
bool ogLRunFailed(String conclusion) =>
    _kFailedConclusions.contains(conclusion);

/// 状态 → 语义音调（**唯一映射**，V-47）。
///
/// - 未结束（`status != completed`）→ `primary`（进行中）；
/// - `success` → `primary`；失败结论 → `error`；其余（cancelled / skipped /
///   neutral / stale…）→ `neutral`。
OgLTone ogLRunTone(String status, String conclusion) {
  if (status.isNotEmpty && status != 'completed') {
    return OgLTone.primary;
  }
  if (conclusion == 'success') {
    return OgLTone.primary;
  }
  if (ogLRunFailed(conclusion)) {
    return OgLTone.error;
  }
  return OgLTone.neutral;
}

/// 议题 / PR 状态 → 语义音调（`open` / `merged` → primary，其余 neutral）。
OgLTone ogLStateTone(String state, {bool merged = false}) =>
    merged || state == 'open' ? OgLTone.primary : OgLTone.neutral;

/// 状态 / 结论 → 图标（线性 / 语义填充，见 `docs/UI_GRADING.md` §图标）。
IconData ogLRunIcon(String status, String conclusion) {
  if (status.isNotEmpty && status != 'completed') {
    return OgLIcons.sync;
  }
  switch (conclusion) {
    case 'success':
      return OgLIcons.checkCircle;
    case 'failure':
    case 'timed_out':
    case 'startup_failure':
      return OgLIcons.error;
    case 'cancelled':
    case 'skipped':
      return OgLIcons.cancel;
    default:
      return OgLIcons.helpOutline;
  }
}

/// 状态 / 结论 → 前景色（图标与圆点用；tone 由 [ogLRunTone] 给底色）。
Color ogLRunColor(ThemeData theme, String status, String conclusion) {
  if (status.isNotEmpty && status != 'completed') {
    return theme.colorScheme.primary;
  }
  switch (conclusion) {
    case 'success':
      return theme.extension<OgLSemanticColors>()?.success ??
          theme.colorScheme.primary;
    case 'failure':
    case 'timed_out':
    case 'startup_failure':
      return theme.colorScheme.error;
    default:
      return theme.colorScheme.onSurfaceVariant;
  }
}

/// 结论枚举 → 既有 i18n 键（分片, 键）；没有对应键时返回 null。
(String, String)? _conclusionKey(String conclusion) {
  switch (conclusion) {
    case 'success':
      return ('repo', 'runSuccess');
    case 'failure':
    case 'startup_failure':
      return ('repo', 'runFailed');
    // 「已取消 / 排队中」既有键在下载管理分片（同语义同措辞，不新增 i18n 键）。
    case 'cancelled':
      return ('download_manager_page', 'statusCanceled');
    default:
      return null;
  }
}

/// 运行状态 → 既有 i18n 键；没有对应键时返回 null。
(String, String)? _statusKey(String status) {
  switch (status) {
    case 'in_progress':
      return ('repo', 'runInProgress');
    case 'queued':
    case 'waiting':
    case 'pending':
    case 'requested':
      return ('download_manager_page', 'statusQueued');
    case 'completed':
      return ('download_manager_page', 'statusCompleted');
    default:
      return null;
  }
}

/// 枚举规范化：`timed_out` → `Timed out`、`skipped` → `Skipped`。
String _titleCaseEnum(String raw) {
  final String text = raw.replaceAll('_', ' ').trim();
  if (text.isEmpty) {
    return '';
  }
  return text[0].toUpperCase() + text.substring(1);
}

/// 状态 / 结论 → **已本地化**的胶囊文案（V-44）。
///
/// 空结论（进行中 / 排队的作业）不再显示 `—`，而是显示状态标签
/// （「进行中」/「排队中」）；两者都为空时返回空串，调用方据此不显示胶囊。
String ogLRunStatusLabel(String status, String conclusion) {
  final (String, String)? known = _conclusionKey(conclusion) ??
      (conclusion.isEmpty ? _statusKey(status) : null);
  if (known != null) {
    final String text = OgLI18n.instance.t(known.$1, known.$2);
    if (text.isNotEmpty) {
      return text;
    }
  }
  return _titleCaseEnum(conclusion.isEmpty ? status : conclusion);
}

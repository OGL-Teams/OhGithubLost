/// L3 展示级 · 设置页的 **Mod 贡献分组**（slot = `settings.section`）。
///
/// 放在 `pages/settings/`（pages 子层允许持有装配根 `SurfaceBridge`；view 层禁止）。
/// 无贡献时返回 [SizedBox.shrink]（设置页视觉零变化）。
///
/// 数据链路：`ModSlotRegistry.contributionsOf('settings.section')`
/// → `SurfaceBridge.modSlotNodes`（只透出描述树快照，异常即空）
/// → 本分组 → [OgLModSlotView] 渲染。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/feedback/link_opener.dart';
import '../../controller/notice_center.dart';
import '../../surface_bridge.dart';
import '../../view/mod/mod_ui_bridge.dart';
import '../../view/widgets/settings/settings_group.dart';

/// 设置页 Mod 分组（`settings.section` slot）。
class OgLModSlotSection extends StatelessWidget {
  /// 创建分组。
  const OgLModSlotSection({required this.surface, super.key});

  /// 表面桥（slot 快照来源）。
  final SurfaceBridge surface;

  /// 动作分发（审计 A#4）：此前 onAction 未传 → Mod 按钮永远禁用。
  ///
  /// - `openUrl`：仅 https（注册表已白名单校验，渲染层再次校验 + tryParse）；
  /// - `log`：写一条宿主日志（非敏感，限 200 字）。
  void _dispatchAction(Map<String, Object?> action) {
    final Object? kind = action['action'];
    if (kind == 'openUrl') {
      final Object? raw = action['url'];
      if (raw is String && raw.startsWith('https://') && raw.length <= 500) {
        final Uri? uri = Uri.tryParse(raw);
        if (uri != null && uri.scheme == 'https') {
          unawaited(openExternalLink(uri));
        }
      }
      return;
    }
    if (kind == 'log') {
      final Object? msg = action['message'];
      if (msg is String && msg.isNotEmpty && msg.length <= 200) {
        OgLAppLog.instance.add('Mod', msg);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // ★ 审计 b3c #1：此前只在 build 时读一次快照，Mod 装/卸/启停后设置页
    //   slot 不刷新。监听桥的 `modSlotsRevision`（`mod.stateChanged` 递增）
    //   重读快照。
    return ListenableBuilder(
      listenable: surface.modSlotsRevision,
      builder: (BuildContext context, Widget? _) {
        final List<Map<String, Object?>> nodes =
            surface.modSlotNodes('settings.section');
        if (nodes.isEmpty) {
          return const SizedBox.shrink();
        }
        return OgLSettingsGroup(
          children: <Widget>[
            OgLModSlotView(
              nodes: nodes,
              onAction: _dispatchAction,
            ),
          ],
        );
      },
    );
  }
}

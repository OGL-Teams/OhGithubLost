/// L3 展示级 · 设置页的 **Mod 贡献分组**（slot = `settings.section`）。
///
/// 放在 `pages/settings/`（pages 子层允许持有装配根 `SurfaceBridge`；view 层禁止）。
/// 无贡献时返回 [SizedBox.shrink]（设置页视觉零变化）。
///
/// 数据链路：`ModSlotRegistry.contributionsOf('settings.section')`
/// → `SurfaceBridge.modSlotNodes`（只透出描述树快照，异常即空）
/// → 本分组 → [OgLModSlotView] 渲染。
library;

import 'package:flutter/material.dart';

import '../../surface_bridge.dart';
import '../../view/mod/mod_ui_bridge.dart';
import '../../view/widgets/settings/settings_group.dart';

/// 设置页 Mod 分组（`settings.section` slot）。
class OgLModSlotSection extends StatelessWidget {
  /// 创建分组。
  const OgLModSlotSection({required this.surface, super.key});

  /// 表面桥（slot 快照来源）。
  final SurfaceBridge surface;

  @override
  Widget build(BuildContext context) {
    final List<Map<String, Object?>> nodes =
        surface.modSlotNodes('settings.section');
    if (nodes.isEmpty) {
      return const SizedBox.shrink();
    }
    return OgLSettingsGroup(
      children: <Widget>[
        OgLModSlotView(nodes: nodes),
      ],
    );
  }
}

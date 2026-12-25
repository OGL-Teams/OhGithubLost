/// L3 展示级 · 设置页的 **存储与网络**分组（`storage.dart`）。
///
/// 从 `settings_page.dart` 拆出：存储弹窗、DNS / 下载并发 / 加速段落装配，
/// 通过 [OgLSettingsStorageHost] 接收宿主 shell；行为与文案零变化。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controller/feedback/choice_dialog.dart';
import '../../controller/feedback/notifier.dart';
import '../../controller/feedback/overlays.dart';
import '../../controller/notice_center.dart';
import '../../controller/permissions.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../settings.dart';
import '../../surface_bridge.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import './accel.dart';
import './rows.dart';

/// 存储与网络段宿主契约：由 `_SettingsPageState` 实现并透传。
abstract class OgLSettingsStorageHost {
  /// 表面桥。
  SurfaceBridge get surface;

  /// 统一提示通道。
  OgLNotifier get notifier;

  /// 宿主是否仍挂载。
  bool get hostMounted;

  /// 统一弹窗入口（档位动效）。
  Future<T?> showOgLDialog<T>({
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  });

  /// 弹窗内容宽度。
  double dialogWidth(BuildContext context, {double max = 520});

  /// 打开独立网络设置页（宿主负责导航）。
  void openNetwork();

  /// 加速段宿主（由同一 State 实现）。
  OgLSettingsAccelHost get accelHost;
}

/// 存储与网络分组构建与交互。
class OgLSettingsStorageSection {
  /// 创建。
  const OgLSettingsStorageSection(this.host);

  /// 宿主 shell。
  final OgLSettingsStorageHost host;

  /// 统一提示入口。
  OgLNotifier get notifier => host.notifier;

  /// 宿主是否仍挂载。
  bool get mounted => host.hostMounted;

  /// 统一弹窗入口。
  Future<T?> showDialog<T>({
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) =>
      host.showOgLDialog<T>(
        builder: builder,
        barrierDismissible: barrierDismissible,
      );

  /// 弹窗内容宽度。
  double dialogWidth(BuildContext context, {double max = 520}) =>
      host.dialogWidth(context, max: max);

  /// **存储与网络**分组：存储位置（权限档位 + SAF）/ 网络设置（DNS / 下载 / 加速）。
  ///
  /// 两项各自是"独立设置面"：一个决定文件落到哪里，一个决定请求怎么出去。
  /// 网络那页内容多（DNS / 下载并发 / 加速通道），仍是**独立子页面**，
  /// 这里只留入口，组内不再重复它的条目。
  Widget ogLSettingsStorageGroup(OgLSettings value) => OgLSettingsGroup(
        children: <Widget>[
          ogLSettingsNavTile(
            icon: OgLIcons.folderOutlined,
            title: OgLI18n.instance.t('shell', 'storageAccess'),
            subtitle: OgLI18n.instance.t('shell', 'storageGrantDesc1'),
            onTap: ogLSettingsShowStorage,
          ),
          const OgLSettingsInsetDivider(),
          ogLSettingsNavTile(
            icon: OgLIcons.dnsOutlined,
            title: OgLI18n.instance.t('settings', 'network'),
            subtitle: OgLI18n.instance.t('settings', 'dnsMode'),
            onTap: ogLSettingsOpenNetwork,
          ),
        ],
      );

  /// 统一的"点开就跑"条目行：内边距 / 箭头 / 说明行数**只有一处定义**。
  ///
  /// 说明一律限一行并省略：长说明文字不该把条目挤出屏幕
  /// （要读全文的点进去看，弹窗 / 子页面里是完整的）。
  Widget ogLSettingsNavTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) =>
      OgLSettingsRow(
        title: title,
        subtitle: subtitle,
        leading: Icon(icon),
        trailing: const Icon(OgLIcons.chevronRight, size: OgLIconSize.md),
        onTap: onTap,
      );

  /// 存储弹窗。
  Future<void> ogLSettingsShowStorage() async {
    // 每次都**重新探测**（用户可能刚在系统设置里改过权限）。
    final String mode = await host.surface.appStorageMode();
    final ({String path, bool visible}) info =
        await host.surface.appStorageInfo();
    final String? saf = await host.surface.safTreeUri();
    if (!host.hostMounted) {
      return;
    }
    final String modeText = switch (mode) {
      'public' => OgLI18n.instance.t('settings', 'storageModePublic'),
      'saf' => OgLI18n.instance.t('settings', 'storageModeSaf'),
      _ => OgLI18n.instance.t('settings', 'storageModeInternal'),
    };
    await showDialog<void>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('shell', 'storageAccess')),
        content: SizedBox(
          width: dialogWidth(dialogContext),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  modeText,
                  style: Theme.of(dialogContext).textTheme.titleSmall,
                ),
                const SizedBox(height: OgLSpace.sm),
                Text(
                  '${OgLI18n.instance.t('shell', 'storageWhere')}：${info.path}',
                ),
                if (!info.visible) ...<Widget>[
                  const SizedBox(height: OgLSpace.sm),
                  Text(OgLI18n.instance.t('shell', 'storageHintModern')),
                ],
                if (saf != null) ...<Widget>[
                  const SizedBox(height: OgLSpace.sm),
                  Text(
                    saf,
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: <Widget>[
          if (!info.visible)
            TextButton(
              onPressed: () =>
                  unawaited(ogLSettingsRequestAllFiles(dialogContext)),
              child:
                  Text(OgLI18n.instance.t('settings', 'storageOpenAllFiles')),
            ),
          TextButton(
            onPressed: () => unawaited(ogLSettingsPickSafFolder(dialogContext)),
            child: Text(OgLI18n.instance.t('settings', 'storagePickFolder')),
          ),
          if (saf != null)
            TextButton(
              onPressed: () =>
                  unawaited(ogLSettingsClearSafFolder(dialogContext)),
              child: Text(OgLI18n.instance.t('settings', 'storageClearFolder')),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(OgLI18n.instance.t('settings', 'close')),
          ),
        ],
      ),
    );
  }

  /// 请求「所有文件访问」（Android 11+ 会跳到特殊设置页）。
  Future<void> ogLSettingsRequestAllFiles(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final OgLPermissionGateway gateway = ogLPermissionGateway(
      storageProbe: host.surface.ensureStorage,
      storageLocation: host.surface.appStoragePath,
    );
    final OgLPermissionStatus status = await gateway.request(
      OgLPermission.storage,
    );
    if (!host.hostMounted) {
      return;
    }
    if (status == OgLPermissionStatus.granted) {
      notifier
          .success(OgLI18n.instance.t('settings', 'storageAllFilesGranted'));
    } else {
      // 未拿到授权 → 下载落点受限，属"需要用户留意"，用告警语气而不是普通提示。
      notifier.warning(OgLI18n.instance.t('shell', 'storageHintModern'));
    }
  }

  /// 下载并发档位（选择行已收口到 [OgLSettingsChoiceRow]）。
  List<Widget> ogLSettingsDownloadTiles(OgLSettings value) => <Widget>[
        OgLSettingsChoiceRow<int>(
          title: OgLI18n.instance.t('settings', 'downloadConnections'),
          leading: const Icon(OgLIcons.downloadOutlined),
          valueLabel: OgLI18n.instance
              .t('settings', 'connectionsCount', <String, Object?>{
            'count': value.downloadConnections,
          }),
          current: value.downloadConnections,
          options: <OgLSettingsChoice<int>>[
            for (final int choice in OgLSettings.downloadConnectionChoices)
              OgLSettingsChoice<int>(
                value: choice,
                label: OgLI18n.instance.t('settings', 'connectionsCount',
                    <String, Object?>{'count': choice}),
              ),
          ],
          onSelected: (int picked) =>
              unawaited(ogLSettingsApplyDownloadConnections(picked)),
        ),
      ];

  /// 落盘并发连接数（选择弹窗已收口到 [OgLSettingsChoiceRow]）。
  Future<void> ogLSettingsApplyDownloadConnections(int picked) async {
    await host.surface.setDownloadConnections(picked);
    if (host.hostMounted) {
      // 并发数已落盘生效 → 成功语气（不是普通说明）。
      notifier.success(
        OgLI18n.instance.t(
            'settings', 'connectionsCount', <String, Object?>{'count': picked}),
      );
    }
  }

  /// ── Release 下载加速（总开关 + 多通道 + 协议同意）────────────────────
  ///
  /// 设计：**只有一个总开关**；下面是通道列表（内置 + 自定义），可多选一。
  /// 开启总开关前若尚未同意当前版本协议，会先弹出协议并要求勾选同意

  /// 是同一个 [ogLShowSettingsChoice]）。
  List<Widget> ogLSettingsNetworkTiles(
    BuildContext context,
    ThemeData theme,
    OgLSettings value,
  ) =>
      <Widget>[
        OgLSettingsSwitchRow(
          title: OgLI18n.instance.t('settings', 'customDns'),
          value: value.dnsMode == 'custom',
          onChanged: (bool on) => unawaited(ogLSettingsToggleDnsMode(on)),
        ),
        // 自定义 DNS 子项：条件内容带**过渡**（不再瞬间插拔）。
        AnimatedSize(
          duration: OgLAnim.medium(context),
          curve: OgLAnim.curve(context),
          alignment: Alignment.topCenter,
          child: value.dnsMode == 'custom'
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    OgLSettingsChoiceRow<String>(
                      title: OgLI18n.instance.t('settings', 'dnsServer'),
                      dialogTitle: OgLI18n.instance.t('settings', 'selectDns'),
                      leading: const Icon(OgLIcons.dnsOutlined),
                      // 父项（自定义 DNS 开关）的子项：缩进一级，归属一眼可见。
                      indent: OgLSettingsIndent.step,
                      valueLabel:
                          host.surface.dnsServerChoices[value.dnsServerId] ??
                              value.dnsServerId,
                      current: value.dnsServerId,
                      options: <OgLSettingsChoice<String>>[
                        for (final MapEntry<String, String> entry
                            in host.surface.dnsServerChoices.entries)
                          OgLSettingsChoice<String>(
                            value: entry.key,
                            label: entry.value,
                          ),
                      ],
                      // 一个可选项都没有（预览 / 中枢未起来）时先给一句提示，
                      // 而不是弹一个空气泡。
                      onTap: host.surface.dnsServerChoices.isEmpty
                          ? () => notifier.warning(
                              OgLI18n.instance.t('settings', 'noDnsServers'))
                          : null,
                      onSelected: (String id) =>
                          unawaited(ogLSettingsApplyDnsServer(id)),
                    ),
                    OgLSettingsSwitchRow(
                      title: OgLI18n.instance.t('settings', 'doh'),
                      indent: OgLSettingsIndent.step,
                      value: value.dnsPreferDoh,
                      onChanged: (bool on) =>
                          unawaited(ogLSettingsToggleDoh(on)),
                    ),
                    // ★ 自定义 DNS 服务器（IP + 可选 DoH 端点）。
                    //   内置五家覆盖不了所有网络（企业内网 / 自建解析器），
                    //   这里把"用什么解析"完全交给用户——与内置选择平级，
                    //   不新增设置层级。
                    OgLSettingsRow(
                      title: OgLI18n.instance.t('settings', 'dnsCustom'),
                      subtitle: value.dnsCustomIp.isEmpty
                          ? OgLI18n.instance.t('settings', 'dnsCustomHint')
                          : '${value.dnsCustomIp}'
                              // ★ DoH 徽标必须按「可用 DoH 端点」判定：此前
                              //   只要非空就标 DoH，http:// 这类被底座拒绝的
                              //   值也让界面声称走加密解析（实际明文 UDP）。
                              '${host.surface.netSettings.isUsableDohEndpoint(value.dnsCustomDohUrl) ? ' · DoH' : ''}',
                      leading: const Icon(OgLIcons.editLocationAltOutlined),
                      trailing: const Icon(OgLIcons.chevronRight),
                      onTap: () => unawaited(ogLSettingsEditCustomDns(value)),
                    ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
        const OgLSettingsInsetDivider(),
        ...ogLSettingsDownloadTiles(value),
        ...OgLSettingsAccelSection(host.accelHost).tiles(context, theme, value),
      ];

  /// 落盘 DNS 服务器选择（选择弹窗已收口到 [_SettingsChoiceRow]）。
  Future<void> ogLSettingsApplyDnsServer(String serverId) async {
    final bool ok = await host.surface.setDnsServer(serverId);
    if (!host.hostMounted) {
      return;
    }
    if (ok) {
      notifier.success(OgLI18n.instance.t('settings', 'dnsSaved'));
    } else {
      notifier.warning(OgLI18n.instance.t('settings', 'dnsCustomInvalid'));
    }
  }

  /// 开关自定义 DNS（★ 4批C P1-1：消费底座「是否已应用」结果）。
  Future<void> ogLSettingsToggleDnsMode(bool on) async {
    final bool ok = await host.surface.setDnsMode(on ? 'custom' : 'system');
    if (!host.hostMounted) {
      return;
    }
    if (ok) {
      notifier.success(OgLI18n.instance.t('settings', 'dnsSaved'));
    } else {
      notifier.warning(OgLI18n.instance.t('settings', 'dnsCustomInvalid'));
    }
  }

  /// 开/关 DoH 优先（失败如实提示）。
  Future<void> ogLSettingsToggleDoh(bool on) async {
    final bool ok = await host.surface.setDnsPreferDoh(on);
    if (!host.hostMounted) {
      return;
    }
    if (!ok) {
      notifier.warning(OgLI18n.instance.t('settings', 'dnsCustomInvalid'));
    }
  }

  /// 编辑自定义 DNS（IP 必填，DoH 端点可选）。
  ///
  /// 约束与底座一致：IP 走明文 UDP；DoH 端点必须是 `https://`（明文 HTTP 的
  /// DoH 等于不设防）。清空 IP = 取消自定义。
  Future<void> ogLSettingsEditCustomDns(OgLSettings value) async {
    final TextEditingController ip = TextEditingController(
      text: value.dnsCustomIp,
    );
    final TextEditingController doh = TextEditingController(
      text: value.dnsCustomDohUrl,
    );
    final bool? ok = await showDialog<bool>(
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('settings', 'dnsCustom')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              OgLI18n.instance.t('settings', 'dnsCustomHint'),
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: ip,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                labelText: OgLI18n.instance.t('settings', 'dnsCustomIpLabel'),
                hintText: '223.5.5.5',
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: doh,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: OgLI18n.instance.t('settings', 'dnsCustomDohLabel'),
                hintText: 'https://dns.example.com/resolve',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(OgLI18n.instance.t('settings', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(OgLI18n.instance.t('settings', 'save')),
          ),
        ],
      ),
    );
    // ★ 立刻读出并释放控制器（await 之后 dispose 会让抛错路径泄漏）。
    final String ipText = ip.text.trim();
    final String dohText = doh.text.trim();
    ip.dispose();
    doh.dispose();
    if (ok != true) {
      return;
    }
    // ★ 输入校验与底座同口径（归一化/DoH 仅 https）：此前零校验直接
    //   "保存成功"，底层静默拒绝、解析策略不变。
    final String? normalizedIp = ipText.isEmpty
        ? null
        : host.surface.netSettings.normalizeDnsIp(ipText);
    if (ipText.isNotEmpty && normalizedIp == null) {
      notifier.warning(OgLI18n.instance.t('settings', 'dnsCustomInvalid'));
      return;
    }
    if (dohText.isNotEmpty &&
        !host.surface.netSettings.isUsableDohEndpoint(dohText)) {
      notifier.warning(OgLI18n.instance.t('settings', 'dnsCustomInvalid'));
      return;
    }
    // ★ 1D P1：自定义服务器必须有 IP（底座以 IP 构造服务器，DoH 只是加成）。
    //   只填 DoH 留空 IP 会被 setDnsCustomIp('') 退回内置服务器、DoH 永不生效。
    if (normalizedIp == null && dohText.isNotEmpty) {
      notifier.warning(OgLI18n.instance.t('settings', 'dnsCustomInvalid'));
      return;
    }
    // 先写 DoH 再写 IP：setDnsCustomIp 会把 serverId 切到 'custom'，
    // 顺序反了会让"填了 IP 但 DoH 还没落盘"的瞬间以明文生效。
    final bool dohOk = await host.surface.setDnsCustomDohUrl(dohText);
    final bool ipOk = await host.surface.setDnsCustomIp(normalizedIp ?? '');
    if (host.hostMounted) {
      if (dohOk && ipOk) {
        notifier.success(OgLI18n.instance.t('settings', 'dnsCustomSaved'));
      } else {
        notifier.warning(OgLI18n.instance.t('settings', 'dnsCustomInvalid'));
      }
    }
  }

  Future<void> ogLSettingsPickSafFolder(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final bool ok = await host.surface.pickSafDirectory();
    if (!host.hostMounted) {
      return;
    }
    if (ok) {
      notifier.success(OgLI18n.instance.t('settings', 'storageModeSaf'));
    } else {
      notifier.warning(OgLI18n.instance.t('shell', 'storageHintModern'));
    }
  }

  /// 取消 SAF 授权。
  Future<void> ogLSettingsClearSafFolder(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final bool ok = await host.surface.clearSafDirectory();
    if (!host.hostMounted) {
      return;
    }
    // ★ 4批C P1-2：写盘失败必须如实提示（否则重启后授权会复活）。
    if (ok) {
      notifier.success(OgLI18n.instance.t('settings', 'storageClearFolder'));
    } else {
      notifier.warning(OgLI18n.instance.t('settings', 'actionFailed', {
        'error': OgLI18n.instance.t('shell', 'permStorageProblem'),
      }));
    }
  }

  /// 应用栏返回键（MD3 IconButton）：只在"确实能 pop"时出现 —— 根路由上摆

  /// 打开**网络设置页**（独立页面；由宿主导航）。
  void ogLSettingsOpenNetwork() => host.openNetwork();
}

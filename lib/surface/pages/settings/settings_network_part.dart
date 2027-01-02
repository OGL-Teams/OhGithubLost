/// L3 展示级 · 设置页 `network` 段（`settings_page.dart` 的 part）。
///
/// v28.7：按方法边界机械切出；以 extension on `_SettingsPageState` 保留对私有成员的访问。
part of '../settings_page.dart';

extension on _SettingsPageState {
  List<Widget> _networkTiles(
    BuildContext context,
    ThemeData theme,
    OgLSettings value,
  ) =>
      <Widget>[
        _SettingsSwitchRow(
          title: _t('customDns'),
          value: value.dnsMode == 'custom',
          onChanged: (bool on) => unawaited(_toggleDnsMode(on)),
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
                    _SettingsChoiceRow<String>(
                      title: _t('dnsServer'),
                      dialogTitle: _t('selectDns'),
                      leading: const Icon(OgLIcons.dnsOutlined),
                      // 父项（自定义 DNS 开关）的子项：缩进一级，归属一眼可见。
                      indent: OgLSettingsIndent.step,
                      valueLabel:
                          widget.surface.dnsServerChoices[value.dnsServerId] ??
                              value.dnsServerId,
                      current: value.dnsServerId,
                      options: <OgLSettingsChoice<String>>[
                        for (final MapEntry<String, String> entry
                            in widget.surface.dnsServerChoices.entries)
                          OgLSettingsChoice<String>(
                            value: entry.key,
                            label: entry.value,
                          ),
                      ],
                      // 一个可选项都没有（预览 / 中枢未起来）时先给一句提示，
                      // 而不是弹一个空气泡。
                      onTap: widget.surface.dnsServerChoices.isEmpty
                          ? () => _notifier.warning(_t('noDnsServers'))
                          : null,
                      onSelected: (String id) => unawaited(_applyDnsServer(id)),
                    ),
                    _SettingsSwitchRow(
                      title: _t('doh'),
                      indent: OgLSettingsIndent.step,
                      value: value.dnsPreferDoh,
                      onChanged: (bool on) => unawaited(_toggleDoh(on)),
                    ),
                    // ★ 自定义 DNS 服务器（IP + 可选 DoH 端点）。
                    //   内置五家覆盖不了所有网络（企业内网 / 自建解析器），
                    //   这里把"用什么解析"完全交给用户——与内置选择平级，
                    //   不新增设置层级。
                    _SettingsRow(
                      title: _t('dnsCustom'),
                      subtitle: value.dnsCustomIp.isEmpty
                          ? _t('dnsCustomHint')
                          : '${value.dnsCustomIp}'
                              // ★ DoH 徽标必须按「可用 DoH 端点」判定：此前
                              //   只要非空就标 DoH，http:// 这类被底座拒绝的
                              //   值也让界面声称走加密解析（实际明文 UDP）。
                              '${widget.surface.netSettings.isUsableDohEndpoint(value.dnsCustomDohUrl) ? ' · DoH' : ''}',
                      leading: const Icon(OgLIcons.editLocationAltOutlined),
                      trailing: const Icon(OgLIcons.chevronRight,
                          size: OgLIconSize.lg),
                      onTap: () => unawaited(_editCustomDns(value)),
                    ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
        const OgLDivider.inset(),
        ..._downloadTiles(value),
        ..._accelTiles(context, theme, value),
      ];

  /// 落盘 DNS 服务器选择（选择弹窗已收口到 [_SettingsChoiceRow]）。

  /// DNS 落盘失败的通用文案（★ 审计 b3b #7：模式 / DoH / 选服务器失败与
  /// 「自定义 IP 无效」无关，此前一律报「自定义 DNS 无效」把用户指去改 IP）。
  String get _dnsApplyFailed => _t(
        'actionFailed',
        {'error': OgLI18n.instance.t('shell', 'errorUnknown')},
      );

  Future<void> _applyDnsServer(String serverId) async {
    final bool ok = await widget.surface.setDnsServer(serverId);
    if (!mounted) {
      return;
    }
    if (ok) {
      _notifier.success(_t('dnsSaved'));
    } else {
      _notifier.warning(_dnsApplyFailed);
    }
  }

  /// 开关自定义 DNS（★ 4批C P1-1：消费底座「是否已应用」结果）。

  Future<void> _toggleDnsMode(bool on) async {
    final bool ok = await widget.surface.setDnsMode(on ? 'custom' : 'system');
    if (!mounted) {
      return;
    }
    if (ok) {
      _notifier.success(_t('dnsSaved'));
    } else {
      _notifier.warning(_dnsApplyFailed);
    }
  }

  /// 开/关 DoH 优先（失败如实提示）。

  Future<void> _toggleDoh(bool on) async {
    final bool ok = await widget.surface.setDnsPreferDoh(on);
    if (!mounted) {
      return;
    }
    if (!ok) {
      _notifier.warning(_dnsApplyFailed);
    }
  }

  /// 编辑自定义 DNS（IP 必填，DoH 端点可选）。
  ///
  /// 约束与底座一致：IP 走明文 UDP；DoH 端点必须是 `https://`（明文 HTTP 的
  /// DoH 等于不设防）。清空 IP = 取消自定义。

  Future<void> _editCustomDns(OgLSettings value) async {
    final TextEditingController ip = TextEditingController(
      text: value.dnsCustomIp,
    );
    final TextEditingController doh = TextEditingController(
      text: value.dnsCustomDohUrl,
    );
    final bool? ok = await _showOgLDialog<bool>(
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('dnsCustom')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _t('dnsCustomHint'),
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: ip,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                labelText: _t('dnsCustomIpLabel'),
                hintText: '223.5.5.5',
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: doh,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: _t('dnsCustomDohLabel'),
                hintText: 'https://dns.example.com/resolve',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('save')),
          ),
        ],
      ),
    );
    // ★ 立刻读出并释放控制器（await 之后 dispose 会让抛错路径泄漏）。
    final String ipText = ip.text.trim();
    final String dohText = doh.text.trim();
    ip.dispose();
    doh.dispose();
    if (ok != true || !mounted) {
      // ★ 审计 b3b #8：对话框返回时设置页路由可能已被移除（深层链接 /
      //   外部 popUntil）—— 未判 mounted 就用 deactivated 的 context 查
      //   ScaffoldMessenger 会抛。这里统一提前返回。
      return;
    }
    // ★ 输入校验与底座同口径（归一化/DoH 仅 https）：此前零校验直接
    //   "保存成功"，底层静默拒绝、解析策略不变。
    final String? normalizedIp = ipText.isEmpty
        ? null
        : widget.surface.netSettings.normalizeDnsIp(ipText);
    if (ipText.isNotEmpty && normalizedIp == null) {
      _notifier.warning(_t('dnsCustomInvalid'));
      return;
    }
    if (dohText.isNotEmpty &&
        !widget.surface.netSettings.isUsableDohEndpoint(dohText)) {
      _notifier.warning(_t('dnsCustomInvalid'));
      return;
    }
    // ★ 1D P1：自定义服务器必须有 IP（底座以 IP 构造服务器，DoH 只是加成）。
    //   只填 DoH 留空 IP 会被 setDnsCustomIp('') 退回内置服务器、DoH 永不生效。
    if (normalizedIp == null && dohText.isNotEmpty) {
      _notifier.warning(_t('dnsCustomInvalid'));
      return;
    }
    // 先写 DoH 再写 IP：setDnsCustomIp 会把 serverId 切到 'custom'，
    // 顺序反了会让"填了 IP 但 DoH 还没落盘"的瞬间以明文生效。
    final bool dohOk = await widget.surface.setDnsCustomDohUrl(dohText);
    final bool ipOk = await widget.surface.setDnsCustomIp(normalizedIp ?? '');
    if (mounted) {
      if (dohOk && ipOk) {
        _notifier.success(_t('dnsCustomSaved'));
      } else {
        // 校验已通过、底座仍拒绝写盘：报通用失败（不是「输入无效」）。
        _notifier.warning(_dnsApplyFailed);
      }
    }
  }

  /// 打开**网络设置页**（独立页面；不再是可折叠分组）。
  ///
  /// 分节内容仍由本页闭包生成——逻辑与文案只有一份。

  void _openNetwork() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => NetworkSettingsPage(
          surface: widget.surface,
          builder: (BuildContext context, OgLSettings value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _networkTiles(context, Theme.of(context), value),
          ),
        ),
      ),
    );
  }

  /// **存储与网络**分组：存储位置（权限档位 + SAF）/ 网络设置（DNS / 下载 / 加速）。
  ///
  /// 两项各自是"独立设置面"：一个决定文件落到哪里，一个决定请求怎么出去。
  /// 网络那页内容多（DNS / 下载并发 / 加速通道），仍是**独立子页面**，
  /// 这里只留入口，组内不再重复它的条目。
}

/// L3 展示级 · 设置页 `storage` 段（`settings_page.dart` 的 part）。
///
/// v28.7：按方法边界机械切出；以 extension on `_SettingsPageState` 保留对私有成员的访问。
part of '../settings_page.dart';

extension on _SettingsPageState {
  Widget _storageGroup(OgLSettings value) => OgLSettingsGroup(
        children: <Widget>[
          _navTile(
            icon: OgLIcons.folderOutlined,
            title: OgLI18n.instance.t('shell', 'storageAccess'),
            subtitle: OgLI18n.instance.t('shell', 'storageGrantDesc1'),
            onTap: _showStorage,
          ),
          const _SettingsInsetDivider(),
          _navTile(
            icon: OgLIcons.dnsOutlined,
            title: _t('network'),
            subtitle: _t('dnsMode'),
            onTap: _openNetwork,
          ),
        ],
      );

  /// 统一的"点开就跑"条目行：内边距 / 箭头 / 说明行数**只有一处定义**。
  ///
  /// 说明一律限一行并省略：长说明文字不该把条目挤出屏幕
  /// （要读全文的点进去看，弹窗 / 子页面里是完整的）。

  Future<void> _showStorage() async {
    // 每次都**重新探测**（用户可能刚在系统设置里改过权限）。
    final String mode = await widget.surface.appStorageMode();
    final ({String path, bool visible}) info =
        await widget.surface.appStorageInfo();
    final String? saf = await widget.surface.safTreeUri();
    if (!mounted) {
      return;
    }
    final String modeText = switch (mode) {
      'public' => _t('storageModePublic'),
      'saf' => _t('storageModeSaf'),
      _ => _t('storageModeInternal'),
    };
    await _showOgLDialog<void>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('shell', 'storageAccess')),
        content: SizedBox(
          width: _dialogWidth(dialogContext),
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
              onPressed: () => unawaited(_requestAllFiles(dialogContext)),
              child: Text(_t('storageOpenAllFiles')),
            ),
          TextButton(
            onPressed: () => unawaited(_pickSafFolder(dialogContext)),
            child: Text(_t('storagePickFolder')),
          ),
          if (saf != null)
            TextButton(
              onPressed: () => unawaited(_clearSafFolder(dialogContext)),
              child: Text(_t('storageClearFolder')),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_tc('close')),
          ),
        ],
      ),
    );
  }

  /// 请求「所有文件访问」（Android 11+ 会跳到特殊设置页）。

  Future<void> _requestAllFiles(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final OgLPermissionGateway gateway = ogLPermissionGateway(
      storageProbe: widget.surface.ensureStorage,
      storageLocation: widget.surface.appStoragePath,
    );
    final OgLPermissionStatus status = await gateway.request(
      OgLPermission.storage,
    );
    if (!mounted) {
      return;
    }
    if (status == OgLPermissionStatus.granted) {
      _notifier.success(_t('storageAllFilesGranted'));
    } else {
      // 未拿到授权 → 下载落点受限，属"需要用户留意"，用告警语气而不是普通提示。
      _notifier.warning(OgLI18n.instance.t('shell', 'storageHintModern'));
    }
  }

  /// 选一个文件夹（SAF）并持久化授权。

  Future<void> _pickSafFolder(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final bool ok = await widget.surface.pickSafDirectory();
    if (!mounted) {
      return;
    }
    if (ok) {
      _notifier.success(_t('storageModeSaf'));
    } else {
      _notifier.warning(OgLI18n.instance.t('shell', 'storageHintModern'));
    }
  }

  /// 取消 SAF 授权。

  Future<void> _clearSafFolder(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final bool ok = await widget.surface.clearSafDirectory();
    if (!mounted) {
      return;
    }
    // ★ 4批C P1-2：写盘失败必须如实提示（否则重启后授权会复活）。
    if (ok) {
      _notifier.success(_t('storageClearFolder'));
    } else {
      _notifier.warning(_t(
        'actionFailed',
        {'error': OgLI18n.instance.t('shell', 'permStorageProblem')},
      ));
    }
  }

  /// 应用栏返回键（MD3 IconButton）：只在"确实能 pop"时出现 —— 根路由上摆
  /// 一个会把整个应用退掉的箭头是错的。

  List<Widget> _downloadTiles(OgLSettings value) => <Widget>[
        _SettingsChoiceRow<int>(
          title: _t('downloadConnections'),
          leading: const Icon(OgLIcons.downloadOutlined),
          valueLabel: _t('connectionsCount', <String, Object?>{
            'count': value.downloadConnections,
          }),
          current: value.downloadConnections,
          options: <OgLSettingsChoice<int>>[
            for (final int choice in OgLSettings.downloadConnectionChoices)
              OgLSettingsChoice<int>(
                value: choice,
                label:
                    _t('connectionsCount', <String, Object?>{'count': choice}),
              ),
          ],
          onSelected: (int picked) =>
              unawaited(_applyDownloadConnections(picked)),
        ),
      ];

  /// 落盘并发连接数（选择弹窗已收口到 [_SettingsChoiceRow]）。

  Future<void> _applyDownloadConnections(int picked) async {
    await widget.surface.setDownloadConnections(picked);
    if (mounted) {
      // 并发数已落盘生效 → 成功语气（不是普通说明）。
      _notifier.success(
        _t('connectionsCount', <String, Object?>{'count': picked}),
      );
    }
  }

  /// ── Release 下载加速（总开关 + 多通道 + 协议同意）────────────────────
  ///
  /// 设计：**只有一个总开关**；下面是通道列表（内置 + 自定义），可多选一。
  /// 开启总开关前若尚未同意当前版本协议，会先弹出协议并要求勾选同意
  /// （同意版本与时间会落盘，作为凭据）。
}

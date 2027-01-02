/// L3 展示级 · 设置页 `accel` 段（`settings_page.dart` 的 part）。
///
/// v28.7：按方法边界机械切出；以 extension on `_SettingsPageState` 保留对私有成员的访问。
part of '../settings_page.dart';

extension on _SettingsPageState {
  List<Widget> _accelTiles(
    BuildContext context,
    ThemeData theme,
    OgLSettings value,
  ) {
    final List<Widget> tiles = <Widget>[
      _SettingsSwitchRow(
        title: _t('accelTitle'),
        value: value.releaseProxyEnabled,
        onChanged: (bool on) => unawaited(_toggleAccel(on)),
      ),
    ];
    // 总开关之后的条件内容（约 120 行的插拔）挂**过渡**：开关一拨
    // 不再瞬间撑开 / 收起整块内容。
    tiles.add(
      AnimatedSize(
        duration: OgLAnim.medium(context),
        curve: OgLAnim.curve(context),
        alignment: Alignment.topCenter,
        child: !value.releaseProxyEnabled
            ? const SizedBox(width: double.infinity)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // ── 风险警示：API 兼容性 + 易泄露（放在最前，先读再开）──
                  Padding(
                    padding: kOgLFlatRowPadding,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              OgLIcons.warningAmberRounded,
                              size: OgLIconSize.md,
                              color: theme.colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: OgLSpace.sm),
                            Expanded(
                              child: Text(
                                _t('accelCompatWarning'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: OgLSpace.sm),
                        Text(
                          _t('accelLeakWarning'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // ── 适用范围：哪些资源允许走通道 ──────────────────────
                  // 前缀式代理开放的端点有限（有的能转 Release 附件却转不了仓库图片），
                  // 写死"哪些加速"必然有人用不了，所以逐项可关。
                  _subTitle(theme, _t('accelScopes')),
                  _SettingsRow(title: _t('accelScopesHint')),
                  // ★ 4批C P2-1：未接入的适用域不渲染（假选项比没有更糟）。
                  for (final OgLAccelScope scope in OgLAccelScope.values)
                    if (scope.id != 'actionLog' && scope.id != 'avatarImage')
                      _SettingsSwitchRow(
                        title: _t(scope.labelKey),
                        value: value.accelScopeEnabled(scope),
                        onChanged: (bool on) =>
                            unawaited(widget.surface.setAccelScope(scope, on)),
                      ),
                  const OgLDivider.inset(height: OgLSpace.xl),
                  _subTitle(theme, _t('accelChannels')),
                  // 说明一行：通道由用户自备，本应用不预置任何通道。
                  _SettingsRow(title: _tc('accelSelfProvided')),
                  // 私有仓库加速 = 把令牌交给第三方代理。这里给一个**永久开关**：
                  // 关掉 = 不再询问**且**不再加速（而不是"别问了但照旧送令牌"）。
                  _SettingsSwitchRow(
                    leading: const Icon(OgLIcons.privacyTipOutlined),
                    title: _t('accelPrivateRepo'),
                    value: value.accelPrivateRepoAccepted,
                    onChanged: (bool on) =>
                        unawaited(_setPrivateAccelAccepted(on)),
                  ),
                  // 空态 / 通道列表的**增删**都不单独包动画：它们与上面这一整块
                  // 同处外层 `AnimatedSize` 的覆盖内 —— 新增 / 删除通道时整块
                  // 高度变化由它平滑过渡（档位 0 → 零时长 = 立即变化）。
                  if (value.allAccelChannels.isEmpty)
                    // 空态必须说清楚：**本应用不提供通道**，想加速得自己填一个。
                    _SettingsRow(
                      title: _tc('accelNoChannelTitle'),
                      subtitle: _tc('accelNoChannelBody'),
                      leading: const Icon(OgLIcons.infoOutline),
                    ),
                  for (final OgLAccelChannel channel in value.allAccelChannels)
                    _SettingsRow(
                      title: channel.name,
                      subtitle: channel.baseUrl,
                      // 单选状态进无障碍语义：屏幕阅读器能念出"已选中"，
                      // 而不是只报一个图标（写法对照色板的 Semantics）；
                      // `inMutuallyExclusiveGroup` 声明通道是一组互斥单选。
                      leading: Semantics(
                        selected: channel.id == value.releaseProxySelectedId,
                        inMutuallyExclusiveGroup: true,
                        label: channel.name,
                        child: Icon(
                          channel.id == value.releaseProxySelectedId
                              ? OgLIcons.radioButtonChecked
                              : OgLIcons.radioButtonUnchecked,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(OgLIcons.delete),
                        tooltip: _t('removeChannel'),
                        onPressed: () => unawaited(
                          widget.surface.removeAccelChannel(channel.id),
                        ),
                      ),
                      onTap: () => unawaited(
                        widget.surface.setReleaseProxySelected(channel.id),
                      ),
                    ),
                  _SettingsRow(
                    title: _t('addCustomChannel'),
                    // 说明**不截断**（"需自行确认可信"是安全提示，
                    // 被省略号吃掉就等于没写）。
                    subtitle: _t('accelAddHint'),
                    leading: const Icon(OgLIcons.add),
                    onTap: _addAccelChannel,
                  ),
                  _SettingsRow(
                    title: _t('viewAccelAgreement'),
                    subtitle: value.accelConsentCurrent
                        ? (value.releaseProxyConsentAt == null
                            ? _t('consented', {
                                'version':
                                    '${value.releaseProxyConsentVersion}',
                              })
                            : _t('consentedAt', {
                                'version':
                                    '${value.releaseProxyConsentVersion}',
                                'at': '${value.releaseProxyConsentAt}',
                              }))
                        : _t('notConsented'),
                    leading: const Icon(OgLIcons.gavelOutlined),
                    trailing:
                        const Icon(OgLIcons.chevronRight, size: OgLIconSize.lg),
                    onTap: () =>
                        unawaited(_showAccelAgreement(requireConsent: true)),
                  ),
                ],
              ),
      ),
    );
    return tiles;
  }

  /// 打开总开关：必须先同意当前版本协议。

  Future<void> _toggleAccel(bool on) async {
    if (!on) {
      await widget.surface.setReleaseProxyEnabled(false);
      return;
    }
    final OgLSettings value = widget.surface.settings.settings;
    if (!value.accelConsentCurrent) {
      final bool accepted = await _showAccelAgreement(requireConsent: true);
      if (!accepted) {
        return;
      }
    }
    await widget.surface.setReleaseProxyEnabled(true);
  }

  /// 切换「私有仓库是否允许走加速」。
  ///
  /// ## 两个方向不对称，是刻意的
  /// - **关掉**：直接生效，不再询问。语义是「我不要这个风险」 =
  ///   「不要加速」，所以关掉之后私有仓库回退到 API 直取（不加速）。
  /// - **打开**：必须先过警告弹窗 —— 这是**唯一一次**让人看清
  ///   「令牌会离开设备」的机会，不能一键滑过去。

  Future<void> _setPrivateAccelAccepted(bool on) async {
    if (!on) {
      await widget.surface.setAccelPrivateRepoAccepted(false);
      return;
    }
    final bool ok = await _showPrivateAccelWarning();
    if (ok) {
      await widget.surface.setAccelPrivateRepoAccepted(true);
    }
  }

  /// 私有仓库加速的**知情警告**。
  ///
  /// ## 为什么强制 3 秒
  /// 这不是普通确认框，而是「把令牌交给第三方」这件事的**唯一一道闸门**。
  /// 手滑连点就能通过的话，这道闸门等于没有。前 3 秒按钮禁用，并在按钮上
  /// 显示剩余秒数 —— 让人看得见自己在等什么，而不是干瞪眼。
  ///
  /// ## 文案必须讲清的事实（都是实测结论）
  /// 内置通道会**原样转发** `Authorization` 头给 GitHub（带令牌 200 /
  /// 不带 404），所以这确实是「令牌离开设备」，不是理论风险。

  Future<bool> _showPrivateAccelWarning() async {
    const int holdSeconds = 3;
    int remain = holdSeconds;
    // 本次弹窗是否已启动倒计时（builder 会被 setState 重建，不能每次都起）。
    bool timerStarted = false;
    final bool? ok = await _showOgLDialog<bool>(
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) {
          void tick() {
            Future<void>.delayed(const Duration(seconds: 1), () {
              // setState 在弹窗销毁后会抛，不能让它炸掉。这不是"静默吞错"：
              // 弹窗都没了，再改它的状态没有任何用户可见的意义。
              try {
                if (remain > 0) {
                  setLocal(() => remain -= 1);
                  tick(); // 继续下一秒，直到归零。
                }
              } catch (_) {
                // 弹窗已销毁：停止倒计时。
              }
            });
          }

          // 只在第一次构建时启动（builder 会因 setState 重建，不能每次都起一个）。
          if (remain == holdSeconds && !timerStarted) {
            timerStarted = true;
            tick();
          }
          final bool ready = remain <= 0;
          return PopScope<Object?>(
            canPop: false,
            child: AlertDialog(
              icon: const Icon(OgLIcons.privacyTipOutlined),
              title: Text(_t('accelPrivateWarnTitle')),
              content: SizedBox(
                width: _dialogWidth(context),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _t('accelPrivateWarnBody'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: OgLSpace.md),
                      for (final String key in <String>[
                        'accelPrivateWarnPoint1',
                        'accelPrivateWarnPoint2',
                        'accelPrivateWarnPoint3',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: OgLSpace.sm),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text('· '),
                              Expanded(child: Text(_t(key))),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text(_t('cancel')),
                ),
                FilledButton(
                  // 没到时间就是禁用 —— 防手滑，也防"不看就点"。
                  onPressed: ready
                      ? () => Navigator.of(dialogContext).pop(true)
                      : null,
                  child: Text(
                    ready
                        ? _t('accelPrivateWarnAccept')
                        : _t('accelPrivateWarnWait', <String, Object?>{
                            'seconds': remain,
                          }),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    return ok == true;
  }

  /// 展示协议；[requireConsent] 为真时返回"是否勾选并同意"。
  ///
  /// v6.4.3 起只有**一种**协议（外来服务自负责任）—— 内置通道被删除后，
  /// "本应用自建通道"的声明不复存在。

  Future<bool> _showAccelAgreement({required bool requireConsent}) async {
    bool agreed = false;
    final bool? ok = await _showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) => AlertDialog(
          title: Text(_t('accelThirdPartyTitle')),
          content: SizedBox(
            width: _dialogWidth(context),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // 先定性：本文不产生法律效力，唯一生效的是 Apache-2.0。
                  Text(
                    OgLI18n.instance.t(
                      'onboarding',
                      'licenseAuthoritativeLine',
                    ),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                  const OgLDivider.inset(height: OgLSpace.xl),
                  MarkdownBody(
                    data: ogLAccelAgreement(),
                    selectable: true,
                    shrinkWrap: true,
                  ),
                  const OgLDivider.inset(height: OgLSpace.xl),
                  // 语言效力：以中文文本为准。放在正文最后、勾选之前。
                  MarkdownBody(
                    data: _tc('accelLangNote'),
                    selectable: true,
                    shrinkWrap: true,
                  ),
                  const SizedBox(height: OgLSpace.sm),
                  Text(
                    OgLI18n.instance.t('onboarding', 'licenseOfficialLine'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                  ),
                  // 勾选框紧贴声明文字（阅读顺序：先读文，再勾选）——
                  // 原来塞在 `actions` 里，屏幕阅读器与视觉顺序都是倒的。
                  if (requireConsent) ...<Widget>[
                    const SizedBox(height: OgLSpace.md),
                    _SettingsRow(
                      title: _t('agreeRead'),
                      trailing: Checkbox(
                        value: agreed,
                        onChanged: (bool? v) => setLocal(() => agreed = v!),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(_t('disagree')),
            ),
            FilledButton(
              onPressed:
                  agreed ? () => Navigator.of(dialogContext).pop(true) : null,
              child: Text(_t('agreeContinue')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && agreed) {
      await widget.surface.acceptAccelConsent();
      if (mounted) {
        // v6.4.3：只有一种协议（外来服务自负责任），不再按通道类型区分。
        OgLAppLog.instance.result(_t('title'), _t('agreedAccel'));
      }
      return true;
    }
    return false;
  }

  /// 添加自定义通道（名称 + https 地址）。

  Future<void> _addAccelChannel() async {
    final TextEditingController name = TextEditingController();
    final TextEditingController url = TextEditingController();
    final bool? ok = await _showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(_t('addCustomChannel')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 先讲清约束再让人填：自定义通道**只支持前缀式代理**
            // （如 GHproxy 项目），且可能缺失部分代理端点。
            Text(
              _tc('accelPrefixOnlyTitle'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: OgLSpace.sm),
            MarkdownBody(
              data: _tc('accelPrefixOnlyBody'),
              selectable: true,
              shrinkWrap: true,
            ),
            const OgLDivider.inset(height: OgLSpace.xl),
            TextField(
              controller: name,
              decoration: InputDecoration(
                labelText: _t('channelName'),
                hintText: _t('channelNameHint'),
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: url,
              decoration: InputDecoration(
                labelText: _t('channelUrl'),
                hintText: 'https://example.com/',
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
            child: Text(_t('add')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) {
      name.dispose();
      url.dispose();
      return;
    }
    // ★ 审计 b3b #12：校验内部会 trim，但落盘此前存的是**未 trim 的原始
    //   输入** —— 数据与校验口径不一致（列表副标题带首尾空格）。统一归一化。
    final String rawUrl = url.text.trim();
    final String? error = ogLValidateAccelBaseUrl(rawUrl);
    if (error != null) {
      name.dispose();
      url.dispose();
      _notifier.warning(error);
      return;
    }
    final String label =
        name.text.trim().isEmpty ? _t('customChannel') : name.text.trim();
    final String id = 'custom-${DateTime.now().millisecondsSinceEpoch}';
    await widget.surface.upsertAccelChannel(
      OgLAccelChannel(id: id, name: label, baseUrl: rawUrl),
    );
    name.dispose();
    url.dispose();
    if (mounted) {
      _notifier.success(_t('channelAdded', {'label': label}));
    }
  }

  /// **账户**条（常驻，不做成折叠分组）。
  ///
  /// 只有一个分组却要折叠，反而多一次点击；身份信息放在设置页最上方，
  /// 一眼知道"现在是谁登录着"（退出登录在「用户页」，那里才是危险动作的归属地）。
}

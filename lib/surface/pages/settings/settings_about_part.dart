/// L3 展示级 · 设置页 `about` 段（`settings_page.dart` 的 part）。
///
/// v28.7：按方法边界机械切出；以 extension on `_SettingsPageState` 保留对私有成员的访问。
part of '../settings_page.dart';

extension on _SettingsPageState {
  void _openOnboarding() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => OnboardingPage(
          surface: widget.surface,
          review: true,
          onFinished: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  /// 打开关于页（全屏子页面）。

  void _openAbout() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => AboutPage(
          report: widget.report,
          runtimeGate: widget.surface.runtimeGateSnapshot,
          surface: widget.surface,
        ),
      ),
    );
  }

  /// 捐赠一颗心：二次确认后，用当前登录令牌给项目仓库加星。
  ///
  /// 已 star 时不重复操作，直接给出提示（幂等，不制造"操作了但没变化"的疑惑）。

  Future<void> _donateStar() async {
    // ★ 审计 b3b #5：读当前账号也会失败（存储 / 安全存储异常）—— 此前这句
    //   在 try 之外，失败就是一条未捕获异常：点「捐赠一颗心」毫无反应。
    final GhAccount? account;
    try {
      account = await widget.surface.domain.auth.activeAccount();
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('actionFailed', {'error': ogLUserError(error)}));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (account == null) {
      _notifier.warning(_t('starLoginFirst'));
      return;
    }
    final String login = account.login;
    final bool? confirmed = await _showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('donateHeart')),
        content: Text(
          _t('donateDesc1', {'login': login}) +
              _t('donateDesc2', {'repo': OgLProjectInfo.repoFullName}) +
              _t('donateDesc3'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('thinkAgain')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('donateHeart')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      final bool already = await widget.surface.domain.api.isRepoStarred(
        OgLProjectInfo.repoFullName,
      );
      if (already) {
        if (mounted) {
          _notifier.info(_t('alreadyStarred'));
        }
        return;
      }
      await widget.surface.domain.api.setStarred(
        OgLProjectInfo.repoFullName,
        true,
      );
      ogLStarChanged();
      if (mounted) {
        _notifier.success(_t('starredThanks'));
      }
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('actionFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 复制全部日志到剪贴板。

  Future<void> _copyLogs(List<String> lines) async {
    await ogLCopyText(lines.join('\n'), tag: '日志');
    if (!mounted) {
      return;
    }
    _notifier.success(_t('copiedLogLines', {'count': lines.length}));
  }

  /// 打开「我的」页（账户切换 / 移除 / 退出登录都在那里）。
  void _openProfile() {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => ProfilePage(
            surface: widget.surface,
            report: widget.report,
            // 账户变更后本页已监听 auth 通知（_refreshAccount），
            // 这里再显式重建一次账户 Future，双保险。
            onAccountsChanged: () async => _refreshAccount(),
          ),
        ),
      ),
    );
  }

  /// ★ 单层进入式：根页**只有入口**，没有任何折叠组。
  /// 点分类 → SettingsSectionPage（子页内部分组可折叠）。
  /// 子页只是展示容器，不复制状态。

  Widget _accountCard(ThemeData theme) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 卡片小标题：只有一行的卡片也把"这是什么"写出来 ——
          // 否则那只是一个带钥匙图标的 @名字，新用户不知道它指谁。
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.md,
              OgLSpace.lg,
              0,
            ),
            child: Text(
              _t('account'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          AnimatedSize(
            duration: OgLAnim.medium(context),
            curve: OgLAnim.curve(context),
            alignment: Alignment.topCenter,
            // 「读取中 → 已登录 / 未登录」切换的是**高度不同**的行：
            // 用常驻 AnimatedSize 承载这次换挡（档位 0 → 零时长 = 立即跳变）。
            child: FutureBuilder<GhAccount?>(
              future: _accountFuture,
              builder:
                  (BuildContext context, AsyncSnapshot<GhAccount?> snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return _SettingsRow(
                    title: _t('readingAccount'),
                    leading: const Icon(OgLIcons.key),
                    // 读取中：MD1 自绘环形进度（不确定态）。
                    trailing: Semantics(
                      label: _t('readingAccount'),
                      child: const SizedBox(
                        width: OgLIconSize.md,
                        height: OgLIconSize.md,
                        child: OgLInlineSpinner(),
                      ),
                    ),
                  );
                }
                // ★ 审计 b3b #2：读取异常时 `connectionState == done` 且
                //   `data == null` —— 此前直接落成「未登录」且丢掉账户管理入口。
                //   必须先判 hasError，给出错误行 + 重试。
                if (snapshot.hasError) {
                  return _SettingsRow(
                    title: _t('errorLoad', {
                      'error': ogLUserError(snapshot.error!),
                    }),
                    leading: Icon(
                      OgLIcons.errorOutline,
                      color: theme.colorScheme.error,
                    ),
                    trailing: IconButton(
                      tooltip: OgLI18n.instance.t('common', 'retry'),
                      icon: const Icon(OgLIcons.refresh),
                      onPressed: _refreshAccount,
                    ),
                  );
                }
                final GhAccount? account = snapshot.data;
                if (account == null) {
                  return _SettingsRow(
                    title: _t('notLoggedIn'),
                    subtitle: _t('notLoggedInHint'),
                    leading: const Icon(OgLIcons.key),
                    // 未登录也保留进「我的」页的入口（那里能接入令牌）。
                    trailing:
                        const Icon(OgLIcons.chevronRight, size: OgLIconSize.lg),
                    onTap: _openProfile,
                  );
                }
                return _SettingsRow(
                  title: '@${account.login}',
                  subtitle:
                      _t('accountId', <String, Object?>{'id': account.id}),
                  leading: const Icon(OgLIcons.key),
                  // 账户管理（切换 / 移除 / 退出）在「个人」页——
                  // 此前这条不可点、也无跳转，用户找不到退出登录入口。
                  trailing:
                      const Icon(OgLIcons.chevronRight, size: OgLIconSize.lg),
                  onTap: _openProfile,
                );
              },
            ),
          ),
        ],
      );

  /// **关于与帮助**分组：权限与引导 / 关于 / 捐赠 / 开源许可 / 法律文本。
  ///
  /// 五项原先散在三个卡片里（"维护"里的权限引导、"捐赠"卡片、"关于"卡片、
  /// "许可"卡片）。它们同属"看说明 / 找人帮忙"，合并后根级少三个卡片；
  /// 顺带把危险动作（重置）从"维护"里摘出去 —— 它现在单独在危险区，
  /// 不再和"权限与引导"当邻居。

  Widget _aboutGroup() => OgLSettingsGroup(
        children: <Widget>[
          _navTile(
            icon: OgLIcons.privacyTipOutlined,
            title: _t('permissionsGuide'),
            onTap: _openOnboarding,
          ),
          const OgLDivider.inset(),
          _navTile(
            icon: OgLIcons.infoOutline,
            title: OgLI18n.instance.t('shell', 'about'),
            onTap: _openAbout,
          ),
          const OgLDivider.inset(),
          _navTile(
            icon: OgLIcons.favoriteOutline,
            title: _t('donateHeart'),
            // 捐赠入口：README 一直承诺此项，实现早已写好却没接线，
            // 这里把它接上（用当前登录令牌给项目仓库加星，含二次确认）。
            // 该键 30 种语言都没有 {repo} 占位符（多余实参曾留在调用点）。
            subtitle: _t('donateTileDesc'),
            onTap: () => unawaited(_donateStar()),
          ),
          const OgLDivider.inset(),
          _navTile(
            icon: OgLIcons.gavelOutlined,
            title: _t('licenses'),
            onTap: () => unawaited(_showLicenses()),
          ),
          const OgLDivider.inset(),
          // 法律文本：**逐语言对照查看**。引导页那份面向首次阅读（重点 +
          // 折叠全文），这里面向查阅 —— 可以把全部可用语言逐个调出来。
          // 效力以中文为准的声明在该页顶部常驻。
          _navTile(
            icon: OgLIcons.translate,
            title: _t('legalText'),
            onTap: () => unawaited(
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) =>
                      LegalTextPage(surface: widget.surface),
                ),
              ),
            ),
          ),
        ],
      );

  /// 展示 **Apache-2.0 全文**（从打进资源的 `LICENSE` 读取）。
  ///
  /// 为什么不只显示标识：Apache-2.0 第 4 条要求随分发提供本许可的副本
  /// （并在存在 NOTICE 时一并提供）。只写 `Apache-2.0` 几个字不构成提供副本
  /// —— 许可全文与 NOTICE 现在都随构建产物分发，
  /// 这一层负责把它呈现给用户。

  Future<void> _showFullLicense() async {
    // ★ v28.12：许可全文改为**本地排版页**（唯一有效文本 = 随包 LICENSE，
    //   Apache-2.0 全文 + NC-2.0 STRICT 附录）。此前是弹窗里一大段等宽原文，
    //   窄屏/大字号下可读性差，且看不出条款结构。
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const OgLLicensePage(),
      ),
    );
  }

  /// 许可弹窗：本项目许可 + 第三方依赖清单（**合并为一个入口**）。

  Future<void> _showLicenses() async {
    await _showOgLDialog<void>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('licenses')),
        content: SizedBox(
          width: _dialogWidth(dialogContext),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _SettingsRow(
                  title: _t('licenseSelf', {'name': OgLProjectInfo.name}),
                  subtitle:
                      '${OgLProjectInfo.licenseId} · ${OgLProjectInfo.licenseName}',
                  leading: const Icon(OgLIcons.gavelOutlined),
                  trailing:
                      const Icon(OgLIcons.chevronRight, size: OgLIconSize.lg),
                  // ★ 提供**全文**，而不是只给标识：Apache-2.0 第 4 条要求
                  //   向接收者提供许可副本。此时 `LICENSE` 已打进资源，
                  //   随构建产物一起分发。
                  onTap: () => unawaited(_showFullLicense()),
                ),
                const OgLDivider.inset(),
                _SettingsRow(
                  title: _t('thirdPartyDeps'),
                  subtitle: _t('depsCount', {
                    'count': ogLDependencyLicenses().length,
                  }),
                  leading: const Icon(OgLIcons.inventory2Outlined),
                ),
                for (final OgLDependencyLicense dep in ogLDependencyLicenses())
                  _SettingsRow(
                    title: dep.name,
                    subtitle: '${dep.license} · ${dep.purpose}',
                  ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_tc('close')),
          ),
        ],
      ),
    );
  }

  /// **日志**分组：当前文件 + 未落盘原因 + 末尾若干行 + 复制全部。

  Widget _logsGroup(ThemeData theme) => ListenableBuilder(
        listenable: OgLAppLog.instance,
        builder: (BuildContext context, Widget? _) => _logsCard(theme),
      );

  /// 日志分组卡片本体。

  Widget _logsCard(ThemeData theme) => OgLSettingsGroup(
        children: <Widget>[
          // 分组说明：收起时标题下是**当前值**摘要，展开后才给这段解释。
          _SettingsRow(title: _t('logs')),
          ListenableBuilder(
            listenable: OgLAppLog.instance,
            builder: (BuildContext context, Widget? _) {
              final List<String> allLines = OgLAppLog.instance.entries
                  .map((OgLAppLogEntry entry) => entry.toDisplay())
                  .toList();
              final int shown =
                  allLines.length > _SettingsPageState._logTailShown
                      ? _SettingsPageState._logTailShown
                      : allLines.length;
              final List<String> tail =
                  allLines.sublist(allLines.length - shown);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _SettingsRow(
                    title: _t('currentLogFile'),
                    subtitle: OgLLogFile.filePath ?? _t('logDisabled'),
                    leading: const Icon(OgLIcons.descriptionOutlined),
                  ),
                  if (!OgLLogFile.isEnabled)
                    _SettingsRow(
                      title: _t('logDisabledReason'),
                      subtitle: OgLLogFile.lastError ?? _t('unknown'),
                      leading: Icon(
                        OgLIcons.errorOutline,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  // 空态 ↔ 正文的切换由常驻 `AnimatedSize` 承载：
                  // 两种状态高度不同，不再瞬间跳变（档位 0 → 零时长 = 立即切换）。
                  AnimatedSize(
                    duration: OgLAnim.medium(context),
                    curve: OgLAnim.curve(context),
                    alignment: Alignment.topCenter,
                    child: tail.isEmpty
                        ? _SettingsRow(title: _t('noLogs'))
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(
                              OgLSpace.lg,
                              OgLSpace.sm,
                              OgLSpace.lg,
                              OgLSpace.sm,
                            ),
                            child: SelectableText(
                              tail.join('\n'),
                              style: const TextStyle(
                                fontFamily: kOglMonoFamily,
                                fontSize: OgLFont.monoSm,
                              ),
                            ),
                          ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        right: OgLSpace.sm,
                        bottom: OgLSpace.sm,
                      ),
                      child: FilledButton.tonal(
                        child: Text(_t('copyAllLogs')),
                        onPressed: () => _copyLogs(allLines),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      );
  // ───────────────────────── 通用零件 ─────────────────────────

  /// 分组内的二级小标题。

  Widget _subTitle(ThemeData theme, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.lg,
          OgLSpace.xxs,
          OgLSpace.lg,
          0,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(text, style: theme.textTheme.labelLarge),
        ),
      );

  /// 自定义配色的一行：名称 + 当前颜色 + 选择入口。
}

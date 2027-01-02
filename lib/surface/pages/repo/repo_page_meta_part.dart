/// L3 展示级 · 仓库页 `meta` 段（`repo_page.dart` 的 part）。
///
/// v28.8：按方法边界机械切出；以 extension on `_RepoPageState` 访问私有成员（不含 setState/override/protected）。
part of '../repo_page.dart';

extension on _RepoPageState {
  /// 仓库横幅：**单行「图标 + 紧凑数值」统计条**（v29 重写）。
  ///
  /// 用户要求（v29）：「横幅那里，用英文缩短长度，尽量挤到单行，release 仅版本
  /// 号，其余图标即可」。据此：
  /// - 词全部上屏撤掉（此前是 `Commits 2024-01-01` /
  ///   `Releases v1.2.3 · 2024-01-01`，英文长词 + 日期把横幅撑成两行）；
  ///   词义改由 [Semantics.label] 承载 —— 读屏不退化，反而把此前只念裸数字的
  ///   fork / 关注者也念全了；
  /// - release **只显示版本号**（去掉 `· 日期`，并剥掉前导 `v` 省宽度）；
  /// - 统计行用 `LayoutBuilder` + `Wrap`（**不再** `FittedBox(scaleDown)` —
  ///   v30 批8-C RP-14：等比缩放会把 3.2× 字号缩回 0.3×，等于把用户的放大
  ///   设置抵消掉）。放得下就是单行；放不下换行（永不 RenderFlex overflow）；
  ///   可用宽过窄时先省掉「最新发布」槽；
  /// - 不再「没有提交 / 没有 release 就整条消失」：三个计数来自已到手的
  ///   `_repo`（+ 星标 / fork 的本地增量），任何仓库都显示。
  Widget _repoMetaBar(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    final Color accent = scheme.onSurfaceVariant;
    final String starsText =
        OgLI18n.instance.t('search_page', 'starsCount', args: <String, String>{
      'count': '$_starsCount',
    });
    // ★ v30 批8-C（RP-14）：单行统计条不再整体 `FittedBox(scaleDown)` —
    //   320dp × 3.2× 下它把 5 组「图标 + 数值」等比缩到 ≈0.3×（实测字高
    //   约 11dp，肉眼不可读），等于「用户放大字号我把它缩回去」。现在：
    //   ① 放不下就 `Wrap` 到第二行（绝不溢出，也不缩字号）；
    //   ② 可用宽过窄时省掉「最新发布」槽（信息密度最低的一项）；
    //   ③ 每个语义标签都带上**具体数值**（此前 `Semantics(label:)` 取代了
    //      子 Text 的语义，只念「Commits」不念 `03-14`）。
    final Widget commitSlot = _metaSlot(
      state: _lastCommitAt == null
          ? 'commit-none'
          : 'commit-${_lastCommitAt!.millisecondsSinceEpoch}',
      child: _lastCommitAt == null
          ? null
          : _metaStat(
              theme,
              icon: OgLIcons.commit,
              text: _shortMetaDate(_lastCommitAt!),
              semanticLabel:
                  '${repoT('commits')} ${_shortMetaDate(_lastCommitAt!)}',
            ),
    );
    final Widget releaseSlot = _metaSlot(
      state: _latestReleaseTag.isEmpty ? 'rel-none' : 'rel-$_latestReleaseTag',
      child: _latestReleaseTag.isEmpty
          ? null
          : _metaStat(
              theme,
              icon: OgLIcons.localOfferOutlined,
              text: _shortReleaseTag(_latestReleaseTag),
              semanticLabel:
                  '${repoT('releases')} ${_shortReleaseTag(_latestReleaseTag)}',
            ),
    );
    final List<Widget> counts = <Widget>[
      // 星标统计：点开「谁 star 了这个仓库」详情弹层（既有行为，保持不变）。
      _metaStat(
        theme,
        icon: _starred ? OgLIcons.star : OgLIcons.starBorder,
        iconColor: _starred ? scheme.primary : accent,
        text: _compactMetaCount(_starsCount),
        semanticLabel: starsText,
        onTap: () => unawaited(_showStargazers()),
      ),
      // 复刻：跳到 GitHub 的 forks 列表（应用内没有 fork 列表页）。
      _metaStat(
        theme,
        icon: OgLIcons.callSplit,
        text: _compactMetaCount(_forksCount),
        semanticLabel: '${repoT('forkTitle')} $_forksCount',
        onTap: () => unawaited(
          openLinkOrCopy(context, 'https://github.com/$_full/forks', tag: '仓库'),
        ),
      ),
      // ★ v28 F10：这里展示真正的关注者（subscribers_count），
      //   而不是 GitHub 遗留的 watchers_count（= stars）。
      //   GitHub 已把 watchers 页并入 stargazers，没有可跳转的目标 → 纯展示。
      _metaStat(
        theme,
        icon: OgLIcons.visibilityOutlined,
        text: _compactMetaCount(_repo.subscribersCount),
        semanticLabel: '${repoT('detailInfo')} ${_repo.subscribersCount}',
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.sm,
        OgLSpace.lg,
        OgLSpace.sm,
      ),
      child: Material(
        color: scheme.surfaceContainerLow,
        // ★ RP-13：横幅是卡片（不是对话框）→ 圆角与同族卡片同档 `cMd`。
        borderRadius: OgLRadius.cMd,
        clipBehavior: Clip.antiAlias,
        // ★ v29 B6（无障碍）：整条 stats 卡可点进 insights，但缺 `button`
        //   语义 → 读屏只念内容不听出「可点」。补一行 Semantics 即可（内容
        //   仍由子节点念，不 exclude）。
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: OgLRadius.cMd,
            onTap: () => unawaited(_openInsights()),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.md,
                OgLSpace.sm,
                OgLSpace.sm,
                OgLSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  OgLRepoGitAvatar(
                    login: _repo.owner.login,
                    avatarUrl: _repo.owner.avatarUrl,
                    size: OgLIconSize.xl,
                    onTap: () => unawaited(_openUser(_repo.owner.login)),
                  ),
                  const SizedBox(width: OgLSpace.sm),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (
                        BuildContext context,
                        BoxConstraints constraints,
                      ) {
                        // 窄屏（320dp 等）先省掉「最新发布」槽，其余按需换行。
                        final bool compact = constraints.maxWidth < 220;
                        return Wrap(
                          spacing: OgLSpace.sm,
                          runSpacing: OgLSpace.xxs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            if (!compact) releaseSlot,
                            // 提交日期槽：无值时是 `SizedBox.shrink()`，不占位。
                            commitSlot,
                            ...counts,
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: OgLSpace.xxs),
                  Icon(OgLIcons.chevronRight,
                      size: OgLIconSize.sm, color: accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 元信息条的条件槽：内容为空时渲染 `SizedBox.shrink()`；内容变化经
  /// `OgLSurfaceSwitch` 淡入淡出（不再硬插 / 硬拔，见 AC-14）。
  Widget _metaSlot({required String state, Widget? child}) {
    final Widget content = child ?? const SizedBox.shrink();
    if (!OgLAnim.enabled(context)) {
      return content;
    }
    return OgLSurfaceSwitch(
      child: KeyedSubtree(key: ValueKey<String>(state), child: content),
    );
  }

  /// 统计图标：图标或颜色变化时经 `OgLSurfaceSwitch` 淡入（档位 0 直接返回）。
  Widget _metaIcon(IconData icon, Color color) {
    final Widget glyph = Icon(icon, size: OgLIconSize.xs, color: color);
    if (!OgLAnim.enabled(context)) {
      return glyph;
    }
    return OgLSurfaceSwitch(
      child: KeyedSubtree(
        key: ValueKey<int>(Object.hash(icon.codePoint, color)),
        child: glyph,
      ),
    );
  }

  /// 单个统计单元：图标 + 短值（无文字标签，词义走 [Semantics.label]）。
  ///
  /// [onTap] 非空时包 `InkWell` + `Semantics(button: true)`，可点区用胶囊圆角；
  /// 为空则纯展示（不给出「看起来能点」的假象）。
  Widget _metaStat(
    ThemeData theme, {
    required IconData icon,
    required String text,
    required String semanticLabel,
    Color? iconColor,
    VoidCallback? onTap,
  }) {
    final Color accent = theme.colorScheme.onSurfaceVariant;
    final Widget body = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // ★ v30 批5-C（AC-13）：星标态换图标 / 颜色时淡入切换（不硬跳）。
        _metaIcon(icon, iconColor ?? accent),
        const SizedBox(width: OgLSpace.xxs),
        Text(
          text,
          style: theme.textTheme.labelMedium?.copyWith(color: accent),
          maxLines: 1,
          softWrap: false,
          // Wrap 下万一单项就比可用宽更宽 → 省略号兜底（不画溢出条纹）。
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: onTap == null
          ? body
          : InkWell(
              borderRadius: OgLRadius.cPill,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OgLSpace.xxs,
                  vertical: OgLSpace.xxs,
                ),
                child: body,
              ),
            ),
    );
  }

  /// 紧凑数字：`12.3k` / `1.2M`（与用户主页 / 搜索页同口径）。
  ///
  /// 横幅只留「图标 + 数字」，`256000` 这种裸长数字会把统计行推宽。
  String _compactMetaCount(int n) {
    if (n < 0) {
      return '0';
    }
    if (n < 1000) {
      return '$n';
    }
    if (n < 1000000) {
      return '${(n / 1000).toStringAsFixed(n < 10000 ? 1 : 0)}k';
    }
    return '${(n / 1000000).toStringAsFixed(1)}M';
  }

  /// 提交时间短写：`MM-DD`（横幅要单行，年份在「提交」标签页可看）。
  String _shortMetaDate(DateTime value) {
    final DateTime local = value.toLocal();
    return '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  /// Release 短写：只留版本号（`v1.2.3` → `1.2.3`；只剥前导 v，不截断本体）。
  String _shortReleaseTag(String tag) =>
      tag.length > 1 && (tag[0] == 'v' || tag[0] == 'V')
          ? tag.substring(1)
          : tag;

  /// 打开用户主页（仓库所有者头像 / 列表作者头像共用）。

  Widget _branchBar(ThemeData theme) {
    final bool isDefault = _branch.isEmpty || _branch == _repo.defaultBranch;
    final String shown = _branch.isEmpty ? _repo.defaultBranch : _branch;
    return Semantics(
      button: true,
      label: repoT('selectBranch'),
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        child: InkWell(
          onTap: _pickBranch,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OgLSpace.lg,
              vertical: OgLSpace.sm,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: OgLRadius.cSm,
                  ),
                  child: Icon(
                    OgLIcons.accountTreeOutlined,
                    size: OgLIconSize.sm,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: OgLSpace.sm),
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          shown.isEmpty ? repoT('defaultBranch') : shown,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isDefault) ...<Widget>[
                        const SizedBox(width: OgLSpace.sm),
                        OgLStatusPill(repoT('defaultLabel')),
                      ],
                    ],
                  ),
                ),
                // ★ RP-15：分支列表在途时给 spinner（此前点完毫无反馈）。
                if (_branchBusy)
                  const OgLInlineSpinner(size: OgLSpace.lg, strokeWidth: 2)
                else
                  Icon(
                    OgLIcons.unfoldMore,
                    size: OgLIconSize.md,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 切换分支（surface 层决策；domain 的 404 语义不变）。
  ///
  /// 为什么在这里处理路径失效：用户在 A 分支进入子目录后切到 B 分支，
  /// B 分支可能没有该子目录 —— `listDirectory` 抛 404 会顶出错误面板。
  /// 404 在这里（且只在这里）是**预期内**的探测结果：旧目录在新分支不
  /// 存在不是故障。做法：先把路径复位到根并加载根目录，再用单路径探测
  /// （[GhApi.content]，404 返回 null 而不抛）尝试恢复原目录；探测失败
  /// 就安静停在根目录，并给一次轻提示（复用既有 i18n 键，不新增）。
}

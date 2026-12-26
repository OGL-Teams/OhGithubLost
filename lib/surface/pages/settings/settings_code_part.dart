/// L3 展示级 · 设置页 `code` 段（`settings_page.dart` 的 part）。
///
/// v28.7：按方法边界机械切出；以 extension on `_SettingsPageState` 保留对私有成员的访问。
part of '../settings_page.dart';

extension on _SettingsPageState {
  Future<void> _pickCodeColor(String field, int current, String title) async {
    final int? picked = await _showOgLDialog<int>(
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(title),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(OgLSpace.lg),
            // 色板宽度：280 保持为**下限**（随字号放大），并受屏宽约束。
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: _dialogWidth(dialogContext, max: 280),
              ),
              child: Wrap(
                spacing: OgLSpace.sm,
                runSpacing: OgLSpace.sm,
                children: <Widget>[
                  for (final int argb in kOgLCodePalette)
                    Semantics(
                      // 色板是「可选项」：屏幕阅读器要能念出颜色名与选中态，
                      // 否则用户只能靠肉眼分辨哪个被选中；
                      // `inMutuallyExclusiveGroup` 声明"这一组里只会选中一个"。
                      button: true,
                      selected: argb == current,
                      inMutuallyExclusiveGroup: true,
                      label: _t('colorSwatch', <String, Object?>{
                        'color':
                            '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
                      }),
                      child: InkWell(
                        borderRadius: OgLRadius.cXl,
                        onTap: () => Navigator.of(dialogContext).pop(argb),
                        // 触控命中区 48dp（视觉圆仍 34dp）：34dp 低于 Material
                        // 的最小触控目标，密集点按容易点错。
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Color(argb),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: argb == current
                                      ? Theme.of(dialogContext)
                                          .colorScheme
                                          .primary
                                      : Theme.of(dialogContext)
                                          .colorScheme
                                          .outlineVariant,
                                  width: argb == current ? 3 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    await _settings.setCodeColor(field, picked);
  }

  Widget _codeGroup(BuildContext context, ThemeData theme, OgLSettings value) =>
      OgLSettingsGroup(
        children: <Widget>[
          // 分组说明：展开后给一行解释（与日志组同一写法）。
          _SettingsRow(title: _t('codeDesc')),
          _SettingsChoiceRow<String>(
            title: _t('tagSort'),
            valueLabel: value.tagSort == 'nameDesc'
                ? _t('tagSortNameDesc')
                : _t('tagSortName'),
            current: value.tagSort,
            options: <OgLSettingsChoice<String>>[
              OgLSettingsChoice<String>(
                value: 'name',
                label: _t('tagSortName'),
              ),
              OgLSettingsChoice<String>(
                value: 'nameDesc',
                label: _t('tagSortNameDesc'),
              ),
            ],
            onSelected: (String v) => unawaited(_settings.setTagSort(v)),
          ),
          const _SettingsInsetDivider(),
          _SettingsChoiceRow<int>(
            title: _t('tagsPerPage'),
            valueLabel: '${value.tagsPerPage}',
            current: value.tagsPerPage,
            options: <OgLSettingsChoice<int>>[
              for (final int n in const <int>[20, 30, 50, 100])
                OgLSettingsChoice<int>(value: n, label: '$n'),
            ],
            onSelected: (int v) => unawaited(_settings.setTagsPerPage(v)),
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('tagDeleteConfirm'),
            subtitle: _t('tagDeleteConfirmDesc'),
            value: value.tagDeleteConfirm,
            onChanged: (bool on) =>
                unawaited(_settings.setTagDeleteConfirm(on)),
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('syntaxHighlight'),
            value: value.codeHighlight,
            onChanged: (bool on) => unawaited(_settings.setCodeHighlight(on)),
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('tokenScan'),
            subtitle: _t('tokenScanDesc'),
            value: value.tokenScanEnabled,
            onChanged: (bool on) =>
                unawaited(_settings.setTokenScanEnabled(on)),
          ),
          const _SettingsInsetDivider(),
          _SettingsChoiceRow<String>(
            title: _t('highlightTheme'),
            valueLabel: ogLCodePresetLabel(value.codeThemePreset),
            current: value.codeThemePreset,
            options: <OgLSettingsChoice<String>>[
              for (final MapEntry<String, String> entry
                  in kOgLCodePresetLabels.entries)
                OgLSettingsChoice<String>(
                  value: entry.key,
                  label: ogLCodePresetLabel(entry.key),
                ),
            ],
            onSelected: (String id) =>
                unawaited(_settings.setCodeThemePreset(id)),
          ),
          // 条件子项：常驻 AnimatedSize 承载（带过渡，档位 0 = 立即插拔）。
          AnimatedSize(
            duration: OgLAnim.medium(context),
            curve: OgLAnim.curve(context),
            alignment: Alignment.topCenter,
            child: value.codeThemePreset == kOgLCodePresetCustom
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _codeColorTile(
                        theme,
                        _t('tokenBackground'),
                        'background',
                        value.codeColorBackground,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenForeground'),
                        'foreground',
                        value.codeColorForeground,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenKeyword'),
                        'keyword',
                        value.codeColorKeyword,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenType'),
                        'typeName',
                        value.codeColorTypeName,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenString'),
                        'string',
                        value.codeColorString,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenComment'),
                        'comment',
                        value.codeColorComment,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenNumber'),
                        'number',
                        value.codeColorNumber,
                      ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('codeWrap'),
            value: value.codeWrap,
            onChanged: (bool on) => unawaited(_settings.setCodeWrap(on)),
          ),
          const _SettingsInsetDivider(),
          OgLSettingsSliderRow(
            title: _t('codeFontSize'),
            value: value.codeFontSize,
            min: OgLSettings.minCodeFontSize,
            max: OgLSettings.maxCodeFontSize,
            divisions: 12,
            display: (double v) => '${v.round()}',
            onCommit: _settings.setCodeFontSize,
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('foldersFirst'),
            value: value.foldersFirst,
            onChanged: (bool on) => unawaited(_settings.setFoldersFirst(on)),
          ),
        ],
      );

  /// 网络 / DNS / 下载并发 / 加速通道。
  ///
  /// 这些内容渲染在**独立的网络设置页**里（见 `network_page.dart`），
  /// 不再是一个"可折叠分组"。
  ///
  /// ## 行型与设置页同一套零件
  /// 开关走 [OgLSettingsSwitchRow]、可选值走 [_SettingsChoiceRow] ——
  /// 子页面不再自造第二种内边距（原来自带默认 16/16，与设置页的 16/12
  /// 不一致），也不再各自手写选择弹窗（选 DNS 的弹窗与设置页的选择行
  /// 是同一个 [ogLShowSettingsChoice]）。

  Widget _codeColorTile(
    ThemeData theme,
    String label,
    String field,
    int argb,
  ) =>
      _SettingsRow(
        title: label,
        // 父项（高亮主题）的子项：缩进一级，归属一眼可见。
        indent: OgLSettingsIndent.step,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // 色块进无障碍语义：屏幕阅读器能念出当前颜色的十六进制值，
            // 而不是只报一个装饰性容器（写法对照色板的 Semantics）。
            Semantics(
              label: _t('colorSwatch', <String, Object?>{
                'color':
                    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
              }),
              child: Container(
                width: OgLSpace.lg,
                height: OgLSpace.lg,
                decoration: BoxDecoration(
                  color: Color(argb),
                  borderRadius: OgLRadius.cSm,
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
              ),
            ),
            const SizedBox(width: OgLSpace.sm),
            const Icon(OgLIcons.chevronRight),
          ],
        ),
        onTap: () =>
            _pickCodeColor(field, argb, _t('chooseColor', {'label': label})),
      );
}

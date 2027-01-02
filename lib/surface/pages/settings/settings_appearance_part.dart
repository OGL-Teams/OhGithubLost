/// L3 展示级 · 设置页 `appearance` 段（`settings_page.dart` 的 part）。
///
/// v28.7：按方法边界机械切出；以 extension on `_SettingsPageState` 保留对私有成员的访问。
part of '../settings_page.dart';

extension on _SettingsPageState {
  String _modeLabel(OgLSettings value) => switch (value.mode) {
        OgLThemeMode.system => _t('followSystem'),
        OgLThemeMode.light => _t('light'),
        OgLThemeMode.dark => _t('dark'),
      };

  /// 折叠摘要：界面分组（明暗 · 主题色 · 文字缩放）。

  String _motionDesc(int level) {
    switch (level) {
      case 0:
        return _t('motionMinDesc');
      case 1:
        return _t('motionLowDesc');
      case 2:
        return _t('motionMiddleDesc');
      case 3:
        return _t('motionHighDesc');
      case 4:
        return _t('motionXHighDesc');
      case 5:
        return _t('motionMaxDesc');
      default:
        return _t('motionUltraDesc');
    }
  }

  /// 预览当前动效档位：用一张临时卡片做一次入场动画。

  // ★ 审计 b3b #10：走统一弹窗入口（接动效档位；档位 0 零时长 = 立即打开），
  // 不再手写 showDialog 绕过档位。
  Future<void> _previewMotion() => _showOgLDialog<void>(
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(_t('motionPreview')),
          content: OgLReveal(
            delay: OgLAnim.staggerOf(dialogContext, 0),
            child: Text(_t('motionPreviewBody')),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_t('close')),
            ),
          ],
        ),
      );

  Widget _interfaceGroup(ThemeData theme, OgLSettings value) {
    final int motion =
        value.motionLevel.clamp(0, _motionShort.length - 1).toInt();
    return OgLSettingsGroup(
      children: <Widget>[
        _SettingsChoiceRow<OgLThemeMode>(
          title: _t('themeMode'),
          valueLabel: _modeLabel(value),
          current: value.mode,
          options: <OgLSettingsChoice<OgLThemeMode>>[
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.system,
              label: _t('followSystem'),
            ),
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.light,
              label: _t('light'),
            ),
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.dark,
              label: _t('dark'),
            ),
          ],
          onSelected: (OgLThemeMode mode) => unawaited(_settings.setMode(mode)),
        ),
        const OgLDivider.inset(),
        _SettingsChoiceRow<String>(
          title: _t('themeColor'),
          // 色点本身就是最强的选中线索（沿用原色板的取舍：不用勾号）。
          leading: _SettingsColorDot(color: ogLSeedColorOf(value.seedColorId)),
          valueLabel: ogLSeedColorLabel(value.seedColorId),
          current: value.seedColorId,
          options: <OgLSettingsChoice<String>>[
            for (final MapEntry<String, Color> entry in kOgLSeedColors.entries)
              OgLSettingsChoice<String>(
                value: entry.key,
                label: ogLSeedColorLabel(entry.key),
                leading: _SettingsColorDot(color: entry.value),
              ),
          ],
          onSelected: (String id) => unawaited(_settings.setSeedColor(id)),
        ),
        const OgLDivider.inset(),
        _SettingsChoiceRow<String>(
          title: _t('density'),
          valueLabel:
              value.density == 'compact' ? _t('compact') : _t('comfortable'),
          current: value.density,
          options: <OgLSettingsChoice<String>>[
            OgLSettingsChoice<String>(
              value: 'comfortable',
              label: _t('comfortable'),
            ),
            OgLSettingsChoice<String>(value: 'compact', label: _t('compact')),
          ],
          onSelected: (String id) => unawaited(_settings.setDensity(id)),
        ),
        const OgLDivider.inset(),
        OgLSettingsSliderRow(
          title: _t('fontScale'),
          value: value.fontScale,
          min: OgLSettings.minFontScale,
          max: OgLSettings.maxFontScale,
          // ★ 审计 v30 ST-01：下限 0.85（原 0.80 与最终夹紧 0.85 等效），
          //   步长仍 0.05 → 0.85–1.60 共 15 档。
          divisions: 15,
          display: (double v) => '${(100 * v).round()}%',
          onCommit: _settings.setFontScale,
        ),
        const OgLDivider.inset(),
        _SettingsChoiceRow<int>(
          title: _t('motionLevel'),
          valueLabel: _motionShort[motion],
          current: motion,
          // 档位语义（"静默 / 保守 / 标准 / 拉满"各是什么）收进选项说明：
          // 平铺时这四行说明是页面变长最大的来源之一。
          options: <OgLSettingsChoice<int>>[
            // 每档带一句"它到底做了什么"，让分档可理解而不是抽象数字。
            for (int i = 0; i < _motionShort.length; i++)
              OgLSettingsChoice<int>(
                value: i,
                label: _motionShort[i],
                hint: _motionDesc(i),
              ),
          ],
          onSelected: (int level) => unawaited(_settings.setMotionLevel(level)),
        ),
        const OgLDivider.inset(),
        // 预览：切档后立即重放一次"列表入场 + 抽屉"演示，避免用户"改了看不出差别"。
        _SettingsActionRow(
          title: _t('motionPreview'),
          icon: OgLIcons.playCircleOutline,
          onTap: () => unawaited(_previewMotion()),
        ),
        const OgLDivider.inset(),
        _SettingsSwitchRow(
          title: _t('startupSound'),
          value: value.startupSoundEnabled,
          onChanged: (bool on) => unawaited(
              _settings.apply(value.copyWith(startupSoundEnabled: on))),
        ),
        // ★ 审计 v30 BN-01/BN-02：启动音量（0–1）—— 契约 `playAsset(volume:)`
        //   早就有这个参数，此前唯一调用点没传 → 只能"全开或全关"。关闭时
        //   不显示子项；文案复用既有键 `startupSound`（本批不新增 i18n 键）。
        if (value.startupSoundEnabled) ...<Widget>[
          OgLSettingsSliderRow(
            indent: OgLSettingsIndent.step,
            title: _t('startupSound'),
            value: value.startupSoundVolume,
            min: 0,
            max: 1,
            divisions: 10,
            display: (double v) => '${(v * 100).round()}%',
            onCommit: (double v) =>
                unawaited(_settings.setStartupSoundVolume(v)),
          ),
        ],
        const OgLDivider.inset(),
        // ★ MD3 dynamic color：跟随系统动态配色（Android 12+ Material You）。
        //   仅在支持的平台生效；不支持时开关保留但无视觉变化（回落种子色）。
        _SettingsSwitchRow(
          title: _t('dynamicColor'),
          value: value.dynamicColor,
          onChanged: (bool on) => unawaited(_settings.setDynamicColor(on)),
        ),
        const OgLDivider.inset(),
        _SettingsSwitchRow(
          title: _t('reduceMotionA11y'),
          value: value.reduceMotion,
          onChanged: (bool on) => unawaited(_settings.setReduceMotion(on)),
        ),
        const OgLDivider.inset(),
        _SettingsChoiceRow<String>(
          title: _t('language'),
          leading: const Icon(OgLIcons.translate),
          valueLabel: OgLI18n.instance.localeLabel,
          current: _settings.settings.languageCode,
          options: <OgLSettingsChoice<String>>[
            for (final OgLLocale item in OgLI18n.locales)
              OgLSettingsChoice<String>(
                value: item.code,
                label: ogLLanguageOptionLabel(
                  code: item.code,
                  nativeLabel: item.label,
                  uiLocale: OgLI18n.instance.locale,
                ),
              ),
          ],
          onSelected: (String code) => unawaited(_setLanguage(code)),
        ),
        const OgLDivider.inset(),
        _SettingsChoiceRow<String>(
          title: _t('uiFont'),
          valueLabel: _uiFontLabel(value),
          current: value.uiFontId,
          options: <OgLSettingsChoice<String>>[
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.system,
              label: _t('uiFontSystem'),
            ),
            const OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.ubuntuMono,
              label: 'Ubuntu Mono',
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.mixed,
              label: _t('uiFontMixed'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.notoSerifSc,
              label: _t('uiFontNotoSerif'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.notoSansSc,
              label: _t('uiFontNotoSans'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.lxgwWenkai,
              label: _t('uiFontLxgw'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.jetbrainsMono,
              label: 'JetBrains Mono',
            ),
            for (final OgLCustomFont font in value.customFonts)
              OgLSettingsChoice<String>(value: font.id, label: font.name),
          ],
          onSelected: (String id) => unawaited(_applyUiFont(id, value)),
        ),
        // ★ 字体管理子项：仅当字体为思源宋体（需下载）或已添加私有字体时
        //   展开——层级跟随父项（OgLSettingsIndent.step），归属一眼可见。
        if (OgLBuiltinFonts.urlsOf(value.uiFontId).isNotEmpty &&
            !OgLFontLoader.instance.isLoaded(value.uiFontId)) ...<Widget>[
          const OgLDivider.inset(),
          _SettingsActionRow(
            indent: OgLSettingsIndent.step,
            title: _t('uiFontDownload'),
            icon: OgLIcons.download,
            onTap: () => unawaited(_downloadBuiltinFont(theme, value.uiFontId)),
          ),
        ],
        // ★ 6C P1-2：字体管理是添加私有字体的唯一入口，不能按「已有字体」
        //   条件隐藏——否则新用户永远加不了第一个字体。
        ...<Widget>[
          const OgLDivider.inset(),
          _SettingsActionRow(
            indent: OgLSettingsIndent.step,
            title: _t('uiFontManage'),
            icon: OgLIcons.folderSpecialOutlined,
            onTap: () => _manageCustomFonts(value),
          ),
        ],
      ],
    );
  }

  /// 字体选择行的当前值文案。
}

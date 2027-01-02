/// L3 展示级 · 设置页 `fonts` 段（`settings_page.dart` 的 part）。
///
/// v28.7：按方法边界机械切出；以 extension on `_SettingsPageState` 保留对私有成员的访问。
part of '../settings_page.dart';

extension on _SettingsPageState {
  String _uiFontLabel(OgLSettings value) {
    switch (value.uiFontId) {
      case OgLBuiltinFonts.system:
        return _t('uiFontSystem');
      case OgLBuiltinFonts.ubuntuMono:
        return 'Ubuntu Mono';
      case OgLBuiltinFonts.mixed:
        return _t('uiFontMixed');
      case OgLBuiltinFonts.notoSerifSc:
        return _t('uiFontNotoSerif');
      case OgLBuiltinFonts.notoSansSc:
        return _t('uiFontNotoSans');
      case OgLBuiltinFonts.lxgwWenkai:
        return _t('uiFontLxgw');
      case OgLBuiltinFonts.jetbrainsMono:
        return 'JetBrains Mono'; // 品牌名，各语言同形
    }
    for (final OgLCustomFont font in value.customFonts) {
      if (font.id == value.uiFontId) {
        return font.name;
      }
    }
    // ★ 审计 v30 ST-08：悬空 id（手改配置 / 已被删掉的字体）不再把内部
    //   字符串（如 `custom:9f3a…`）显示出来，而是按「已回落系统字体」呈现
    //   —— fromJson / setUiFont 的白名单已把它清成 `system`，这里是最后一道兜底。
    return _t('uiFontSystem');
  }

  /// 应用界面字体：思源宋体需先下载注册；私有字体需已在清单中注册。

  Future<void> _applyUiFont(String id, OgLSettings value) async {
    try {
      if (id == OgLBuiltinFonts.notoSerifSc) {
        _notifier.info(_t('uiFontLoading'));
        await OgLFontLoader.instance.ensureNotoSerifSc();
      } else if (OgLBuiltinFonts.urlsOf(id).isNotEmpty) {
        // ★ 其余「链接加载」内置字体（思源黑体/霞鹜文楷/JetBrains Mono）：
        //   此前什么都没下载就写入 uiFontId → 主题编译器发现未加载只写
        //   WARN 并回落系统字体（选了没反应）。必须先加载，失败不写入。
        _notifier.info(_t('uiFontLoading'));
        // ★ 审计 v30 FT-11：走多镜像顺序尝试（与「下载」入口同一失败率口径；
        //   此前只取第一个地址，单源超时即失败）。
        await OgLFontLoader.instance.ensureBuiltinFont(id);
      } else {
        for (final OgLCustomFont font in value.customFonts) {
          if (font.id == id) {
            _notifier.info(_t('uiFontLoading'));
            await OgLFontLoader.instance.ensureLoaded(font);
            break;
          }
        }
      }
      await _settings.setUiFont(id);
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 下载并注册思源宋体（设置页入口；正文随主题重建生效）。
  /// 下载并应用一个"链接加载"的内置字体（多镜像顺序尝试）。

  Future<void> _downloadBuiltinFont(ThemeData theme, String id) async {
    try {
      _notifier.info(_t('uiFontLoading'));
      // ★ v28.4（审计 B1#9）：走多镜像顺序尝试（此前只取第一个地址，
      //   `ensureBuiltinFont` 的镜像回退成了死代码）。
      await OgLFontLoader.instance.ensureBuiltinFont(id);
      await _settings.setUiFont(id);
      if (mounted) {
        _notifier.success(_t('uiFontDone'));
      }
    } catch (error) {
      // 下载失败不假装成功：提示可改为本地导入。
      if (mounted) {
        _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 私有字体管理：添加（本地文件 / 链接）与删除。

  Future<void> _manageCustomFonts(OgLSettings value) async {
    // ★ 审计 b3b #10：走统一弹窗入口（动效档位 0 下零时长 = 立即打开），
    //   不再这里手写 showDialog 绕过动效档位。
    final String? action = await _showOgLDialog<String>(
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(_t('uiFontManage')),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop('file'),
            child: _SettingsRow(
              leading: const Icon(OgLIcons.fileOpenOutlined),
              title: _t('uiFontAddLocal'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop('url'),
            child: _SettingsRow(
              leading: const Icon(OgLIcons.link),
              title: _t('uiFontAddUrl'),
            ),
          ),
          for (final OgLCustomFont font in value.customFonts)
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.of(dialogContext).pop('del:${font.id}'),
              child: _SettingsRow(
                leading: const Icon(OgLIcons.delete),
                title: font.name,
                subtitle: font.source,
              ),
            ),
        ],
      ),
    );
    if (action == null || !mounted) {
      return;
    }
    if (action == 'file') {
      await _addFontFromLocal();
    } else if (action == 'url') {
      await _addFontFromUrl();
    } else if (action.startsWith('del:')) {
      final String id = action.substring(4);
      try {
        final String? filePath = _customFontPathOf(value, id);
        await _settings.removeCustomFont(id);
        // ★ 审计 v30 FT-06/FT-07：删除字体要真卸载（`_loaded` 只增不减会让
        //   同名重新导入不生效）并尽力删掉磁盘副本（CJK 字库单个 10–30MB）。
        OgLFontLoader.instance.forget(id);
        await _deleteFontFile(filePath);
        if (mounted) {
          _notifier.success(_t('uiFontRemoved'));
        }
      } catch (error) {
        if (mounted) {
          _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
        }
      }
    }
  }

  /// 从本地字体文件添加（.ttf / .otf）：读字节 → 落盘到应用字体目录 → 注册。

  Future<void> _addFontFromLocal() async {
    try {
      final OgLPickedFont? picked = await OgLFontPickers.pickFont(this);
      if (picked == null || picked.bytes.isEmpty) {
        return;
      }
      // ★ 审计 b4a #1（v28.13）：此前 source 固定写 'local'，id = sha1('local')
      //   对每个本地字体都相同 → 第二次导入覆盖第一个的字体文件与设置项。
      //   这里用「选中路径」作为来源（id = sha1(路径)），并用文件名作为显示名。
      await _registerPickedFont(picked.bytes, source: picked.path);
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 从链接添加：下载字节 → 落盘 → 注册。

  Future<void> _addFontFromUrl() async {
    final TextEditingController controller = TextEditingController();
    // ★ 审计 b3b #10：统一走 _showOgLDialog（与其它设置弹窗同一动效档位）。
    final String? url = await _showOgLDialog<String>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('uiFontAddUrl')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(hintText: 'https://…'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('ok'),
            child: Text(_t('ok')),
          ),
        ],
      ),
    );
    // ★ 先读出文本并立即释放 controller，再判断取消 / mounted —— 此前
    //   `url != 'ok'` 和 `!mounted` 两条 return 都在 dispose 之前，每次取消
    //   对话框都泄漏一个 controller。
    final String link = controller.text.trim();
    controller.dispose();
    if (url != 'ok' || !mounted) {
      return;
    }
    if (link.isEmpty) {
      // ★ 审计 b3b #11：点「确定」但没填内容时此前零反馈（用户以为没反应）。
      _notifier.warning(OgLI18n.instance.t('common', 'linkInvalid'));
      return;
    }
    try {
      _notifier.info(_t('uiFontLoading'));
      final OgLCustomFont probe = OgLCustomFont(
        id: 'pending',
        name: link,
        source: link,
      );
      final Uint8List bytes = await OgLFontLoader.instance.bytesOf(probe);
      await _registerPickedFont(bytes, source: link);
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 从本地路径 / URL 取字体文件名（去 query，最后一个路径段）。
  ///
  /// ★ 审计 b3b #11：此前 `source.split('/').last` 会把 `?raw=1` 这类 query
  ///   带进显示名（`NotoSerifSC.otf?raw=1`，还会把设置行挤溢出），大写
  ///   `.OTF` 也落成 `.ttf`。这里统一按 URI 路径段 + 小写判断 + 限长。
  String _fontFileNameOf(String source) {
    final Uri? uri = Uri.tryParse(source);
    final String fromUri =
        uri == null || uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    final String base = fromUri.isNotEmpty
        ? fromUri
        : source.split(Platform.pathSeparator).last.split('/').last;
    return base.length > 60 ? base.substring(0, 60) : base;
  }

  /// 注册：落盘 → 设置清单 → FontLoader 加载 → 提示。

  Future<void> _registerPickedFont(
    Uint8List bytes, {
    required String source,
  }) async {
    // ★ 审计 v30 FT-04：非字体内容（HTML / 截断 / woff2）不写盘、不进清单。
    if (!OgLFontLoader.looksLikeFont(bytes)) {
      throw StateError('不是有效的 TTF / OTF 字体文件（不支持 woff / woff2）');
    }
    final String id =
        sha1.convert(utf8.encode(source)).toString().substring(0, 16);
    final Directory dir = await OgLFontLoader.instance.privateFontsDirectory();
    final String name = _fontFileNameOf(source);
    final String ext = name.toLowerCase().endsWith('.otf') ? '.otf' : '.ttf';
    final File file = File('${dir.path}${Platform.pathSeparator}$id$ext');
    await file.writeAsBytes(bytes, flush: true);
    final OgLCustomFont font = OgLCustomFont(
      id: id,
      name: name.isEmpty ? id : name,
      source: source,
      filePath: file.path,
    );
    // ★ 审计 v30 FT-06：同一路径重新导入（修好的新版本）此前命中 `_loaded`
    //   直接返回旧 family → 界面仍是旧字形。落盘后先卸载再注册。
    OgLFontLoader.instance.forget(id);
    await OgLFontLoader.instance.ensureLoaded(font);
    await _settings.upsertCustomFont(font);
    if (mounted) {
      _notifier.success(_t('uiFontDone'));
    }
  }

  /// 取一条私有字体的落盘路径（没有记录 / 无 filePath 返回 null）。
  String? _customFontPathOf(OgLSettings value, String id) {
    for (final OgLCustomFont font in value.customFonts) {
      if (font.id == id && font.filePath.isNotEmpty) {
        return font.filePath;
      }
    }
    return null;
  }

  /// 尽力删除字体落盘文件（失败只记一行日志，不抛：删设置项已成功）。
  Future<void> _deleteFontFile(String? path) async {
    if (path == null || path.isEmpty) {
      return;
    }
    try {
      final File file = File(path);
      if (file.existsSync()) {
        await file.delete();
      }
    } catch (error) {
      OgLLogFile.line('UI', '字体文件删除失败（已从清单移除）：$path · $error', level: 'WARN');
    }
  }

  /// **代码与文件**分组：高亮 / 高亮主题 / （自定义配色）/ 换行 / 代码字号 / 排序。
  ///
  /// 层级：**依赖主题的子项紧跟父项并缩进** —— 选到"自定义"高亮主题时，
  /// 7 个色值行才出现在父项（高亮主题）正下方，缩进一级
  /// （[OgLSettingsIndent.step]）并用紧凑行，归属一眼可见。
}

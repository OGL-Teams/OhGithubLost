/// L3 展示级 · **主题编译**（`SurfaceBridge.themeFor` 的实现，从桥里拆出）。
///
/// 为什么从 `SurfaceBridge` 搬到这里：
/// - 主题编译依赖 **controller** 的字体加载（`OgLFontLoader`）与设置枚举
///   （`OgLBuiltinFonts`）——按 L3 子层规则 `view` 不能 import controller，
///   所以编译函数属于 controller，不是 `view/theme.dart`；
/// - 桥（装配根）只负责「给一次 settings 快照」；编译 + 缓存 + 字体回落
///   规则集中在这个文件。
/// - **页面过渡**也在这里接到动效档位（`pageTransitionsTheme` =
///   `OgLMotion.pageTransitions(motionLevel)`）；`view/theme.dart` 不设第二份。
library;

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';

import '../../../kernel/log/og_l_log_file.dart';
import '../../settings.dart';
import '../../view/motion/motion.dart';
import '../../view/theme.dart';
import '../../view/tokens/og_l_font.dart';
import '../font_loader.dart';

/// 主题编译缓存（按 `settings` 快照键缓存：键不变就复用同一实例）。
///
/// `ThemeData` 构造不便宜，而每次设置 / 语言 / 通知变化都会走到这里；
/// 键不变就复用同一实例 —— 顺带让 `AnimatedTheme` 不再把「等价主题」当成变化。
class OGThemeCompiler {
  /// 上次缓存的键（与 `SurfaceBridge.themeFor` 原来的 6 项缓存键一致）。
  Brightness? _cachedBrightness;
  String? _cachedSeed;
  String? _cachedDensity;
  int? _cachedMotion;
  String? _cachedUiFont;
  bool _cachedFontReady = false;
  bool _cachedDynamicOn = false;

  /// 上次生效的动态配色**整份**（不是只比 primary：系统换壁纸后主色可能不变
  /// 而次级色 / 表面色全变，只比 primary 会命中旧缓存不重建）。
  ColorScheme? _cachedDynamic;
  ThemeData? _cached;

  /// 已预热过的字体族（每族只排一次版，见 [_prewarmFonts]）。
  final Set<String> _prewarmedFamilies = <String>{};

  /// 按当前设置编译主题（带缓存）。
  ///
  /// [settings] 是 `SurfaceBridge.settings.settings` 的**快照**；
  /// [brightness] 是已解析好的明暗（`brightnessFor(systemBrightness)`）；
  /// [motionLevel] 是有效动效档位；[dynamicScheme] 是系统动态配色。
  ThemeData themeFor(
    OgLSettings settings, {
    required Brightness brightness,
    required int motionLevel,
    ColorScheme? dynamicScheme,
  }) {
    final String seed = settings.seedColorId;
    final String density = settings.density;
    final String uiFontId = settings.uiFontId;
    final bool useDynamic =
        settings.dynamicColor && dynamicScheme != null && seed == 'github';
    final ColorScheme? dynamicOverride =
        useDynamic ? dynamicScheme.harmonized() : null;

    final ThemeData? cached = _cached;
    if (cached != null &&
        _cachedBrightness == brightness &&
        _cachedSeed == seed &&
        _cachedDensity == density &&
        _cachedMotion == motionLevel &&
        _cachedUiFont == uiFontId &&
        _cachedFontReady == OgLFontLoader.instance.isLoaded(uiFontId) &&
        _cachedDynamicOn == useDynamic &&
        _cachedDynamic == dynamicOverride) {
      return cached;
    }

    final ThemeData base = buildOgLTheme(
      brightness,
      seedColor: ogLSeedColorOf(seed),
      density: ogLDensityOf(density),
      overrideScheme: dynamicOverride,
    );

    // ★ 字体族只解析一次：此前 3 个 text style 各自调 `_uiFontFamilyOf` /
    //   `_uiFontFallbackOf`（共 6 次）——字体未注册时会重复写 3 行 WARN 日志。
    final String? fontFamily = _uiFontFamilyOf(uiFontId);
    final List<String>? fontFallback = _uiFontFallbackOf(uiFontId);

    final ThemeData built = base.copyWith(
      textTheme: base.textTheme.copyWith(
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
        ),
        bodySmall: base.textTheme.bodySmall?.copyWith(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
        ),
      ),
      pageTransitionsTheme: OgLMotion.pageTransitions(motionLevel),
      expansionTileTheme: ExpansionTileThemeData(
        expansionAnimationStyle: AnimationStyle(
          duration: OgLOAnimQuality.of(motionLevel).medium,
          curve: OgLOAnimQuality.of(motionLevel).curve,
        ),
      ),
    );

    _cached = built;
    _cachedBrightness = brightness;
    _cachedSeed = seed;
    _cachedDensity = density;
    _cachedMotion = motionLevel;
    _cachedUiFont = uiFontId;
    _cachedFontReady = OgLFontLoader.instance.isLoaded(uiFontId);
    _cachedDynamicOn = useDynamic;
    _cachedDynamic = dynamicOverride;

    // 自定义字体的启动预热（首帧之后，不持有 context；见 [_prewarmFonts]）。
    _prewarmFonts(settings, fontFamily, fontFallback);
    return built;
  }

  /// 界面字体 → 引擎 family 名。
  String? _uiFontFamilyOf(String uiFontId) {
    if (uiFontId == OgLBuiltinFonts.system || uiFontId.isEmpty) {
      return null;
    }
    if (uiFontId == OgLBuiltinFonts.ubuntuMono) {
      return kOglMonoFamily;
    }
    if (uiFontId == OgLBuiltinFonts.mixed) {
      return kOglMonoFamily;
    }
    if (!OgLFontLoader.instance.isLoaded(uiFontId)) {
      OgLLogFile.line('UI', '字体未注册，回落系统字体：$uiFontId', level: 'WARN');
      return null;
    }
    return ogLCustomFontFamily(uiFontId);
  }

  /// 混合字体的中文回退：思源宋体已注册则用它，否则交给平台默认中文字体。
  ///
  /// ★ 审计 v30 FT-01：`ubuntu-mono` 与 `mixed` 解析出的 family 是同一个
  ///   （`kOglMonoFamily`，纯拉丁等宽、无 CJK 字形）。此前只给 `mixed` 挂
  ///   回退链 → 两个选项观感不同（`ubuntu-mono` 少声明中文回落）。统一成
  ///   同一口径：两者都挂这条回退链，不再暗示它们有区别。
  List<String>? _uiFontFallbackOf(String uiFontId) {
    if (uiFontId != OgLBuiltinFonts.mixed &&
        uiFontId != OgLBuiltinFonts.ubuntuMono) {
      return null;
    }
    final bool notoReady =
        OgLFontLoader.instance.isLoaded(OgLBuiltinFonts.notoSerifSc);
    return <String>[
      if (notoReady) ogLCustomFontFamily(OgLBuiltinFonts.notoSerifSc),
    ];
  }

  /// 自定义字体**启动预热**：把已注册的界面字体先排一次版，触发字形装配。
  ///
  /// ## 为什么
  /// `FontLoader.load()` 只把字体注册进引擎；真正的**字形装配 / 排版缓存**
  /// 发生在这段文本**第一次**用该字体排版时 —— 落在首屏或首个对话框上就是
  /// 一帧卡顿。这里在**首帧之后**用 `TextPainter` 对一小段文本 layout 一次，
  /// 把这份一次性成本挪到启动空闲期。
  ///
  /// ## 约束
  /// - **不持有 `BuildContext`**：`TextPainter` 只碰 `dart:ui` 段落对象，
  ///   不挂 Element，不会拖住任何已卸载的子树；
  /// - **只预热已注册的字体**：未注册（family 为 `null`）直接跳过，不假装预热；
  /// - **每族只做一次**（[_prewarmedFamilies] 去重），切档 / 改其它设置的重编译
  ///   不会重复排一遍；
  /// - **失败不阻断**：装配失败只写一行日志，界面字体照旧由平台回退；
  /// - binding 尚未初始化（纯 Dart 单测 / 极早期启动）时不调度。
  void _prewarmFonts(
    OgLSettings settings,
    String? family,
    List<String>? fallback,
  ) {
    final List<String> pending = <String>[
      for (final String? candidate in <String?>[
        family,
        ...?fallback,
        // 本次会话里已经注册的其它私有字体：用户随时可能切过去，一并预热。
        for (final OgLCustomFont font in settings.customFonts)
          if (OgLFontLoader.instance.isLoaded(font.id))
            ogLCustomFontFamily(font.id),
      ])
        if (candidate != null &&
            candidate.isNotEmpty &&
            _prewarmedFamilies.add(candidate))
          candidate,
    ];
    if (pending.isEmpty) {
      return;
    }
    final WidgetsBinding? binding = _binding();
    if (binding == null) {
      // binding 尚未初始化：撤回登记标记，等绑定就绪后的下一次编译再预热。
      _prewarmedFamilies.removeAll(pending);
      return;
    }
    // 首帧之后再做：排版会占用当帧，不能塞进 build。
    binding.addPostFrameCallback((Duration _) {
      for (final String target in pending) {
        _prewarmFamily(target);
      }
    });
  }

  /// 取 binding；未初始化时返回 `null`（纯 Dart 单测 / 极早期启动）。
  static WidgetsBinding? _binding() {
    try {
      return WidgetsBinding.instance;
    } catch (_) {
      return null;
    }
  }

  /// 单个字体族的最小排版（拉丁 + 数字 + 符号，覆盖基本字形来源）。
  ///
  /// 只做一次 `layout`（不走 `paint`）：layout 已经触发字体装配与 shaping，
  /// 不需要画到任何图层上，也就不占像素预算。
  void _prewarmFamily(String family) {
    try {
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: 'OgL 0123456789 Aa',
          style: TextStyle(fontFamily: family, fontSize: OgLFont.monoMd),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: 512);
      // 立即释放原生段落对象（不 dispose 会一直占着引擎侧内存）。
      painter.dispose();
    } catch (error) {
      // 预热失败不影响任何功能（平台回退仍在），只留一行日志。
      OgLLogFile.line('UI', '字体预热失败：$family · $error', level: 'WARN');
    }
  }
}

/// 全局唯一主题编译器（`SurfaceBridge.themeFor` 转发到这里）。
final OGThemeCompiler ogLThemeCompiler = OGThemeCompiler();

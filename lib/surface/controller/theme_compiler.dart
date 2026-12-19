/// L3 展示级 · **主题编译**（`SurfaceBridge.themeFor` 的实现，从桥里拆出）。
///
/// 为什么从 `SurfaceBridge` 搬到这里：
/// - 主题编译依赖 **controller** 的字体加载（`OgLFontLoader`）与设置枚举
///   （`OgLBuiltinFonts`）——按 L3 子层规则 `view` 不能 import controller，
///   所以编译函数属于 controller，不是 `view/theme.dart`；
/// - 桥（装配根）只负责「给一次 settings 快照」；编译 + 缓存 + 字体回落
///   规则集中在这个文件。
library;

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';

import '../../kernel/log/og_l_log_file.dart';
import '../settings.dart';
import '../view/motion/motion.dart';
import '../view/theme.dart';
import 'font_loader.dart';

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
  bool _cachedDynamicOn = false;
  Color? _cachedDynamic;
  ThemeData? _cached;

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
    final Color? dynamicKey = dynamicOverride?.primary;

    final ThemeData? cached = _cached;
    if (cached != null &&
        _cachedBrightness == brightness &&
        _cachedSeed == seed &&
        _cachedDensity == density &&
        _cachedMotion == motionLevel &&
        _cachedUiFont == uiFontId &&
        _cachedDynamicOn == useDynamic &&
        _cachedDynamic == dynamicKey) {
      return cached;
    }

    final ThemeData base = buildOgLTheme(
      brightness,
      seedColor: ogLSeedColorOf(seed),
      density: ogLDensityOf(density),
      overrideScheme: dynamicOverride,
    );

    final ThemeData built = base.copyWith(
      textTheme: base.textTheme.copyWith(
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          fontFamily: _uiFontFamilyOf(uiFontId),
          fontFamilyFallback: _uiFontFallbackOf(uiFontId),
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          fontFamily: _uiFontFamilyOf(uiFontId),
          fontFamilyFallback: _uiFontFallbackOf(uiFontId),
        ),
        bodySmall: base.textTheme.bodySmall?.copyWith(
          fontFamily: _uiFontFamilyOf(uiFontId),
          fontFamilyFallback: _uiFontFallbackOf(uiFontId),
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
    _cachedDynamicOn = useDynamic;
    _cachedDynamic = dynamicKey;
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
  List<String>? _uiFontFallbackOf(String uiFontId) {
    if (uiFontId != OgLBuiltinFonts.mixed) {
      return null;
    }
    final bool notoReady =
        OgLFontLoader.instance.isLoaded(OgLBuiltinFonts.notoSerifSc);
    return <String>[
      if (notoReady) ogLCustomFontFamily(OgLBuiltinFonts.notoSerifSc),
    ];
  }
}

/// 全局唯一主题编译器（`SurfaceBridge.themeFor` 转发到这里）。
final OGThemeCompiler ogLThemeCompiler = OGThemeCompiler();

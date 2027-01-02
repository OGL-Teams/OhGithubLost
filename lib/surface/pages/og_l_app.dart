/// L3 展示级 · 应用外壳（App Shell）。
///
/// ## 它做四件事
/// 1. `MaterialApp` 组装（主题 / 标题 / 根 Navigator）；
/// 2. 全局错误呈现层 [OgLNoticeHost]（未捕获异常 → 弹窗；告警 → 横幅）；
/// 3. 文字缩放夹紧（0.85–3.2，覆盖 HIG Dynamic Type 全档）与键盘 inset 守卫；
/// 4. 把启动报告交给主壳（关于页展示"到底加载了什么"）。
///
/// ## 保守实现
/// - 主题：`surface.themeFor(系统亮度)`，唯一一次编译；
/// - 组件：全部 Material 3（不再有自绘 Kit / 自研滚动行为以外的定制）。
library;

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../kernel/kernel.dart';
import '../controller/desktop_window.dart';
import '../controller/keyboard_guard.dart';
import '../controller/notice_center.dart';
import '../controller/shortcuts.dart';
import '../core/i18n/og_l_i18n.dart';
import '../settings.dart';
import '../surface_bridge.dart';
import '../view/boot_splash.dart';
import '../view/motion/motion.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_space.dart';
import './client_shell.dart';

/// 取 `shell` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'shell', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 应用根。
class OgLApp extends StatefulWidget {
  /// 创建应用根。
  const OgLApp({required this.surface, required this.report, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  /// 启动报告。
  final KernelReport report;

  /// 应用根 Navigator 的 key。
  ///
  /// 错误弹窗宿主（[OgLNoticeHost]）挂在 `MaterialApp.builder`，
  /// 该层 context 在 Navigator **之上**——`showDialog` 必须借这个 key 的
  /// context 才能工作（否则 critical 弹窗会抛 "does not include a Navigator"）。
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  @override
  State<OgLApp> createState() => _OgLAppState();
}

class _OgLAppState extends State<OgLApp> {
  SurfaceBridge get surface => widget.surface;
  KernelReport get report => widget.report;
  GlobalKey<NavigatorState> get navigatorKey => OgLApp.navigatorKey;

  /// 上一次构建的 MaterialApp 与其"外壳签名"。
  ///
  /// ★ 为什么要有：设置控制器一变（**任何一个开关**）就重建整个 MaterialApp，
  ///   会连带重建 Navigator → 当前路由 → 当前页（设置页再被整页重算一遍）。
  ///   多数设置（如启动音、代码换行、DNS…）并不影响外壳；外壳签名没变时
  ///   直接返回**同一个** MaterialApp 实例，Flutter 对比 widget 同一实例后
  ///   跳过整棵子树的重建。
  Widget? _cachedApp;
  String? _cachedSig;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          surface.settings,
          OgLI18n.instance,
        ]),
        builder: (BuildContext context, Widget? _) {
          final OgLSettings current = surface.settings.settings;
          // ★ MD3 dynamic color（Material You）：DynamicColorBuilder 取系统
          //   动态配色（Android 12+ / 部分桌面平台）；不支持的平台回调 null，
          //   主题自然回落种子色。用户开启「跟随系统配色」且种子色为品牌色
          //   时生效（手动选其它种子色 = 明确要手动配色，动态色让位）。
          return DynamicColorBuilder(
            builder: (ColorScheme? dynamicLight, ColorScheme? dynamicDark) {
              final Brightness platformBrightness =
                  MediaQuery.platformBrightnessOf(context);
              // ★ 有效档位：系统「减少动效」或设置里的 reduceMotion 开启时归零。
              //   此前只有 `MediaQuery.disableAnimations` 一条通路，转场 / Hero /
              //   ExpansionTile 拿到的是原始档位，导致「开了减少动效但整页还在动」。
              //   统一在这里算出，喂给下面所有消费点。
              // 用细粒度 disableAnimationsOf 而非全量 MediaQuery.of：
              // 后者订阅整个 MediaQueryData，键盘/旋转变化都会重建应用根。
              final int effectiveLevel = OgLMotion.disableAnimations(
                MediaQuery.disableAnimationsOf(context),
                motionLevel: current.motionLevel,
                reduceMotion: current.reduceMotion,
              )
                  ? 0
                  : current.motionLevel;
              // ★ 动态配色必须按**已解析的明暗**（settings.mode 优先，system 才跟随
              //   系统）选：此前按 platformBrightness 选 —— 手动选深色而系统是浅色
              //   时，dynamicLight 的浅底配上 dark 的 textTheme（白字）= 不可读。
              final Brightness resolvedBrightness =
                  surface.brightnessFor(platformBrightness);
              final ColorScheme? dynamicScheme = current.dynamicColor &&
                      dynamicLight != null &&
                      dynamicDark != null
                  ? (resolvedBrightness == Brightness.dark
                      ? dynamicDark
                      : dynamicLight)
                  : null;
              final String shellSig = <String>[
                OgLI18n.instance.locale.toString(),
                '$platformBrightness',
                // ★ 用户明暗档（light/dark/system）必须在签名里：此前漏了
                //   mode，切「浅色/深色/跟随系统」时命中旧缓存返回同一个旧
                //   MaterialApp → 切换不生效直到其它设置变化或重启。
                current.mode.name,
                '$effectiveLevel',
                current.seedColorId,
                current.density,
                current.uiFontId,
                '${current.dynamicColor}',
                '${dynamicLight.hashCode}',
                '${dynamicDark.hashCode}',
                '${current.fontScale}',
              ].join('|');
              if (_cachedSig == shellSig && _cachedApp != null) {
                return _cachedApp!;
              }
              final Widget app = MaterialApp(
                title: 'OhGithubLost',
                debugShowCheckedModeBanner: false,
                navigatorKey: navigatorKey,
                // 界面语言：由 i18n 内核决定（JSON 分片）；系统组件文案交给 delegates。
                locale: ogLMaterialLocaleOf(OgLI18n.instance.locale),
                supportedLocales: ogLMaterialSupportedLocales(),
                localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                // 桌面：鼠标 / 触控板可拖拽滚动（Flutter 默认只认触摸）。
                scrollBehavior: const OgLScrollBehavior(),
                // R7：主题切换也带动画（设置里换明暗/主题色时不再"硬切"）。
                // 档位质量表：主题切换影响面大 → 用「慢」档；低档位自动更短、0 档为 0。
                // 用显式档位而非 `OgLAnim.slow(context)`：此处 context 在
                // MaterialApp 之上，OgLMotionScope 还没挂，查找恒回落档位 1。
                themeAnimationDuration: OgLOAnimQuality.of(effectiveLevel).slow,
                themeAnimationCurve: OgLOAnimQuality.of(effectiveLevel).curve,
                // 主题由桥缓存（含动效档位）；这里只读，不再每次 build 重新 copyWith。
                theme: surface.themeFor(
                  MediaQuery.platformBrightnessOf(context),
                  motionLevel: effectiveLevel,
                  dynamicScheme: dynamicScheme,
                ),
                // ⚠️ 文字缩放必须在 `builder` 里覆盖：
                // 该层位于 `WidgetsApp` 自建的 MediaQuery **之内**，
                // 若在外层包 MediaQuery，会被 WidgetsApp 的 MediaQuery 覆盖掉。
                builder: (BuildContext context, Widget? child) {
                  final MediaQueryData query = MediaQuery.of(context);
                  // 系统字号 × 用户系数，再夹紧到 [0.85, 3.2]：
                  // 既尊重系统无障碍设置，又允许用户再微调。
                  // ★ 审计 v30 ST-01：下限引用 `OgLSettings.minFontScale`
                  //   （0.85，与设置滑杆同一常量/同一口径），不再各写一份魔数。
                  final double systemScale = query.textScaler.scale(1.0);
                  final double scale = (systemScale * current.fontScale)
                      .clamp(OgLSettings.minFontScale, 3.2)
                      .toDouble();
                  final Widget shell = OgLMotionScope(
                    level: effectiveLevel,
                    child: MediaQuery(
                      data: query.copyWith(
                        textScaler: TextScaler.linear(scale),
                        disableAnimations: OgLMotion.disableAnimations(
                          query.disableAnimations,
                          motionLevel: current.motionLevel,
                          reduceMotion: current.reduceMotion,
                        ),
                      ),
                      // 键盘 inset 守卫：无文本焦点时的"幽灵键盘"一律归零，
                      // 并把窗口指标写进日志（真机复现时"半屏从哪来"有第一手数据）。
                      child: OgLKeyboardGuard(
                        // ★ IN-01：桌面快捷键骨架（Ctrl+S / Ctrl+F / Ctrl+R / Esc）。
                        //   挂在 NoticeHost 外层：Navigator 动作需要根上下文。
                        child: OgLShortcuts(
                          // 全局错误呈现层：未捕获异常 → 弹窗；一般告警 → 横幅。
                          child: OgLNoticeHost(
                            navigatorKey: navigatorKey,
                            child: child ?? const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  );
                  return _OgLBootFade(
                    level: effectiveLevel,
                    systemAnimationsOff: query.disableAnimations,
                    child: shell,
                  );
                },
                // 桌面端：自绘标题栏（不用系统默认装饰）。
                // 非桌面平台 / 用户选择系统装饰时，本组件原样返回子组件。
                home: OgLWindowFrame(
                  child: OgLClientShell(surface: surface, report: report),
                ),
              ); // MaterialApp
              _cachedSig = shellSig;
              _cachedApp = app;
              return app;
            }, // DynamicColorBuilder.builder
          ); // DynamicColorBuilder
        },
      );

  @override
  void didUpdateWidget(covariant OgLApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.surface, widget.surface) ||
        !identical(oldWidget.report, widget.report)) {
      _cachedSig = null;
      _cachedApp = null;
    }
  }
}

/// 启动页 → 应用的首帧遮罩淡出（★ 审计 v30 BA-03 / BA-08）。
///
/// ## 为什么
/// `main()` 的第二次 `runApp(OgLApp)` 是**硬替换**根树：启动页深底
/// `#12151C` 一帧内换成主题底色 —— 浅色主题下是**闪白**，已缓存着色器的
/// 快路径下是「闪一下启动页」。这里在根层铺一层启动底色的不透明遮罩，
/// `medium` 档时长淡出（时长/曲线取 `OgLOAnimQuality` 档位表），把硬替换
/// 变成一次有交代的过渡；**不动** splash、不动导航。
///
/// ## 两条纪律
/// - **M0**：系统「关闭动画」或有效档位 0 → `Duration.zero`（同一帧消失，
///   等于没有动画）；
/// - **树形恒定**：始终 `TweenAnimationBuilder → Stack → [child, 遮罩?]`，
///   淡出完成只摘掉 Stack 的第二个孩子 —— 否则 `Stack → child` 的形状变化会
///   重建根 Navigator（整棵路由树重置）。
class _OgLBootFade extends StatefulWidget {
  const _OgLBootFade({
    required this.level,
    required this.systemAnimationsOff,
    required this.child,
  });

  /// 有效动效档位（已合并 reduceMotion / 系统关闭动画）。
  final int level;

  /// 系统「关闭动画」。
  final bool systemAnimationsOff;

  /// 被遮罩的应用根。
  final Widget child;

  @override
  State<_OgLBootFade> createState() => _OgLBootFadeState();
}

class _OgLBootFadeState extends State<_OgLBootFade> {
  /// 淡出已完成：此后（含主题 / 设置引起的重建）不再重播。
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    final bool instant =
        _done || widget.systemAnimationsOff || widget.level <= 0;
    final OgLOAnimQuality quality = OgLOAnimQuality.of(widget.level);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: _done ? 0 : 1, end: 0),
      duration: instant ? Duration.zero : quality.medium,
      curve: quality.curve,
      onEnd: () {
        if (mounted && !_done) {
          setState(() => _done = true);
        }
      },
      child: widget.child,
      builder: (BuildContext context, double value, Widget? inner) {
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            inner ?? const SizedBox.shrink(),
            if (value > 0.001)
              // 不拦交互：遮罩只是颜色层，第一下点击照样穿透到底下界面。
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color:
                        OgLBootSplash.kBootBackground.withValues(alpha: value),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 启动被拒时的兜底界面。
///
/// **不静默降级**：引导清单签名失败 / 模块依赖不满足时，
/// 直接把原因摊开给用户，并说明"数据没有被改动"。
class OgLBootFailureApp extends StatelessWidget {
  /// 创建兜底界面。
  const OgLBootFailureApp({required this.message, super.key});

  /// 失败原因。
  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        scrollBehavior: const OgLScrollBehavior(),
        locale: ogLMaterialLocaleOf(OgLI18n.instance.locale),
        supportedLocales: const <Locale>[Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // 错误兜底主题固定暗色（恢复 v15：fromSeed + 完整本地化委托）。
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: kOgLErrorSeedColor,
            brightness: Brightness.dark,
          ),
        ),
        home: Scaffold(
          body: Center(
            // ★ G-06：长堆栈 + 大字号下 Column 会 RenderFlex overflow——
            //   加 SingleChildScrollView 让失败页可滚动，内容不再被裁切。
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: const EdgeInsets.all(OgLSpace.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      // M5: 用 textTheme.titleLarge 替代硬编码 22/w6 —— 跟随系统
                      // fontScale 缩放（用户把字号拉到 130% 时这一行会一起变大，
                      // 旧实现钉死 22px 看起来不协调）。
                      Text(
                        // i18n 可能尚未加载（清单拒绝发生在模块注册之前），
                        // 此时 _t 回落键名——用中文兜底，别把键名糊到脸上。
                        _t('bootRejected') == 'bootRejected'
                            // i18n-allow: i18n 未加载时的中文兜底
                            ? '启动被拒绝'
                            : _t('bootRejected'),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: OgLSpace.md),
                      Text(
                        _t('dataUntouched') == 'dataUntouched'
                            // i18n-allow: i18n 未加载时的中文兜底
                            ? '未改动任何数据'
                            : _t('dataUntouched'),
                      ),
                      const SizedBox(height: OgLSpace.lg),
                      SelectableText(
                        message,
                        style: const TextStyle(fontFamily: kOglMonoFamily),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// 把 i18n 语言代码映射为 Material `Locale`（`zh_TW` → `Locale('zh','TW')`）。
Locale ogLMaterialLocaleOf(String code) {
  // ★ `zh_Hant` 的 `Hant` 是**脚本**不是地区：`Locale('zh','Hant')` 会把 Hant
  //   塞进 countryCode，Flutter 的 Material 本地化按 scriptCode/countryCode
  //   两轮都匹配不上 → 繁体用户看到的是简体 Material 文案。
  if (code == 'zh_Hant') {
    return const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant');
  }
  if (code == 'zh') {
    return const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
  }
  // 娱乐语言借用最接近的 Material 本地化（中文系用简中，其余用英文）。
  if (code == 'lzh' || code == 'nyan' || code == 'chuuni' || code == 'paper') {
    return const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
  }
  if (code == 'eo' ||
      code == 'pirate' ||
      code == 'shakespeare' ||
      code == 'uwu') {
    return const Locale('en');
  }
  final int sep = code.indexOf('_');
  if (sep > 0 && sep < code.length - 1) {
    return Locale(code.substring(0, sep), code.substring(sep + 1));
  }
  return Locale(code);
}

/// 应用支持的 locale 列表（与 `OgLI18n.locales` 严格一致）。
List<Locale> ogLMaterialSupportedLocales() => <Locale>[
      for (final OgLLocale item in OgLI18n.locales)
        ogLMaterialLocaleOf(item.code),
    ];

/// 滚动行为：桌面端允许"鼠标 / 触控板拖拽滚动"。
///
/// Flutter 默认只让**触摸**拖拽滚动，桌面用户拿鼠标拖列表是拖不动的——
/// 这是社区里最常见的"一眼看出是移动端套壳"的细节。
class OgLScrollBehavior extends MaterialScrollBehavior {
  /// 创建滚动行为。
  const OgLScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      };
}

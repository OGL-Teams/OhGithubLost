/// L3 · 启动占位屏（**冷启动首帧**）。
///
/// ## 为什么需要它
/// `main()` 在 `runApp` 之前必须完成若干 `await`：日志落盘初始化、平台存储
/// 解析、内核引导（信任链校验）。这些合计可能几百毫秒到数秒——期间如果
/// **不先渲染任何东西**，用户看到的是系统 splash 之后的一片空白（观感 =
/// 卡住）。本组件在第一帧就渲染，真正的 [OgLApp] 随后通过第二次 `runApp`
/// 顶替它。
///
/// ## 与 Android 原生启动屏的关系
/// Android 12+ 的系统启动屏由平台强制显示，无法关闭，只能定制颜色与图标。
/// 这里用**同一个背景色**（`kBootBackground`）和**同一份图标资源**
/// （`assets/icon/boot_glyph.png`），原生启动主题里也指向它，因此
/// 系统屏 → 应用首帧之间不出现颜色或图形跳变。
///
/// ## 设计约束
/// 1. 零依赖：只 import `flutter/material.dart` 和图标资源，不碰 i18n / 桥 / 磁盘；
/// 2. 不做无限转圈：首次启动编译着色器期间显示**确定性进度条**（见
///    [OgLBootSplash.progress]），编译完成后直接进入应用；
/// 3. 背景固定深色，不跟随系统明暗，否则系统屏（深）与首帧（浅）会闪一下。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import './tokens/og_l_radius.dart';
import './tokens/og_l_space.dart';

/// 启动占位屏。
class OgLBootSplash extends StatelessWidget {
  /// 创建。
  const OgLBootSplash({super.key, this.progress});

  /// 首次启动的着色器编译进度（0..1）。
  ///
  /// 为 null 时表示没有编译任务，不显示进度条（常规冷启动路径）。
  /// 非 null 时显示确定性进度条——**不转圈**：转圈无法表达进度，
  /// 首次启动可能长达一分钟，转圈会让人以为卡死。
  final ValueListenable<double>? progress;

  /// 启动底色：与 Android 原生启动主题同色（`@color/ogl_splash_bg`）。
  static const Color kBootBackground = Color(0xFF12151C);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      // 深色主题 + 浅色状态栏图标：启动屏是深底，若沿用默认 Light 主题，
      // 状态栏（时间/电量）会是深色图标，压在深底上几乎看不见。
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBootBackground,
      ),
      home: _BootSplashBody(progress: progress),
    );
  }
}

/// 启动页主体。
class _BootSplashBody extends StatelessWidget {
  const _BootSplashBody({this.progress});

  final ValueListenable<double>? progress;

  @override
  Widget build(BuildContext context) {
    const Color bg = OgLBootSplash.kBootBackground;
    const Color fg = Color(0xFFFFC93C);
    const Color hint = Color(0xFF8A93A6);

    return Scaffold(
      backgroundColor: bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // 与原生启动屏同一份图标：透明底的狐狸线稿。
            Image.asset(
              'assets/icon/boot_glyph.png',
              width: 96,
              height: 96,
              filterQuality: FilterQuality.medium,
              // 不加 semanticLabel：下方已有同品牌名的文字节点，
              // 两者都进语义树会让读屏把品牌名读两遍。
              excludeFromSemantics: true,
            ),
            const SizedBox(height: OgLSpace.xl),
            const Text(
              'OhGithubLost',
              style: TextStyle(
                color: fg,
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
            // 进度区**始终占位、固定高度**：若按需插入，Column 总高变化会让
            // Center 重新对中，图标与标题会向上跳约 40dp——首次启动恰恰最
            // 不该出现位移。没有编译任务时这里只是空白。
            const SizedBox(height: OgLSpace.xxl),
            SizedBox(
              width: 220,
              height: 76,
              child: progress == null
                  ? null
                  : ValueListenableBuilder<double>(
                      valueListenable: progress!,
                      builder: (BuildContext context, double value, Widget? _) {
                        return Column(
                          children: <Widget>[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(OgLRadius.sm),
                              child: LinearProgressIndicator(
                                value: value,
                                minHeight: 4,
                                backgroundColor: const Color(0xFF20242E),
                                color: fg,
                              ),
                            ),
                            const SizedBox(height: OgLSpace.md),
                            // 启动屏必须零依赖（不能读 i18n 分片），因此这里
                            // 中英并列，而不用 `OgLI18n`。
                            Text(
                              // i18n-allow: 启动屏零依赖，中英并列
                              '首次启动：正在编译界面效果 ${(value * 100).round()}%\n'
                              'First launch: compiling UI effects',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: hint, fontSize: 12),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

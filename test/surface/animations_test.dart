/// 展示层 · 动效分档与回退检查。
///
/// 覆盖两点：
/// 1. 档位越高，时长越长；
/// 2. 降到 `0` 时动画完全关闭（时长为零、`OgLReveal` 直接显示）。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/view/motion/animations.dart';
import 'package:ohgithublost/surface/view/motion/motion.dart';

/// 用给定档位包一层作用域，并回传 context 供断言。
Future<BuildContext> _pumpAt(WidgetTester tester, int level) async {
  late BuildContext captured;
  await tester.pumpWidget(
    MaterialApp(
      home: OgLMotionScope(
        level: level,
        child: Builder(
          builder: (BuildContext context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  return captured;
}

void main() {
  testWidgets('档位 0：动画关闭、时长归零', (WidgetTester tester) async {
    final BuildContext context = await _pumpAt(tester, 0);
    expect(OgLAnim.enabled(context), isFalse);
    expect(OgLAnim.fast(context), Duration.zero);
    expect(OgLAnim.medium(context), Duration.zero);
    expect(OgLAnim.slow(context), Duration.zero);
    // 静默档：错峰返回 null（= 该项**不参与**入场动画），而不是"延迟 0"。
    expect(OgLAnim.staggerOf(context, 3), isNull);
  });

  testWidgets('档位 1 / 2 / 3：时长递增', (WidgetTester tester) async {
    final BuildContext c1 = await _pumpAt(tester, 1);
    final Duration m1 = OgLAnim.medium(c1);
    final BuildContext c2 = await _pumpAt(tester, 2);
    final Duration m2 = OgLAnim.medium(c2);
    final BuildContext c3 = await _pumpAt(tester, 3);
    final Duration m3 = OgLAnim.medium(c3);

    expect(OgLAnim.enabled(c1), isTrue);
    expect(m1.inMilliseconds, greaterThan(0));
    expect(m2.inMilliseconds, greaterThan(m1.inMilliseconds));
    expect(m3.inMilliseconds, greaterThan(m2.inMilliseconds));
  });

  testWidgets('从高档降到 0：时长即时回退为零', (WidgetTester tester) async {
    await _pumpAt(tester, 3);
    final BuildContext context = await _pumpAt(tester, 0);
    expect(OgLAnim.enabled(context), isFalse);
    expect(OgLAnim.medium(context), Duration.zero);
  });

  testWidgets('OgLReveal 按档位叠加效果（成本随档位增加）', (WidgetTester tester) async {
    Future<void> pumpAt(int level) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OgLMotionScope(
            level: level,
            child: const OgLReveal(delay: Duration.zero, child: Text('内容')),
          ),
        ),
      );
    }

    // 注意：`delay == null` 表示"该项不参与动画"（长列表尾部按档位限项）。
    // 这里显式给 Duration.zero 以验证**各档位的叠加效果**。

    // 档位 0：无动画层。
    await pumpAt(0);
    expect(find.text('内容'), findsOneWidget);
    expect(find.byType(AnimatedOpacity), findsNothing);

    // 档位 1：仅淡入。
    await pumpAt(1);
    expect(find.byType(AnimatedOpacity), findsOneWidget);
    expect(find.byType(AnimatedSlide), findsNothing);

    // 档位 2（倒数第二档）：全覆盖淡入，仍无位移（revealOffset 0）。
    await pumpAt(2);
    expect(find.byType(AnimatedOpacity), findsOneWidget);
    expect(find.byType(AnimatedSlide), findsNothing);
    expect(find.byType(AnimatedScale), findsNothing);

    // 档位 3：MD3 拉满档淡入 + 位移 + 缩放（0.985）。
    await pumpAt(3);
    expect(find.byType(AnimatedSlide), findsOneWidget);
    expect(find.byType(AnimatedScale), findsOneWidget);
    expect(find.byType(RepaintBoundary), findsWidgets);
  });

  group('档位质量表（降档 = 降质量，而不是砍掉效果）', () {
    test('逐级单调：0..6 每一档都不比下一档更重', () {
      // ★ 档位已扩到 0..6：此前只测到 2，导致 4–6 档的单调性无人把关。
      for (int level = 0; level <= 5; level++) {
        expect(
          OgLOAnimQuality.of(level)
              .isNotHeavierThan(OgLOAnimQuality.of(level + 1)),
          isTrue,
          reason: '档位 $level 应不比 ${level + 1} 更重',
        );
      }
    });

    test('过渡主题缓存覆盖全部档位（缓存上限与档位数同步）', () {
      // ★ 曾出错：档位从 4 扩到 7 时忘记同步 transitionCacheLimit，
      //   high 以上每帧重建 PageTransitionsTheme（主题比较永不命中）。
      int highest = 0;
      while (OgLOAnimQuality.of(highest + 1).level > highest) {
        highest++;
      }
      expect(
        OgLMotion.transitionCacheLimit,
        highest + 1,
        reason: '缓存上限必须等于档位总数（0..$highest）',
      );
      for (int level = 0; level <= highest; level++) {
        expect(OgLMotion.transitionCacheCovers(level), isTrue,
            reason: '档位 $level 必须落在缓存范围');
        // 同一档位必须拿到**同一个实例**（ThemeData 比较才能命中）。
        expect(
          identical(
            OgLMotion.pageTransitions(level),
            OgLMotion.pageTransitions(level),
          ),
          isTrue,
          reason: '档位 $level 的过渡主题应被缓存复用',
        );
      }
    });

    test('时长逐档更长（严格递增，而不是"档位相同"）', () {
      final OgLOAnimQuality q1 = OgLOAnimQuality.of(1);
      final OgLOAnimQuality q2 = OgLOAnimQuality.of(2);
      final OgLOAnimQuality q3 = OgLOAnimQuality.of(3);
      expect(q1.medium < q2.medium, isTrue);
      expect(q2.medium < q3.medium, isTrue);
      // ★ MD3：错峰随档位递增（1 档只覆盖前 3 项）。
      expect(q1.staggerMaxIndex, greaterThan(0));
      expect(q2.staggerMaxIndex, greaterThan(q1.staggerMaxIndex));
      expect(q3.staggerMaxIndex, greaterThan(q2.staggerMaxIndex));
      // ★ MD3：转场位移随档位递增（微位移视差）。
      expect(q1.transitionOffset, greaterThan(0));
      expect(q2.transitionOffset, greaterThan(q1.transitionOffset));
    });

    test('大体积动画：时长逐档增加，但都**比 5.2 更快**', () {
      final OgLOAnimQuality q1 = OgLOAnimQuality.of(1);
      final OgLOAnimQuality q2 = OgLOAnimQuality.of(2);
      final OgLOAnimQuality q3 = OgLOAnimQuality.of(3);
      // 逐档更重（1 < 2 < 3）
      expect(q1.shellDuration < q2.shellDuration, isTrue);
      expect(q2.shellDuration < q3.shellDuration, isTrue);
      expect(q1.stateSwapDuration < q2.stateSwapDuration, isTrue);
      expect(q2.stateSwapDuration < q3.stateSwapDuration, isTrue);
      expect(q1.pageViewDuration < q2.pageViewDuration, isTrue);
      expect(q2.pageViewDuration < q3.pageViewDuration, isTrue);
      expect(q1.sheetDuration < q2.sheetDuration, isTrue);
      expect(q2.sheetDuration < q3.sheetDuration, isTrue);
      // 手感目标：全页 / 半页动画都在 250ms 以内（原先路由默认 300ms 起）
      for (final OgLOAnimQuality q in <OgLOAnimQuality>[q1, q2, q3]) {
        expect(q.shellDuration.inMilliseconds, lessThanOrEqualTo(200));
        expect(q.stateSwapDuration.inMilliseconds, lessThanOrEqualTo(200));
        expect(q.pageViewDuration.inMilliseconds, lessThanOrEqualTo(280));
        expect(q.sheetDuration.inMilliseconds, lessThanOrEqualTo(220));
      }
      // 静默档：全部为零（面板/翻页/memo 都"直接出现"）
      final OgLOAnimQuality q0 = OgLOAnimQuality.of(0);
      expect(q0.shellDuration, Duration.zero);
      expect(q0.stateSwapDuration, Duration.zero);
      expect(q0.pageViewDuration, Duration.zero);
      expect(q0.sheetDuration, Duration.zero);
      expect(q0.transitionWindow, 0);
    });

    test('MD3 曲线：全档 ease-out 阶梯（1 easeOut → 3 easeOutQuint），绝不匀速', () {
      expect(OgLOAnimQuality.of(1).curve, Curves.easeOut);
      expect(OgLOAnimQuality.of(2).curve, Curves.easeOutCubic);
      expect(OgLOAnimQuality.of(3).curve, Curves.easeOutQuart);
      expect(OgLOAnimQuality.of(1).largeCurve, Curves.easeOutCubic);
      expect(OgLOAnimQuality.of(2).largeCurve, Curves.easeOutQuart);
      expect(OgLOAnimQuality.of(3).largeCurve, Curves.easeOutQuint);
      for (int level = 1; level <= 3; level++) {
        expect(OgLOAnimQuality.of(level).curve, isNot(Curves.linear),
            reason: '档位 $level 的通用曲线不能是匀速（机械 / 死板）');
        expect(OgLOAnimQuality.of(level).largeCurve, isNot(Curves.linear),
            reason: '档位 $level 的大体积曲线不能是匀速（机械 / 死板）');
      }
      // 静默档（0）不做任何动画，曲线取值无关紧要。
      expect(OgLOAnimQuality.of(0).curve, Curves.linear);
    });

    test('MD3 覆盖面：reveal 位移随档位递增、缩放只在拉满档', () {
      expect(OgLOAnimQuality.of(1).revealAll, isFalse);
      expect(OgLOAnimQuality.of(3).revealAll, isTrue);
      expect(OgLOAnimQuality.of(1).revealOffset, 0);
      expect(OgLOAnimQuality.of(2).revealOffset, 0);
      expect(OgLOAnimQuality.of(3).revealOffset, greaterThan(0));
      expect(OgLOAnimQuality.of(1).revealScaleFrom, 1);
      expect(OgLOAnimQuality.of(2).revealScaleFrom, 1);
      expect(OgLOAnimQuality.of(3).revealScaleFrom, lessThan(1));
    });

    test('MD3 弹簧物理：全档临界-欠阻尼，ζ 单调递减（回弹随档位增强）', () {
      // MD3：1 档临界阻尼（ζ=1.00 不振荡）→ 3 档欠阻尼（ζ≈0.63 明显回弹）。
      for (int level = 1; level <= 3; level++) {
        final OgLOAnimQuality q = OgLOAnimQuality.of(level);
        expect(q.springStiffness, greaterThan(0), reason: '档位 $level 应有弹簧刚度');
        expect(q.spring, isNotNull, reason: '档位 $level 应有弹簧');
      }
      for (int level = 1; level < 3; level++) {
        final double zetaLow = OgLOAnimQuality.of(level).springDamping /
            (2 * math.sqrt(OgLOAnimQuality.of(level).springStiffness));
        final double zetaHigh = OgLOAnimQuality.of(level + 1).springDamping /
            (2 * math.sqrt(OgLOAnimQuality.of(level + 1).springStiffness));
        expect(zetaHigh, lessThanOrEqualTo(zetaLow),
            reason: '档位 $level→${level + 1} 的阻尼比应单调递减');
      }
    });

    test('MD3 收尾曲线：1/2 档纯减速，3 档 easeOutBack 轻回弹', () {
      expect(OgLOAnimQuality.of(1).settleCurve, Curves.easeOut);
      expect(OgLOAnimQuality.of(2).settleCurve, Curves.easeOutCubic);
      expect(OgLOAnimQuality.of(3).settleCurve, Curves.easeOutBack);
      // 1/2 档无过冲；3 档允许受控过冲（MD3 Expressive）。
      expect(OgLOAnimQuality.of(1).settleCurve.transform(0.8),
          lessThanOrEqualTo(1.0));
      expect(OgLOAnimQuality.of(2).settleCurve.transform(0.8),
          lessThanOrEqualTo(1.0));
    });

    testWidgets('共享元素（容器变换）只在标准档及以上启用', (WidgetTester tester) async {
      expect(OgLAnim.sharedElement(await _pumpAt(tester, 1)), isFalse);
      expect(OgLAnim.sharedElement(await _pumpAt(tester, 2)), isTrue);
      expect(OgLAnim.sharedElement(await _pumpAt(tester, 3)), isTrue);
    });

    testWidgets('OgLSpring.run：静默档直接落位（不产生动画）', (WidgetTester tester) async {
      final BuildContext ctx = await _pumpAt(tester, 0);
      final AnimationController c =
          AnimationController(vsync: const TestVSync(), value: 0);
      OgLSpring.run(c, ctx, from: 0);
      expect(c.value, 1);
      c.dispose();
    });

    test('整页缩放全面取消、模糊只在拉满档', () {
      // ★ 3-2：整页缩放（转场缩放）已全面取消——所有档位的
      //   transitionScaleFrom 都是 1，不再有"整页被缩放"的画面。
      for (int level = 0; level <= 3; level++) {
        expect(OgLOAnimQuality.of(level).transitionScaleFrom, 1,
            reason: '档位 $level 仍带整页缩放');
      }
      // 内容级缩放只在拉满档（revealScaleFrom 0.985）。
      expect(OgLOAnimQuality.of(1).hasScale, isFalse, reason: '档位 1 不缩放');
      expect(OgLOAnimQuality.of(2).hasScale, isFalse, reason: '档位 2 不缩放');
      expect(OgLOAnimQuality.of(3).hasScale, isTrue, reason: 'MD3 拉满档有内容级缩放');
      // MD3：blur 只在拉满档（3 档 sigma 6）。
      for (int level = 0; level <= 2; level++) {
        expect(OgLOAnimQuality.of(level).hasBlur, isFalse,
            reason: '档位 $level 不应有 blur');
      }
      expect(OgLOAnimQuality.of(3).hasBlur, isTrue, reason: '拉满档应有 blur');
    });

    test('档位 0：全静默（时长零、无位移、无缩放）', () {
      final OgLOAnimQuality q0 = OgLOAnimQuality.of(0);
      expect(q0.fast, Duration.zero);
      expect(q0.medium, Duration.zero);
      expect(q0.slow, Duration.zero);
      expect(q0.hasScale, isFalse);
      expect(q0.revealOffset, 0);
      expect(q0.transitionOffset, 0);
    });

    testWidgets('MD2 错峰全档归零：staggerOf 恒为零延迟或 null（无错峰）',
        (WidgetTester tester) async {
      Future<BuildContext> pump(int level) => _pumpAt(tester, level);

      // MD2（M-3）：错峰是 Expressive 体系，全档移除——
      // staggerStep = 0 且 staggerMaxIndex = 0。
      for (int level = 1; level <= 3; level++) {
        final BuildContext ctx = await pump(level);
        expect(OgLAnim.staggerOf(ctx, 0), Duration.zero,
            reason: '档位 $level 首项应零延迟（无错峰）');
        // 按档位表实际语义断言：MD2 全档保守（revealAll 只有档位 3 为 true）。
        final bool revealAll = OgLOAnimQuality.of(level).revealAll;
        if (revealAll) {
          expect(OgLAnim.staggerOf(ctx, 200), Duration.zero,
              reason: '档位 $level 全覆盖：尾部也有动画（零延迟无错峰）');
        } else {
          expect(OgLAnim.staggerOf(ctx, 200), isNull,
              reason: '档位 $level 保守覆盖：尾部直接静态渲染');
        }
      }

      final BuildContext c0 = await pump(0);
      expect(OgLAnim.staggerOf(c0, 0), isNull, reason: '静默档不参与任何入场动画');
    });
  });
}

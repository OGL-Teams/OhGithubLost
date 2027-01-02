/// OGL 应用入口。
///
/// ## 这个文件做三件事
/// 1. **组装四层**：`baseLayerModules()` + `domainLayerModules()` + `SurfaceLayerModule`
///    （顺序即拓扑：L1 → L2 → L3，内核会自己校验依赖）；
/// 2. **零外部资源启动**：引导清单**不读文件、不落盘**——
///    引导清单不进 `assets/`（assets/ 现存 i18n、fonts 等，但都不是引导清单），
///    调试构建允许缺失（`developmentBypass`，必然产生 `OGL-BOOT-107` 告警）；
///    发布构建要求清单已签名，否则**拒绝启动**（这是信任链条的第一环）。
/// 3. **把启动结果交给 UI**：[OgLApp] 会展示启动报告与信任告警，
///    用户第一次打开就能看见"到底加载了什么"。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ohgithublost/surface/controller/guard/app_update.dart';
import 'package:ohgithublost/surface/core/i18n/og_l_i18n.dart';
import 'package:ohgithublost/surface/view/motion/shader_warmup.dart';

import './surface/controller/feedback/error_presenter.dart';
import './surface/controller/guard/permission_selftest.dart';
import './surface/controller/guard/startup_idle.dart';
import './surface/controller/notice_center.dart';
import './surface/pages/og_l_app.dart';
import './surface/view/tokens/og_l_space.dart';
import 'base/base_bootstrap.dart';
import 'base/disk/disk_guard.dart';
import 'base/log/log_dirs.dart';
import 'base/net/transport/net_guard.dart';
import 'domain/domain_bridge.dart';
import 'domain/ix/ix_notify.dart';
import 'kernel/boot/boot_fs.dart';
import 'kernel/boot/boot_loader.dart';
import 'kernel/boot/integrity_verifier.dart';
import 'kernel/boot/release_trust_root.dart';
import 'kernel/boot/trust_policy.dart';
import 'kernel/boot/trust_warnings.dart';
import 'kernel/contract/disk_store.dart';
import 'kernel/contract/event_bus.dart';
import 'kernel/contract/module.dart';
import 'kernel/di.dart';
import 'kernel/diagnostics.dart';
import 'kernel/kernel.dart';
import 'kernel/log/og_l_diagnostics_file_sink.dart';
import 'kernel/log/og_l_log_file.dart';
import 'mod/mod_bootstrap.dart';
import 'mod/mod_module.dart';
import 'platform/platform.dart';
import 'platform/platform_capability_registry.dart';
import 'surface/surface_bridge.dart';
import 'surface/view/boot_splash.dart';

/// 应用版本（零外部资源：不读 pubspec，直接内联常量）。
///
/// ★ **必须与 `pubspec.yaml` 的 `version:` 一致**——由 CI 的
/// `tool/version_sync.py` 强制校验（不一致直接失败）。
/// 历史上这里曾长期停留在 `7.4.0` 而 pubspec 已到 9.x，导致「关于」页与
/// 诊断日志谎报版本；该脚本就是为杜绝这类漂移而存在。
const String kOgLAppVersion = '29.0.1';

/// 发布构建注入的引导清单 JSON（由 `--dart-define-from-file` 提供；调试构建为空）。
///
/// 零外部资源：清单不落盘、不进 assets，直接编译进二进制；
/// 由 CI（`tool/boot_manifest.py`）生成并 Ed25519 签名，见 `.github/signing/`。
const String kOgLBootManifestJson = String.fromEnvironment('OGL_BOOT_MANIFEST');

void main() {
  // ★ 审计 b1a #3（v28.13）：zone 级未捕获异常此前没有捕获点——异步回调里
  //   抛出的错误既不走 FlutterError.onError 也不一定进 platformDispatcher.onError，
  //   会静默消失。这里把整个启动主体放进 runZonedGuarded 统一落盘（走
  //   OgLLogFile → 已脱敏）+ 通知中心。
  runZonedGuarded(
    () {
      unawaited(_ogLMainBody());
    },
    (Object error, StackTrace stack) {
      try {
        OgLLogFile.line('崩溃', 'zone 未捕获异常：$error\n$stack', level: 'ERR');
        OgLNoticeCenter.instance.report(
          title: '未捕获异常',
          detail: error.toString(),
          severity: OgLNoticeSeverity.critical,
        );
      } catch (_) {
        // 崩溃上报自身失败不能再抛（否则递归）。
      }
    },
  );
}

// 原 main 主体（由上面的 runZonedGuarded 包裹执行）。
Future<void> _ogLMainBody() async {
  // ★ 启动耗时埋点：进程开始 → 首帧渲染完成。
  //   没有这个数字，"冷启动优化"就只能靠感觉；有了它，每次改动的影响可对比。
  final Stopwatch bootWatch = Stopwatch()..start();
  // 分阶段耗时（毫秒，按发生顺序累计）。只有总耗时时无法定位瓶颈——
  // 到底是日志落盘、平台存储探针，还是内核验签慢，必须分开看。
  final Map<String, int> bootPhases = <String, int>{};
  int lapStart = bootWatch.elapsedMilliseconds;
  void lap(String name) {
    bootPhases[name] = bootWatch.elapsedMilliseconds - lapStart;
    lapStart = bootWatch.elapsedMilliseconds;
  }

  WidgetsFlutterBinding.ensureInitialized();
  // ★ 冷启动首帧：**先渲染占位屏**，再做重活。
  //
  // 下面的 `await` 链（日志落盘 / 平台存储 / 内核引导 / 权限自检）合计可能
  // 数百毫秒到数秒；此前不先渲染任何东西，用户看到的是系统 splash 之后的
  // 空白（观感 = 卡住）。这里先 `runApp` 一个零依赖的占位屏，真正的
  // [OgLApp] 在初始化完成后通过**第二次 `runApp`** 顶替它（Flutter 官方
  // 推荐的启动模式；第二次 runApp 会替换整棵根树）。
  //
  // 安全边界：占位屏不读磁盘、不碰内核、不显示任何用户数据，因此**不削弱**
  // 引导清单的信任链语义（校验仍在下面的 `kernel.boot` 里、仍在显示真实
  // 界面之前完成）。
  // ★ 图片缓存上限（默认 1000 项 / 100MB 对本应用偏小：README 常引用多张
  //   大图，滚动回来就重新解码）。按"约 200 张中等图"给到 2000 项 / 160MB；
  //   解码尺寸已被 cacheWidth 压到视口宽，所以单张成本可控。
  PaintingBinding.instance.imageCache
    ..maximumSize = 2000
    ..maximumSizeBytes = 160 << 20;

  runApp(const OgLBootSplash());
  // ── 日志落盘：**任何后续日志都必须先能写盘** ──────────────────────────
  // 候选顺序：sdcard/logging → 应用外部目录 → 文档目录 → 支持目录；
  // 全失败也不静默——把原因写进内存日志（关于页可见）。
  // ★ 并行：日志目录探测与平台存储解析同时发起（两者都只是 path_provider
  //   查询，互不依赖）。日志 init 仍先完成——后续日志必须能落盘。
  final Future<List<String>> logDirsFuture = ogLLogDirectoryCandidates();
  final Future<({List<OgLModule> modules, Object? storageError})>
      storageFuture = baseLayerModulesOnPlatform();

  // ★ 2批B P0-1：准备阶段也必须有超时与失败页（否则异常/挂起=永久占位屏）。
  final List<String> logDirCandidates = await logDirsFuture
      .timeout(const Duration(seconds: 5), onTimeout: () => const <String>[]);
  await OgLLogFile.init(
    candidates: logDirCandidates,
    appVersion: kOgLAppVersion,
    buildMode: kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug'),
    platform: _ogLPlatformName(),
  );
  lap('日志落盘');
  // 平台与版本：`dart:io` 的 `Platform.operatingSystemVersion` 在 Web 上不存在，
  // 而诊断日志真正需要的是"哪个平台"这一项，因此这里只写规范化后的平台名
  // （web / android / ios / linux / macos / windows），**不编造**系统版本号。
  OgLAppLog.instance.add(
    '启动',
    '进程启动：版本=$kOgLAppVersion 平台=${_ogLPlatformName()}',
  );
  if (!OgLLogFile.isEnabled) {
    OgLAppLog.instance.add(
      '日志',
      '日志落盘不可用（尝试过：${OgLLogFile.triedDirectories.join(' | ')}；'
          '最后错误：${OgLLogFile.lastError}）',
      severity: OgLNoticeSeverity.critical,
    );
  }

  // ── 全局错误捕获：任何未捕获异常都必须"被看见"，不许无声消失 ──────────
  // 1) Flutter 框架异常（构建/布局/绘制）：先走默认呈现（控制台），
  //    再上报全局通知中心 → 由 OgLNoticeHost 弹窗给用户。
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    // 框架异常连**堆栈与上下文**一起落盘：这是排查"界面全空"唯一的线索。
    OgLLogFile.line('崩溃', details.toString(), level: 'ERR');
    OgLNoticeCenter.instance.report(
      title: '界面异常',
      detail: details.exceptionAsString(),
      severity: OgLNoticeSeverity.critical,
    );
  };
  // 2) 平台/异步未捕获异常：返回 true 表示"已处理"（已呈现给用户），
  //    避免被框架静默吞掉。
  WidgetsBinding.instance.platformDispatcher.onError =
      (Object error, StackTrace stack) {
    OgLLogFile.line('崩溃', '未捕获异常：$error\n$stack', level: 'ERR');
    OgLNoticeCenter.instance.report(
      title: '未捕获异常',
      detail: error.toString(),
      severity: OgLNoticeSeverity.critical,
    );
    return true;
  };
  // 3) **构建期**异常：默认的红屏（release 下是灰底 ErrorWidget）会把整页
  //    替换成错误块——单个控件出错不该让整个界面消失。这里换成紧凑的错误卡：
  //    只占它自己的位置，页面其余部分照常可用（用户仍能操作其它区域）。
  ErrorWidget.builder = (FlutterErrorDetails details) => _OgLErrorBox(
        message: details.exceptionAsString(),
      );

  final diagnostics = KernelDiagnostics(appVersion: kOgLAppVersion);
  final warnings = TrustWarningCollector();

  // ★ 通知系统贯穿全局：把内核诊断的 error 与引导层信任告警转发到通知中心，
  //   这样"任何一层"的告警都能触达用户，而不是只躺在日志里。
  diagnostics.addSink(const OgLDiagnosticsNoticeSink());
  // ★ 结构化诊断必须落盘：此前只有"转通知中心"的 sink，引导 / 生命周期 /
  //   信任链的失败（含事件码与 data）进程一死全丢。
  diagnostics.addSink(const OgLDiagnosticsFileSink());
  warnings.addSink(const OgLTrustNoticeSink());
  // ★ 审计 b1a #2：领域事件订阅者抛错不得静默吞掉，统一记入诊断中枢。
  OgLDomainBus.attachErrorDiagnostics(
    (Object error, StackTrace stack, String type) {
      diagnostics.error(
        'EVENT',
        '事件订阅者异常（$type）：$error',
        code: 'OGL-EVENT-201',
        data: <String, Object?>{'type': type, 'error': '$error'},
      );
    },
  );

  // ★ R11：系统「减少动效 / 开发者选项 → 动画缩放」被关闭时，应用内的过渡与
  //   反馈动画会**静默消失**（此前应用不给任何提示，用户会以为"应用没做好"）。
  //   这里在启动时检测一次并提交通知中心（告警级 → 横幅），绝不静默。
  bool systemAnimationsOff = false;
  try {
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    systemAnimationsOff = features.disableAnimations;
    if (features.disableAnimations) {
      OgLNoticeCenter.instance.report(
        title: '系统已关闭动画',
        detail: '检测到系统已关闭动画（常见于「开发者选项 → 动画程序时长缩放」'
            '或「无障碍 → 移除动画」）。应用内的页面切换与控件反馈动画将不可见，'
            '但功能不受影响。如需动画，请在系统设置中重新开启。',
        severity: OgLNoticeSeverity.warning,
      );
    }
  } catch (error) {
    // 读取无障碍设置失败也要留痕（不允许静默降级）。
    OgLAppLog.instance.add(
      '启动',
      '读取系统无障碍设置失败（无法判断动画是否被关闭）：$error',
      severity: OgLNoticeSeverity.warning,
    );
  }

  // ★ 零外部资源的关键一步：
  // 引导文件系统完全在内存里；引导清单不经 assets/（编译期 dart-define 注入）。
  // 发布构建时把 CI 签名好的清单（经 `--dart-define-from-file` 注入）
  // 写入内存文件系统；调试构建允许缺失（开发旁路 + OGL-BOOT-107 告警）。
  final bootFileSystem = InMemoryBootFileSystem();
  // 发布构建必须携带已签名清单（CI 注入）；缺失 = 拒绝启动，不静默降级。
  final hasSignedManifest = kOgLBootManifestJson.isNotEmpty;
  if (hasSignedManifest) {
    bootFileSystem.writeText('boot/manifest.json', kOgLBootManifestJson);
  }

  final kernel = OgLKernel(
    diagnostics: diagnostics,
    appVersion: kOgLAppVersion,
    bootLoader: BootLoader(
      fileSystem: bootFileSystem,
      verifier: BootIntegrityVerifier(
        fileSystem: bootFileSystem,
        // 发布信任根：内嵌 Ed25519 公钥（私钥仅 CI 持有，见 `.github/signing/`）。
        releasePublicKey: kOgLReleasePublicKey,
      ),
      diagnostics: diagnostics,
      warnings: warnings,
      policy: const BootTrustPolicy(),
      manifestPath: 'boot/manifest.json',
      // 开发旁路**仅对调试构建**开放：发布构建缺清单 / 签名无效 = 拒绝启动。
      developmentBypass: !hasSignedManifest && kDebugMode,
      // ★ B2：官方模块完整性校验延后到首帧之后（冷启动关键路径上最重的
      //   文件 I/O）。信任语义见 [BootLoader.verifyDeferredModules]：
      //   延后 ≠ 跳过——校验失败时下面的 `OgLBootFailureApp` 会**替换**
      //   正常界面（fail-closed），失败永远不会被跳过或静默。
      deferModuleIntegrity: true,
    ),
  );

  // 展示层模块单独持有，方便拿到装配好的桥（避免依赖内核内部结构）。
  final surfaceModule = SurfaceLayerModule();
  // Mod 扩展宿主模块（L2.5，ModuleLayer.mod；装配在 domain 之后、surface 之前）。
  final modModule = ModLayerModule();

  // ★ 组合根：装配 L1 —— 解析平台存储（登录 / 设置 / 缓存真正落盘）；
  // 失败退回内存并把错误原样带上来（下面大声上报，绝不静默）。
  final ({List<OgLModule> modules, Object? storageError}) bootstrap;
  try {
    bootstrap = await storageFuture.timeout(
      const Duration(seconds: 8),
      onTimeout: () => (
        modules: const <OgLModule>[],
        storageError: TimeoutException('平台存储初始化超时'),
      ),
    );
  } catch (error) {
    runApp(OgLBootFailureApp(
      message: '平台存储初始化失败，已停止加载。\n'
          '${ogLUserError(error, log: false)}',
    ));
    return;
  }
  lap('平台存储');

  final List<OgLModule> modules = <OgLModule>[
    ...bootstrap.modules,
    ...domainLayerModules(),
    modModule,
    surfaceModule,
  ];

  // ★ 审计 b4a #10：`.timeout` 只放弃等待，不取消底层 Future。超时后必须
  //   主动关停内核（并阻止在途 `onRegister/onStart` 继续装配），否则后台
  //   仍会注册定时器 / 启动重放并往已显示的失败页写状态；完整性校验
  //   也不再被 `_aborted` 屏蔽。
  bool bootAborted = false;
  try {
    OgLAppLog.instance.step('启动', '内核引导（${modules.length} 个模块）…');
    // ★ 批 9 交叉 X-04：真实装配必须到齐 L1/L2/L3 三座层桥。
    //   L0 内核自身没有桥（它是被依赖方）。
    //   漏注册在启动期就抛 KernelBridgeError，不再拖到运行期 resolve。
    final report = await kernel.boot(
      modules,
      expectedBridges: <String>{
        ModuleLayer.base.key,
        ModuleLayer.domain.key,
        ModuleLayer.surface.key,
      },
    ).timeout(const Duration(seconds: 15), onTimeout: () {
      bootAborted = true;
      throw TimeoutException('内核引导超过 15 秒', const Duration(seconds: 15));
    });
    if (bootAborted) {
      return;
    }
    lap('内核引导');
    OgLAppLog.instance.result(
      '启动',
      '内核引导完成',
      '模块 ${report.moduleStates.length} 项 / 告警 ${report.trustWarnings.length} 条 / '
          '阶段 ${report.stages.length} 个 / 安全模式=${report.safeMode}',
    );
    for (final BootTrustWarning warning in report.trustWarnings) {
      // ★ 2批B P2-7：按真实严重级映射（info/danger 不再被抹平成 warning）。
      OgLAppLog.instance.add(
        '启动',
        '信任告警 ${warning.code}：${warning.message}（${warning.subject}）',
        severity: switch (warning.severity) {
          TrustSeverity.danger => OgLNoticeSeverity.critical,
          TrustSeverity.warn => OgLNoticeSeverity.warning,
          TrustSeverity.info => OgLNoticeSeverity.info,
        },
      );
    }
    final storageError = bootstrap.storageError;
    if (storageError != null) {
      // 不静默：进应用级日志（关于页可见），并弹窗提醒。
      // 日志：结构化诊断（异常类型 / 字段都进日志，可排查）。
      OgLAppLog.instance.failure('存储', '初始化平台存储', storageError);
      // 用户：只要人话——不把 StateError / SocketException 原文糊到脸上。
      OgLNoticeCenter.instance.report(
        title: '存储不可用',
        detail: '平台存储初始化失败，登录与设置将无法保存到本机。\n'
            '${ogLUserError(storageError, area: '存储', action: '初始化平台存储', log: false)}',
        severity: OgLNoticeSeverity.critical,
      );
    }
    // ★ 先上界面：权限自检**不再阻塞首屏**（它是诊断性自检，5.0 起每次启动
    //   复核，但完全没有"必须做完才能显示界面"的理由）。这里把它挪到
    //   `runApp` 之后 fire-and-forget：用户立即看到应用，自检结果以
    //   通知/日志形式稍后呈现。
    // 首帧之前的全部准备工作已完成。这里**不**打印总耗时：
    // 首次启动还要经过着色器编译，且 `runApp(OgLApp)` 尚未发生，
    // 此刻的数字既不完整、也不代表「真实界面就绪」。
    // 统一在进入界面后打印完整分解（见下方 `lap('真实界面装配')` 之后）。
    lap('首帧前杂项');

    // ★ 把中枢通知中心接到应用日志（展示层订阅中枢，方向正确）。
    //   此前 IxNotificationCenter 装配齐全、下载器也在往里 push，
    //   但**没有任何消费端**——下载成功/失败的通知永远不显示。
    //   通知中心有去重/计数/危险红点能力，日志有界面；两者接通才闭环。
    // 组合根允许直接触达 domain（main 已是唯一装配处），
    // 展示层仍只经 SurfaceBridge 取用。
    final IxNotificationCenter notifications =
        surfaceModule.bridge.domain.notifications;
    // ★ 只转发**新增/累加**的条目：此前每次 notify 都把通知中心里的全部
    //   历史条目重新灌一遍日志 → n 条通知产生 n(n+1)/2 条日志（200 条上限时
    //   约 2 万条噪音，很快把日志环挤爆、把别的日志挤掉）。
    final Map<String, int> forwardedSeq = <String, int>{};
    void forwardNotifications() {
      for (final IxNotification item in notifications.items) {
        if (forwardedSeq[item.id] == item.count) {
          continue;
        }
        forwardedSeq[item.id] = item.count;
        // 下载通知的标题由 domain 以中文常量推送（domain 不该依赖 i18n）；
        // 在这里按 code 换成当前语言的文案再入日志（通知中心页读的就是它）。
        // ★ 审计 A#22：优先用条目自带的 `titleKey`（域层只记键、不翻文案）；
        //   键缺失 / 译文缺失（t 原样返回 key）时才回退到下面的 code 判定。
        String title = item.title;
        final String? titleKey = item.titleKey;
        if (titleKey != null && titleKey.isNotEmpty) {
          final String localized = OgLI18n.instance.t('common', titleKey);
          if (localized != titleKey) {
            title = localized;
          }
        } else if (item.source == 'download') {
          // ★ v28.4（审计 C1#2）：408「校验未完成」也不能显示成「下载完成」。
          final bool failed = item.code == 'OGL-DL-202' ||
              item.code == 'OGL-DL-403' ||
              item.code == 'OGL-DL-408';
          final String key = failed ? 'downloadFailed' : 'downloadDone';
          final String localized = OgLI18n.instance.t('common', key);
          if (localized != key) {
            title = localized;
          }
        }
        OgLAppLog.instance.add(
          title,
          item.message,
          severity: switch (item.level) {
            IxNotificationLevel.info => OgLNoticeSeverity.info,
            IxNotificationLevel.warning => OgLNoticeSeverity.warning,
            IxNotificationLevel.danger => OgLNoticeSeverity.critical,
          },
        );
      }
    }

    notifications.addListener(forwardNotifications);
    OgLShaderWarmUp.onDone = (int ms) => OgLAppLog.instance.result(
          '启动', // i18n-allow: 日志区域名
          OgLI18n.instance.t('common', 'shaderWarmUpDone'),
          '${ms}ms',
        );
    OgLShaderWarmUp.onFail = (Object error) => OgLAppLog.instance.failure(
          '启动', // i18n-allow: 日志区域名
          '着色器预热', // i18n-allow: 日志动作名
          error,
        );
    final int motionLevel = surfaceModule.bridge.settings.settings.motionLevel;
    final bool reduceMotion =
        surfaceModule.bridge.settings.settings.reduceMotion;
    // 有效动画档位：系统关闭动画 / 设置「减少动效」→ 0（动画全关，无需预热）。
    final int warmLevel =
        (systemAnimationsOff || reduceMotion) ? 0 : motionLevel;
    final DiskKv? uiPrefs = surfaceModule.bridge.uiPrefs;
    bool shaderWarmed = false;
    try {
      shaderWarmed = (await uiPrefs?.read(OgLShaderWarmUp.doneKey)) != null;
    } catch (error) {
      // 读不到标记按"未编译"处理（宁可多编译一次，也不要漏掉）。
      OgLAppLog.instance.add(
        '启动',
        '读取着色器标记失败，按未编译处理：$error',
        severity: OgLNoticeSeverity.warning,
      );
    }

    lap('通知装配与标记读取');
    bool compiled = false;
    Future<void> Function()? deferredWarmTask;
    if (!shaderWarmed && warmLevel > 0) {
      // 首次启动：重挂一次首屏（带进度 ValueListenable），然后阻塞编译。
      // 两次挂载的画面完全相同（同背景、同图标），差别只是进度条何时出现，
      // 因此用户看不到切换。
      runApp(OgLBootSplash(progress: OgLShaderWarmUp.progress));
      // ★ 必须等首屏进度条真正绘制出来再开始编译：否则 8 阶段可能在几个
      //   await 内跑完，用户只在最后一瞬看到进度条闪一下（「都加载完了
      //   进度条才出来」）。endOfFrame 保证 0% 的进度条已上屏。
      await WidgetsBinding.instance.endOfFrame;
      lap('重挂首屏');
      // ★ 必须带超时：预热内部已有 55s 上限，这里再兜一层。
      //   任一侧挂住都不能让应用永远停在首屏（无退出路径，只能杀进程）。
      bool warmed = false;
      try {
        warmed = await OgLShaderWarmUp.runBlocking(level: warmLevel).timeout(
          OgLShaderWarmUp.deadline + const Duration(seconds: 10),
          onTimeout: () {
            // ★ 审计 b4a #10：`.timeout` 不取消底层 Future；标记放弃，
            //   让在途预热在下一阶段前退出，不与失败页争抢栅格线程。
            OgLShaderWarmUp.abandon();
            return false;
          },
        );
      } catch (error) {
        OgLAppLog.instance.failure('启动', '着色器预热', error);
      }
      lap('着色器编译');
      // ★ 只有真正编译成功才写标记。失败仍写会让用户永久失去
      //   首次编译的机会（之后永远走静默后台预热，卡顿帧长期存在）。
      if (warmed) {
        compiled = true;
        try {
          await uiPrefs?.write(OgLShaderWarmUp.doneKey, '1');
        } catch (error) {
          OgLAppLog.instance.add(
            '启动',
            '写入着色器标记失败（下次仍会重新编译）：$error',
            severity: OgLNoticeSeverity.warning,
          );
        }
      } else {
        OgLAppLog.instance.add(
          '启动',
          '着色器编译未成功，本次不写完成标记（下次启动会再试）',
          severity: OgLNoticeSeverity.warning,
        );
      }
    } else if (!shaderWarmed) {
      // 静默档位（含系统关闭动画 / 「减少动效」）：不编译，但记下"已完成"，
      // 避免下次再判断。
      try {
        await uiPrefs?.write(OgLShaderWarmUp.doneKey, '1');
      } catch (error) {
        OgLAppLog.instance.add(
          '启动',
          '写入着色器标记失败（下次仍会重新判断）：$error',
          severity: OgLNoticeSeverity.warning,
        );
      }
    } else {
      // 已编译过：兜底预热交给空闲队列（驱动更新等场景）。
      // 合并跑完、无逐帧等待，且与其它启动任务串行执行。
      // ★ 先把任务存起来、稍后在「延后完整性校验之后」才登记：
      //   安全校验（fail-closed）必须排在最重的可选预热之前。
      deferredWarmTask = OgLShaderWarmUp.scheduleTask(level: warmLevel);
    }
    runApp(OgLApp(surface: surfaceModule.bridge, report: report));
    lap('真实界面装配');

    // ★ 完整启动分解：此时所有 lap 都已完成，数字才代表「进程 → 进入界面」。
    //   首次启动包含着色器编译，与后续冷启动不可直接比较，故分开标注。
    final String breakdown = bootPhases.entries
        .map((MapEntry<String, int> e) => '${e.key}=${e.value}ms')
        .join(' · ');
    OgLAppLog.instance.add(
      '启动',
      '启动分解：$breakdown · 合计=${bootWatch.elapsedMilliseconds}ms'
          '${compiled ? '（本次含首启着色器编译）' : ''}',
      severity: OgLNoticeSeverity.info,
    );
    OgLAppLog.instance.result('启动', '进入界面（runApp）', '启动报告已就绪');

    // ★ 启动音效：冷启动时播放（三端统一，接近 Ubuntu 启动音）。
    //   走 platform 层的音频能力契约，展示层不直接依赖音频引擎。
    //   不阻塞首帧——排在 runApp 之后、fire-and-forget；失败只写日志。
    final bool bootSoundOn =
        surfaceModule.bridge.settings.settings.startupSoundEnabled;
    final double bootSoundVolume =
        surfaceModule.bridge.settings.settings.startupSoundVolume;
    if (bootSoundOn) {
      // ★ 审计 v30 BN-02：契约的 `volume` 此前没传（永远满音量）。音量来自
      //   设置里的「启动音量」滑杆（0–1，默认 1.0）；0 = 静音不发声。
      unawaited(ogLAudio.playAsset(
        'assets/audio/startup.ogg',
        volume: bootSoundVolume,
        onError: (Object error) => OgLAppLog.instance.add(
          '启动',
          '启动音效播放失败（不影响使用）：$error',
          severity: OgLNoticeSeverity.info,
        ),
      ));
    }

    // ★ B2 延后完整性校验的收尾（组合根必须消费，否则"延后"就等于"跳过"）：
    //   首帧之后异步跑逐文件指纹校验；不通过 → 用失败界面**替换**正常界面
    //   （模块已装配，无法事后排除，故比安全模式更严格），并已由
    //   BootLoader 写 diagnostics.error + 信任告警（OGL-BOOT-102）触达通知中心。
    //
    // ★ 必须走 addPostFrameCallback：`runApp` 只 scheduleFrame，microtask
    //   通常先于首帧栅格化排空；直接调用会让最重的逐文件 sha256 I/O
    //   与首帧绘制竞争，违背「移出冷启动关键路径」的设计。
    //
    // ★ 审计 b3c #8：周期门禁定时器句柄。fail-closed（校验失败 → 换成
    //   失败页）之后必须把它取消：失败页已在屏上，后台不该再每 30 秒采集
    //   一层门禁并往**已不可见的宿主**写告警 / 耗电。
    Timer? runtimeGateTimer;
    OgLStartupIdle.run(
      () => _verifyDeferredIntegrityLater(
        kernel,
        stopBackground: () => runtimeGateTimer?.cancel(),
      ),
      label: '延后完整性校验',
    );
    // 兜底预热排在安全校验之后（可选任务不该挡住 fail-closed 校验）。
    if (deferredWarmTask != null) {
      OgLStartupIdle.run(deferredWarmTask, label: '着色器兜底预热');
    }
    // ★ v28.4（审计 A#6/#11）：平台能力握手 + 内核环境探针——此前两者零调用，
    //   平台能力恒为默认可用、网关 platform_unavailable 分支与 OGL-PROBE 码永不生效。
    OgLStartupIdle.run(() async {
      try {
        await PlatformCapabilityRegistry.instance.probeAll();
      } catch (error) {
        OgLAppLog.instance
            .add('启动', '平台能力探测失败：$error', severity: OgLNoticeSeverity.warning);
      }
      try {
        await kernel.runProbes();
      } catch (error) {
        OgLAppLog.instance
            .add('启动', '内核探针失败：$error', severity: OgLNoticeSeverity.warning);
      }
      // ★ v28.4（审计 A#1）：扫描 <应用根>/mods 自动安装（目录放置即安装）。
      try {
        final ModBootstrapReport br =
            await ModBootstrap.installFromAppDir(modModule.host);
        if (br.installed > 0 || br.failed > 0) {
          OgLAppLog.instance.add(
            'Mod',
            '启动自动安装：成功 ${br.installed} / 失败 ${br.failed}'
                '（扫描 ${br.scanned}）',
            severity: br.failed > 0
                ? OgLNoticeSeverity.warning
                : OgLNoticeSeverity.info,
          );
        }
      } catch (_) {
        // ModBootstrap 自身永不抛；此处再兜底一次（不影响启动）。
      }
    }, label: '环境探针与 Mod 自动安装');

    // ★ 运行时门禁：首屏之后各采集层巡检一次。发现 degradation 时写
    //   diagnostics.warn → 既有 OgLDiagnosticsNoticeSink → 通知中心 + 磁盘日志，
    //   与 CI 离线门禁互补（用户设备上此刻的真实状态）。组合根允许直接取
    //   两层 guard；展示层仍只经 SurfaceBridge。
    // ★ 审计 b4a #9：周期门禁（30s）与空闲队列共用同一入口；加防重入，
    //   单次门禁（含磁盘探针 IO）超过 30s 时不再叠加并发执行（DiskGuard
    //   持有 _warnCount/_errorCount/_emitting 等可变字段）。
    bool gatesInFlight = false;
    Future<void> runRuntimeGates() async {
      if (gatesInFlight) {
        return;
      }
      gatesInFlight = true;
      try {
        // 两层 guard 在各自 Module.onRegister 里注册；取不到视为尚未装配，跳过。
        for (final Object Function() lookup in <Object Function()>[
          () => kernel.di.resolve<NetGuard>(),
          () => kernel.di.resolve<DiskGuard>(),
        ]) {
          try {
            final Object guard = lookup();
            if (guard is NetGuard) {
              await guard.check();
            } else if (guard is DiskGuard) {
              await guard.check();
            }
          } on KernelDiError {
            // 模块未注册（如安全模式隔离）——不是门禁失败，跳过。
          } catch (error) {
            diagnostics.warn('GATE', '运行时门禁巡检异常：$error',
                code: 'OGL-RUNTIME-G00');
          }
        }
      } finally {
        gatesInFlight = false;
      }
    }

    OgLStartupIdle.run(
      runRuntimeGates,
      label: '运行时门禁巡检',
    );
    // 周期巡检：单次检查的窗口增量恒为 0（prev=now），只有周期调用才能
    // 让 G01–G03 真正触发并反映到 degraded。
    runtimeGateTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(runRuntimeGates());
    });

    // ── 首屏之后：权限自检（不阻塞启动）────────────────────────────────
    //   只复核、不弹窗（重新请求交给引导页 / 设置页）；缺什么、影响什么、
    //   怎么修 → 诊断日志 + 通知中心（**带事件码** OGL-PERM-00x）。
    //   加超时兜底：权限查询走平台通道，超时即放弃（不挂住任何东西）。
    //   ★ 延迟到首屏交互稳定后：与主界面首帧和着色器预热错峰，避免
    //     一进主界面时几件重活同时抢帧（用户感到"卡一下"）。
    OgLStartupIdle.run(() async {
      OgLAppLog.instance.step('启动', '权限自检（每次启动）…');
      try {
        await ogLRunPermissionSelfTest(
          diagnostics: diagnostics,
          storageProbe: surfaceModule.bridge.ensureStorage,
          storageLocation: surfaceModule.bridge.appStoragePath,
        ).timeout(const Duration(seconds: 5));
      } catch (error) {
        OgLLogFile.line('权限', '权限自检未完成（超时或异常）：$error', level: 'WARN');
        OgLAppLog.instance.add(
          '权限',
          '权限自检未完成：$error',
          severity: OgLNoticeSeverity.warning,
        );
      }
    }, label: '权限自检');

    // ★ 自动检查更新：空闲时查一次本项目最新 Release；有新版本才提示。
    //   失败静默（检查更新失败不是错误），不影响任何使用。
    OgLStartupIdle.run(() async {
      final OgLAppUpdateInfo? info =
          await ogLCheckForUpdate(surfaceModule.bridge, kOgLAppVersion);
      if (info == null || !info.isNewer) {
        return;
      }
      OgLAppLog.instance.add(
        '更新',
        OgLI18n.instance.t('about_page', 'updateAvailable',
            args: <String, String>{'version': info.latestVersion}),
      );
    }, label: '检查更新');
  } on KernelBootException catch (error, stackTrace) {
    // 启动被拒（清单签名失败 / 模块依赖不满足）：**不静默降级**，
    // 直接把原因摊给用户看——这是数据安全产品该有的态度。
    OgLLogFile.line(
      '崩溃',
      '内核拒绝启动：$error\n$stackTrace',
      level: 'ERR',
    );
    OgLAppLog.instance.add(
      '启动',
      '内核拒绝启动：$error',
      severity: OgLNoticeSeverity.critical,
    );
    OgLStartupIdle.abort();
    // 用户只看到 message（error.toString() 会带内部 cause）。
    runApp(OgLBootFailureApp(message: error.message));
  } catch (error, stackTrace) {
    // 兜底：任何**未预期**的装配 / 启动异常也必须可见——绝不允许白屏。
    OgLLogFile.line(
      '崩溃',
      '启动流程未捕获异常：$error\n$stackTrace',
      level: 'ERR',
    );
    OgLAppLog.instance.add(
      '启动',
      '启动流程异常：$error',
      severity: OgLNoticeSeverity.critical,
    );
    OgLStartupIdle.abort();
    // ★ 审计 b4a #10：超时只是放弃等待（`kernel.boot` 底层仍在后台跑），
    //   主动关停内核以撤销已注册的订阅 / 定时器 / 重放，防止后台继续装配
    //   并往失败页写状态；之后照常跑一次延后完整性校验（fail-closed）。
    if (bootAborted) {
      try {
        await kernel.shutdown().timeout(const Duration(seconds: 5));
      } catch (shutdownError) {
        OgLAppLog.instance.add(
          '启动',
          '超时后关停内核未完成：$shutdownError',
          severity: OgLNoticeSeverity.warning,
        );
      }
      unawaited(_verifyDeferredIntegrityLater(kernel));
    }
    // ★ 用户只看到人话：堆栈进日志（上一行已写 ERR），不进失败页。
    runApp(const OgLBootFailureApp(
      message: '启动流程出现未预期异常，已停止加载。\n'
          '请重启应用；若反复出现，请在「关于 → 日志」中导出日志反馈。',
    ));
  }
}

/// 首帧之后完成**延后的模块完整性校验**，不通过则用失败界面替换正常界面。
///
/// 信任语义（与 `BootLoader.deferModuleIntegrity` 的注释配套）：
/// 延后只是把重 I/O 移出冷启动关键路径，**不是跳过**——校验照跑，
/// 失败照旧 fail-closed（模块已装配，无法事后排除，只能替换界面）。
Future<void> _verifyDeferredIntegrityLater(
  OgLKernel kernel, {
  void Function()? stopBackground,
}) async {
  try {
    // ★ 必须带超时：挂起不等于通过。此前裸 await，若校验永不返回既不入
    //   catch 也不入失败分支，正常界面一直可交互（实为 fail-open）。
    final IntegrityReport? report = await kernel.bootLoader
        .verifyDeferredModules()
        .timeout(const Duration(seconds: 30));
    if (report == null) {
      return;
    }
    if (report.results.isEmpty) {
      // 清单未声明模块条目（核心为 AOT，无逐文件指纹）：不是「校验通过」，
      // 必须留痕，否则排障时看不出这次其实没有校验对象。
      OgLAppLog.instance.add(
        '启动',
        '延后完整性校验：清单未声明模块条目，本阶段无校验对象',
        severity: OgLNoticeSeverity.info,
      );
      return;
    }
    if (report.allPassed) {
      return;
    }
    OgLAppLog.instance.add(
      '启动',
      '延后完整性校验未通过（模块指纹不符，已阻断）',
      severity: OgLNoticeSeverity.critical,
    );
    OgLStartupIdle.abort();
    stopBackground?.call();
    runApp(OgLBootFailureApp(
      message: '模块完整性校验未通过，应用已停止加载以保护数据安全。\n'
          '请重新安装官方发布的版本。',
    ));
  } catch (error) {
    // 校验本身异常 = 无法证明完整 = 同样 fail-closed。
    OgLAppLog.instance.add(
      '启动',
      '延后完整性校验异常（视为失败）：$error',
      severity: OgLNoticeSeverity.critical,
    );
    OgLStartupIdle.abort();
    stopBackground?.call();
    runApp(OgLBootFailureApp(
      message: '模块完整性校验未完成，应用已停止加载以保护数据安全。\n'
          '请重新安装官方发布的版本。',
    ));
  }
}

/// 构建期错误的**紧凑错误卡**（替换框架默认的整页 ErrorWidget）。
///
/// 单个控件构建失败时，用户仍应能使用页面其余部分——而不是面对一片红/灰。
/// 卡片只显示异常摘要，详细信息走 `FlutterError.onError`（已落盘 + 通知中心）。
///
/// 【为什么要自己提供 `Directionality` 与 `Material`】`ErrorWidget` 会被插入到
/// **出错控件原来的位置**，那里可能位于 `MaterialApp` 之外（如根部脚手架构建
/// 失败）。直接用 `Text` 会因缺少 `Directionality` 二次抛错，因此这里自备
/// 方向与最小化样式。
class _OgLErrorBox extends StatelessWidget {
  const _OgLErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    // 错误文案来自 ogLUserError，随 locale 变化 → RTL 语言下要跟目标一致。
    // （错误卡可能在 MaterialApp 之外，读不到 context，用内核单例决定。）
    final String loc = OgLI18n.instance.locale;
    return Directionality(
      textDirection:
          (loc == 'ar' || loc == 'he') ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        color: const Color(0xFF4A1D1F),
        padding: const EdgeInsets.all(OgLSpace.md),
        child: Text(
          message,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFFFFDAD6), fontSize: 12),
        ),
      ),
    );
  }
}

/// 当前平台名（诊断日志用；**规范化**为小写标识，如 `android` / `linux` / `windows`）。
///
/// 这里刻意**不使用 `dart:io` 的 `Platform`**，只用 Flutter 的
/// `defaultTargetPlatform`（Web 检查已随 Web 支持一并移除）。
String _ogLPlatformName() {
  // ★ Web 必须优先判定：`defaultTargetPlatform` 在浏览器里返回的是**宿主
  //   系统**（如 Chrome on Android → "android"），会让诊断日志与门禁把
  //   Web 构建误判为原生平台（"看起来支持 dart:io" 的假象就是这么来的）。
  if (kIsWeb) {
    return 'web';
  }
  return defaultTargetPlatform.name.toLowerCase();
}

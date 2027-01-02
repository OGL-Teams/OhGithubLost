/// L3 展示级 · 设置（外观 / 代码与文件 / 网络 → 真实行为）。
///
/// ## 纪律
/// - **只留"真选项"**：每个字段都接到真实行为（主题 / 文字缩放 / 动效 / 代码
///   查看器 / 底座网络 / 引导标记），不放假选项；
/// - 反序列化**永不抛异常**：坏字段回落默认值，数值越界一律夹紧；
/// - 存储键沿用 `ogl.settings`：老配置可平滑读取，缺失的新字段回落保守默认。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../kernel/contract/event_bus.dart';
import './controller/guard/accel.dart';
import './core/i18n/og_l_i18n.dart';
import 'controller/feedback/error_presenter.dart';
import 'controller/font_loader.dart';

/// 解析历史 / 手改配置里的下载并发（非法值 → 默认）。
int _asDownloadConnections(Object? raw) {
  final int? value = raw is int ? raw : int.tryParse('${raw ?? ''}');
  return OgLSettings.downloadConnectionChoices.contains(value)
      ? value!
      : OgLSettings.kOgLDefaultDownloadConnections;
}

/// 明暗模式偏好。
enum OgLThemeMode {
  /// 跟随系统。
  system,

  /// 强制亮色。
  light,

  /// 强制暗色。
  dark;

  /// 解析（坏值回落 [OgLThemeMode.system]）。
  static OgLThemeMode parse(Object? raw) {
    if (raw is String) {
      for (final OgLThemeMode value in values) {
        if (value.name == raw) {
          return value;
        }
      }
    }
    return system;
  }
}

/// 用户私有字体（本地文件或链接下载）。
@immutable
class OgLCustomFont {
  /// 创建。
  const OgLCustomFont({
    required this.id,
    required this.name,
    required this.source,
    this.filePath = '',
  });

  /// 稳定 ID（来源 URL/路径的散列）。
  final String id;

  /// 显示名。
  final String name;

  /// 来源描述（链接或文件路径，用于诊断与重载）。
  final String source;

  /// 本机字体文件路径（链接下载后落盘；本地导入即原路径复制）。
  final String filePath;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'source': source,
        'filePath': filePath,
      };

  static OgLCustomFont? fromJson(Map<String, dynamic> json) {
    // ★ 绝不强转：坏条目只跳过该字体，不得让整个 fromJson 抛出（否则
    //   全部设置被重置并被后续 apply 覆盖写盘）。
    final Object? rawId = json['id'];
    final Object? rawPath = json['filePath'];
    if (rawId is! String || rawPath is! String) {
      return null;
    }
    if (rawId.isEmpty || rawPath.isEmpty) {
      return null;
    }
    final Object? rawName = json['name'];
    final Object? rawSource = json['source'];
    return OgLCustomFont(
      id: rawId,
      name: rawName is String ? rawName : rawId,
      source: rawSource is String ? rawSource : '',
      filePath: rawPath,
    );
  }
}

/// 用户设置（不可变；容错反序列化）。
///
/// 新增字段一律给**保守默认值**（等于旧行为），保证老配置文件升级后
/// 不会因为"新字段缺失"而改变用户已有的体验。
@immutable
class OgLSettings {
  /// 创建设置。
  const OgLSettings({
    this.mode = OgLThemeMode.system,
    this.seedColorId = 'github',
    this.dynamicColor = false,
    this.fontScale = 1.0,
    this.density = 'comfortable',
    this.reduceMotion = false,
    this.dnsMode = 'system',
    this.dnsServerId = 'alidns',
    this.dnsPreferDoh = true,
    this.dnsCustomIp = '',
    this.dnsCustomDohUrl = '',
    this.downloadConnections = OgLSettings.kOgLDefaultDownloadConnections,
    this.releaseProxyEnabled = false,
    this.accelPrivateRepoAccepted = false,
    this.accelScopes = kOgLAccelDefaultScopeIds,
    this.releaseProxyChannels = const <OgLAccelChannel>[],
    this.releaseProxySelectedId = '',
    this.releaseProxyConsentVersion = 0,
    this.releaseProxyConsentAt,
    this.foldersFirst = true,
    this.codeHighlight = true,
    this.tokenScanEnabled = true, // 默认开启：提交前检测疑似密钥
    this.codeFontSize = 13,
    this.codeWrap = false,
    this.codeThemePreset = 'theme',
    this.codeColorBackground = 0xFF1E1E1E,
    this.codeColorForeground = 0xFFE6EDF3,
    this.codeColorKeyword = 0xFF569CD6,
    this.codeColorTypeName = 0xFF4EC9B0,
    this.codeColorString = 0xFFCE9178,
    this.codeColorComment = 0xFF6A9955,
    this.codeColorNumber = 0xFFB5CEA8,
    this.onboardingDone = false,
    this.motionLevel = 1,
    this.startupSoundEnabled = true,
    this.startupSoundVolume = 1.0,
    this.uiFontId = 'system',
    this.customFonts = const <OgLCustomFont>[],
    this.languageCode = 'zh',
    // ★ v13 Tags：客户端偏好，旧配置缺失时保持保守默认。
    this.tagSort = 'name',
    this.tagsPerPage = 30,
    this.tagDeleteConfirm = true,
  });

  /// 默认值。
  static const OgLSettings defaults = OgLSettings();

  /// 默认并发连接数（4：三条以上并行足够吃满家用宽带，又不至于把
  /// 小水管拖成"每片都在排队"）。
  static const int kOgLDefaultDownloadConnections = 4;

  /// 字号缩放滑杆上下限（★ v30 ST-01：下限 0.85 = 最终夹紧下限，同一口径）。
  static const double minFontScale = 0.85;
  static const double maxFontScale = 1.6;

  /// 代码字号上下限。
  static const double minCodeFontSize = 10;
  static const double maxCodeFontSize = 22;

  /// 允许的下载并发档位（设置页只给这几档，避免「随便填个大数」）。
  static const List<int> downloadConnectionChoices = <int>[1, 2, 4, 8, 16, 32];

  /// 由 JSON 构造（**永不抛**：坏数据回落默认）。
  factory OgLSettings.fromJson(Object? raw) {
    if (raw is! Map) {
      return defaults;
    }
    final Object? serverId = raw['dnsServerId'];
    final Object? seed = raw['seedColorId'];
    final List<OgLCustomFont> customFonts = _customFontsOf(raw['customFonts']);
    return OgLSettings(
      mode: OgLThemeMode.parse(raw['mode']),
      seedColorId: seed is String && seed.isNotEmpty ? seed : 'github',
      dynamicColor:
          raw['dynamicColor'] is bool ? raw['dynamicColor'] as bool : false,
      fontScale: _clampDouble(
        raw['fontScale'],
        fallback: 1.0,
        min: minFontScale,
        max: maxFontScale,
      ),
      density: raw['density'] == 'compact' ? 'compact' : 'comfortable',
      reduceMotion: _asBool(raw['reduceMotion'], fallback: false),
      dnsMode: raw['dnsMode'] == 'custom' ? 'custom' : 'system',
      dnsServerId:
          serverId is String && serverId.isNotEmpty ? serverId : 'alidns',
      dnsPreferDoh: _asBool(raw['dnsPreferDoh'], fallback: true),
      dnsCustomIp:
          raw['dnsCustomIp'] is String ? raw['dnsCustomIp'] as String : '',
      dnsCustomDohUrl: raw['dnsCustomDohUrl'] is String
          ? raw['dnsCustomDohUrl'] as String
          : '',
      downloadConnections: _asDownloadConnections(raw['downloadConnections']),
      releaseProxyEnabled: _asBool(raw['releaseProxyEnabled'], fallback: false),
      accelPrivateRepoAccepted:
          _asBool(raw['accelPrivateRepoAccepted'], fallback: false),
      accelScopes: _asAccelScopes(raw['accelScopes']),
      releaseProxyChannels: _asAccelChannels(raw['releaseProxyChannels']),
      releaseProxySelectedId: _asAccelSelectedId(raw['releaseProxySelectedId']),
      releaseProxyConsentVersion:
          _asInt(raw['releaseProxyConsentVersion'], fallback: 0),
      releaseProxyConsentAt: raw['releaseProxyConsentAt'] is String &&
              (raw['releaseProxyConsentAt'] as String).isNotEmpty
          ? raw['releaseProxyConsentAt'] as String
          : null,
      foldersFirst: _asBool(raw['foldersFirst'], fallback: true),
      codeHighlight: _asBool(raw['codeHighlight'], fallback: true),
      tokenScanEnabled: _asBool(raw['tokenScanEnabled'], fallback: true),
      codeFontSize: _clampDouble(
        raw['codeFontSize'],
        fallback: 13,
        min: minCodeFontSize,
        max: maxCodeFontSize,
      ),
      codeWrap: _asBool(raw['codeWrap'], fallback: false),
      codeThemePreset: _asPreset(raw['codeThemePreset']),
      codeColorBackground:
          _asColorInt(raw['codeColorBackground'], fallback: 0xFF1E1E1E),
      codeColorForeground:
          _asColorInt(raw['codeColorForeground'], fallback: 0xFFE6EDF3),
      codeColorKeyword:
          _asColorInt(raw['codeColorKeyword'], fallback: 0xFF569CD6),
      codeColorTypeName:
          _asColorInt(raw['codeColorTypeName'], fallback: 0xFF4EC9B0),
      codeColorString:
          _asColorInt(raw['codeColorString'], fallback: 0xFFCE9178),
      codeColorComment:
          _asColorInt(raw['codeColorComment'], fallback: 0xFF6A9955),
      codeColorNumber:
          _asColorInt(raw['codeColorNumber'], fallback: 0xFFB5CEA8),
      onboardingDone: _asBool(raw['onboardingDone'], fallback: false),
      motionLevel: _motionLevelOf(raw),
      startupSoundEnabled: _asBool(raw['startupSoundEnabled'], fallback: true),
      startupSoundVolume: _asVolume(raw['startupSoundVolume']), // ★ BN-02
      languageCode: _asLocale(raw['languageCode']),
      uiFontId: ogLAllowedUiFontId('${raw['uiFontId'] ?? ''}', customFonts),
      customFonts: customFonts,
      // ★ v13：坏值一律回落保守默认，fromJson 永不抛。
      // ★ 5B P2-5：`updated`（实为按名称倒序）改名 `nameDesc`，旧值迁移。
      tagSort: raw['tagSort'] == 'nameDesc' || raw['tagSort'] == 'updated'
          ? 'nameDesc'
          : 'name',
      // ★ 先判 `is int`：`{20,30,50,100}.contains(30.0)` 在 Dart 里为真
      //   （num 的 == 不区分 int/double），随后 `as int` 会抛
      //   TypeError → 被 load 的上层 catch 吞掉 → **全部设置被重置为默认**。
      tagsPerPage: raw['tagsPerPage'] is int &&
              <int>{20, 30, 50, 100}.contains(raw['tagsPerPage'])
          ? raw['tagsPerPage'] as int
          : 30,
      tagDeleteConfirm: _asBool(raw['tagDeleteConfirm'], fallback: true),
    );
  }

  /// 动效档位解析（0–6：关闭/low/middle/high/xhigh/max/ultra；旧键 `reduceMotion` 为真时视为最小动效）。
  static int _motionLevelOf(Map<dynamic, dynamic> raw) {
    final Object? level = raw['motionLevel'];
    if (level is num) {
      // Infinity/NaN 的 toInt() 会抛 UnsupportedError——那会击穿
      // 「fromJson 永不抛」纪律（一处坏值 = 全部设置丢失）。非有限值回落。
      if (!level.isFinite) {
        return 1;
      }
      final int v = level.toInt();
      // ★ 上限取档位表的最后一档（现为 6）：此前写死 3，于是 4–6 档
      //   存下来读回去会被静默压成 3（设置页能选、实际不生效）。
      return v < 0 ? 0 : (v > motionLevelIds.last ? motionLevelIds.last : v);
    }
    if (_asBool(raw['reduceMotion'], fallback: false)) {
      return 0;
    }
    return 1;
  }

  static bool _asBool(Object? value, {required bool fallback}) =>
      value is bool ? value : fallback;

  static int _asInt(Object? value, {required int fallback}) => value is int
      ? value
      : (value is num && value.isFinite ? value.toInt() : fallback);

  static double _asVolume(Object? value) =>
      _clampDouble(value, fallback: 1.0, min: 0, max: 1);

  /// 解析自定义通道列表（坏条目直接丢弃，绝不抛异常）。
  static List<OgLAccelChannel> _asAccelChannels(Object? value) {
    if (value is! List) {
      return const <OgLAccelChannel>[];
    }
    final List<OgLAccelChannel> result = <OgLAccelChannel>[];
    final Set<String> seen = <String>{};
    for (final Object? item in value) {
      final OgLAccelChannel? channel = OgLAccelChannel.fromJson(item);
      if (channel == null) {
        continue;
      }
      if (seen.add(channel.id)) {
        result.add(channel);
      }
    }
    return result;
  }

  /// 解析加速适用范围：只保留认识的 id；字段缺失（老配置升级）→ 保守默认
  /// （只开既有 4 类，新增 5 类默认关——绝不悄悄替用户打开"经过第三方"的区域）。
  static List<String> _asAccelScopes(Object? value) {
    if (value is! List) {
      return kOgLAccelDefaultScopeIds;
    }
    final List<String> out = <String>[];
    for (final Object? item in value) {
      final OgLAccelScope? scope = OgLAccelScope.fromId('$item');
      if (scope != null && !out.contains(scope.id)) {
        out.add(scope.id);
      }
    }
    // 显式写成空列表 = 用户把每一项都关了，那是合法状态，不回落成全开。
    return out;
  }

  /// 选中的通道 id。v6.4.3 起**没有内置通道**，因此默认是空串
  /// （= 没有选中任何通道 = 不加速），而不是回落到某个"产品默认通道"。
  static String _asAccelSelectedId(Object? value) =>
      value is String ? value : '';

  /// 代码主题预设白名单（与展示层 `code_editor_field.dart` 保持一致）。
  static const List<String> codeThemePresetIds = <String>[
    'theme',
    'high_contrast',
    'soft',
    'custom',
  ];

  /// 动效档位可选值（0–6：关闭 / low / middle / high / xhigh / max / ultra）。
  static const List<int> motionLevelIds = <int>[0, 1, 2, 3, 4, 5, 6];

  static String _asPreset(Object? value) =>
      value is String && codeThemePresetIds.contains(value) ? value : 'theme';

  /// 支持的语言代码白名单（与展示层 `og_l_i18n.dart` 保持一致）。
  ///
  /// 与 [OgLI18n.locales]、语言资源目录及 pubspec 声明保持一致（当前 38 种）。
  /// ★ 必须与 `OgLI18n.locales` 同步维护：白名单缺一种语言，设置页就能
  ///   选中它但存储时被回落成 `zh`（选择即失效，v10.3.0 实际踩坑）。
  static const List<String> languageCodes = <String>[
    'zh',
    'zh_Hant',
    'en',
    'de',
    'fr',
    'ru',
    'ja',
    'ko',
    'es',
    'pt',
    'it',
    'nl',
    'pl',
    'tr',
    'ar',
    'hi',
    'th',
    'vi',
    'id',
    'ms',
    'uk',
    'cs',
    'sv',
    'da',
    'fi',
    'no',
    'hu',
    'ro',
    'he',
    'el',
    // 娱乐语言（与 OgLI18n.locales 同步）。
    'lzh',
    'eo',
    'nyan',
    'pirate',
    'shakespeare',
    'uwu',
    'chuuni',
    'paper',
  ];

  static String _asLocale(Object? value) =>
      value is String && languageCodes.contains(value) ? value : 'zh';

  static int _asColorInt(Object? value, {required int fallback}) {
    if (value is int && value >= 0 && value <= 0xFFFFFFFF) {
      return value;
    }
    if (value is num && value.isFinite) {
      // Infinity/NaN 的 toInt() 会抛（见 _motionLevelOf 处注）——先挡掉。
      final int v = value.toInt();
      if (v >= 0 && v <= 0xFFFFFFFF) {
        return v;
      }
    }
    return fallback;
  }

  static double _clampDouble(
    Object? value, {
    required double fallback,
    required double min,
    required double max,
  }) {
    if (value is! num) {
      return fallback;
    }
    final double v = value.toDouble();
    if (v.isNaN) {
      return fallback;
    }
    return v.clamp(min, max).toDouble();
  }

  /// 明暗模式。
  final OgLThemeMode mode;

  /// 主题种子色 id（映射见展示层 `theme.dart`）。
  final String seedColorId;

  /// 是否跟随系统动态配色（Android 12+ Material You / 桌面平台系统强调色）。
  ///
  /// 开启且系统支持时，[seedColorId] 为品牌色（`github`）的场景下
  /// 整个 ColorScheme 改用系统动态取色；手动选了其它种子色则视为
  /// 用户明确要手动配色，动态色让位。
  final bool dynamicColor;

  /// 全局文字缩放（相对系统字号的额外倍数）。
  final double fontScale;

  /// 界面密度（`comfortable` / `compact`）。
  final String density;

  /// 是否减少动效（无障碍）。
  final bool reduceMotion;

  /// DNS 解析模式（`system` / `custom`）。
  final String dnsMode;

  /// 自定义模式下的内置 DNS 服务器 id。
  final String dnsServerId;

  /// 是否优先 DoH（加密解析）。
  final bool dnsPreferDoh;

  /// 自定义 DNS 服务器 IP（空串 = 未自定义）。
  ///
  /// 与 [dnsServerId] 的关系：`dnsServerId == 'custom'` 时用本字段；
  /// 内置五家（ali/dnspod/114/cloudflare/google）用不到它。
  final String dnsCustomIp;

  /// 自定义 DoH 端点（可选；必须 `https://`，空串 = 用明文 UDP）。
  final String dnsCustomDohUrl;

  /// 下载并发连接数（1 = 单连接走库；>1 = 多连接分片）。
  ///
  /// 由设置页给出，跟随 `enqueue` 传入中枢层；服务端不支持 Range 时
  /// 中枢层会**自动回退**到单连接，不会因为并发调高而下载失败。
  final int downloadConnections;

  /// Release 附件是否走加速通道。
  ///
  /// 默认**关闭**：加速通道属于第三方信任边界，需用户显式开启；
  /// 通道地址属实现细节，**不出现在界面文案中**。
  final bool releaseProxyEnabled;

  /// 用户是否已知情并接受「私有仓库走加速 = 令牌交给第三方代理」。
  ///
  /// ## 语义很关键：true 表示**接受风险**，false 表示**不加速**
  /// 本项目不留「别再问我、但照旧送令牌」这种选项 —— 那等于把一次性的
  /// 知情同意悄悄变成永久授权。用户在弹窗里关掉问询，得到的就是退回
  /// 不加速的默认行为。
  ///
  /// 默认 `false`：私有仓库的 raw 一律不加速（令牌不出设备）。
  final bool accelPrivateRepoAccepted;

  /// **加速适用范围**：哪些资源允许走通道（见 [OgLAccelScope]）。
  ///
  /// 前缀式代理开放的端点有限，"哪些资源加速"写死必然有人用不了；
  /// 所以逐项可关。默认全开 = 与历史行为一致；全关也合法（= 不加速）。
  final List<String> accelScopes;

  /// 用户自定义的加速通道（**不含**内置通道；内置通道是常量）。
  final List<OgLAccelChannel> releaseProxyChannels;

  /// 当前选中的通道 id；空串 = 没有选中（也就没有加速）。
  final String releaseProxySelectedId;

  /// 已同意的协议版本（0 = 从未同意；与 [kOgLAccelConsentVersion] 不一致需重新同意）。
  final int releaseProxyConsentVersion;

  /// 同意时间（ISO8601，作为"已同意"的凭据留痕）。
  final String? releaseProxyConsentAt;

  /// 全部可选通道（**只有用户自建的**；本应用不预置任何通道）。
  List<OgLAccelChannel> get allAccelChannels =>
      List<OgLAccelChannel>.unmodifiable(releaseProxyChannels);

  /// 当前选中的通道；**没有则为 `null`**（没建通道 = 没得选 = 不加速）。
  ///
  /// 此前这里会"回落内置通道"——那是一种隐式选择：用户没选，程序替他选了一个
  /// 开发者自建的代理。现在没有可回落的东西，没有就是没有。
  OgLAccelChannel? get activeAccelChannel {
    for (final OgLAccelChannel channel in allAccelChannels) {
      if (channel.id == releaseProxySelectedId) {
        return channel;
      }
    }
    return null;
  }

  /// 是否已完成当前版本的协议同意。
  bool get accelConsentCurrent =>
      releaseProxyConsentVersion >= kOgLAccelConsentVersion;

  /// 某个适用范围是否开启。
  bool accelScopeEnabled(OgLAccelScope scope) => accelScopes.contains(scope.id);

  /// **按范围**取生效前缀：范围关掉、或总开关/协议/通道任一不满足 → 空列表。
  ///
  /// 这是各调用点唯一的判断入口：调用方只说"我是哪一类资源"，是否加速由这里
  /// 决定（也就只有一处规则，不会两处结论不同）。
  List<String> accelPrefixesFor(OgLAccelScope scope) =>
      accelScopeEnabled(scope) ? activeAccelPrefixes : const <String>[];

  /// 当前生效的加速前缀列表（**至多一项**）；不可用时为空列表。
  ///
  /// 曾经这里返回"按优先级排列的链"并静默降级；现在一个通道就是一个前缀，
  /// 见 `util/download_proxy.dart` 的说明。
  List<String> get activeAccelPrefixes {
    final OgLAccelChannel? channel = activeAccelChannel;
    if (!releaseProxyEnabled || !accelConsentCurrent || channel == null) {
      return const <String>[];
    }
    return ogLAccelPrefixesFor(channel);
  }

  /// 仓库浏览器是否**目录优先**。
  final bool foldersFirst;

  /// 代码查看是否启用语法高亮。
  final bool codeHighlight;

  /// 提交前扫描疑似 Token / 密钥（默认开启，可在设置关闭）。
  final bool tokenScanEnabled;

  /// 代码字号。
  final double codeFontSize;

  /// 代码是否自动换行。
  final bool codeWrap;

  /// 代码高亮主题预设（见 [codeThemePresetIds]）。
  final String codeThemePreset;

  /// 自定义预设：背景色（ARGB）。
  final int codeColorBackground;

  /// 自定义预设：普通文本色。
  final int codeColorForeground;

  /// 自定义预设：关键词色。
  final int codeColorKeyword;

  /// 自定义预设：类型名色。
  final int codeColorTypeName;

  /// 自定义预设：字符串色。
  final int codeColorString;

  /// 自定义预设：注释色。
  final int codeColorComment;

  /// 自定义预设：数字色。
  final int codeColorNumber;

  /// 是否已完成首次引导（含权限说明）。
  final bool onboardingDone;

  /// 界面语言代码（见 [languageCodes]）。
  final String languageCode;

  /// 动效档位：0 最小、1 当前、2 标准、3 增强（详见 `app/motion.dart`）。
  final int motionLevel;

  final bool startupSoundEnabled;

  /// 启动音量（0–1；1.0 = 满音量，0 = 静音；★ v30 BN-02）。
  final double startupSoundVolume;

  /// 界面字体（`system` = 平台默认；内置：ubuntu-mono / 思源宋体；
  /// 其余为用户私有字体的 id）。B2 后新增：外观字体管理。
  final String uiFontId;

  /// 用户添加的私有字体清单。
  final List<OgLCustomFont> customFonts;

  /// 复制并覆盖部分字段。
  /// 标签列表排序（`name` 名称升序 / `nameDesc` 名称倒序；旧 `updated` 迁移）。
  final String tagSort;

  /// 标签列表每页数量。
  final int tagsPerPage;

  /// 删除标签前二次确认。
  final bool tagDeleteConfirm;

  OgLSettings copyWith({
    String? tagSort,
    int? tagsPerPage,
    bool? tagDeleteConfirm,
    OgLThemeMode? mode,
    String? seedColorId,
    double? fontScale,
    String? density,
    bool? reduceMotion,
    String? dnsMode,
    String? dnsServerId,
    String? dnsCustomIp,
    String? dnsCustomDohUrl,
    bool? dnsPreferDoh,
    int? downloadConnections,
    bool? releaseProxyEnabled,
    bool? accelPrivateRepoAccepted,
    List<String>? accelScopes,
    List<OgLAccelChannel>? releaseProxyChannels,
    String? releaseProxySelectedId,
    int? releaseProxyConsentVersion,
    String? releaseProxyConsentAt,
    bool? foldersFirst,
    bool? codeHighlight,
    bool? tokenScanEnabled,
    double? codeFontSize,
    bool? codeWrap,
    String? codeThemePreset,
    int? codeColorBackground,
    int? codeColorForeground,
    int? codeColorKeyword,
    int? codeColorTypeName,
    int? codeColorString,
    int? codeColorComment,
    int? codeColorNumber,
    bool? onboardingDone,
    String? languageCode,
    int? motionLevel,
    bool? startupSoundEnabled,
    double? startupSoundVolume,
    String? uiFontId,
    List<OgLCustomFont>? customFonts,
    bool? dynamicColor,
  }) =>
      OgLSettings(
        mode: mode ?? this.mode,
        seedColorId: seedColorId ?? this.seedColorId,
        dynamicColor: dynamicColor ?? this.dynamicColor,
        fontScale: fontScale ?? this.fontScale,
        density: density ?? this.density,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        dnsMode: dnsMode ?? this.dnsMode,
        dnsServerId: dnsServerId ?? this.dnsServerId,
        dnsCustomIp: dnsCustomIp ?? this.dnsCustomIp,
        dnsCustomDohUrl: dnsCustomDohUrl ?? this.dnsCustomDohUrl,
        dnsPreferDoh: dnsPreferDoh ?? this.dnsPreferDoh,
        downloadConnections: downloadConnections ?? this.downloadConnections,
        releaseProxyEnabled: releaseProxyEnabled ?? this.releaseProxyEnabled,
        accelPrivateRepoAccepted:
            accelPrivateRepoAccepted ?? this.accelPrivateRepoAccepted,
        accelScopes: accelScopes ?? this.accelScopes,
        releaseProxyChannels: releaseProxyChannels ?? this.releaseProxyChannels,
        releaseProxySelectedId:
            releaseProxySelectedId ?? this.releaseProxySelectedId,
        releaseProxyConsentVersion:
            releaseProxyConsentVersion ?? this.releaseProxyConsentVersion,
        releaseProxyConsentAt:
            releaseProxyConsentAt ?? this.releaseProxyConsentAt,
        foldersFirst: foldersFirst ?? this.foldersFirst,
        codeHighlight: codeHighlight ?? this.codeHighlight,
        tokenScanEnabled: tokenScanEnabled ?? this.tokenScanEnabled,
        codeFontSize: codeFontSize ?? this.codeFontSize,
        codeWrap: codeWrap ?? this.codeWrap,
        codeThemePreset: codeThemePreset ?? this.codeThemePreset,
        codeColorBackground: codeColorBackground ?? this.codeColorBackground,
        codeColorForeground: codeColorForeground ?? this.codeColorForeground,
        codeColorKeyword: codeColorKeyword ?? this.codeColorKeyword,
        codeColorTypeName: codeColorTypeName ?? this.codeColorTypeName,
        codeColorString: codeColorString ?? this.codeColorString,
        codeColorComment: codeColorComment ?? this.codeColorComment,
        codeColorNumber: codeColorNumber ?? this.codeColorNumber,
        onboardingDone: onboardingDone ?? this.onboardingDone,
        languageCode: languageCode ?? this.languageCode,
        // 夹紧：`copyWith` 曾被用作越界入口，而 `of()` 对越界静默回落 0 档，
        // 两处策略相反。统一在此夹紧，保证写入内存的值永远合法。
        motionLevel: (motionLevel ?? this.motionLevel)
            .clamp(motionLevelIds.first, motionLevelIds.last)
            .toInt(),
        startupSoundEnabled: startupSoundEnabled ?? this.startupSoundEnabled,
        startupSoundVolume: startupSoundVolume ?? this.startupSoundVolume,
        tagSort: tagSort ?? this.tagSort,
        tagsPerPage: tagsPerPage ?? this.tagsPerPage,
        tagDeleteConfirm: tagDeleteConfirm ?? this.tagDeleteConfirm,
        uiFontId: uiFontId ?? this.uiFontId,
        customFonts: customFonts ?? this.customFonts,
      );

  /// 序列化。
  Map<String, Object?> toJson() => <String, Object?>{
        'mode': mode.name,
        'seedColorId': seedColorId,
        'dynamicColor': dynamicColor,
        'fontScale': fontScale,
        'density': density,
        'reduceMotion': reduceMotion,
        'dnsMode': dnsMode,
        'dnsServerId': dnsServerId,
        'dnsPreferDoh': dnsPreferDoh,
        'dnsCustomIp': dnsCustomIp,
        'dnsCustomDohUrl': dnsCustomDohUrl,
        'downloadConnections': downloadConnections,
        'releaseProxyEnabled': releaseProxyEnabled,
        'accelPrivateRepoAccepted': accelPrivateRepoAccepted,
        'accelScopes': accelScopes,
        'releaseProxyChannels': <Object?>[
          for (final OgLAccelChannel channel in releaseProxyChannels)
            channel.toJson(),
        ],
        'releaseProxySelectedId': releaseProxySelectedId,
        'releaseProxyConsentVersion': releaseProxyConsentVersion,
        if (releaseProxyConsentAt != null)
          'releaseProxyConsentAt': releaseProxyConsentAt,
        'foldersFirst': foldersFirst,
        'codeHighlight': codeHighlight,
        'tokenScanEnabled': tokenScanEnabled,
        'codeFontSize': codeFontSize,
        'codeWrap': codeWrap,
        'codeThemePreset': codeThemePreset,
        'codeColorBackground': codeColorBackground,
        'codeColorForeground': codeColorForeground,
        'codeColorKeyword': codeColorKeyword,
        'codeColorTypeName': codeColorTypeName,
        'codeColorString': codeColorString,
        'codeColorComment': codeColorComment,
        'codeColorNumber': codeColorNumber,
        'onboardingDone': onboardingDone,
        'motionLevel': motionLevel,
        'startupSoundEnabled': startupSoundEnabled,
        'startupSoundVolume': startupSoundVolume,
        'languageCode': languageCode,
        'uiFontId': uiFontId,
        'customFonts': <Object?>[
          for (final OgLCustomFont font in customFonts) font.toJson(),
        ],
        'tagSort': tagSort,
        'tagsPerPage': tagsPerPage,
        'tagDeleteConfirm': tagDeleteConfirm,
      };

  /// 编码为 JSON 文本。
  String encode() => jsonEncode(toJson());
}

/// 设置持久化接口（由表面桥用底座 KV 实现；展示层不直接依赖底座）。
abstract class OgLSettingsPersistence {
  /// 读取原始 JSON（无记录返回 `null`）。
  Future<String?> read();

  /// 写入原始 JSON。
  Future<void> write(String raw);

  /// 清空。
  Future<void> clear();
}

/// 内存实现（测试 / 纯内存模式）。
class OgLInMemorySettingsPersistence implements OgLSettingsPersistence {
  /// 创建。
  OgLInMemorySettingsPersistence([this._raw]);

  String? _raw;

  @override
  Future<String?> read() async => _raw;

  @override
  Future<void> write(String raw) async {
    _raw = raw;
  }

  @override
  Future<void> clear() async {
    _raw = null;
  }
}

/// 设置控制器（UI 唯一读取设置的入口）。
class OgLSettingsController extends ChangeNotifier {
  /// 创建控制器。
  OgLSettingsController({OgLSettingsPersistence? persistence})
      : _persistence = persistence ?? OgLInMemorySettingsPersistence();

  /// 存储键（由表面桥绑定到底座 KV）。
  static const String storageKey = 'ogl.settings';

  final OgLSettingsPersistence _persistence;

  OgLSettings _settings = OgLSettings.defaults;
  String? _lastError;
  bool _loaded = false;

  /// `load()` 在途（UI 门控只看它；不可用 `!isLoaded`，见 [loadPending]）。
  bool _loading = false;

  /// 最近一次 `load()` 失败（此时显示的可能是回落后的默认值）。
  bool _loadFailed = false;

  /// 从未成功加载且加载未完成（在途/失败）→ `apply()` 禁止整量写盘。
  bool _loadIncomplete = false;

  /// load 世代号：每次 load 自增；迟到的 load 若发现自己不是最新一代，
  /// 不得覆盖内存（防 apply 先落、load 后到把新值冲回旧值）。
  int _loadGen = 0;

  /// 当前设置。
  OgLSettings get settings => _settings;

  /// 最近一次加载 / 保存错误（**不吞**，UI 可提示）。
  String? get lastError => _lastError;

  /// 是否已完成一次加载。
  bool get isLoaded => _loaded;

  /// 是否有一次 `load()` 在途（UI 门控：`loadPending && !isLoaded` → 占位）。
  bool get loadPending => _loading;

  /// 最近一次 `load()` 是否失败（此时显示的是回落后的默认值）。
  bool get loadFailed => _loadFailed;

  /// UI 已消费一次错误后清零（弹过一次 SnackBar 后调用，避免反复弹同一条）。
  ///
  /// **不是**「下一次错误前不要再弹」——而是「这次已经告诉过用户了」。
  void clearLastError() {
    if (_lastError == null) {
      return;
    }
    _lastError = null;
    notifyListeners();
  }

  /// 加载（**永不抛**：坏数据回落默认并记录原因）。
  ///
  /// **首次启动**（尚无持久化数据）跟随系统语言：系统语言受支持就用它，
  /// 否则回落 `zh`。已有配置则一律尊重用户选择，不再被系统语言改写。
  Future<void> load() async {
    // 世代号：load 期间用户可能已 apply（迟到的 load 不得用旧快照覆盖内存）。
    final int gen = ++_loadGen;
    _loading = true; // UI 门控只看它（见 [loadPending]）
    _loadIncomplete = true;
    notifyListeners();
    try {
      final String? raw = await _persistence.read();
      if (gen != _loadGen) {
        return; // 期间又来了一次 load/apply，本次结果作废。
      }
      if (raw == null) {
        _settings = OgLSettings.defaults
            .copyWith(languageCode: ogLDetectDeviceLocale());
      } else {
        _settings = OgLSettings.fromJson(jsonDecode(raw));
      }
      _lastError = null;
      // ★ v29 2批A A2：`_loaded` 只在"仍是当前世代且成功"时置位（旧写法在
      //   finally 里无条件置真 → 被世代守卫丢掉的 load 也声称"已加载"）。
      _loaded = true;
      _loadFailed = false;
      _loadIncomplete = false;
    } catch (error) {
      if (gen != _loadGen) {
        return;
      }
      // ★ 已成功加载过再失败：保留内存真值（不用 defaults 顶掉用户改动）。
      if (!_loaded) {
        _settings = OgLSettings.defaults;
      }
      _loadFailed = true;
      _loadIncomplete = true;
      _lastError = OgLI18n.instance.t('settings', 'errorLoad',
          args: <String, String>{'error': ogLUserError(error)});
    } finally {
      // 只有"我仍是当前世代"才允许改可见状态（含在途标志）。
      if (gen == _loadGen) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// 写链尾：把并发的 `apply()` 串行化（否则先发后至的旧快照会反过来
  /// 覆盖磁盘上的新值——快速连拨两个开关即可静默丢失改动）。
  Future<void> _writeChain = Future<void>.value();

  /// 应用一份新设置（改内存并通知 → 串行写盘；失败保留内存新值并记录，绝不静默）。
  Future<void> apply(OgLSettings next) async {
    // ★ 世代递增：load 的 read 在途期间用户 apply 了新值——迟到的 load
    //   快照（旧数据）不得覆盖内存里更新的设置（否则改动被静默回退、
    //   下一次 apply 再把旧值写盘，永久丢失）。
    _loadGen++;
    // 世代已推进 → 在途的 load 会早退（不再清标志），这里代为收尾：
    // 否则 `loadPending` 永远为真（设置页骨架常驻）。
    if (_loading) {
      _loading = false;
    }
    // ★ 2批A P2-5：公开通道也归一化（非法值不得进内存/磁盘）。
    final OgLSettings normalized;
    try {
      normalized = OgLSettings.fromJson(next.toJson());
    } catch (_) {
      _settings = next;
      notifyListeners();
      return;
    }
    final Map<String, Object?> before = _settings.toJson();
    _settings = normalized;
    notifyListeners();
    // ★ 架构升级 v2：设置变化事件（订阅者按 changedKeys 精准响应，避免整页重建）。
    final Map<String, Object?> after = normalized.toJson();
    final List<String> changedKeys = <String>[
      for (final String k in after.keys)
        if ('${before[k]}' != '${after[k]}') k,
    ];
    if (changedKeys.isNotEmpty) {
      OgLDomainBus.emit(OgLDomainEvents.settingsChanged, <String, Object?>{
        'changedKeys': changedKeys,
      });
    }
    // ★ 写序串行：每次 apply 排在上一次写完之后，且**写的是入队时捕获的
    //   快照**（调用顺序即落盘顺序，先写更慢也不会倒挂）。
    final Future<void> prev = _writeChain;
    late final Future<void> current;
    current = prev.then((_) async {
      // ★ v29 2批A A3：**未成功加载前禁止整量写盘** —— 磁盘上的原始设置
      //   还没被读出来（load 失败 / 在途）时把 `defaults + 本次改动` 整份
      //   写回去会永久覆盖用户偏好（"就关了个动效，主题/语言/字体全被重置
      //   了"）。这时只保留内存的乐观更新，磁盘等一次成功的 `load()`。
      if (_loadIncomplete) {
        return;
      }
      try {
        await _persistence.write(normalized.encode());
        // 保存结果改变 UI 可见状态（错误横幅），必须通知——否则横幅双向
        // 滞留：失败时横幅不出现，恢复成功后旧横幅不消失。
        if (_lastError != null) {
          _lastError = null;
          notifyListeners();
        }
      } catch (error) {
        _lastError = OgLI18n.instance.t('settings', 'errorSave',
            args: <String, String>{'error': ogLUserError(error)});
        notifyListeners();
      }
    });
    _writeChain = current;
    await current;
  }

  /// 便捷：切换明暗。
  Future<void> setMode(OgLThemeMode mode) =>
      apply(_settings.copyWith(mode: mode));

  /// 便捷：设置标签排序（`name` / `nameDesc`，非法值回落 `name`）。
  Future<void> setTagSort(String sort) => apply(
      _settings.copyWith(tagSort: sort == 'nameDesc' ? 'nameDesc' : 'name'));

  /// 每页标签数白名单（与 fromJson 的容错口径一致，非法值回落默认 30）。
  static const List<int> tagsPerPageChoices = <int>[20, 30, 50, 100];

  Future<void> setTagsPerPage(int count) => apply(
        _settings.copyWith(
          tagsPerPage: tagsPerPageChoices.contains(count) ? count : 30,
        ),
      );

  /// 删除确认可显式置 false（copyWith 的 `??` 写不了 false）——
  /// 用完整 JSON 重建，保持 fromJson 的容错语义。
  Future<void> setTagDeleteConfirm(bool enabled) =>
      apply(_settings.copyWith(tagDeleteConfirm: enabled));

  Future<void> setDnsMode(String mode) => apply(
      _settings.copyWith(dnsMode: mode == 'custom' ? 'custom' : 'system'));

  /// 便捷：设置自定义模式下的内置 DNS。
  Future<void> setDnsServer(String serverId) =>
      apply(_settings.copyWith(dnsServerId: serverId));

  /// 便捷：设置 DoH 优先。
  Future<void> setDnsPreferDoh(bool enabled) =>
      apply(_settings.copyWith(dnsPreferDoh: enabled));

  /// 便捷：设置自定义 DNS 服务器 IP（空串 = 取消自定义）。
  ///
  /// 切换 id 到 `custom`：设置了 IP 即视为用户想用自定义解析器。
  Future<void> setDnsCustomIp(String ip) {
    final String trimmed = ip.trim();
    // ★ 清空 IP = 取消自定义：此前把 dnsServerId 留在 'custom'，底座在
    //   「custom 但无 IP」时拒绝本次选择并沿用上一条自定义服务器 →
    //   界面显示"已取消/空 IP"，实际仍在用旧的自定义解析器。
    final String serverId = trimmed.isEmpty
        ? (_settings.dnsServerId == 'custom'
            ? OgLSettings.defaults.dnsServerId
            : _settings.dnsServerId)
        : 'custom';
    return apply(
      _settings.copyWith(dnsCustomIp: trimmed, dnsServerId: serverId),
    );
  }

  /// 便捷：设置自定义 DoH 端点（空串 = 只用明文 UDP）。
  Future<void> setDnsCustomDohUrl(String url) =>
      apply(_settings.copyWith(dnsCustomDohUrl: url.trim()));

  /// 便捷：Release 附件是否走加速通道（总开关）。
  Future<void> setReleaseProxyEnabled(bool enabled) =>
      apply(_settings.copyWith(releaseProxyEnabled: enabled));

  /// 便捷：选择生效的加速通道。
  Future<void> setReleaseProxySelected(String channelId) =>
      apply(_settings.copyWith(releaseProxySelectedId: channelId));

  /// 便捷：开关某个加速适用范围。
  Future<void> setAccelScope(OgLAccelScope scope, bool enabled) {
    final List<String> next = <String>[
      for (final String id in _settings.accelScopes)
        if (id != scope.id) id,
    ];
    if (enabled && !next.contains(scope.id)) {
      next.add(scope.id);
    }
    // 保持枚举顺序，落盘可读、diff 稳定。
    next.sort((String a, String b) => OgLAccelScope.values
        .indexWhere((OgLAccelScope s) => s.id == a)
        .compareTo(
            OgLAccelScope.values.indexWhere((OgLAccelScope s) => s.id == b)));
    return apply(_settings.copyWith(accelScopes: next));
  }

  /// 便捷：私有仓库是否允许走加速（**知情接受**才置 true）。
  Future<void> setAccelPrivateRepoAccepted(bool on) =>
      apply(_settings.copyWith(accelPrivateRepoAccepted: on));

  /// 便捷：新增/更新一个自定义加速通道。
  Future<void> upsertAccelChannel(OgLAccelChannel channel) {
    final List<OgLAccelChannel> next = <OgLAccelChannel>[
      for (final OgLAccelChannel item in _settings.releaseProxyChannels)
        if (item.id != channel.id) item,
      channel,
    ];
    return apply(_settings.copyWith(releaseProxyChannels: next));
  }

  /// 便捷：删除一个自定义加速通道（内置通道不可删）。
  Future<void> removeAccelChannel(String channelId) {
    final List<OgLAccelChannel> next = <OgLAccelChannel>[
      for (final OgLAccelChannel item in _settings.releaseProxyChannels)
        if (item.id != channelId) item,
    ];
    // 删掉的正是当前选中项 → 选中清空（**不回落到别的通道**：那等于替用户
    // 换了个代理，而用户可能并不接受那一个）。
    final bool needClear = _settings.releaseProxySelectedId == channelId;
    return apply(_settings.copyWith(
      releaseProxyChannels: next,
      releaseProxySelectedId: needClear ? '' : _settings.releaseProxySelectedId,
    ));
  }

  /// 便捷：记录"已同意当前版本协议"（写入时间作为凭据）。
  Future<void> acceptAccelConsent() => apply(_settings.copyWith(
        releaseProxyConsentVersion: kOgLAccelConsentVersion,
        releaseProxyConsentAt: DateTime.now().toIso8601String(),
      ));

  /// 便捷：设置主题色。
  Future<void> setSeedColor(String id) =>
      apply(_settings.copyWith(seedColorId: id));

  /// 便捷：开/关跟随系统动态配色（MD3 Material You）。
  Future<void> setDynamicColor(bool enabled) =>
      apply(_settings.copyWith(dynamicColor: enabled));

  /// 便捷：设置全局文字缩放。
  Future<void> setFontScale(double scale) => apply(_settings.copyWith(
        fontScale: scale
            .clamp(
              OgLSettings.minFontScale,
              OgLSettings.maxFontScale,
            )
            .toDouble(),
      ));

  /// 便捷：设置界面密度（`comfortable` / `compact`）。
  Future<void> setDensity(String density) => apply(
        _settings.copyWith(
          density: density == 'compact' ? 'compact' : 'comfortable',
        ),
      );

  /// 便捷：设置减少动效。
  Future<void> setReduceMotion(bool enabled) =>
      apply(_settings.copyWith(reduceMotion: enabled));

  /// 便捷：设置启动音量（0–1，越界夹紧；★ v30 BN-02）。
  Future<void> setStartupSoundVolume(double volume) => apply(
      _settings.copyWith(startupSoundVolume: OgLSettings._asVolume(volume)));

  /// 便捷：设置全局动效档位（越界夹紧到 0–6）。
  /// 切换界面字体（★ v30 ST-08：白名单校验，悬空 id 回落 `system`）。
  Future<void> setUiFont(String fontId) => apply(_settings.copyWith(
        uiFontId: ogLAllowedUiFontId(fontId, _settings.customFonts),
      ));

  /// 保存 / 更新一条私有字体。
  Future<void> upsertCustomFont(OgLCustomFont font) {
    final List<OgLCustomFont> next = <OgLCustomFont>[
      for (final OgLCustomFont item in _settings.customFonts)
        if (item.id != font.id) item,
      font,
    ];
    return apply(_settings.copyWith(customFonts: next));
  }

  /// 删除一条私有字体；若正是当前使用则回落系统字体。
  Future<void> removeCustomFont(String fontId) {
    final List<OgLCustomFont> next = <OgLCustomFont>[
      for (final OgLCustomFont item in _settings.customFonts)
        if (item.id != fontId) item,
    ];
    return apply(_settings.copyWith(
      customFonts: next,
      // 只在删的正是当前使用字体时回落 system；否则保持不变。
      uiFontId: _settings.uiFontId == fontId ? 'system' : null,
    ));
  }

  Future<void> setMotionLevel(int level) => apply(
        _settings.copyWith(
          // ★ 同上：按档位表末档夹紧（写死 3 会让 high 以上选不上去）。
          //   注意控制器在另一个类里，需带类名访问 OgLSettings 的静态表。
          motionLevel: level < 0
              ? 0
              : (level > OgLSettings.motionLevelIds.last
                  ? OgLSettings.motionLevelIds.last
                  : level),
        ),
      );

  /// 便捷：设置目录优先。
  Future<void> setFoldersFirst(bool enabled) =>
      apply(_settings.copyWith(foldersFirst: enabled));

  /// 便捷：设置代码高亮。
  Future<void> setCodeHighlight(bool enabled) =>
      apply(_settings.copyWith(codeHighlight: enabled));

  /// 便捷：设置提交前 Token 检测（默认开启）。
  Future<void> setTokenScanEnabled(bool enabled) =>
      apply(_settings.copyWith(tokenScanEnabled: enabled));

  /// 便捷：设置代码字号。
  Future<void> setCodeFontSize(double size) => apply(_settings.copyWith(
        codeFontSize: size
            .clamp(
              OgLSettings.minCodeFontSize,
              OgLSettings.maxCodeFontSize,
            )
            .toDouble(),
      ));

  /// 便捷：设置代码自动换行。
  Future<void> setCodeWrap(bool enabled) =>
      apply(_settings.copyWith(codeWrap: enabled));

  /// 便捷：设置代码高亮预设。
  Future<void> setCodeThemePreset(String preset) => apply(
        _settings.copyWith(
          codeThemePreset: OgLSettings.codeThemePresetIds.contains(preset)
              ? preset
              : 'theme',
        ),
      );

  /// 便捷：设置自定义预设的某一颜色。
  ///
  /// [field] 取 `background` / `foreground` / `keyword` / `typeName` /
  /// `string` / `comment` / `number`；未知字段忽略（不抛）。
  Future<void> setCodeColor(String field, int argb) async {
    switch (field) {
      case 'background':
        await apply(_settings.copyWith(codeColorBackground: argb));
        break;
      case 'foreground':
        await apply(_settings.copyWith(codeColorForeground: argb));
        break;
      case 'keyword':
        await apply(_settings.copyWith(codeColorKeyword: argb));
        break;
      case 'typeName':
        await apply(_settings.copyWith(codeColorTypeName: argb));
        break;
      case 'string':
        await apply(_settings.copyWith(codeColorString: argb));
        break;
      case 'comment':
        await apply(_settings.copyWith(codeColorComment: argb));
        break;
      case 'number':
        await apply(_settings.copyWith(codeColorNumber: argb));
        break;
      default:
        break;
    }
  }

  /// 便捷：标记首次引导已完成。
  Future<void> setOnboardingDone(bool done) =>
      apply(_settings.copyWith(onboardingDone: done));

  /// 便捷：设置下载并发连接数（非法档位回落默认）。
  Future<void> setDownloadConnections(int value) => apply(
        _settings.copyWith(
          downloadConnections:
              OgLSettings.downloadConnectionChoices.contains(value)
                  ? value
                  : OgLSettings.kOgLDefaultDownloadConnections,
        ),
      );

  /// 便捷：设置界面语言（非法代码回落 `zh`）。
  Future<void> setLanguage(String code) => apply(
        _settings.copyWith(
          languageCode: OgLSettings.languageCodes.contains(code) ? code : 'zh',
        ),
      );

  /// 重置为默认（并清空持久化）。
  Future<void> reset() async {
    // ★ 4批C P0：重置只回滚「可重置域」——引导完成标记、自建加速通道与
    //   同意记录、私有字体清单、界面语言都属用户数据，清掉等于静默丢数据。
    final OgLSettings keep = _settings;
    await apply(OgLSettings.defaults.copyWith(
      onboardingDone: keep.onboardingDone,
      languageCode: keep.languageCode,
      customFonts: keep.customFonts,
      releaseProxyChannels: keep.releaseProxyChannels,
      releaseProxySelectedId: keep.releaseProxySelectedId,
      releaseProxyConsentVersion: keep.releaseProxyConsentVersion,
      releaseProxyConsentAt: keep.releaseProxyConsentAt,
      accelPrivateRepoAccepted: keep.accelPrivateRepoAccepted,
    ));
    // ★ 8D P1-7：apply 已把「默认值 + 保留字段」落盘；此处再 clear() 会把
    //   刚写的持久化删掉，重启后引导标记 / 语言 / 字体 / 加速通道全丢。
    await _writeChain;
  }
}

/// 解析用户私有字体清单；坏条目丢弃（永不抛）。
List<OgLCustomFont> _customFontsOf(Object? raw) {
  if (raw is! List) {
    return const <OgLCustomFont>[];
  }
  final List<OgLCustomFont> out = <OgLCustomFont>[];
  final Set<String> seen = <String>{}; // ★ ST-09：同 id 只保留先出现的那条
  for (final Object? item in raw) {
    if (item is Map) {
      try {
        final OgLCustomFont? font =
            OgLCustomFont.fromJson(Map<String, dynamic>.from(item));
        if (font != null && seen.add(font.id)) {
          out.add(font);
        }
      } catch (_) {
        // 单条坏字体数据不影响其余设置。
      }
    }
  }
  return out;
}

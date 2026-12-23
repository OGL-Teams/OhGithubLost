/// L3 展示级 · 轻量国际化（i18n）。
///
/// ## 设计要点
/// 1. **JSON 分片、按页面组织**：`assets/i18n/<locale>/<page>.json`
///    （page = `common` / `shell` / `settings` / `repo` / `login`…）。
///    要改某个页面的文案，只动那一个文件即可，不用翻一个巨型翻译表。
/// 2. **英文基线 + 就近兜底**：缺失键依次回落「当前语言 → 英文 → 键名」，
///    绝不因为漏翻而显示空白。
/// 3. **中文语境保留英文术语**：`issue` / `release` / `action` / `pr` 等
///    在 `zh` 分片里**原样保留英文**（按产品要求）。
/// 4. 不引入 `intl`：本需求只需"查表替换"，无需复数/日期本地化
///    （日期由 GitHub 原样返回，系统组件文案由 `flutter_localizations` 负责）。
library;

import 'dart:convert';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 一个可选语言。
@immutable
class OgLLocale {
  /// 创建语言项。
  const OgLLocale(this.code, this.label);

  /// 语言代码（同时是目录名）。
  final String code;

  /// 原生展示名（下拉框里显示）。
  final String label;
}

/// 系统语言 → 受支持的界面语言代码（**首次启动**用；不认识就回落 `zh`）。
///
/// 按设备语言匹配支持的语言；未识别语言统一回落简体中文。
String ogLDetectDeviceLocale() {
  // 别名归一：CLDR/Android 常见写法与我们的代码表不一致。
  const Map<String, String> aliases = <String, String>{
    'nb': 'no',
    'nn': 'no',
    'iw': 'he',
    'in': 'id',
    'ji': 'yi',
    'pt_BR': 'pt',
  };
  const Set<String> supported = <String>{
    'zh',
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
  };
  // 顺序遍历设备语言列表（首选不支持下看下一个），而不是只看首选。
  for (final Locale locale in PlatformDispatcher.instance.locales) {
    String language = locale.languageCode.toLowerCase();
    language = aliases[language] ?? language;
    if (!supported.contains(language)) {
      continue;
    }
    // 中文细分：繁体（Hant 脚本，或 TW/HK/MO 地区）回落繁中，其余简中。
    if (language == 'zh') {
      final String script = (locale.scriptCode ?? '').toLowerCase();
      final String country = (locale.countryCode ?? '').toUpperCase();
      const Set<String> hantRegions = <String>{'TW', 'HK', 'MO'};
      return (script == 'hant' || hantRegions.contains(country))
          ? 'zh_Hant'
          : 'zh';
    }
    return language;
  }
  return 'zh';
}

/// i18n 内核（全局单例；仅展示层使用）。
class OgLI18n extends ChangeNotifier {
  OgLI18n._();

  /// 全局实例。
  static final OgLI18n instance = OgLI18n._();

  /// 基线语言（任何缺失键的最终兜底）。
  static const String baseLocale = 'en';

  /// 全部可选语言（30 种常规 + 8 种娱乐语言 = 38 种）。
  ///
  /// 简中／繁中／英／德／法／俄为长期维护语言；其余 24 种在重要版本由
  /// 子代理按 andrew-translate skill 分片级精译补全，全部键为真译文。
  /// 末尾 8 种为娱乐语言（文言汉字 / 世界语 / 猫娘语 / 海盗语 / 莎翁英语 /
  /// 萌语 / 中二病语 / 纸片语），其中中文系/英文系风格由对应基线生成，世界语为机翻。
  /// 加回语种的前提始终是**全部键都是真译文**，而不是复制英文占位：
  /// 键集合由 `tool/i18n_scan.py --check` 强制与 `zh` 一致，
  /// 逐分片译文由 `tool/i18n_shard_check.py` 校验占位符与顺序。
  static const List<OgLLocale> locales = <OgLLocale>[
    OgLLocale('zh', '简体中文'),
    OgLLocale('zh_Hant', '繁體中文'),
    OgLLocale('en', 'English'),
    OgLLocale('de', 'Deutsch'),
    OgLLocale('fr', 'Français'),
    OgLLocale('ru', 'Русский'),
    OgLLocale('ja', '日本語'),
    OgLLocale('ko', '한국어'),
    OgLLocale('es', 'Español'),
    OgLLocale('pt', 'Português'),
    OgLLocale('it', 'Italiano'),
    OgLLocale('nl', 'Nederlands'),
    OgLLocale('pl', 'Polski'),
    OgLLocale('tr', 'Türkçe'),
    OgLLocale('ar', 'العربية'),
    OgLLocale('hi', 'हिन्दी'),
    OgLLocale('th', 'ไทย'),
    OgLLocale('vi', 'Tiếng Việt'),
    OgLLocale('id', 'Bahasa Indonesia'),
    OgLLocale('ms', 'Bahasa Melayu'),
    OgLLocale('uk', 'Українська'),
    OgLLocale('cs', 'Čeština'),
    OgLLocale('sv', 'Svenska'),
    OgLLocale('da', 'Dansk'),
    OgLLocale('fi', 'Suomi'),
    OgLLocale('no', 'Norsk'),
    OgLLocale('hu', 'Magyar'),
    OgLLocale('ro', 'Română'),
    OgLLocale('he', 'עברית'),
    OgLLocale('el', 'Ελληνικά'),
    // ── 娱乐语言（8 种；只做风格化/机翻，不替代正式译文）──────────────
    OgLLocale('lzh', '文言汉字'),
    OgLLocale('eo', 'Esperanto'),
    OgLLocale('nyan', '猫娘语'),
    OgLLocale('pirate', 'Pirate Speak'),
    OgLLocale('shakespeare', 'Shakespearean English'),
    OgLLocale('uwu', 'UwU Speak'),
    OgLLocale('chuuni', '中二病语'),
    OgLLocale('paper', '纸片语'),
  ];

  /// 需要加载的页面分片（新增页面时在这里补一项即可）。
  static const List<String> pages = <String>[
    'about_page',
    'repo_insights_page',
    'action_log_page',
    'action_run_page',
    'code_editor_page',
    'commit_page',
    'common',
    'dashboard_page',
    'download_manager_page',
    'drafts_page',
    'github_notifications_page',
    'gist_detail_page',
    'gists_page',
    'issue_page',
    'login',
    'new_gist_page',
    'new_issue_page',
    'new_release_page',
    'new_repo_page',
    'notifications_page',
    'onboarding',
    'profile_page',
    'pull_page',
    'release_detail_page',
    'repo',
    'repo_tags',
    'search_page',
    'settings',
    'shell',
    'user_page',
    'workflow_dispatch_page',
  ];

  String _locale = 'zh';
  // locale → page → key → value
  final Map<String, Map<String, Map<String, String>>> _data =
      <String, Map<String, Map<String, String>>>{};

  /// 当前语言代码。
  String get locale => _locale;

  /// 当前语言的展示名。
  String get localeLabel {
    for (final OgLLocale item in locales) {
      if (item.code == _locale) {
        return item.label;
      }
    }
    return _locale;
  }

  /// 加载某语言的全部页面分片（同时确保英文基线已加载）。
  ///
  /// **永不抛**：单个分片读取失败只记录，不阻断应用（缺键会兜底到英文）。
  Future<void> load(String code) async {
    final String target = _isSupported(code) ? code : 'zh';
    // ★ 代际：快速连点两个语言时两次 load 并行，后完成的未必是后点的。
    //   只让最新一次调用落地，避免最终语言与用户最后的选择不一致。
    final int mine = ++_loadSeq;
    // 基线与目标语言互不依赖，可同时读取；两者都到齐后兜底链才成立。
    await Future.wait(<Future<void>>[
      if (!_data.containsKey(baseLocale)) _loadLocale(baseLocale),
      if (!_data.containsKey(target)) _loadLocale(target),
    ]);
    if (mine != _loadSeq) {
      return;
    }
    if (_locale != target) {
      _locale = target;
      notifyListeners();
    }
  }

  /// `load()` 的代际计数（见 [load] 的说明）。
  int _loadSeq = 0;

  bool _isSupported(String code) {
    for (final OgLLocale item in locales) {
      if (item.code == code) {
        return true;
      }
    }
    return false;
  }

  Future<void> _loadLocale(String code) async {
    // ★ 分片必须**并发**读取，不能顺序 await。
    //
    // 每个分片是一次独立的资源请求（Web 上就是一次 HTTP 取回）。20 余个分片
    // 顺序读取意味着 20 余次往返：桌面宽带下约 1~2 秒，移动网络下可达十几秒，
    // 期间界面停在启动画面。并发读取后总耗时接近单次往返。
    final List<Map<String, String>> results = await Future.wait(
      pages.map((String page) => _loadPage(code, page)),
    );
    final Map<String, Map<String, String>> pagesData =
        <String, Map<String, String>>{};
    for (int i = 0; i < pages.length; i++) {
      pagesData[pages[i]] = results[i];
    }
    _data[code] = pagesData;
  }

  Future<Map<String, String>> _loadPage(String code, String page) async {
    try {
      final String raw = await rootBundle.loadString(
        'assets/i18n/$code/$page.json',
      );
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const <String, String>{};
      }
      return <String, String>{
        for (final MapEntry<Object?, Object?> e in decoded.entries)
          '${e.key}': '${e.value}',
      };
    } catch (_) {
      // 分片缺失 / 解析失败：返回空表，交给兜底链（英文 → 键名）。
      return const <String, String>{};
    }
  }

  /// 取文案：`t('shell', 'home')`；需要插值用 `t('repo', 'deleted', args: {'path': p})`。
  ///
  /// 兜底顺序：当前语言 → 英文基线 → 键名（**绝不返回空串**）。
  ///
  /// 占位符：文案里写 `{path}`，调用时传 `args: {'path': ...}`；
  /// 缺参时**保留原样**（`{path}`）而不是抛异常——UI 不该因为缺一个参数就崩。
  String t(String page, String key, {Map<String, String>? args}) {
    final String raw = _raw(page, key);
    if (args == null || args.isEmpty) {
      return raw;
    }
    // 单次扫描替换：顺序 replaceAll 会让先插入的值（如仓库名 `{path}`）
    // 在后续实参替换时被二次替换。占位符与值都不含 `{}`，一次扫完更安全。
    return raw.replaceAllMapped(
      RegExp(r'\{(\w+)\}'),
      (Match m) {
        final String? v = args[m.group(1)!];
        if (v == null) {
          return m.group(0)!; // 缺参保留原样
        }
        // B8-A-04：插值来自外部数据（文件名 / 用户名 / 路径…），过滤
        // 控制字符 —— 分片文案中的换行占位是排版设计，外部值里的
        // \n / \t / \u0000 只会破坏布局或被用于伪造多行提示。
        return v.replaceAll(_controlChars, '');
      },
    );
  }

  /// 控制字符正则：**必须**是静态常量——写在插值循环里会每次重新编译，
  /// 列表页每帧几十次 `_t()` 时这笔开销可观。
  // ★ 原先漏掉 0x09(\t) 与 0x0A(\n)——与上面注释「外部值里的 \n / \t 会破坏布局」
  //   自相矛盾。整段 0x00–0x1F 一律清掉。
  static final RegExp _controlChars = RegExp(r'[\x00-\x1F\x7F]');

  /// 原始文案（当前语言 → 英文基线 → 键名）。
  String _raw(String page, String key) {
    final String? current = _data[_locale]?[page]?[key];
    if (current != null && current.isNotEmpty) {
      return current;
    }
    final String? base = _data[baseLocale]?[page]?[key];
    if (base != null && base.isNotEmpty) {
      return base;
    }
    return key;
  }

  /// 仅测试用：注入内存数据（避免测试环境读不到 assets）。
  @visibleForTesting
  void debugInject(String code, Map<String, Map<String, String>> pagesData) {
    _data[code] = pagesData;
    _locale = code;
  }
}

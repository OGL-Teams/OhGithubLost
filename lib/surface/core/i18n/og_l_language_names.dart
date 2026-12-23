/// L3 展示级 · 语言名称的本地化表（“语言选择列表”括号里的译文来源）。
///
/// 结构：`当前界面语言 → 目标语言代码 → 目标语言的本地化名称`。
/// 30 种常驻语种全部本地化；8 种娱乐语种（文言/世界语/猫娘语/海盗语/
/// 莎翁英语/萌语/中二病语/纸片语）的名称也全部本地化（38 张表 × 38 语种）。
/// 娱乐语种作为界面语言时，借用中文（文言/猫娘/中二）或英文（其余）表。
library;

import 'og_l_language_names_data.dart';

export 'og_l_language_names_data.dart' show kOgLLanguageNames;

/// 当前界面语言 → 语言代码 → 本地化名称。

/// 取 `code` 在当前界面语言 `uiLocale` 下的本地化名称（缺失时回落英文，再回落代码）。
String ogLLocalizedLanguageName(String code, String uiLocale) {
  final Map<String, String>? table =
      kOgLLanguageNames[uiLocale] ?? kOgLLanguageNames['en'];
  final String? name = table?[code];
  if (name != null && name.isNotEmpty) {
    return name;
  }
  return kOgLLanguageNames['en']?[code] ?? code;
}

/// 语言选择列表的展示文案：原生名 + 当前界面语言的译文括号。
///
/// 当前界面的语言自身不加括号（与原生名重复）；中文语境用全角括号，
/// 其余用半角括号。
String ogLLanguageOptionLabel({
  required String code,
  required String nativeLabel,
  required String uiLocale,
}) {
  if (code == uiLocale) {
    return nativeLabel;
  }
  final String translated = ogLLocalizedLanguageName(code, uiLocale);
  if (translated.isEmpty || translated == nativeLabel) {
    return nativeLabel;
  }
  final bool cjkPunct = uiLocale == 'zh' ||
      uiLocale == 'zh_Hant' ||
      uiLocale == 'lzh' ||
      uiLocale == 'nyan' ||
      uiLocale == 'chuuni' ||
      uiLocale == 'paper';
  return cjkPunct ? '$nativeLabel（$translated）' : '$nativeLabel ($translated)';
}

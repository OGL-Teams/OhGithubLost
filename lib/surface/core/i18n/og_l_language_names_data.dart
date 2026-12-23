/// L3 展示级 · 语言名称的本地化数据表（拆成 A/B 两份控制单文件体积）。
library;

import 'og_l_language_names_data_a.dart';
import 'og_l_language_names_data_b.dart';

const Map<String, Map<String, String>> kOgLLanguageNames =
    <String, Map<String, String>>{
  ...kOgLLanguageNamesA,
  ...kOgLLanguageNamesB,
};

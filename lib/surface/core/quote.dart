/// L3 共享层 · 随机语录（内置语料 + 安全随机）。
///
/// ## 数据源
/// 原方案走 `yingo-server/Quote-me` 的 `/api/quote`，但该 Vercel 部署已
/// `DEPLOYMENT_DISABLED`，且仓库内无 `data.txt`（运行时私有），因此改为
/// **内置语料**，完全离线可用。数据格式沿用原脚本的 `中文@@英文`：
/// 把完整 `data.txt` 按行拆进 `assets/quote/quotes.json` 的 `quotes` 数组
/// 即可无缝扩充，无需改代码。
///
/// ## 刷新语义（用户要求）
/// - 点击语录卡 → 重新随机一条（避开刚显示的那条）；
/// - 重启 APP → 冷启动自然得到新的一条（不持久化上次索引）。
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

/// 一条语录。
class OgLQuote {
  /// 创建。
  const OgLQuote({
    required this.original,
    required this.zh,
    required this.en,
  });

  /// 原文（`中文 + 英文`，按原脚本的自然阅读顺序拼接）。
  final String original;

  /// 中文（可能为空）。
  final String zh;

  /// 英文（可能为空）。
  final String en;

  /// 展示文本：优先按调用方语言，缺省回落原文。
  String displayFor(String locale) {
    // 仅简体中文走 zh；zh_Hant 不要拿简体凑（简繁混排更别扭）→ 回落英文。
    if ((locale == 'zh' || locale == 'zh_Hans') && zh.isNotEmpty) {
      return zh;
    }
    if (en.isNotEmpty) {
      return en;
    }
    return original;
  }
}

/// 语录服务：加载内置语料并安全随机取用。
abstract final class OgLQuoteService {
  static List<OgLQuote>? _cache;
  static final Random _rng = Random.secure();

  /// 已加载的语料（未加载时为 null）——供 UI 首帧免 spinner 直接取用。
  static List<OgLQuote>? get cached => _cache;

  /// 从资产加载语料（只加载一次，进程级缓存）。
  static Future<List<OgLQuote>> load() async {
    final List<OgLQuote>? cached = _cache;
    if (cached != null) {
      return cached;
    }
    final String raw = await rootBundle.loadString('assets/quote/quotes.json');
    final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
    final List<dynamic> lines = (json['quotes'] as List<dynamic>?) ?? const [];
    final List<OgLQuote> out = <OgLQuote>[];
    final Set<String> seen = <String>{};
    for (final Object? item in lines) {
      if (item is! String) {
        continue; // 非字符串项（null/数字）跳过，别变成 "null" 语录
      }
      final String line = item.trim();
      if (line.isEmpty) {
        continue;
      }
      final int sep = line.indexOf('@@');
      final String zh = (sep >= 0 ? line.substring(0, sep) : line).trim();
      final String en = (sep >= 0 ? line.substring(sep + 2) : '').trim();
      final String original = en.isEmpty ? zh : '$zh $en';
      if (original.isEmpty || !seen.add(original)) {
        continue; // 去重（替换成完整 data.txt 时可能有重复行）
      }
      out.add(OgLQuote(original: original, zh: zh, en: en));
    }
    _cache = List<OgLQuote>.unmodifiable(out);
    return _cache!;
  }

  /// 随机取一条，避开 [exclude]（按原文比较）；语料不足时原样返回随机项。
  static OgLQuote? random({OgLQuote? exclude}) {
    final List<OgLQuote>? data = _cache;
    if (data == null || data.isEmpty) {
      return null;
    }
    if (data.length == 1) {
      return data.first;
    }
    int idx = _rng.nextInt(data.length);
    if (exclude != null && data[idx].original == exclude.original) {
      idx = (idx + 1 + _rng.nextInt(data.length - 1)) % data.length;
    }
    return data[idx];
  }
}

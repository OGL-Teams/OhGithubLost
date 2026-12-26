/// L0 内核级 · 引导清单（Boot Manifest）：模型、容错解析与**规范化序列化**。
///
/// 安全关键说明：
/// - 清单签名覆盖的是「去掉 `signature` 字段后的规范化 JSON」；
/// - [canonicalJsonEncode] 必须是**确定性**的（键按字典序、无空白、数字原样输出）；
/// - 任何修改本文件序列化行为的提交，都必须同步升级签名工具，否则将误伤全部正常安装；
/// - 解析遵循容错原则：缺字段给默认值，未知字段原样保留（`extra`），永不因协议演进崩溃。
library;

import 'dart:convert';

import '../contract/module.dart';

/// 当前支持的清单 schema 版本。
const int kSupportedManifestSchema = 1;

/// 规范化 JSON 编码（确定性）。
///
/// 规则：`null` → `null`；布尔 → `true/false`；数字 → `toString()`；
/// 字符串 → `jsonEncode` 转义；数组 → 保持顺序；对象 → 键按字典序排序。
String canonicalJsonEncode(Object? value) {
  final buffer = StringBuffer();
  _writeCanonical(value, buffer);
  return buffer.toString();
}

void _writeCanonical(Object? value, StringBuffer out) {
  if (value == null) {
    out.write('null');
    return;
  }
  if (value is bool) {
    out.write(value ? 'true' : 'false');
    return;
  }
  if (value is num) {
    if (value is double && !value.isFinite) {
      throw const FormatException('规范化 JSON 不支持 NaN / Infinity');
    }
    out.write(value.toString());
    return;
  }
  if (value is String) {
    out.write(jsonEncode(value));
    return;
  }
  if (value is List) {
    out.write('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) {
        out.write(',');
      }
      _writeCanonical(value[i], out);
    }
    out.write(']');
    return;
  }
  if (value is Map) {
    // ★ 键必须是 String：此前 map(toString) 后用字符串回查原 Map，非字符串
    //   键会静默写成 null、toString 相同的键会产出重复键（签名字节源被改）。
    final entries = value.entries.toList();
    for (final entry in entries) {
      if (entry.key is! String) {
        throw FormatException(
            '规范化 JSON 的 Map 键必须为 String: ${entry.key.runtimeType}');
      }
    }
    entries.sort((a, b) => (a.key as String).compareTo(b.key as String));
    out.write('{');
    for (var i = 0; i < entries.length; i++) {
      if (i > 0) {
        out.write(',');
      }
      out.write(jsonEncode(entries[i].key as String));
      out.write(':');
      _writeCanonical(entries[i].value, out);
    }
    out.write('}');
    return;
  }
  throw FormatException('规范化 JSON 不支持的类型: ${value.runtimeType}');
}

/// 清单中的模块条目。
///
/// 两种条目形状（**同一 schema 版本 1 内的兼容扩展**，见
/// `docs/guides/BOOT_TRUST_CHAIN.md` §2.4）：
///
/// 1. **资产型条目**（`size` 存在，或 `kind == 'asset'`）——逐文件指纹：
///    `id` / `path`（相对 `assets/`）/ `sha256`（64 位小写 hex）/ `size`（int）
///    / 可选 `signature`。校验时读取该资源字节算 sha256 并比对字节数。
/// 2. **目录型条目**（旧式，无 `size`）——目录指纹：`id` / `layer` /
///    `path`（相对应用根）/ `sha256`（目录指纹）/ `version`。校验逻辑不变
///    （`BootIntegrityVerifier.directoryFingerprint`）。
///
/// 形状判定只看条目自身字段：不改变旧式条目的解析与判定。
class BootModuleEntry {
  /// 创建条目。
  const BootModuleEntry({
    required this.id,
    required this.layer,
    required this.path,
    required this.sha256,
    required this.version,
    this.size,
    this.signature,
    this.index = -1,
    this.parseIssue,
    this.extra = const <String, Object?>{},
  });

  /// 未解析/畸形条目的占位（`modules[]` 里不是对象、或无法识别的条目）。
  ///
  /// 这类条目**不得静默丢弃**：由 `BootIntegrityVerifier.verifyModules`
  /// 转成 `IntegrityReport` 的失败项（带原因），并在自检阶段单独计数。
  const BootModuleEntry.invalid({
    required this.index,
    required this.parseIssue,
  })  : id = '',
        layer = null,
        path = '',
        sha256 = '',
        version = '',
        size = null,
        signature = null,
        extra = const <String, Object?>{};

  /// 模块 ID（`<layer>.<name>`，资产型为 `asset.<相对路径>`）。
  final String id;

  /// 所属层级（解析失败为 `null`；资产型条目可缺省）。
  final ModuleLayer? layer;

  /// 路径：目录型为相对应用根的目录，资产型为相对 `assets/` 的资源路径。
  final String path;

  /// 指纹：目录型为目录指纹，资产型为资源字节的 sha256（64 位小写 hex）。
  final String sha256;

  /// 模块版本。
  final String version;

  /// 资产型条目的字节数（**仅资产型条目**；目录型为 `null`）。
  final int? size;

  /// 资产型条目的可选签名（字符串，非空；空/缺失视为未签名）。
  final String? signature;

  /// 在 `modules[]` 中的下标（占位条目保留位置，便于排障；-1 表示未记录）。
  final int index;

  /// 解析阶段的问题（非 `null` 表示该条目不合法，值为原因）。
  final String? parseIssue;

  /// 未识别字段（向前兼容）。
  final Map<String, Object?> extra;

  /// 是否为资产型（逐文件指纹）条目。
  bool get isAssetEntry =>
      size != null || extra['kind'] == 'asset' || extra['kind'] == 'assetFile';

  /// 资产型条目的字段合法性：`null` 表示合法，否则为失败原因。
  ///
  /// 校验项：`id` 非空、`path` 相对 `assets/` 且不逃逸（无 `..` / 绝对路径 /
  /// 反斜杠 / 空段）、`sha256` 为 64 位小写十六进制、`size` 为非负整数、
  /// `signature`（若出现）为非空字符串。
  String? get assetValidationIssue {
    if (parseIssue != null) {
      return parseIssue;
    }
    if (id.isEmpty) {
      return '缺少 id（或 id 不是非空字符串）';
    }
    if (!isSafeRelativePath(path)) {
      return 'path 非法（必须为相对 assets/ 的安全路径，不得含 .. 或绝对路径）: "$path"';
    }
    if (!isSha256Hex(sha256)) {
      return 'sha256 格式非法（需 64 位小写十六进制）: "$sha256"';
    }
    final declaredSize = size;
    if (declaredSize == null || declaredSize < 0) {
      return 'size 非法（需为非负整数）: $declaredSize';
    }
    final sig = signature;
    if (sig != null && sig.isEmpty) {
      return 'signature 非法（出现时必须为非空字符串）';
    }
    return null;
  }

  /// 条目是否完整合法。
  ///
  /// 目录型条目沿用旧判定（`id`/`layer`/`path`/`sha256`/`version` 齐备）；
  /// 资产型条目按 [assetValidationIssue] 判定。
  bool get isWellFormed {
    if (parseIssue != null) {
      return false;
    }
    if (isAssetEntry) {
      return assetValidationIssue == null;
    }
    return id.isNotEmpty &&
        layer != null &&
        path.isNotEmpty &&
        sha256.isNotEmpty &&
        version.isNotEmpty;
  }

  /// 容错解析。
  factory BootModuleEntry.fromJson(Map<String, Object?> json,
      {int index = -1}) {
    const knownKeys = <String>{
      'id',
      'layer',
      'path',
      'sha256',
      'version',
      'size',
      'signature',
    };
    final extra = <String, Object?>{};
    for (final entry in json.entries) {
      if (!knownKeys.contains(entry.key)) {
        extra[entry.key] = entry.value;
      }
    }
    final rawSize = json['size'];
    final rawSignature = json['signature'];
    // ★ 字段类型错误不能静默降级成默认值（否则"被改过类型的条目"会被当成
    //   合法条目放行）。记入 parseIssue → 校验报告里出现带原因的失败项。
    String? parseIssue;
    if (json.containsKey('id') && json['id'] is! String) {
      parseIssue = 'id 字段类型非法（需为字符串）';
    } else if (json.containsKey('path') && json['path'] is! String) {
      parseIssue = 'path 字段类型非法（需为字符串）';
    } else if (json.containsKey('sha256') && json['sha256'] is! String) {
      parseIssue = 'sha256 字段类型非法（需为字符串）';
    } else if (json.containsKey('size') && rawSize is! int) {
      parseIssue = 'size 字段类型非法（需为整数）';
    } else if (json.containsKey('signature') && rawSignature is! String) {
      parseIssue = 'signature 字段类型非法（需为字符串）';
    }
    return BootModuleEntry(
      id: _asString(json['id']),
      layer: ModuleLayer.fromKey(_asStringOrNull(json['layer'])),
      path: _asString(json['path']),
      sha256: _asString(json['sha256']).toLowerCase(),
      version: _asString(json['version']),
      size: rawSize is int ? rawSize : null,
      signature: rawSignature is String ? rawSignature : null,
      index: index,
      parseIssue: parseIssue,
      extra: extra,
    );
  }

  /// 序列化（包含 `extra`，保证往返不丢字段）。
  ///
  /// 目录型条目保持旧字段集合（不新增 `size`/`signature`）；
  /// 资产型条目输出逐文件指纹字段。
  Map<String, Object?> toJson() => isAssetEntry
      ? <String, Object?>{
          if (id.isNotEmpty) 'id': id,
          if (layer != null) 'layer': layer!.key,
          if (path.isNotEmpty) 'path': path,
          if (sha256.isNotEmpty) 'sha256': sha256,
          if (size != null) 'size': size,
          if (version.isNotEmpty) 'version': version,
          if (signature != null) 'signature': signature,
          ...extra,
        }
      : <String, Object?>{
          'id': id,
          if (layer != null) 'layer': layer!.key,
          'path': path,
          'sha256': sha256,
          'version': version,
          ...extra,
        };

  @override
  String toString() => 'BootModuleEntry($id @ $path, ${layer?.key ?? '?'})';
}

/// `sha256` 是否为 64 位小写十六进制。
bool isSha256Hex(String value) => RegExp(r'^[0-9a-f]{64}$').hasMatch(value);

/// 路径是否为安全相对路径（不逃逸：无 `..`、无绝对路径、无反斜杠、无空段）。
bool isSafeRelativePath(String path) {
  if (path.isEmpty || path.contains('\\') || path.contains('\u0000')) {
    return false;
  }
  if (path.startsWith('/') || path.endsWith('/')) {
    return false;
  }
  for (final segment in path.split('/')) {
    if (segment.isEmpty || segment == '.' || segment == '..') {
      return false;
    }
  }
  return true;
}

/// 引导清单。
class BootManifest {
  /// 创建清单（通常通过 [BootManifest.fromJson] 构造）。
  BootManifest({required this.payload, required this.signature})
      : modules = _parseModules(payload['modules']),
        invalidModuleItems = _parseMalformedItems(payload['modules']),
        invalidModuleEntries = _countInvalidModuleEntries(payload['modules']);

  /// 负载（**不含** `signature` 字段）。
  ///
  /// 签名校验与规范化序列化都基于它；未识别字段会被完整保留。
  final Map<String, Object?> payload;

  /// Ed25519 签名（base64）；未签名为 `null`。
  final String? signature;

  /// 模块条目列表。
  final List<BootModuleEntry> modules;

  /// 未解析成对象的畸形条目（`modules[]` 里的非对象项 / `modules` 形状错误），
  /// 以 [BootModuleEntry.invalid] 占位保留位置与原因。
  ///
  /// ★ 这些条目**不再静默丢弃**：`verifyModules` 会为每一条产出
  ///   `IntegrityReport` 的失败项（带原因），自检阶段仍按
  ///   [invalidModuleEntries] 拒绝启动。
  final List<BootModuleEntry> invalidModuleItems;

  /// 解析时**被丢弃**的非法条目数（非 Map 的条目、或 `modules` 不是数组）。
  ///
  /// ★ 为什么必须单独计数：`_parseModules` 会静默跳过形状不对的条目，
  ///   于是「被删改过的模块条目」既不在 `modules` 里、也不进
  ///   `malformedModuleCount`（后者只统计"已解析但字段不合法"的条目）。
  ///   缺项被当成合法空清单 → 自检通过 → 模块层信任链被完全旁路。
  final int invalidModuleEntries;

  /// `modules` 字段是否存在且为数组（缺字段不能当"空清单合法"放行）。
  bool get hasModulesList => payload['modules'] is List;

  /// schema 版本（缺失按 0 处理）。
  int get schema {
    final value = payload['schema'];
    return value is int ? value : 0;
  }

  /// 应用版本。
  String get appVersion => _asString(payload['appVersion']);

  /// 构建标识。
  String get buildId => _asString(payload['buildId']);

  /// 生成时间（ISO-8601）。
  String get generatedAt => _asString(payload['generatedAt']);

  /// 是否携带签名。
  bool get isSigned => signature != null && signature!.isNotEmpty;

  /// schema 版本是否受支持。
  bool get isSchemaSupported =>
      schema >= 1 && schema <= kSupportedManifestSchema;

  /// 结构损坏的**目录型（旧式）**条目数量（>0 视为清单损坏 → 自检拒绝启动）。
  ///
  /// 资产型条目的字段问题不计入这里：它们在 `verifyModules` 里转成
  /// `IntegrityReport` 失败项（带原因）→ 安全模式并排除该模块，
  /// 这样"被改坏的条目"既不会被静默丢弃，也能在报告里看到原因。
  int get malformedModuleCount => modules
      .where((module) => !module.isAssetEntry && !module.isWellFormed)
      .length;

  /// 资产型（逐文件指纹）条目。
  List<BootModuleEntry> get assetModules =>
      modules.where((module) => module.isAssetEntry).toList();

  /// 重复出现的模块 ID（按首次出现顺序；空 ID 不参与）。
  List<String> get duplicateModuleIds {
    final seen = <String>{};
    final duplicates = <String>{};
    for (final module in modules) {
      if (module.id.isEmpty) {
        continue;
      }
      if (!seen.add(module.id)) {
        duplicates.add(module.id);
      }
    }
    return duplicates.toList();
  }

  /// 未识别字段（清单级，向前兼容）。
  Map<String, Object?> get extra {
    const knownKeys = <String>{
      'schema',
      'appVersion',
      'buildId',
      'generatedAt',
      'modules',
    };
    return <String, Object?>{
      for (final entry in payload.entries)
        if (!knownKeys.contains(entry.key)) entry.key: entry.value,
    };
  }

  /// 按层级筛选模块条目。
  List<BootModuleEntry> modulesOfLayer(ModuleLayer layer) =>
      modules.where((module) => module.layer == layer).toList();

  /// 容错解析：剥离 `signature`，其余字段进入负载。
  factory BootManifest.fromJson(Map<String, Object?> json) {
    final payload = <String, Object?>{};
    String? signature;
    for (final entry in json.entries) {
      if (entry.key == 'signature') {
        final value = entry.value;
        if (value is String && value.isNotEmpty) {
          signature = value;
        }
        continue;
      }
      payload[entry.key] = entry.value;
    }
    return BootManifest(payload: payload, signature: signature);
  }

  /// 构造空清单（开发旁路与测试用）。
  factory BootManifest.empty() => BootManifest(
        payload: const <String, Object?>{
          'schema': kSupportedManifestSchema,
          'appVersion': 'dev',
          'buildId': 'dev',
          'generatedAt': '',
          'modules': <Object?>[],
        },
        signature: null,
      );

  /// 签名所覆盖的规范化字节。
  List<int> canonicalPayloadBytes() =>
      utf8.encode(canonicalJsonEncode(payload));

  /// 序列化（含签名）。
  Map<String, Object?> toJson() => <String, Object?>{
        ...payload,
        if (signature != null) 'signature': signature,
      };

  @override
  String toString() => 'BootManifest(schema=$schema, appVersion=$appVersion, '
      'buildId=$buildId, modules=${modules.length}, signed=$isSigned)';
}

int _countInvalidModuleEntries(Object? value) {
  if (value == null) {
    return 0; // 字段缺失：由 hasModulesList 单独判定（不在这里重复计）
  }
  if (value is! List) {
    return 1; // 形状错误（字符串 / Map / 数字等）
  }
  int invalid = 0;
  for (final item in value) {
    if (item is! Map) {
      invalid++;
    }
  }
  return invalid;
}

List<BootModuleEntry> _parseModules(Object? value) {
  if (value is! List) {
    return const <BootModuleEntry>[];
  }
  final entries = <BootModuleEntry>[];
  for (var i = 0; i < value.length; i++) {
    final item = value[i];
    if (item is Map) {
      entries.add(BootModuleEntry.fromJson(_asMap(item), index: i));
    }
  }
  return entries;
}

/// 收集无法解析成对象/数组形状错误的条目（保留下标与原因，不静默丢）。
List<BootModuleEntry> _parseMalformedItems(Object? value) {
  if (value == null) {
    return const <BootModuleEntry>[];
  }
  if (value is! List) {
    return const <BootModuleEntry>[
      BootModuleEntry.invalid(index: -1, parseIssue: 'modules 字段不是数组'),
    ];
  }
  final invalid = <BootModuleEntry>[];
  for (var i = 0; i < value.length; i++) {
    if (value[i] is! Map) {
      invalid.add(BootModuleEntry.invalid(
        index: i,
        parseIssue: 'modules[$i] 不是对象（实际类型: ${value[i].runtimeType}）',
      ));
    }
  }
  return invalid;
}

String _asString(Object? value) {
  if (value is String) {
    return value;
  }
  if (value == null) {
    return '';
  }
  return '$value';
}

String? _asStringOrNull(Object? value) {
  if (value is String && value.isNotEmpty) {
    return value;
  }
  return null;
}

Map<String, Object?> _asMap(Object? value) {
  if (value is! Map) {
    return const <String, Object?>{};
  }
  final result = <String, Object?>{};
  for (final entry in value.entries) {
    result[entry.key.toString()] = entry.value;
  }
  return result;
}

/// L2 领域级 · Mod 清单（`ModManifest`）：不可信输入的解析与校验。
///
/// ## 为什么独立成纯 Dart 文件
/// 清单来自 `.oglmod` / `manifest.json` 等**不可信输入**（见
/// `archive/plans/PERMISSION_GATEWAY_SPEC.md` §1.2 H2）。解析器必须：
/// - **永不抛出**：任何畸形输入一律返回 `null`，由调用方 fail-closed 拒绝装载；
/// - **不依赖 Flutter / IO**：便于宿主与测试在纯 Dart 环境复用；
/// - **只做语法与字段完整性校验**：能力是否登记、是否授予由 `ModPermGateway`
///   在运行时裁决（鉴权与解析分离）。
library;

/// Mod 清单（不可变值对象）。
///
/// 语法约束：
/// - [id]：只允许 `[a-z0-9._-]`，非空（区分大小写不敏感文件系统上的混淆）；
/// - [name] / [version] / [author]：非空字符串（缺字段一律拒绝）；
/// - [capabilities]：能力声明集合（去重、不可变）；未知能力由网关拒绝；
/// - [entry]、[description]：可选。
class ModManifest {
  /// 创建清单（防御性复制 [capabilities]，外部修改不影响本对象）。
  ModManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    Set<String> capabilities = const <String>{},
    this.entry,
    this.description,
    this.minContract = 0,
  }) : capabilities = Set<String>.unmodifiable(capabilities);

  /// 全局唯一 Mod 标识（`[a-z0-9._-]+`）。
  final String id;

  /// 人类可读名称。
  final String name;

  /// 语义化版本字符串。
  final String version;

  /// 作者署名。
  final String author;

  /// 声明的能力集合（只读）。
  final Set<String> capabilities;

  /// 可选入口文件（相对 Mod 私有目录）。
  final String? entry;

  /// 可选说明。
  final String? description;

  /// 需要的最低宿主契约版本（[OgLModApi.version]；0 表示不要求）。
  ///
  /// 解析自清单 `minContract`（整数 ≥0）；非法类型/负值整条清单拒绝。
  final int minContract;

  /// id 语法：只允许小写字母、数字、点、下划线、连字符，且非空。
  static final RegExp _idPattern = RegExp(r'^[a-z0-9._-]+$');

  /// 能力标识语法：非空且不含空白/控制字符（具体是否登记由网关裁决）。
  static final RegExp _capabilityPattern = RegExp(r'^[A-Za-z0-9._:-]+$');

  /// 判断 [id] 是否为合法 Mod 标识。
  static bool isValidId(String id) => id.isNotEmpty && _idPattern.hasMatch(id);

  /// 判断 [capability] 是否为语法合法的能力标识。
  static bool isValidCapability(String capability) =>
      capability.isNotEmpty && _capabilityPattern.hasMatch(capability);

  /// 当前对象是否满足全部清单约束（供宿主在直接构造后复核）。
  bool get isValid =>
      isValidId(id) &&
      name.trim().isNotEmpty &&
      version.trim().isNotEmpty &&
      author.trim().isNotEmpty &&
      capabilities.every(isValidCapability) &&
      minContract >= 0;

  /// 解析并校验一条清单 JSON；**永不抛出**，任何不合法输入返回 `null`。
  ///
  /// 必填：`id` / `name` / `version` / `author`；
  /// 可选：`capabilities`（字符串数组）、`entry`、`description`（字符串）。
  static ModManifest? tryParse(Object? json) {
    try {
      if (json is! Map<Object?, Object?>) {
        return null;
      }
      final Object? rawId = json['id'];
      final Object? rawName = json['name'];
      final Object? rawVersion = json['version'];
      final Object? rawAuthor = json['author'];
      if (rawId is! String ||
          rawName is! String ||
          rawVersion is! String ||
          rawAuthor is! String) {
        return null;
      }
      final Object? rawEntry = json['entry'];
      final Object? rawDescription = json['description'];
      final Object? rawMinContract = json['minContract'];
      if (rawMinContract != null && rawMinContract is! int) {
        return null;
      }
      final int minContract = (rawMinContract as int?) ?? 0;
      if (minContract < 0) {
        return null;
      }
      if ((rawEntry != null && rawEntry is! String) ||
          (rawDescription != null && rawDescription is! String)) {
        return null;
      }
      final Set<String> capabilities = <String>{};
      final Object? rawCapabilities = json['capabilities'];
      if (rawCapabilities != null) {
        if (rawCapabilities is! Iterable<Object?>) {
          return null;
        }
        for (final Object? item in rawCapabilities) {
          if (item is! String || !isValidCapability(item)) {
            return null;
          }
          capabilities.add(item);
        }
      }
      final String? entry = rawEntry as String?;
      final String? description = rawDescription as String?;
      final ModManifest manifest = ModManifest(
        id: rawId,
        name: rawName,
        version: rawVersion,
        author: rawAuthor,
        capabilities: capabilities,
        entry: (entry == null || entry.isEmpty) ? null : entry,
        description:
            (description == null || description.isEmpty) ? null : description,
        minContract: minContract,
      );
      if (!manifest.isValid) {
        return null;
      }
      return manifest;
    } catch (_) {
      // 不可信输入：任何异常都按"解析失败"处理（fail-closed）。
      return null;
    }
  }

  /// 解析一组清单；**任一非法或重复 id 即整体拒绝**（返回 `null`）。
  ///
  /// 重复 id 必须在装载前拒绝：否则后装载者会覆盖前者授权/审计归属。
  static List<ModManifest>? tryParseAll(Object? json) {
    try {
      if (json is! Iterable<Object?>) {
        return null;
      }
      final List<ModManifest> result = <ModManifest>[];
      final Set<String> seen = <String>{};
      for (final Object? item in json) {
        final ModManifest? manifest = tryParse(item);
        if (manifest == null) {
          return null;
        }
        if (!seen.add(manifest.id)) {
          return null;
        }
        result.add(manifest);
      }
      return List<ModManifest>.unmodifiable(result);
    } catch (_) {
      return null;
    }
  }

  /// 序列回 JSON 安全值（能力按字典序输出，便于比对）。
  Map<String, Object?> toJson() {
    final List<String> caps = capabilities.toList()..sort();
    return <String, Object?>{
      'id': id,
      'name': name,
      'version': version,
      'author': author,
      'capabilities': List<String>.unmodifiable(caps),
      if (entry != null) 'entry': entry,
      if (description != null) 'description': description,
      if (minContract > 0) 'minContract': minContract,
    };
  }

  @override
  String toString() => 'ModManifest($id@$version, author=$author, '
      'capabilities=${capabilities.length})';
}

/// L2 领域级 · **仓库与议题引用值对象**（`owner/name`、`owner/name#12` 的收口）。
///
/// 目标：把散落在各页的 `'$owner/$name'` 拼接与 `split('/')` 解析统一到两个不可变值对象：
/// - [RepoRef]：仓库引用。`owner` / `name` 去除首尾空白；相等与哈希**忽略大小写**
///   （GitHub 的 owner / repo 名大小写不敏感）；
/// - [IssueRef]：仓库 + 正整数编号。编号 ≤ 0 一律拒绝（构造抛 [ArgumentError]，
///   [IssueRef.tryParse] 返回 null）。
///
/// 纯 Dart（只依赖 `dart:core`）。
library;

/// 仓库引用（不可变值对象）。
class RepoRef {
  /// 创建仓库引用（`owner` / `name` 会去除首尾空白；空值在 [parse] 处校验）。
  RepoRef(String owner, String name)
      : owner = owner.trim(),
        name = name.trim();

  /// 从 `owner/name` 解析；非法输入抛 [FormatException]。
  factory RepoRef.parse(String full) {
    final RepoRef? parsed = tryParse(full);
    if (parsed == null) {
      throw FormatException('invalid repo slug', full);
    }
    return parsed;
  }

  /// owner（账号或组织）。
  final String owner;

  /// 仓库名。
  final String name;

  /// `owner/name`（保留原始大小写）。
  String get full => '$owner/$name';

  /// 小写规范化形式（缓存键 / 比较用）。
  String get slug => full.toLowerCase();

  /// 是否为空引用（解析失败时的兜底判断用）。
  bool get isEmpty => owner.isEmpty || name.isEmpty;

  /// 宽松解析 `owner/name`：**永不抛异常**，非法输入返回 null。
  ///
  /// 容忍首尾空白、首尾 `/`、重复 `/`（取前两段）、`https://github.com/` 前缀、
  /// 以及 `.git` 后缀。
  static RepoRef? tryParse(String full) {
    String s = full.trim();
    if (s.isEmpty) {
      return null;
    }
    if (s.startsWith('http://') || s.startsWith('https://')) {
      final int idx = s.indexOf('github.com/');
      if (idx < 0) {
        return null;
      }
      s = s.substring(idx + 'github.com/'.length);
    }
    s = s.replaceAll(RegExp(r'^/+|/+$'), '');
    if (s.endsWith('.git')) {
      s = s.substring(0, s.length - 4);
    }
    final List<String> parts = s
        .split('/')
        .map((String p) => p.trim())
        .where((String p) => p.isNotEmpty)
        .toList();
    if (parts.length < 2) {
      return null;
    }
    final String owner = parts[0];
    final String name = parts[1];
    if (!_validSegment(owner) || !_validSegment(name)) {
      return null;
    }
    return RepoRef(owner, name);
  }

  /// 同 [tryParse]：**永不抛异常**，非法输入返回 null。
  static RepoRef? fromSlug(String slug) => tryParse(slug);

  @override
  bool operator ==(Object other) =>
      other is RepoRef &&
      other.owner.toLowerCase() == owner.toLowerCase() &&
      other.name.toLowerCase() == name.toLowerCase();

  @override
  int get hashCode => Object.hash(owner.toLowerCase(), name.toLowerCase());

  @override
  String toString() => 'RepoRef($full)';
}

/// 议题 / 拉取请求引用（仓库 + 正整数编号）。
class IssueRef {
  /// 创建议题引用；[number] ≤ 0 抛 [ArgumentError]。
  IssueRef(this.repo, int number) : number = _checkNumber(number);

  /// 从 `owner/name#12`（或 `https://github.com/owner/name/issues/12`）解析。
  ///
  /// **永不抛异常**，非法输入返回 null。
  static IssueRef? tryParse(String input) {
    final String s = input.trim();
    if (s.isEmpty) {
      return null;
    }
    String repoPart;
    int? number;
    final int hash = s.lastIndexOf('#');
    if (hash > 0) {
      repoPart = s.substring(0, hash);
      number = int.tryParse(s.substring(hash + 1).trim());
    } else {
      final RegExpMatch? m =
          RegExp(r'^(.*?)/(?:issues|pull|pulls)/(\d+)/?$').firstMatch(s);
      if (m == null) {
        return null;
      }
      repoPart = m.group(1) ?? '';
      number = int.tryParse(m.group(2) ?? '');
    }
    if (number == null || number <= 0) {
      return null;
    }
    final RepoRef? repo = RepoRef.tryParse(repoPart);
    if (repo == null) {
      return null;
    }
    return IssueRef(repo, number);
  }

  /// 所属仓库。
  final RepoRef repo;

  /// 编号（恒 > 0）。
  final int number;

  /// `owner/name#12`。
  String get slug => '${repo.full}#$number';

  @override
  bool operator ==(Object other) =>
      other is IssueRef && other.repo == repo && other.number == number;

  @override
  int get hashCode => Object.hash(repo, number);

  @override
  String toString() => 'IssueRef($slug)';
}

/// 编号校验：必须为正整数。
int _checkNumber(int number) {
  if (number <= 0) {
    throw ArgumentError.value(number, 'number', 'must be > 0');
  }
  return number;
}

/// GitHub 名称段校验（字母 / 数字 / `-` / `_` / `.`，且不以 `.` 开头结尾）。
bool _validSegment(String s) {
  if (s.isEmpty || s.length > 100) {
    return false;
  }
  if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(s)) {
    return false;
  }
  if (s == '.' || s == '..') {
    return false;
  }
  return true;
}

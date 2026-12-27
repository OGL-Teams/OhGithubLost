/// L1 底座级 · 硬盘逻辑：真实平台持久化（Android / Windows / Linux）。
///
/// ## 为什么单独成文件
/// 上层（缓存引擎 / 提交日志 / 草稿 / 偏好）只认识
/// [DiskKv] / [DiskFileStore] / [DiskVault] / [DiskPaths] 接口；
/// 本文件是**唯一**知道"东西到底落在哪、怎么落"的地方。
/// 换平台、换存储后端，都只改这里。
///
/// ## 两条硬规则
/// 1. **原子写**：先写 `*.tmp` 并 `flush`（fsync），再 `rename` 覆盖目标。
///    掉电 / 被系统杀**不会**产生半截文件——这是 D5 完整性校验之外的第二道保险。
/// 2. **启动清扫**：残留的 `*.tmp` 一律删除。它们是中断的残骸，不是数据；
///    留着只会污染目录列举结果。
///
/// ## 安全边界
/// 所有相对路径在落盘前必须通过 [IoDiskFileStore.abs]：
/// **归一化**前导 `/`（绝对路径因此落在根内，不会逃逸）、**拒绝** `..`。
/// 空串是合法入参（`list('')` = 列根目录）。
/// 这组行为由 `test/base/platform_io_test.dart` 锁定 —— 改实现前先看那组用例。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../../kernel/log/og_l_log_file.dart';
import './draft/disk_draft.dart';
import 'disk_bridge.dart';
import 'disk_cache.dart';
import 'disk_journal.dart';
import 'disk_store.dart';

/// 基于 `dart:io` 的文件存储（**原子写**）。
class IoDiskFileStore implements DiskFileStore {
  /// 创建文件存储。
  IoDiskFileStore({required String root}) : _root = _normalizeRoot(root);

  final String _root;

  /// 根目录（绝对路径，POSIX 分隔符）。
  String get root => _root;

  static String _normalizeRoot(String root) {
    var value = root.replaceAll(r'\', '/');
    while (value.length > 1 && value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  /// 触发长路径处理的门槛（Win32 的 MAX_PATH 是 260）。
  static const int kWinPathSoftLimit = 240;

  /// Windows 长路径前缀：`\\?\` 让 Win32 **跳过 MAX_PATH 解析**。
  ///
  /// 三个约束（缺一不可，否则前缀反而会让调用失败）：
  /// 1. 必须是**绝对路径**（本项目 `abs()` 保证）；
  /// 2. 必须用**反斜杠**；
  /// 3. UNC 路径（`\\server\share`）要写成 `\\?\UNC\server\share`。
  ///
  /// 非 Windows 平台原样返回。
  static String winLong(String posixAbs) {
    if (!Platform.isWindows) {
      return posixAbs;
    }
    final String native = posixAbs.replaceAll('/', r'\');
    if (native.startsWith(r'\\?\')) {
      return native;
    }
    if (native.length < kWinPathSoftLimit) {
      return native;
    }
    if (native.startsWith(r'\\')) {
      return r'\\?\UNC' + native.substring(1);
    }
    return r'\\?\' + native;
  }

  /// Windows 设备保留名（`CON` / `NUL` / `COM1` …，带扩展名同样非法）。
  static const Set<String> _kWinReserved = <String>{
    'CON', 'PRN', 'AUX', 'NUL', //
    'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8', 'COM9',
    'LPT1', 'LPT2', 'LPT3', 'LPT4', 'LPT5', 'LPT6', 'LPT7', 'LPT8', 'LPT9',
  };

  /// 把仓库相对路径解析为绝对路径，并执行安全校验。
  ///
  /// `relative` 为空表示根目录本身（仅 [list] 允许）。
  String abs(String relative) {
    // 归一化：前导 `/` 被剥掉（绝对路径因此**落在根内**，不会逃逸），
    // `..` 一律拒绝。空串是合法入参 —— `list('')` 就是「列根目录」。
    // 这几条行为由 test/base/platform_io_test.dart 锁定，改前先看那组用例。
    final path = InMemoryFileStore.normalize(relative);
    if (path.split('/').contains('..')) {
      throw ArgumentError.value(relative, 'path', '路径不得包含 ..（防目录穿越）');
    }
    // ★ 审计 b2a #16（v28.13）：Windows 下非法字符与设备保留名此前不校验，
    //   落盘会被系统拒绝并归成莫名其妙的 server 失败。只在 Windows 校验，
    //   不影响其它平台既有行为（Linux 上 `a:b` 是合法文件名）。
    if (Platform.isWindows && path.isNotEmpty) {
      for (final String seg in path.split('/')) {
        if (seg.isEmpty ||
            RegExp(r'[<>:"|?*]').hasMatch(seg) ||
            _kWinReserved.contains(seg.split('.').first.toUpperCase())) {
          throw ArgumentError.value(
              relative, 'path', 'Windows 下非法或保留的文件名：$seg');
        }
      }
    }
    return path.isEmpty ? _root : '$_root/$path';
  }

  String _absFile(String relative) {
    if (InMemoryFileStore.normalize(relative).isEmpty) {
      throw ArgumentError.value(relative, 'path', '文件路径不能为空');
    }
    return abs(relative);
  }

  @override
  Future<String?> readText(String path) async {
    final file = File(winLong(_absFile(path)));
    if (await file.exists()) {
      return file.readAsString();
    }
    // 曾经因超长被压缩收纳的内容：从压缩包里还原。
    return _readPacked(path);
  }

  @override
  Future<void> writeText(String path, String content) async {
    final target = File(winLong(_absFile(path)));
    await target.parent.create(recursive: true);

    // 原子写：临时文件 → flush（fsync）→ rename 替换。
    // 临时文件名必须**唯一**：固定 `<目标>.tmp` 在"同一目标被并发写"时
    // 会互相踩（A 写完 tmp、B 覆盖 tmp、A rename 时文件已被 B 移走 → ENOENT）。
    final temp = File(_tempNameOf(target));
    await temp.writeAsString(content, flush: true);
    try {
      await temp.rename(target.path);
    } catch (_) {
      // Windows：路径超限 / 保留名 / 非法字符。先清残骸，再走收纳回退。
      try {
        if (await temp.exists()) {
          await temp.delete();
        }
      } catch (_) {
        // 清不掉就算了，不掩盖原始错误。
      }
      if (await _packTooLong(path, content)) {
        return;
      }
      rethrow;
    }
  }

  static int _tempSeq = 0;

  /// 生成唯一临时文件名（保持 `.tmp` 后缀，便于启动清扫识别）。
  static String _tempNameOf(File target) =>
      '${target.path}.${DateTime.now().microsecondsSinceEpoch}-${_tempSeq++}.tmp';

  // ── 长路径收纳（Windows 路径超限 / 保留名的回退）────────────────────────

  /// 收纳包前缀（形如 `TooLongRoad_a1b2c3d4.zip`）。
  static const String tooLongPrefix = 'TooLongRoad_';

  /// 收纳索引文件名（位于应用根目录，记录「原路径 → 收纳包」）。
  static const String tooLongIndexName = '.ogl_toolong.json';

  /// 索引读改写的串行队列尾（★ 批2A #9）。
  ///
  /// [_packTooLong] / [_deletePacked] 都是「读全表 → 改 → 写全表」的读改写，
  /// 此前无互斥：并发写两个超长路径时，后写者会用旧快照覆盖前者的索引项，
  /// 被覆盖的条目随后被 `_index()` 视为不存在（KV / Journal / 草稿静默消失）。
  Future<void> _indexTail = Future<void>.value();

  /// 在索引互斥内执行 [action]（按调用顺序串行）。
  Future<T> _serialOnIndex<T>(Future<T> Function() action) {
    final Completer<T> result = Completer<T>();
    _indexTail = _indexTail.then((_) async {
      try {
        result.complete(await action());
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  /// 收纳索引：`相对路径 → 收纳包绝对路径`。
  Future<Map<String, String>> _index() async {
    try {
      final File file = File(winLong('$_root/$tooLongIndexName'));
      if (!await file.exists()) {
        return <String, String>{};
      }
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return <String, String>{};
      }
      return decoded.map(
        (Object? k, Object? v) => MapEntry<String, String>('$k', '$v'),
      );
    } catch (_) {
      return <String, String>{};
    }
  }

  Future<void> _saveIndex(Map<String, String> index) async {
    try {
      // ★ 必须原子写（tmp → rename）：这是所有超长路径收纳包（KV / Journal /
      //   草稿）唯一的反查表。直写覆盖时一旦掉电/中断写坏，_index() 会
      //   catch 成空 Map → 所有收纳内容被当作"不存在"静默清空。
      final File target = File(winLong('$_root/$tooLongIndexName'));
      final File tmp = File(
        '${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await tmp.writeAsString(jsonEncode(index), flush: true);
      await tmp.rename(target.path);
    } catch (_) {
      // 索引写不进去只能放弃：内容仍在包里，只是无法自动还原。
    }
  }

  /// 把内容收纳进 `TooLongRoad_<8位随机十六进制>.zip`。
  ///
  /// 放在**最近可用的父目录**：从目标父目录逐级向上退，直到
  /// `目录/包名` 的长度落在安全范围内。包内保留**完整相对路径**。
  Future<bool> _packTooLong(String relative, String content) =>
      // ★ 批2A #9：索引读改写在互斥内进行，并发写不丢索引项。
      _serialOnIndex(() => _packTooLongLocked(relative, content));

  Future<bool> _packTooLongLocked(String relative, String content) async {
    try {
      final Random rnd = Random.secure();
      final String hex = List<String>.generate(
        8,
        (_) => rnd.nextInt(16).toRadixString(16),
      ).join();
      final String name = '$tooLongPrefix$hex.zip';

      final String norm = InMemoryFileStore.normalize(relative);
      String dir =
          norm.contains('/') ? norm.substring(0, norm.lastIndexOf('/')) : '';
      while (dir.isNotEmpty && '$_root/$dir/$name'.length > kWinPathSoftLimit) {
        final int cut = dir.lastIndexOf('/');
        dir = cut <= 0 ? '' : dir.substring(0, cut);
      }
      final String zipAbs = dir.isEmpty ? '$_root/$name' : '$_root/$dir/$name';

      final List<int> bytes = utf8.encode(content);
      final Archive archive = Archive()
        ..addFile(ArchiveFile(norm, bytes.length, bytes));
      final List<int>? zipped = ZipEncoder().encode(archive);
      if (zipped == null) {
        return false;
      }
      final File target = File(winLong(zipAbs));
      await target.parent.create(recursive: true);
      await target.writeAsBytes(zipped, flush: true);

      final Map<String, String> index = await _index();
      index[norm] = zipAbs;
      await _saveIndex(index);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 从收纳包里还原内容（没有收纳记录时返回 `null`）。
  Future<String?> _readPacked(String relative) async {
    String zipAbs = '';
    try {
      final Map<String, String> index = await _index();
      final String norm = InMemoryFileStore.normalize(relative);
      zipAbs = index[norm] ?? '';
      if (zipAbs.isEmpty) {
        return null;
      }
      final File file = File(winLong(zipAbs));
      if (!await file.exists()) {
        return null; // 收纳包确实不在：这是「没有」，不是「读失败」。
      }
      final Archive archive =
          ZipDecoder().decodeBytes(await file.readAsBytes());
      for (final ArchiveFile entry in archive.files) {
        if (entry.name == norm) {
          final Object? data = entry.content;
          if (data is List<int>) {
            return utf8.decode(data);
          }
        }
      }
      // 包在、条目却找不到：内容可能已损坏，不能当「不存在」静默清空。
      throw StateError('收纳包缺少条目：$norm');
    } on StateError {
      rethrow;
    } on Object catch (error) {
      // ★ B2-A-10：IO 失败 / 包损坏 ≠ 文件不存在。伪装成 null 会让
      //   KV / Journal / 草稿被当作「没有」而静默清空（数据事故）。
      //   原样抛出，由上层折成可见失败结果。
      throw StateError('收纳内容读取或解码失败（$zipAbs）：$error');
    }
  }

  /// 删除收纳条目（连同它的包；包为空即删）。
  Future<void> _deletePacked(String relative) =>
      _serialOnIndex(() => _deletePackedLocked(relative));

  Future<void> _deletePackedLocked(String relative) async {
    try {
      final Map<String, String> index = await _index();
      final String norm = InMemoryFileStore.normalize(relative);
      final String? zipAbs = index.remove(norm);
      if (zipAbs == null) {
        return;
      }
      final File file = File(winLong(zipAbs));
      if (await file.exists()) {
        await file.delete();
      }
      await _saveIndex(index);
    } catch (_) {
      // 删不掉就留着，绝不外抛。
    }
  }

  /// 是否为内部文件（收纳索引），列举时应当跳过。
  static bool _isInternalName(String name) =>
      name == tooLongIndexName || name.endsWith('.tmp');

  @override
  Future<void> delete(String path) async {
    final file = File(winLong(_absFile(path)));
    if (await file.exists()) {
      await file.delete();
      return;
    }
    // 可能被收纳过：连包一起删。
    await _deletePacked(path);
  }

  @override
  Future<bool> exists(String path) async {
    if (await File(winLong(_absFile(path))).exists()) {
      return true;
    }
    final Map<String, String> index = await _index();
    return index.containsKey(InMemoryFileStore.normalize(path));
  }

  @override
  Future<List<String>> list(String directory) async {
    final dir = Directory(winLong(abs(directory)));
    final names = <String>[];
    if (await dir.exists()) {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) {
          continue;
        }
        // ★ 审计 b2a #16（v28.13）：`entity.uri.pathSegments.last` 对含 `%`
        //   或非 ASCII 的文件名会抛 FormatException，一个坏名字就能让整个
        //   `list()` 崩（journal/草稿/缓存全部无法枚举）。改用文件系统路径
        //   取 basename（不走 URI 解析），并逐条 try/catch 跳过坏项。
        try {
          final String name = _baseNameOf(entity.path);
          if (_isInternalName(name)) {
            continue; // 残骸与收纳索引不算条目。
          }
          names.add(name);
        } on Object {
          continue;
        }
      }
    }
    // 被收纳的条目：名字在索引里，不在目录里——也要如实列出来。
    final String prefix =
        directory.isEmpty ? '' : '${InMemoryFileStore.normalize(directory)}/';
    for (final String rel in (await _index()).keys) {
      if (!rel.startsWith(prefix)) {
        continue;
      }
      final String rest = rel.substring(prefix.length);
      if (rest.isEmpty || rest.contains('/')) {
        continue;
      }
      // ★ 批2A #10：同名文件既在磁盘又在索引里时此前会列两次
      //   （待同步计数虚高 / 草稿重复）。
      if (!names.contains(rest)) {
        names.add(rest);
      }
    }
    names.sort();
    return names;
  }

  /// 取路径最后一段（不依赖 URI 解析，坏文件名不会抛）。
  static String _baseNameOf(String path) {
    final String p = path.replaceAll(r'\', '/');
    final int i = p.lastIndexOf('/');
    return i < 0 ? p : p.substring(i + 1);
  }

  /// 清扫上次中断留下的临时文件。
  ///
  /// 返回 `(removed, failed)`：失败项**不静默吞掉**，交由调用方诊断。
  Future<({int removed, List<String> failed})> sweepTemp() async {
    final rootDir = Directory(_root);
    if (!await rootDir.exists()) {
      return (removed: 0, failed: const <String>[]);
    }
    var removed = 0;
    final failed = <String>[];
    await for (final entity
        in rootDir.list(recursive: true, followLinks: false)) {
      if (entity is! File ||
          !entity.path.replaceAll(r'\', '/').endsWith('.tmp')) {
        continue;
      }
      try {
        await entity.delete();
        removed++;
      } catch (error) {
        failed.add('${entity.path}: $error');
      }
    }
    return (removed: removed, failed: failed);
  }
}

/// 基于文件的键值存储。
///
/// **文件名 = `sha256(键)`，文件内容 = `{"k": 原键, "v": 值}`。**
///
/// 为什么不直接把键当文件名：键里含 `/`、`|`，且可能因深层路径超过文件系统
/// 的长度上限。用摘要做文件名 + 在文件里存原键，既安全又可反查
/// （[keys] 靠读原键还原）。
class IoDiskKv implements DiskKv {
  /// 创建键值存储。
  IoDiskKv({required String root}) : _store = IoDiskFileStore(root: '$root/kv');

  final IoDiskFileStore _store;

  /// 底层文件存储（诊断用）。
  IoDiskFileStore get store => _store;

  static String _nameOf(String key) =>
      '${sha256.convert(utf8.encode(key))}.json';

  @override
  Future<String?> read(String key) async {
    String? raw;
    try {
      raw = await _store.readText(_nameOf(key));
    } catch (error) {
      // 非 UTF-8 / 撕裂文件：按损坏记录处理并留痕，不让读取整体抛出。
      OgLLogFile.line('DISK', 'KV 记录读取失败已丢弃：$error', level: 'ERR');
      try {
        await _store.delete(_nameOf(key));
      } catch (_) {/* 坏记录已记日志，删除失败留待覆盖 */}
      return null;
    }
    if (raw == null) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['k'] != key) {
        // 摘要碰撞或脏数据：当作不存在，绝不返回别人的值。
        return null;
      }
      return decoded['v'] as String;
    } catch (error) {
      // ★ 6 P2-7：结构损坏清掉前留痕（KV 同时承载索引/日志/草稿）。
      OgLLogFile.line('DISK', 'KV 记录结构损坏已丢弃：$error', level: 'ERR');
      await _store.delete(_nameOf(key));
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) => _store.writeText(
        _nameOf(key),
        jsonEncode(<String, Object?>{'k': key, 'v': value}),
      );

  @override
  Future<void> remove(String key) => _store.delete(_nameOf(key));

  @override
  Future<bool> has(String key) => _store.exists(_nameOf(key));

  @override
  Future<List<String>> keys() async {
    final result = <String>[];
    for (final name in await _store.list('')) {
      String? raw;
      try {
        raw = await _store.readText(name);
      } catch (error) {
        OgLLogFile.line('DISK', 'KV 枚举跳过不可读记录：$error', level: 'WARN');
        continue;
      }
      if (raw == null) {
        continue;
      }
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final key = decoded['k'] as String?;
        if (key != null) {
          result.add(key);
        }
      } catch (_) {
        // 脏文件：留给 read/remove 自清。
        continue;
      }
    }
    result.sort();
    return result;
  }
}

/// 安全保险库：走平台密钥库
/// （Android Keystore / Windows DPAPI / Linux libsecret）。
class SecureDiskVault implements DiskVault {
  /// 创建保险库。
  SecureDiskVault({FlutterSecureStorage? storage})
      : _storage = storage ?? FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const String _prefix = 'ogl.vault.';

  @override
  Future<String?> readSecret(String key) => _storage.read(key: '$_prefix$key');

  @override
  Future<void> writeSecret(String key, String value) =>
      _storage.write(key: '$_prefix$key', value: value);

  @override
  Future<void> deleteSecret(String key) => _storage.delete(key: '$_prefix$key');
}

/// 平台目录规划（应用私有目录下）。
class PlatformDiskPaths implements DiskPaths {
  /// 创建路径规划。
  const PlatformDiskPaths({required this.root});

  /// 根目录。
  final String root;

  @override
  Future<String> cacheRoot() async => '$root/cache';

  @override
  Future<String> configRoot() async => '$root/config';

  @override
  Future<String> logRoot() async => '$root/logs';
}

/// 平台存储装配：**一次**解析根目录，构建全部真实实现。
///
/// 用法（必须在 `WidgetsFlutterBinding.ensureInitialized()` 之后）：
/// ```dart
/// final storage = await PlatformStorage.open();
/// final kernel = OgLKernel(...);
/// await kernel.boot(<OgLModule>[...baseLayerModules(disk: storage.toDiskModule())]);
/// ```
class PlatformStorage {
  /// 创建装配结果。
  const PlatformStorage({
    required this.root,
    required this.paths,
    required this.files,
    required this.kv,
    required this.vault,
  });

  /// 根目录。
  final String root;

  /// 路径规划。
  final DiskPaths paths;

  /// 用户文件存储。
  final DiskFileStore files;

  /// 键值存储（缓存索引 / 提交日志 / 草稿共用，靠前缀隔离）。
  final DiskKv kv;

  /// 安全保险库。
  final DiskVault vault;

  /// 进程内缓存：已装配的平台存储。
  ///
  /// 为什么要记：`open` 要走平台通道解析目录 + 建目录 + 3 次递归清扫，
  /// 是启动关键路径上最重的一段文件 I/O；而存储根在进程生命周期内不变。
  /// 同进程内的第二次装配（诊断 / 重入场景）直接复用，不再重复探测。
  static PlatformStorage? _opened;

  /// 缓存对应的 `folder` 与在途装配（★ 批2A #5：缓存键必须含 `folder`，
  /// 且并发 `open()` 要合并成一次）。
  static String? _openedFolder;
  static Future<PlatformStorage>? _opening;
  static String? _openingFolder;

  /// 打开平台存储。
  ///
  /// [folder] 为应用私有根目录下的子目录名。
  /// [rootOverride] 用于测试或让用户指定自定义数据目录（**绕过缓存**，
  /// 测试各自注入独立目录；缓存只对真机缺省路径生效）。
  static Future<PlatformStorage> open({
    String folder = 'ohgithublost',
    String? rootOverride,
  }) async {
    if (rootOverride == null) {
      final PlatformStorage? cached = _opened;
      if (cached != null && _openedFolder == folder) {
        return cached;
      }
      final Future<PlatformStorage>? opening = _opening;
      if (opening != null && _openingFolder == folder) {
        return opening;
      }
      final Future<PlatformStorage> task = _openImpl(folder, null);
      _opening = task;
      _openingFolder = folder;
      try {
        final PlatformStorage result = await task;
        _opened = result;
        _openedFolder = folder;
        return result;
      } finally {
        if (identical(_opening, task)) {
          _opening = null;
          _openingFolder = null;
        }
      }
    }
    return _openImpl(folder, rootOverride);
  }

  static Future<PlatformStorage> _openImpl(
    String folder,
    String? rootOverride,
  ) async {
    final root = rootOverride ?? await _resolveDefaultRoot(folder);
    final normalized = IoDiskFileStore._normalizeRoot(root);

    await Directory(normalized).create(recursive: true);
    final files = IoDiskFileStore(root: '$normalized/files');

    // 启动清扫：上次中断留下的残骸一律清掉。
    await files.sweepTemp();
    await IoDiskFileStore(root: '$normalized/cache').sweepTemp();
    await IoDiskFileStore(root: '$normalized/kv').sweepTemp();

    final result = PlatformStorage(
      root: normalized,
      paths: PlatformDiskPaths(root: normalized),
      files: files,
      kv: IoDiskKv(root: normalized),
      vault: SecureDiskVault(),
    );
    return result;
  }

  static Future<String> _resolveDefaultRoot(String folder) async {
    final base = await getApplicationSupportDirectory();
    return '${base.path.replaceAll(r'\', '/')}/$folder';
  }

  /// 组装成 L1 硬盘模块（缓存 / 日志 / 草稿全部落到真实磁盘）。
  ///
  /// 这里**不提供"关掉日志/草稿"的开关**：一旦关掉，`DiskModule` 会用内存实现
  /// 兜底，反而造出"以为关了、其实在内存里漂"的假象。
  /// 真要换实现，请直接给 `DiskModule` 注入自己的 `store`。
  DiskModule toDiskModule() {
    final indexKv = kv;
    return DiskModule(
      kv: kv,
      vault: vault,
      files: files,
      paths: paths,
      cache: RepositoryCache(
        index: indexKv,
        blobs: IoDiskFileStore(root: '$root/cache'),
      ),
      journal: WriteJournal(store: indexKv),
      drafts: DraftStore(store: indexKv),
    );
  }

  @override
  String toString() => 'PlatformStorage(root=$root)';
}

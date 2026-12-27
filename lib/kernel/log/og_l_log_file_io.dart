/// L0 内核级 · **日志落盘后端**（真实文件 + `IOSink`）。
///
/// 由 `og_l_log_file.dart` 导入；可以放心用 `dart:io`。
/// 公开面（`OgLLogBackend`）只暴露给主门面，不是跨平台契约的一部分。
library;

import 'dart:io';

/// 日志文件后端（真实文件系统）。
///
/// 落盘策略与改造前**逐字一致**：
/// - 每条写入后排队 `flush`；
/// - 文件按天切分（`<prefix>-<yyyymmdd>.log`）、超 [maxBytes] 滚动到 `.1.log`；
/// - `_open` 先写一个空追加作探针，权限不足在**打开时**就抛出。
class OgLLogBackend {
  /// 创建后端。
  OgLLogBackend({this.maxBytes = 2 * 1024 * 1024});

  /// 单文件大小上限（超出即滚动到 `.1.log`）。
  final int maxBytes;

  /// 出错回调（跨天切换 / 写入失败时由主门面记录到 `lastError`）。
  void Function(String error)? onError;

  IOSink? _sink;
  String? _filePath;
  String? _dirPath;
  String? _prefix;
  String _dayStamp = '';

  /// 跨天切换是否在途：并发写入会重复触发 [ensureCurrentDay]，不加锁会
  /// 同时打开多个 sink（旧句柄泄漏 + 日志交错）。
  bool _rolling = false;
  Future<void> _flushTail = Future<void>.value();

  /// 是否已成功落盘。
  bool get isEnabled => _sink != null;

  /// 当前日志文件的绝对路径（未落盘时为 `null`）。
  String? get filePath => _filePath;

  /// 当前日志目录（未落盘时为 `null`）。
  String? get dirPath => _dirPath;

  /// 尝试把日志打开在 [dir]；成功返回 `null`，失败返回错误描述。
  Future<String?> openDir(
    String dir, {
    required String prefix,
    required String stamp,
  }) async {
    final String path = '$dir/$prefix-$stamp.log';
    // ★ 审计 b1a #16：重复 init（重试/切目录）时若已指向同一路径，
    //   不做无谓重开；切到不同路径前先关闭旧 sink，避免句柄泄漏与交错写。
    if (identical(_filePath, path) && _sink != null) {
      _dirPath = dir;
      _prefix = prefix;
      return null;
    }
    try {
      await close();
      Directory(dir).createSync(recursive: true);
      await _open(path, rotateIfNeeded: true);
      _dirPath = dir;
      _filePath = path;
      _prefix = prefix;
      return null;
    } catch (error) {
      return '$error';
    }
  }

  /// 写一行（**已带时间戳的完整行**）；内部处理跨天切换。
  void write(String text) {
    if (_sink == null) {
      return;
    }
    // 先处理跨天切换：切换成功后 `_sink` 已指向新文件，
    // 因此下面**必须重新取一次**句柄，不能沿用进入时的旧引用
    // （否则跨天后的第一行会写向已关闭的旧句柄，静默丢失）。
    ensureCurrentDay();
    final IOSink? sink = _sink;
    if (sink == null) {
      return;
    }
    try {
      sink.writeln(text);
      // 排队 flush：不阻塞调用方，捕获当时的 sink 句柄，
      // 保证 close() 让出期间新入队的写入仍 flush 到正确句柄（b1a #15）。
      _flushTail = _flushTail.then((_) async {
        try {
          await sink.flush();
        } catch (_) {
          // flush 失败不能反过来炸应用；错误在下次 init 时重新暴露。
        }
      });
    } catch (error) {
      onError?.call('$error');
    }
  }

  /// 未落盘时的兜底输出：所有候选日志目录都不可写时，把原因打到 stderr，
  /// 保证「日志永远留下痕迹」而不是被静默丢弃（门面 raw() 的承诺）。
  void fallback(String text) {
    try {
      stderr.writeln(text);
    } on Object {
      // 连 stderr 都不可用时不折腾：日志链路绝不抛。
    }
  }

  /// 等所有已排队的写入落盘（退出前 / 崩溃上报时用）。
  Future<void> flush() async {
    await _flushTail;
    try {
      await _sink?.flush();
    } catch (_) {
      // 同上：不抛出。
    }
  }

  /// 关闭句柄（退出前调用）。
  Future<void> close() async {
    // 先等全部排队 flush 完毕，再 flush/关闭当前句柄；
    // 期间若并发 write 追加了新任务，也由 _flushTail 覆盖（b1a #15）。
    await _flushTail;
    try {
      await _sink?.flush();
    } catch (_) {
      // 关闭失败不影响退出。
    }
    try {
      await _sink?.close();
    } catch (_) {
      // 关闭失败不影响退出。
    }
    _sink = null;
    _filePath = null;
  }

  /// 测试用：绑定一个任意 sink（不做目录探测）。
  @visibleForTesting
  void bindForTest(String path) {
    _dayStamp = _stamp(DateTime.now());
    _sink = File(path).openWrite(mode: FileMode.write);
    _filePath = path;
    _dirPath = File(path).parent.path;
  }

  Future<void> _open(String path, {bool rotateIfNeeded = false}) async {
    final File file = File(path);
    if (rotateIfNeeded && file.existsSync() && file.lengthSync() > maxBytes) {
      final File rotated = File('$path.1.log');
      try {
        if (rotated.existsSync()) {
          rotated.deleteSync();
        }
        file.renameSync(rotated.path);
      } catch (_) {
        // 滚动失败就继续往原文件写：宁可文件大，不可丢日志。
      }
    }
    // 探针：先同步写一个空追加，权限不足会**在这里**就抛出，
    // 而不是等到第一次 flush 才悄悄失败。
    file.writeAsStringSync('', mode: FileMode.append, flush: true);
    final IOSink newSink = file.openWrite(mode: FileMode.append);
    _sink = newSink;
    _dayStamp = _stamp(DateTime.now());
    return newSink;
  }

  /// 跨天时自动切到新文件（每次写入前检查，代价可忽略）。
  ///
  /// 顺序要点：**先把新句柄装好，再关闭旧句柄**——
  /// 反过来的话，切换瞬间正要写的那一行会落到已关闭的旧句柄上（静默丢失）。
  /// `_open` 失败时（如磁盘满）：旧句柄保持可用（未关），日志继续写旧文件，
  /// 错误记入回调，下一条日志会再次尝试切换。
  Future<void> ensureCurrentDay() async {
    final IOSink? sink = _sink;
    final String? dir = _dirPath;
    if (sink == null || dir == null || _filePath == null) {
      return;
    }
    final String today = _stamp(DateTime.now());
    if (today == _dayStamp || _rolling) {
      return;
    }
    _rolling = true;
    // ★ 用 openDir 记住的 prefix：从文件名 split('-').first 推会在
    //   prefix 含连字符时截断（如 ogl-app → ogl），跨天后写错文件名。
    final String prefix =
        _prefix ?? File(_filePath!).uri.pathSegments.last.split('-').first;
    final String next = '$dir/$prefix-$today.log';
    // 先把新句柄装好，再关闭旧句柄——不仅防丢行，也让后续写入立刻走新文件。
    try {
      await _open(next);
    } catch (error) {
      // 切换失败：保持旧句柄继续用（不能丢日志）；下一条写入会再次尝试。
      onError?.call('$error');
      _rolling = false;
      return;
    }
    _filePath = next;
    // 旧句柄先 flush 再 close：挂在旧句柄上的待写队列不会被截断。
    _flushTail.then((_) async {
      try {
        await sink.flush();
      } catch (_) {
        // 旧句柄 flush 失败不阻断切换。
      }
      try {
        await sink.close();
      } catch (_) {
        // 旧句柄关闭失败不影响新句柄继续写。
      }
    });
    _rolling = false;
  }

  static String _stamp(DateTime at) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${at.year}${two(at.month)}${two(at.day)}';
  }
}

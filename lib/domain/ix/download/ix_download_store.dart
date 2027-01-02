/// L2 中枢级 · 下载任务快照的**持久化**（D-1）。
///
/// ## 为什么需要
/// 任务表此前只在内存（`_snapshots`）：杀进程后「下载管理」是空态，已下好的
/// 文件在 App 里找不到，进行中的任务重启后被后端补发的事件也因没有 id 映射
/// 被全部丢弃。这里给管理器一个**最小**的落盘口子：整表 JSON 文本读 / 写。
///
/// ## 边界
/// - 接口只认字符串（[IxDownloadTaskStore]）：管理器不碰 `dart:io`；
/// - 真正的文件读写收敛在本文件的 [IoDownloadTaskStore]（与
///   `ix_download_backend_io.dart` 同一纪律）；
/// - **任何失败都降级为「不持久化」**：读不到 = 没有历史，写不进 = 内存照旧。
///   下载可用性优先，绝不因为索引文件写不进去而让下载失败。
library;

import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 任务快照存储（整表文本读 / 写）。
abstract class IxDownloadTaskStore {
  /// 读出上次落盘的整表 JSON（没有则为 `null`）。
  Future<String?> read();

  /// 写回整表 JSON（失败自行吞掉，不得向调用方抛出）。
  Future<void> write(String data);
}

/// 按平台创建默认存储（拿不到目录 / 不可写 = `null`，即不持久化）。
///
/// 单测环境没有 `path_provider` 通道 → 返回的实例读到的永远是 `null`、
/// 写入静默丢弃，既有测试无需注入。
IxDownloadTaskStore? createDownloadTaskStore() => IoDownloadTaskStore();

/// 原生存储：应用文档目录下的 `ogl/download_tasks.json`。
class IoDownloadTaskStore implements IxDownloadTaskStore {
  /// 创建（不碰文件系统；首次读写时才解析目录）。
  IoDownloadTaskStore({Future<Directory> Function()? dirProvider})
      : _dirProvider = dirProvider ?? getApplicationDocumentsDirectory;

  static const String _fileName = 'ogl/download_tasks.json';

  final Future<Directory> Function() _dirProvider;

  File? _file;

  /// 解析目标文件（失败 → `null`，此后本实例视为不可用）。
  Future<File?> _resolve() async {
    final File? cached = _file;
    if (cached != null) {
      return cached;
    }
    try {
      final Directory docs = await _dirProvider();
      final File file = File('${docs.path}/$_fileName');
      _file = file;
      return file;
    } on Object {
      // 通道不可用（单测 / 平台不支持）/ 目录拿不到：静默降级为不持久化。
      return null;
    }
  }

  @override
  Future<String?> read() async {
    try {
      final File? file = await _resolve();
      if (file == null || !await file.exists()) {
        return null;
      }
      return await file.readAsString();
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String data) async {
    try {
      final File? file = await _resolve();
      if (file == null) {
        return;
      }
      await file.parent.create(recursive: true);
      // 先写临时文件再改名：写到一半被杀进程不会留下半截 JSON。
      final File tmp = File('${file.path}.tmp');
      await tmp.writeAsString(data, flush: true);
      await tmp.rename(file.path);
    } on Object {
      // 索引写不进不影响下载本身。
    }
  }
}

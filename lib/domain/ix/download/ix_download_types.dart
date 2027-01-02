/// L2 中枢级 · 下载领域的数据类型（分类 / 状态 / 规格 / 事件 / 后端契约 / 文件名规则）。
///
/// 从 `ix_download.dart` 抽出：管理器实现与数据类型分离；
/// `ix_download.dart` 重新导出本文件，既有 import 路径保持可用。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

/// 下载分类（决定落到哪个子目录）。
enum IxDownloadCategory {
  /// Release 附件。
  release,

  /// 仓库文件。
  repo,

  /// Gist 文件。
  gist,

  /// Actions 构建产物。
  artifact,

  /// 其它。
  other;

  /// 子目录名。
  String get folder => switch (this) {
        IxDownloadCategory.release => 'release',
        IxDownloadCategory.repo => 'repo',
        IxDownloadCategory.gist => 'gist',
        IxDownloadCategory.artifact => 'artifact',
        IxDownloadCategory.other => 'other',
      };

  /// 展示名。
  String get label => switch (this) {
        IxDownloadCategory.release => 'Release',
        IxDownloadCategory.repo => '仓库文件',
        IxDownloadCategory.gist => 'Gist',
        IxDownloadCategory.artifact => '构建产物',
        IxDownloadCategory.other => '其它',
      };
}

/// 下载状态。
enum IxDownloadStatus {
  /// 排队中。
  queued,

  /// 下载中。
  running,

  /// 已暂停。
  paused,

  /// 已完成。
  completed,

  /// 失败。
  failed,

  /// 已取消。
  canceled;

  /// 展示名。
  String get label => switch (this) {
        IxDownloadStatus.queued => '排队中',
        IxDownloadStatus.running => '下载中',
        IxDownloadStatus.paused => '已暂停',
        IxDownloadStatus.completed => '已完成',
        IxDownloadStatus.failed => '失败',
        IxDownloadStatus.canceled => '已取消',
      };
}

/// 平台下载后端要执行的**一次任务描述**（不含平台类型，便于 Web/原生共用）。
@immutable
class IxDownloadSpec {
  /// 创建。
  const IxDownloadSpec({
    required this.id,
    required this.url,
    required this.fileName,
    required this.folder,
    this.headers = const <String, String>{},
  });

  /// 任务 id（由 [IxDownloadManager] 派生；后端必须原样沿用，
  /// 因为页面用它做暂停 / 取消 / 移除）。
  final String id;

  /// 源地址。
  final String url;

  /// 已净化的文件名。
  final String fileName;

  /// 分类子目录名。
  final String folder;

  /// 附带请求头（鉴权 / accept）。
  final Map<String, String> headers;

  /// 复制并覆盖部分字段（分片探测失败后**静默降级**到其它候选地址时使用）。
  ///
  /// ★ 重名处理也会改写 [fileName]（入队时目标路径已被占用 → `name (1).ext`）：
  ///   只增不改既有调用面（原 `copyWith(url:)` 用法照常编译）。
  IxDownloadSpec copyWith({String? url, String? fileName}) => IxDownloadSpec(
        id: id,
        url: url ?? this.url,
        fileName: fileName ?? this.fileName,
        folder: folder,
        headers: headers,
      );
}

/// 后端事件：状态变化或进度。
///
/// 用"事件"而不是直接暴露库的 `TaskUpdate`，是为了让管理器与
/// `background_downloader` 的类型解耦——Web 侧不 import 那个库。
@immutable
class IxDownloadEvent {
  /// 状态事件。
  const IxDownloadEvent.state(this.id, this.status,
      {this.error, this.round = 0})
      : received = 0,
        total = 0,
        fraction = null;

  /// 进度事件。
  const IxDownloadEvent.progress(
    this.id, {
    required this.received,
    required this.total,
    this.fraction,
    this.round = 0,
  })  : status = null,
        error = null;

  /// 任务 id。
  final String id;

  /// 状态（进度事件为 `null`）。
  final IxDownloadStatus? status;

  /// 已收字节（进度事件）。
  final int received;

  /// 总字节（进度事件；0 = 未知）。
  final int total;

  /// 失败原因（状态事件）。
  final String? error;

  /// 进度比例（0..1）；**仅当服务端没给 Content-Length（[total] == 0）时**由后端
  /// 用库的 `progress` 补上（D-5：否则 `received` 恒 0，进度条与百分比全丢）。
  ///
  /// 已知总长时为 `null`（此时以 `received / total` 为准，不重复表达）。
  final double? fraction;

  /// 入队代次（后端 `enqueue` 时 +1；0 = 未标记，不参与代次判断）。
  final int round;
}

/// 平台下载后端（原生 = `background_downloader`；Web 暂不支持下载，见 NETWORK.md）。
abstract class IxDownloadBackend {
  /// 后端事件流（状态 + 进度）。
  Stream<IxDownloadEvent> get events;

  /// 本平台能否**读回成品字节**（决定完整性校验与 SAF 导出是否可行）。
  ///
  /// Web = `false`：成品由浏览器写进它自己的下载目录，页面拿不到。
  bool get canReadLocalFile;

  /// 本平台是否支持**多连接分片**（Web = `false`）。
  bool get supportsRanged;

  /// 本平台是否支持**暂停 / 继续**（Web = `false`：浏览器下载不可被页面控制）。
  bool get supportsPauseResume;

  /// 该 id 是否还有一个**活着的**库任务（入队过且未被取消）。
  ///
  /// 分片任务从不入队 → 恒为 false。`resume` 据此决定是「续传」还是
  /// 「重新入队」：否则 restoreTask 恢复出来的任务点「继续」是空转，
  /// 界面会永久停在「下载中」。
  bool hasLiveTask(String id);

  /// 该 id 当前的**入队代次**（从未入队 = 0）。重新入队 / 重试会 +1。
  ///
  /// 事件自带代次，管理器据此丢弃上一代的迟到事件（重试后库补发的
  /// canceled/failed 会把新一轮状态改掉）。
  int roundOf(String id);

  /// 用系统默认应用打开本地文件；成功返回 `true`。
  ///
  /// ★ Android 7+ 禁止把 `file://` URI 交给别的应用（FileUriExposedException），
  ///   所以**不能**走 `url_launcher` 的 `Uri.file(...)` —— 那样在 Android 上
  ///   必然失败，用户看到「无法直接打开，已复制文件路径」，等于没做。
  ///   实现必须用 FileProvider 生成 content:// URI（background_downloader
  ///   的 `openFile` 已内置）。
  Future<bool> openFile(String path);

  /// 计算落盘路径，**不入队**（分片路径需要先知道目标文件位置）。
  ///
  /// Web 上返回下载地址本身（页面没有本地路径可用）。
  Future<String> pathFor(IxDownloadSpec spec);

  /// 重名裁决：返回一个**不覆盖既有文件**的落盘路径。
  ///
  /// [intendedPath] 为调用方期望的路径（可空：由后端按 spec 自行推导）。
  /// 规则：同 id 任务重试 → 保持原路径；不同任务撞名 → `name (1).ext` 递增。
  /// 数据无价：任何情况下不得返回会覆盖用户既有文件的路径。
  Future<String> resolveUniqueSavePath(IxDownloadSpec spec,
      {String? intendedPath});

  /// 真正开始下载。
  Future<void> enqueue(IxDownloadSpec spec);

  /// 暂停（不支持时应为空操作，由管理器先行判能力）。
  Future<void> pause(String id);

  /// 继续。
  Future<void> resume(String id);

  /// 取消（Web 上无法真正中止浏览器下载，为空操作）。
  Future<void> cancel(String id);

  /// 已完成文件的大小（字节）；拿不到返回 `null`（**不编造**）。
  ///
  /// [path] 为**调用方已知的落盘路径**（`savePath`），必须传：
  /// 分片引擎自己写盘的任务**不在库的任务表里**（它从未 `enqueue`），
  /// 只按 id 查库表会一律返回 `null` —— 于是好好的文件被当成"读不到"。
  Future<int?> completedSize(String id, {String? path});

  /// 文件的 sha256（小写十六进制）；不可读返回 `null`。
  ///
  /// [path] 同 [completedSize]：**必须**把落盘路径传进来，否则分片下载
  /// （不经过库队列）的成品读不到 → 校验必然判"不匹配" → 好文件被误杀。
  Future<String?> fileSha256(String id, {String? path});

  /// 删除本地文件（完整性校验不通过时清理）。
  ///
  /// [path] 同 [completedSize]：不传就会删不掉该删的坏文件。
  Future<void> deleteFile(String id, {String? path});

  /// 释放资源。
  void dispose();

  /// 落盘目录裁决器（由装配根注入；`null` = 维持应用私有目录）。
  ///
  /// 后端在构造库任务时调用：返回值决定下载**直接写到哪里**。
  /// ① 公共目录档（用户拿到了 ogl 权限）→ 写 `/storage/emulated/0/ogl/download/…`，
  ///   文件立刻对用户可见；② SAF 档 → 照旧私有 + 完成后导出；③ 内部 → 私有。
  /// 必须容错：裁决抛异常时按未提供处理（私有目录），**绝不阻塞下载**。
  set downloadDirProvider(Future<String?> Function()? provider);
}

/// Windows 保留设备名（大小写不敏感，带任意扩展名都危险）。
const Set<String> _kReservedDeviceNames = <String>{
  'con', 'prn', 'aux', 'nul', //
  'com1', 'com2', 'com3', 'com4', 'com5', 'com6', 'com7', 'com8', 'com9',
  'lpt1', 'lpt2', 'lpt3', 'lpt4', 'lpt5', 'lpt6', 'lpt7', 'lpt8', 'lpt9',
};

/// 落盘文件名的**安全净化**（下载器必须自己守住的边界）。
///
/// ## 为什么不能交给库
/// `fileName` 的来源之一是 Release 附件名（**仓库所有者完全可控**），另一来源
/// 是仓库路径末段。若直接交给 `DownloadTask.filename`，等于把路径构造的责任
/// 外包给 `background_downloader` 的内部实现 —— 而那不在本仓库内、无法审计。
/// 所以在这里收口：只取末段、剔除控制字符与路径分隔符、拒掉 `.`/`..`、
/// 绕开 Windows 保留设备名、限长并**保住扩展名**（用户靠它判断文件类型）。
///
/// 注：Web 上文件名只用于界面展示（真正落盘由浏览器决定），但净化逻辑
/// 仍然照跑——保持两个平台的展示一致，并避免把带路径分隔符的名字带进 URL。
/// 文件名净化用正则：**静态常量**（每条下载都会调用本函数，
/// 写在函数体里等于每个文件名重新编译 4 次）。
final RegExp _rePathSep = RegExp(r'[/\\]');

/// 控制字符 / 非法字符类（D-14 扩充）。
///
/// 除 ASCII 控制区与 Shell/Windows 非法字符外，还剔除：
/// - `\u0080-\u009F`：C1 控制区（终端/部分文件管理器会解释）；
/// - `\u200B-\u200F`：零宽空格与方向标记（视觉同名的两个文件名可指向不同文件）；
/// - `\u202A-\u202E` / `\u2066-\u2069`：BiDi 嵌入/覆写/隔离符 —— `RLO` 能把
///   `invoice\u202Efdp.exe` 显示成 `invoice exe.pdf`（扩展名伪装 / 钓鱼）；
/// - `\uFEFF`：BOM。
final RegExp _reIllegal = RegExp(
  '[\x00-\x1F\x7F\u0080-\u009F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF'
  '<>:"/\\\\|?*]',
);
final RegExp _reSpaces = RegExp(r'\s+');
final RegExp _reLeadDots = RegExp(r'^[.]+');
final RegExp _reTrailDotsSpaces = RegExp(r'[. ]+$');

String ogLSafeDownloadFileName(String raw, {String fallback = 'download'}) {
  // ① 只取末段：任何路径分隔符都在此切断（`\` 在 Windows 上同样是分隔符）。
  String name = raw.trim();
  final int cut = name.lastIndexOf(_rePathSep);
  if (cut >= 0) {
    name = name.substring(cut + 1);
  }
  // ② 剔除控制字符、Shell/Windows 非法字符，并把连续空白收敛成一个空格。
  name = name.replaceAll(_reIllegal, '');
  name = name.trim().replaceAll(_reSpaces, ' ');
  // ③ 去掉前导点（隐藏文件）与尾部的点/空格（Windows 不允许尾随点与空格）。
  name = name.replaceAll(_reLeadDots, '').replaceAll(_reTrailDotsSpaces, '');
  if (name.isEmpty) {
    return fallback;
  }
  // ④ 拆扩展名；限长时优先保住扩展名。
  final int dot = name.lastIndexOf('.');
  final String stem = dot > 0 ? name.substring(0, dot) : name;
  final String ext = dot > 0 ? name.substring(dot) : '';
  const int limit = 120;
  String safeStem = stem.length > limit ? stem.substring(0, limit) : stem;
  if (safeStem.isEmpty) {
    safeStem = fallback;
  }
  // ⑤ Windows 保留设备名：改名，而不是放任它在 Windows 上失败。
  //
  //  ★ 判定取**第一个点之前**的部分：Windows 的设备名识别不是"最后一段
  //    扩展名之前"——`nul.tar.gz` 同样等价于 `NUL`（Microsoft 文档原话：
  //    "NUL.tar.gz is equivalent to NUL"）。旧实现只看最后一个点前的
  //    `safeStem`（如 `aux.tar`），`aux.tar.gz` 这类多扩展名因此绕过判定。
  final int firstDot = name.indexOf('.');
  final String deviceCandidate =
      (firstDot > 0 ? name.substring(0, firstDot) : name).toLowerCase();
  if (_kReservedDeviceNames.contains(deviceCandidate)) {
    safeStem = '_$safeStem';
  }
  // 扩展名本身也可能是攻击面（超长后缀会撑爆路径），过长就整个丢掉。
  return '$safeStem${ext.length > 16 ? '' : ext}';
}

/// 只允许 `http` / `https`，其余一律拒绝。
///
/// ## 为什么
/// 加速通道的地址由**用户填写**：一旦允许 `file://`，等于让远端内容指定去读
/// 本机任意文件；非 http 协议在浏览器端也无法走 CORS（与「web 分支强制开启」
/// 的前提冲突）。
String ogLAssertDownloadUrl(String url) {
  final Uri? parsed = Uri.tryParse(url);
  if (parsed == null || (parsed.scheme != 'http' && parsed.scheme != 'https')) {
    throw ArgumentError.value(url, 'url', '只允许 http/https 地址');
  }
  return url;
}

/// 把**分片引擎**抛出的错误归入分类。
///
/// 引擎只暴露契约层异常类型 —— 实现链使用 `dart:io`（仅原生平台；Web 版限制见 NETWORK.md），
/// 因此 `SocketException` / `FileSystemException` 之类只能按文本特征粗判。

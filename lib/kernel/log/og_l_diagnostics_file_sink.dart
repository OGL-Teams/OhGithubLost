/// L0 内核级 · **诊断中枢的落盘 sink**：把 `KernelDiagnostics` 的结构化日志
/// 写进 `OgLLogFile`（磁盘）。
///
/// ## 为什么必须有它
/// `KernelDiagnostics` 此前只注册了 `OgLDiagnosticsNoticeSink`（转通知中心），
/// 没有任何 sink 把条目落盘——引导 / 生命周期 / 信任链的失败（含事件码与
/// `data` 字段）进程一死全丢。`diagnostics.dart` 头部承诺的"通过
/// [KernelLogSink] 接入磁盘"一直没兑现。本文件补上这一个。
library;

import '../diagnostics.dart';
import 'og_l_log_file.dart';

/// 把内核诊断条目写入磁盘日志。
///
/// 级别映射：`debug → DEBUG`、`info → INFO`、`warn → WARN`、`error → ERR`。
class OgLDiagnosticsFileSink implements KernelLogSink {
  /// 创建接收方。
  const OgLDiagnosticsFileSink();

  @override
  void onLog(KernelLogEntry entry) {
    final String level = _levelName(entry.level);
    final StringBuffer buf = StringBuffer(entry.message);
    if (entry.code != null) {
      buf.write(' (${entry.code})');
    }
    if (entry.data != null) {
      // data 序列化失败不能打断 sink 链（也不能让日志本身抛异常）。
      try {
        buf.write(' ${entry.data}');
      } on Object catch (error) {
        buf.write(' [data 不可序列化: $error]');
      }
    }
    if (entry.traceId != null) {
      buf.write(' [trace=${entry.traceId}]');
    }
    OgLLogFile.line(entry.tag, buf.toString(), level: level);
  }

  static String _levelName(KernelLogLevel level) {
    switch (level) {
      case KernelLogLevel.trace:
        return 'TRACE';
      case KernelLogLevel.debug:
        return 'DEBUG';
      case KernelLogLevel.info:
        return 'INFO';
      case KernelLogLevel.warn:
        return 'WARN';
      case KernelLogLevel.error:
        return 'ERR';
    }
  }
}

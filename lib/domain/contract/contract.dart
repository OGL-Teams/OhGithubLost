/// L2 领域级 · **领域契约总出口**（上层只 import 这一个文件）。
///
/// 只导出 `lib/domain/contract/` 同层文件；**不**再导出 kernel（需要 `DomainResult` /
/// `OgLError` 等内核类型的调用方自行 import `kernel/contract/*`）。
library;

export 'command.dart';
export 'domain_events.dart';
export 'page_result.dart';
export 'repo_refs.dart';

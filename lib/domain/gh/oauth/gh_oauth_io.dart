/// L2 中枢级 · GitHub OAuth 的 dart:io 实现入口。
///
/// 具体实现（OAuth App Web Flow：authorize + access_token 换令牌）在
/// `gh_oauth_webflow_io.dart`；本文件是 `dart.library.io` 条件导入的唯一入口，
/// 必须把 startWebFlow 转发出去（facade 的 impl.startWebFlow 才能解析）。
library;

export 'gh_oauth_webflow_io.dart' show startWebFlow;

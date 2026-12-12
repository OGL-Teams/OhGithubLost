/// L3 交互层 · 星标变更信号（跨页面同步）。
///
/// 仓库页点星 / 设置页赞助加星成功后递增；首页「星标」分段监听：
/// - 当前正在看星标页 → 立即刷新；
/// - 不在星标页 → 记一个"脏"标记，下次切到星标页时刷新一次。
///
/// 只传"发生了变化"这一事实，不传数据，避免页面之间互相持有引用。
library;

import 'package:flutter/foundation.dart';

/// 星标变更版本号（每次变更 +1）。
final ValueNotifier<int> ogLStarRevision = ValueNotifier<int>(0);

/// 标记星标发生了变化。
void ogLStarChanged() {
  ogLStarRevision.value++;
}

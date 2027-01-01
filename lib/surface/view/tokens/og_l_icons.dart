/// L3 展示级 · 语义图标层（单一事实来源）。
///
/// 统一"复制 / 刷新 / 打开外部 / 删除 / 分享"等动作图标的选择，避免
/// `Icons.link` 顶替"复制"、`Icons.language` 顶替"外部打开"这类
/// 图文语义冲突（见 docs/plans/UX_STABILITY_PLAN.md G-11）。
///
/// 约定：
/// - 页面里出现图标时引用本层常量，不直接写 `Icons.*`（v28 U12 起已收编
///   `lib/surface/**` 全部图标；本文件是界面层唯一还出现 `Icons.` 的地方，
///   文件类型视觉色板 `tokens/file_icons.dart` 属同一 L3 展示令牌层，保留原样）；
/// - `Icons.link` 只留给**静态 URL 展示**（不是动作），动作"复制链接"
///   一律用 [copy]；
/// - 全部为 `IconData` 常量，可安全用于 `const Icon(OgLIcons.copy)`。
library;

import 'package:flutter/material.dart';

/// 动作图标语义常量。
abstract final class OgLIcons {
  /// 复制到剪贴板（按钮 / 菜单项文案含"复制""拷贝"时）。
  static const IconData copy = Icons.content_copy;

  /// 批量复制（"复制全部"）。
  static const IconData copyAll = Icons.copy_all_outlined;

  /// 刷新 / 重新拉取（单次、局部刷新）。
  static const IconData refresh = Icons.refresh;

  /// 重试全部（批量重来，与单次 [refresh] 区分）。
  static const IconData retryAll = Icons.restart_alt;

  /// 在外部浏览器 / 系统应用打开（文案含"在浏览器打开""外部打开"）。
  static const IconData openExternal = Icons.open_in_new;

  /// 删除（含批量删除）。
  static const IconData delete = Icons.delete_outline;

  /// 分享。
  static const IconData share = Icons.share;

  // ─── v28 U12 收编：lib/surface 其余图标（按常量名排序） ───

  /// 账户头像（圆圈用户）。
  static const IconData accountCircleOutlined = Icons.account_circle_outlined;

  /// 账户树 / 树状结构。
  static const IconData accountTreeOutlined = Icons.account_tree_outlined;

  /// 新增 / 添加。
  static const IconData add = Icons.add;

  /// 应用 / 九宫格。
  static const IconData apps = Icons.apps;

  /// 返回箭头。
  static const IconData arrowBack = Icons.arrow_back;

  /// 向下箭头。
  static const IconData arrowDownward = Icons.arrow_downward;

  /// 前进箭头。
  static const IconData arrowForward = Icons.arrow_forward;

  /// 向上箭头。
  static const IconData arrowUpward = Icons.arrow_upward;

  /// 文章 / 长文。
  static const IconData articleOutlined = Icons.article_outlined;

  /// 屏蔽 / 禁止。
  static const IconData blockOutlined = Icons.block_outlined;

  /// 图片损坏（占位）。
  static const IconData brokenImageOutlined = Icons.broken_image_outlined;

  /// 组织 / 企业。
  static const IconData businessOutlined = Icons.business_outlined;

  /// 合入（分支合并）。
  static const IconData callMerge = Icons.call_merge;

  /// 分叉（分支拆出）。
  static const IconData callSplit = Icons.call_split;

  /// 取消（圆形叉）。
  static const IconData cancel = Icons.cancel;

  /// 评论气泡。
  static const IconData chatBubbleOutline = Icons.chat_bubble_outline;

  /// 对勾。
  static const IconData check = Icons.check;

  /// 通过（实心圆勾）。
  static const IconData checkCircle = Icons.check_circle;

  /// 通过（空心圆勾）。
  static const IconData checkCircleOutline = Icons.check_circle_outline;

  /// 行尾尖括号（进入下一级 / 可点行尾指示）。
  ///
  /// ★ v29 B6（RTL）：`Icons.chevron_right` 的 `matchTextDirection` 是
  /// `false` → `ar` / `he` 下箭头仍指向右，与"进入下一级"的方向语义相反。
  /// 这里复用同一个字形（codePoint / 字体不变 → LTR 零视觉漂移），只把
  /// `matchTextDirection` 置真：`Icon` 在 RTL 下自动左右镜像。
  // ★ 不能用 `const`：`IconData` 的构造参数里 `Icons.chevron_right.codePoint`
  //   不是常量表达式（Dart const eval 不允许读常量对象的属性）→ 改 `final`；
  //   调用点 `const Icon(…)` 相应去掉 const。
  static final IconData chevronRight = IconData(
    Icons.chevron_right.codePoint,
    fontFamily: Icons.chevron_right.fontFamily,
    fontPackage: Icons.chevron_right.fontPackage,
    matchTextDirection: true,
  );

  /// 圆点 / 状态小圆点。
  static const IconData circle = Icons.circle;

  /// 清理（实心）。
  static const IconData cleaningServices = Icons.cleaning_services;

  /// 清理（空心）。
  static const IconData cleaningServicesOutlined =
      Icons.cleaning_services_outlined;

  /// 关闭 / 取消。
  static const IconData close = Icons.close;

  /// 代码（实心尖括号）。
  static const IconData code = Icons.code;

  /// 代码（空心尖括号）。
  static const IconData codeOutlined = Icons.code_outlined;

  /// 单个提交。
  static const IconData commit = Icons.commit;

  /// 方框（裁剪框）。
  static const IconData cropSquare = Icons.crop_square;

  /// 数据用量。
  static const IconData dataUsage = Icons.data_usage;

  /// 批量删除 / 清空。
  static const IconData deleteSweepOutlined = Icons.delete_sweep_outlined;

  /// 文档 / 说明文件（空心）。
  static const IconData descriptionOutlined = Icons.description_outlined;

  /// DNS / 服务器。
  static const IconData dnsOutlined = Icons.dns_outlined;

  /// 完成（对勾）。
  static const IconData done = Icons.done;

  /// 全部完成（双对勾）。
  static const IconData doneAll = Icons.done_all;

  /// 下载（实心）。
  static const IconData download = Icons.download;

  /// 下载（空心）。
  static const IconData downloadOutlined = Icons.download_outlined;

  /// 移动文件。
  static const IconData driveFileMoveOutline = Icons.drive_file_move_outline;

  /// 重命名文件。
  static const IconData driveFileRenameOutline =
      Icons.drive_file_rename_outline;

  /// 编辑位置。
  static const IconData editLocationAltOutlined =
      Icons.edit_location_alt_outlined;

  /// 编辑备注。
  static const IconData editNote = Icons.edit_note;

  /// 编辑（空心）。
  static const IconData editOutlined = Icons.edit_outlined;

  /// 错误（实心圆感叹）。
  static const IconData error = Icons.error;

  /// 错误（空心圆感叹）。
  static const IconData errorOutline = Icons.error_outline;

  /// 事件 / 日期。
  static const IconData eventOutlined = Icons.event_outlined;

  /// 收起（上尖括号）。
  static const IconData expandLess = Icons.expand_less;

  /// 展开（下尖括号）。
  static const IconData expandMore = Icons.expand_more;

  /// 喜爱（实心）。
  static const IconData favorite = Icons.favorite;

  /// 喜爱（空心）。
  static const IconData favoriteOutline = Icons.favorite_outline;

  /// 打开文件。
  static const IconData fileOpenOutlined = Icons.file_open_outlined;

  /// 清除筛选。
  static const IconData filterAltOffOutlined = Icons.filter_alt_off_outlined;

  /// 无筛选。
  static const IconData filterNone = Icons.filter_none;

  /// 旗标 / 举报。
  static const IconData flagOutlined = Icons.flag_outlined;

  /// 文件夹（实心）。
  static const IconData folder = Icons.folder;

  /// 打开文件夹（实心）。
  static const IconData folderOpen = Icons.folder_open;

  /// 打开文件夹（空心）。
  static const IconData folderOpenOutlined = Icons.folder_open_outlined;

  /// 文件夹（空心）。
  static const IconData folderOutlined = Icons.folder_outlined;

  /// 特殊文件夹。
  static const IconData folderSpecialOutlined = Icons.folder_special_outlined;

  /// 压缩包（zip）。
  static const IconData folderZipOutlined = Icons.folder_zip_outlined;

  /// 字体 / 字体下载。
  static const IconData fontDownloadOutlined = Icons.font_download_outlined;

  /// 引用。
  static const IconData formatQuote = Icons.format_quote;

  /// 裁定（实心）。
  static const IconData gavel = Icons.gavel;

  /// 裁定（空心）。
  static const IconData gavelOutlined = Icons.gavel_outlined;

  /// 帮助（圆圈问号）。
  static const IconData helpOutline = Icons.help_outline;

  /// 历史记录。
  static const IconData history = Icons.history;

  /// 等待中（沙漏）。
  static const IconData hourglassEmpty = Icons.hourglass_empty;

  /// 枢纽 / 关联网络。
  static const IconData hubOutlined = Icons.hub_outlined;

  /// 图片不可用。
  static const IconData imageNotSupportedOutlined =
      Icons.image_not_supported_outlined;

  /// 图片（空心）。
  static const IconData imageOutlined = Icons.image_outlined;

  /// 收件箱。
  static const IconData inboxOutlined = Icons.inbox_outlined;

  /// 信息 / 说明（圆圈 i）。
  static const IconData infoOutline = Icons.info_outline;

  /// 文件。
  static const IconData insertDriveFileOutlined =
      Icons.insert_drive_file_outlined;

  /// 洞察 / 趋势。
  static const IconData insights = Icons.insights;

  /// 归档 / 库存箱。
  static const IconData inventory2Outlined = Icons.inventory_2_outlined;

  /// 密钥（实心）。
  static const IconData key = Icons.key;

  /// 键盘下箭头。
  static const IconData keyboardArrowDown = Icons.keyboard_arrow_down;

  /// 键盘上箭头。
  static const IconData keyboardArrowUp = Icons.keyboard_arrow_up;

  /// 密钥（空心）。
  static const IconData keyOutlined = Icons.key_outlined;

  /// 标签（空心）。
  static const IconData labelOutline = Icons.label_outline;

  /// 链接（仅静态 URL 展示，动作复制用 copy）。
  static const IconData link = Icons.link;

  /// 链接失效。
  static const IconData linkOff = Icons.link_off;

  /// 链接（空心）。
  static const IconData linkOutlined = Icons.link_outlined;

  /// 标签 / 价签（空心）。
  static const IconData localOfferOutlined = Icons.local_offer_outlined;

  /// 位置。
  static const IconData locationOnOutlined = Icons.location_on_outlined;

  /// 已解锁 / 未锁定。
  static const IconData lockOpen = Icons.lock_open;

  /// 锁定（空心）。
  static const IconData lockOutline = Icons.lock_outline;

  /// 退出登录。
  static const IconData logout = Icons.logout;

  /// 管理账户。
  static const IconData manageAccountsOutlined = Icons.manage_accounts_outlined;

  /// 邮件已读。
  static const IconData markEmailReadOutlined = Icons.mark_email_read_outlined;

  /// 更多（横排三点）。
  static const IconData moreHoriz = Icons.more_horiz;

  /// 更多（竖排三点）。
  static const IconData moreVert = Icons.more_vert;

  /// 多段路径（里程碑）。
  static const IconData multipleStop = Icons.multiple_stop;

  /// 音乐。
  static const IconData musicNoteOutlined = Icons.music_note_outlined;

  /// 新版本 / 新发布。
  static const IconData newReleasesOutlined = Icons.new_releases_outlined;

  /// 笔记。
  static const IconData notes = Icons.notes;

  /// 通知（有新提醒）。
  static const IconData notificationsActiveOutlined =
      Icons.notifications_active_outlined;

  /// 通知（实心，无未读）。
  static const IconData notificationsNone = Icons.notifications_none;

  /// 通知（空心，无未读）。
  static const IconData notificationsNoneOutlined =
      Icons.notifications_none_outlined;

  /// 通知（空心）。
  static const IconData notificationsOutlined = Icons.notifications_outlined;

  /// 暂停。
  static const IconData pause = Icons.pause;

  /// 成员 / 多人（空心）。
  static const IconData peopleOutline = Icons.people_outline;

  /// 用户（实心）。
  static const IconData person = Icons.person;

  /// 添加用户。
  static const IconData personAddAlt = Icons.person_add_alt;

  /// 用户已停用。
  static const IconData personOffOutlined = Icons.person_off_outlined;

  /// 用户（空心）。
  static const IconData personOutline = Icons.person_outline;

  /// Android 手机。
  static const IconData phoneAndroid = Icons.phone_android;

  /// 播放。
  static const IconData playArrow = Icons.play_arrow;

  /// 播放（圆形空心）。
  static const IconData playCircleOutline = Icons.play_circle_outline;

  /// 预览。
  static const IconData previewOutlined = Icons.preview_outlined;

  /// 隐私说明。
  static const IconData privacyTipOutlined = Icons.privacy_tip_outlined;

  /// 公开（实心地球）。
  static const IconData public = Icons.public;

  /// 公开（空心地球）。
  static const IconData publicOutlined = Icons.public_outlined;

  /// 单选已选中。
  static const IconData radioButtonChecked = Icons.radio_button_checked;

  /// 单选未选中。
  static const IconData radioButtonUnchecked = Icons.radio_button_unchecked;

  /// 回执 / 明细单。
  static const IconData receiptLong = Icons.receipt_long;

  /// 重做。
  static const IconData redo = Icons.redo;

  /// 移除（减号）。
  static const IconData remove = Icons.remove;

  /// 移除（圆形空心叉）。
  static const IconData removeCircleOutline = Icons.remove_circle_outline;

  /// 保存（空心）。
  static const IconData saveOutlined = Icons.save_outlined;

  /// 计划 / 定时。
  static const IconData schedule = Icons.schedule;

  /// 教程 / 学校。
  static const IconData schoolOutlined = Icons.school_outlined;

  /// 搜索。
  static const IconData search = Icons.search;

  /// 无搜索结果。
  static const IconData searchOff = Icons.search_off;

  /// 安全。
  static const IconData security = Icons.security;

  /// 标签 / 价签（空心）。
  static const IconData sellOutlined = Icons.sell_outlined;

  /// 恢复默认设置。
  static const IconData settingsBackupRestore = Icons.settings_backup_restore;

  /// 设置（空心）。
  static const IconData settingsOutlined = Icons.settings_outlined;

  /// 智能体 / 机器人。
  static const IconData smartToyOutlined = Icons.smart_toy_outlined;

  /// 速度 / 性能。
  static const IconData speed = Icons.speed;

  /// 星标（实心）。
  static const IconData star = Icons.star;

  /// 星标（空心边框）。
  static const IconData starBorder = Icons.star_border;

  /// 星标（空心描边）。
  static const IconData starOutline = Icons.star_outline;

  /// 存储。
  static const IconData storage = Icons.storage;

  /// 上下交换。
  static const IconData swapVert = Icons.swap_vert;

  /// 同步。
  static const IconData sync = Icons.sync;

  /// 系统更新 / 替换下载。
  static const IconData systemUpdateAlt = Icons.system_update_alt;

  /// 任务已完成（圆形对勾）。
  static const IconData taskAlt = Icons.task_alt;

  /// 任务（空心）。
  static const IconData taskOutlined = Icons.task_outlined;

  /// 标题。
  static const IconData title = Icons.title;

  /// 翻译。
  static const IconData translate = Icons.translate;

  /// 调整 / 参数。
  static const IconData tune = Icons.tune;

  /// 撤销。
  static const IconData undo = Icons.undo;

  /// 展开全部（双下箭头）。
  static const IconData unfoldMore = Icons.unfold_more;

  /// 更新。
  static const IconData update = Icons.update;

  /// 已验证（徽章）。
  static const IconData verifiedOutlined = Icons.verified_outlined;

  /// 可见（实心眼）。
  static const IconData visibility = Icons.visibility;

  /// 隐藏（闭眼）。
  static const IconData visibilityOff = Icons.visibility_off;

  /// 可见（空心眼）。
  static const IconData visibilityOutlined = Icons.visibility_outlined;

  /// 警告（空心三角）。
  static const IconData warningAmberOutlined = Icons.warning_amber_outlined;

  /// 警告（实心圆角三角）。
  static const IconData warningAmberRounded = Icons.warning_amber_rounded;

  /// 自动换行。
  static const IconData wrapText = Icons.wrap_text;
}

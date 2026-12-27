/// L0.5 契约层 · **权限串常量**（`permission.<域>.<动作>`）与登记校验。
///
/// ## 与能力（`lib/contract/capability.dart`）的分工
/// - **能力**（`storage.delete` / `audio.record` …）描述「Mod 想做什么」，
///   风险等级挂在能力描述符上；
/// - **权限串**（`permission.*`）描述「用户/宿主授权的那一张凭据」。
///
/// ★ 批2B #11：当前运行期**授权快照的键是能力 id**（`ModPermGateway` 的
///   `_grants` 以 `OgLCapabilities` 的 id 为键，审计记录的 `capability`
///   也是能力 id），不是本表的 `permission.*` 串。本表因此是**预留/展示
///   层口径**（设置页分类、将来的用户授权 UI 用），改它不会改变任何裁决；
///   新增 dangerous 能力时仍须以 `capability.dart` 为准。
///
/// 本文件是权限串的**唯一事实来源**：新增权限串先在此登记；
/// 未登记的权限串一律视为未知（`isKnownPermission == false`，默认拒绝）。
/// 纯常量与纯函数，不 import 任何库（`contract` 层禁止 Flutter 与 `dart:io`）。
library;

/// 权限串前缀。
const String kOgLPermissionPrefix = 'permission.';

/// 权限串常量表。
abstract final class OgLPermissions {
  /// 安装本地 Mod 包（写入 Mod 目录）。
  static const String modInstall = '${kOgLPermissionPrefix}mod.install';

  /// 启用 / 停用已安装 Mod。
  static const String modEnable = '${kOgLPermissionPrefix}mod.enable';

  /// 向宿主 UI slot 注册贡献。
  static const String modSlotRegister =
      '${kOgLPermissionPrefix}mod.slot.register';

  /// 删除本地数据（不可逆）。
  static const String storageDelete = '${kOgLPermissionPrefix}storage.delete';

  /// 录音（麦克风）。
  static const String audioRecord = '${kOgLPermissionPrefix}audio.record';

  /// 经系统分享面板外发文本。
  static const String shareText = '${kOgLPermissionPrefix}share.text';

  /// 发系统通知。
  static const String notifyShow = '${kOgLPermissionPrefix}notify.show';

  /// 写仓库内容（提交文件 / 分支）。
  static const String repoWrite = '${kOgLPermissionPrefix}repo.write';

  /// 全部已登记权限串（稳定顺序，与上方常量一致）。
  static const List<String> all = <String>[
    modInstall,
    modEnable,
    modSlotRegister,
    storageDelete,
    audioRecord,
    shareText,
    notifyShow,
    repoWrite,
  ];

  /// 该权限串是否已登记。
  static bool isKnownPermission(String permissionId) =>
      all.contains(permissionId);

  /// 取权限串的域段（`permission.mod.install` → `mod`）；格式不对返回 `null`。
  static String? domainOf(String permissionId) {
    if (!permissionId.startsWith(kOgLPermissionPrefix)) {
      return null;
    }
    final String rest = permissionId.substring(kOgLPermissionPrefix.length);
    final int dot = rest.indexOf('.');
    if (dot <= 0 || dot == rest.length - 1) {
      return null;
    }
    return rest.substring(0, dot);
  }
}

/// 顶层便捷函数：等价于 [OgLPermissions.isKnownPermission]。
///
/// 供「只 import 一个顶层函数」的调用点使用（例如权限串解析器）。
bool isKnownPermission(String permissionId) =>
    OgLPermissions.isKnownPermission(permissionId);

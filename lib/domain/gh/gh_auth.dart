/// L2 中枢级 · API 逻辑：GitHub 认证（多账号 + 安全保险库 + **可观察状态**）。
///
/// ## 三条安全铁律
/// 1. **令牌只进保险库**（Android Keystore / Windows DPAPI / Linux libsecret），
///    绝不落普通 KV、绝不进日志、绝不进错误信息；
/// 2. **令牌永不进 `toString()`**：只输出脱敏形态（`ghp_****abcd`）；
/// 3. **元数据与密文分开存**：账号元数据（登录名/头像）可被清理，
///    而令牌必须**显式删除**才消失——避免"清缓存把令牌一起清了"。
///
/// ## 为什么是可观察的（[ChangeNotifier]）
/// 登录态此前只在入口一次性读取，导致：令牌失效（401）后无人全局处理、
/// 切号后各页各自刷新。现在认证是**单一可观察状态源**：
/// 外壳与页面订阅它，登录 / 失效 / 切号 / 登出都自动联动。
///
/// ## 依赖约定（分层规则）
/// 本文件只使用 `base` 层暴露的**接口类型**（[DiskVault] / [DiskKv]）；
/// 实例一律由装配层经 `BaseBridge` 注入，**绝不 `new` 底座实现**。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../kernel/contract/disk_store.dart';
import '../../kernel/contract/event_bus.dart';
import '../../kernel/diagnostics.dart';
import '../../kernel/log/og_l_log_file.dart';

/// 认证状态（**全局单一真相**）。
enum GhAuthState {
  /// 尚未探测。
  unknown,

  /// 未登录。
  signedOut,

  /// 登录流程进行中。
  signingIn,

  /// 已登录（令牌可用）。
  signedIn,

  /// 令牌失效（如 401）。
  expired,

  /// 游客模式（只读浏览公开内容）。
  guest,
}

/// 访问令牌（**刻意不可打印明文**）。
class GhToken {
  /// 创建令牌。
  const GhToken(this.value);

  /// 明文（只允许在构造请求头时短暂使用）。
  final String value;

  /// 脱敏展示。
  String get masked => value.length <= 8
      ? '****'
      : '${value.substring(0, 4)}****${value.substring(value.length - 4)}';

  /// 形态是否像 GitHub 令牌。
  ///
  /// 覆盖 GitHub 当前全部公开前缀：
  /// `ghp_`（个人）/ `gho_`（OAuth）/ `ghu_`（用户到服务器）/
  /// `ghs_`（服务器到服务器）/ `ghr_`（刷新）/ `github_pat_`（细粒度）。
  bool get looksValid =>
      value.startsWith('ghp_') ||
      value.startsWith('gho_') ||
      value.startsWith('ghu_') ||
      value.startsWith('ghs_') ||
      value.startsWith('ghr_') ||
      value.startsWith('github_pat_');

  /// **只暴露脱敏形态**。
  @override
  String toString() => 'GhToken($masked)';
}

/// GitHub 账号（**不含令牌**）。
class GhAccount {
  /// 创建账号。
  const GhAccount({
    required this.id,
    required this.login,
    this.name,
    this.avatarUrl,
    this.scopes = const <String>[],
    this.addedAt,
  });

  /// 由 JSON 构造。
  factory GhAccount.fromJson(Map<String, dynamic> json) => GhAccount(
        id: json['id'] is String ? json['id'] as String : '',
        login: json['login'] is String ? json['login'] as String : '',
        name: json['name'] is String ? json['name'] as String : null,
        avatarUrl:
            json['avatarUrl'] is String ? json['avatarUrl'] as String : null,
        scopes: json['scopes'] is List
            ? (json['scopes'] as List<Object?>).whereType<String>().toList()
            : const <String>[],
        addedAt: json['addedAt'] is String
            ? DateTime.tryParse(json['addedAt'] as String)
            : null,
      );

  /// 稳定 ID（用 GitHub 数字 ID 或登录名的派生值，保证同名不同号可区分）。
  final String id;

  /// 登录名。
  final String login;

  /// 昵称。
  final String? name;

  /// 头像。
  final String? avatarUrl;

  /// 令牌作用域（用于提前告知"缺哪个权限"）。
  final List<String> scopes;

  /// 添加时间。
  final DateTime? addedAt;

  /// 是否为该账号配置了写权限（`repo`）。
  ///
  /// ★ 审计 b4c #13：**默认拒绝**——作用域未知（`scopes` 为空，例如令牌式登录
  ///   没有回填作用域）不再默认放行。此前 `scopes.isEmpty` 返回 true，等于
  ///   "未知 ⇒ 可写"，fine-grained PAT 缺 `repo` 也会被当成可写。
  bool get canWrite => scopes.contains('repo');

  /// 序列化（**不含令牌**）。
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'login': login,
        if (name != null) 'name': name,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        'scopes': scopes,
        if (addedAt != null) 'addedAt': addedAt!.toIso8601String(),
      };

  /// 复制并覆盖部分字段。
  GhAccount copyWith({
    String? login,
    String? name,
    String? avatarUrl,
    List<String>? scopes,
  }) =>
      GhAccount(
        id: id,
        login: login ?? this.login,
        name: name ?? this.name,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        scopes: scopes ?? this.scopes,
        addedAt: addedAt,
      );

  @override
  String toString() => 'GhAccount($login)';
}

/// 认证服务（**可观察**）。
class GhAuthService extends ChangeNotifier {
  /// 创建服务。
  GhAuthService({
    required DiskVault vault,
    required DiskKv store,
    KernelDiagnostics? diagnostics,
  })  : _vault = vault,
        _store = store,
        _diagnostics = diagnostics;

  /// 账号元数据前缀。
  static const String accountPrefix = 'ogl.gh.account.';

  /// 损坏账号隔离前缀（**不在** [accountPrefix] 下，避免被再次枚举）。
  static const String corruptPrefix = 'ogl.gh.corrupt.';

  /// 当前账号键。
  static const String activeKey = 'ogl.gh.active';

  /// 令牌密文前缀（存在保险库里）。
  static const String secretPrefix = 'gh.token.';

  final DiskVault _vault;
  final DiskKv _store;
  KernelDiagnostics? _diagnostics;

  GhAuthState _state = GhAuthState.unknown;

  /// 会话级游客态：跳过登录后，本会话内所有「活跃账号」读取一律返回 null，
  /// 让页面侧 `activeAccount()` 与外壳的游客登录门同源（避免 expired 账号
  /// 元数据仍在时被当成已登录、拿失效令牌发请求）。不持久化——重启后重新探测。
  bool _guestMode = false;
  String? _stateReason;

  /// 账号元数据内存缓存：安全存储逐 key 读取很慢（几十 ms/次），
  /// 每次进入个人页都全量重读会明显卡顿。写操作（保存/删除）时失效，
  /// 因此不会出现"新增账号看不到"的陈旧。
  List<GhAccount>? _accountsCache;

  /// 当前认证状态。
  GhAuthState get state => _state;

  /// 状态说明（如 401 的原因）。
  String? get stateReason => _stateReason;

  /// 是否已登录（令牌可用）。
  bool get isSignedIn => _state == GhAuthState.signedIn;

  /// 绑定诊断中枢（装配阶段调用）。
  void attachDiagnostics(KernelDiagnostics diagnostics) {
    _diagnostics = diagnostics;
  }

  void _setState(GhAuthState next, {String? reason}) {
    // ★ B7-A-01：同值短路——refreshState 被 shell 的 auth 监听间接调用，
    //   无短路的 notify 会形成 refreshState → _onAuthChanged → _check →
    //   refreshState 的自激循环（每次 2 次 KV 读 + 1 次密钥库读）。
    if (_state == next && _stateReason == reason) {
      return;
    }
    _state = next;
    _stateReason = reason;
    notifyListeners();
  }

  /// 全部账号（按添加时间升序）。
  Future<List<GhAccount>> accounts() async {
    final List<GhAccount>? cached = _accountsCache;
    if (cached != null) {
      return cached;
    }
    final result = <GhAccount>[];
    for (final key in await _store.keys()) {
      if (!key.startsWith(accountPrefix)) {
        continue;
      }
      // 旧版把损坏账号写成 `<key>.corrupt`（仍带 accountPrefix），会被再次
      // 枚举成「损坏账号」并无限套娃。这里跳过旧后缀，且新隔离键改前缀。
      if (key.endsWith('.corrupt')) {
        continue;
      }
      final raw = await _store.read(key);
      if (raw == null) {
        continue;
      }
      // ★ 审计 b4c #11：崩溃 / 被杀 / 回滚失败的 `pending-*` 占位账号不得
      //   出现在账号列表里（用户会看到一条「登录中…」并可切过去）。令牌
      //   保留在保险库不动（不静默删凭据），但这里必须留痕。
      if (key.startsWith('${accountPrefix}pending-')) {
        _diagnostics?.warn(
          'AUTH',
          '跳过未完成的占位账号（登录未收敛）：'
              '${key.substring(accountPrefix.length)}',
          code: 'OGL-AUTH-104',
          data: <String, Object?>{
            'accountId': key.substring(accountPrefix.length),
          },
        );
        continue;
      }
      try {
        result.add(GhAccount.fromJson(jsonDecode(raw) as Map<String, dynamic>));
      } catch (error) {
        // ★ B5-A-14：结构损坏不再**静默删除**（与「失败必留痕」铁律冲突，
        //   且删除后该账号令牌成孤儿）。改为**隔离 + 告警**：加损坏前缀
        //   使其不再被枚举为账号，但数据保留可人工排查。
        // 隔离键放在 accountPrefix 之外（否则下一轮枚举又会把它当账号读）。
        await _store.write(
          '$corruptPrefix${key.substring(accountPrefix.length)}',
          raw,
        );
        await _store.remove(key);
        // domain 层不 import surface：用内核日志门面（B5-A-14 修复的分层
        // 更正——OgLAppLog 属 surface，此前误用会编译失败）。
        OgLLogFile.line(
          'AUTH',
          '账号元数据损坏，已隔离（令牌保留可排查）：$key（$error）',
          level: 'ERR',
        );
      }
    }
    result.sort((GhAccount a, GhAccount b) {
      final left = a.addedAt;
      final right = b.addedAt;
      if (left == null || right == null) {
        return a.login.compareTo(b.login);
      }
      return left.compareTo(right);
    });
    _accountsCache = result;
    return result;
  }

  /// 保存账号与其令牌（令牌进保险库，元数据进 KV）。
  ///
  /// 两个存储是分开写的：即使 KV 写失败，令牌也不会丢；
  /// 反之令牌写失败则**不落元数据**——避免出现"账号在、令牌不在"的假象。
  Future<void> saveAccount(GhAccount account, GhToken token) async {
    _accountsCache = null; // 写操作：失效缓存
    await _vault.writeSecret('$secretPrefix${account.id}', token.value);
    await _store.write(
      '$accountPrefix${account.id}',
      jsonEncode(account.toJson()),
    );
    // ★ 1B P1-1：保存账号（尤其是尚未激活的 pending-* 占位账号）不得清除
    //   游客态——只有 switchTo 写入 activeKey 后才真正离开游客模式。
    //   否则外壳 _check() 会读到旧 activeKey 把会话判成旧账号 signedIn。
    _diagnostics?.info(
      'AUTH',
      '账号已保存',
      code: 'OGL-AUTH-001',
      // 注意：只记登录名与脱敏令牌，绝不记明文。
      data: <String, Object?>{
        'login': account.login,
        'token': token.masked,
        'scopes': account.scopes,
      },
    );
    if (await activeAccountId() == account.id) {
      _setState(GhAuthState.signedIn);
    }
    // ★ 审计 b4c #15：已是 signedIn 时 `_setState` 同值短路不通知，覆盖更新
    //   已激活账号的元数据（头像/昵称）后界面会停在旧数据 → 这里无条件通知。
    notifyListeners();
  }

  /// 当前账号 ID（未设置返回 `null`）。
  Future<String?> activeAccountId() async {
    if (_guestMode) {
      return null;
    }
    // ★ 审计 b1c #6 根因：令牌已失效（expired）时，账号元数据仍在磁盘上，
    //   但对外必须视为「未登录」——否则页面会拿失效令牌发请求（必 401）、
    //   并把「已登录」的空态/CTA 判断全部算错。
    if (_state == GhAuthState.expired) {
      return null;
    }
    return await _store.read(activeKey);
  }

  /// 当前账号（未设置返回 `null`）。
  Future<GhAccount?> activeAccount() async {
    // 游客态下 activeAccountId() 已返回 null，这里无需再判 _guestMode。
    final id = await activeAccountId();
    if (id == null) {
      return null;
    }
    final raw = await _store.read('$accountPrefix$id');
    if (raw == null) {
      return null;
    }
    try {
      return GhAccount.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// 从磁盘刷新一次认证状态（启动时调用）。
  Future<void> refreshState() async {
    // ★ 审计 b4c #2：`expired` 是**会话级粘性终态**——401 判定令牌失效后，
    //   读盘不得把它冲回 signedOut（进而被下一次刷新"复活"成 signedIn）。
    //   只有显式动作能离开：`switchTo` / `saveAccount`（已激活）→ signedIn、
    //   `markGuest` → guest、`markSignedOut` → signedOut。
    if (_state == GhAuthState.expired) {
      return;
    }
    // ★ guest 是会话级显式状态：`activeAccountId()` 在游客态恒为 null，
    //   若不先返回会把 guest 冲成 signedOut（而 isGuest 仍为 true → 永久不一致）。
    if (_guestMode) {
      _setState(GhAuthState.guest, reason: '游客模式');
      return;
    }
    final id = await activeAccountId();
    if (id == null) {
      _setState(GhAuthState.signedOut);
      return;
    }
    if (id.startsWith('pending-')) {
      // ★ 1B P2-5：崩溃遗留的 pending-* 占位账号不能判成 signedIn（与外壳登录门分叉）。
      _setState(GhAuthState.expired, reason: '上次登录未完成');
      return;
    }
    final bool hasMeta = await _store.read('$accountPrefix$id') != null;
    final bool hasToken = await _vault.readSecret('$secretPrefix$id') != null;
    _setState(
      hasMeta && hasToken ? GhAuthState.signedIn : GhAuthState.expired,
      reason: hasMeta && hasToken ? null : (!hasMeta ? '账号元数据缺失' : '令牌缺失'),
    );
  }

  /// 标记为令牌失效（由 401 统一出口调用）。
  void markExpired([String reason = '令牌无效或已过期']) {
    if (_state == GhAuthState.expired) {
      return;
    }
    // ★ 审计 b4c #14：游客态没有"活跃令牌"，不该被判成令牌失效——
    //   否则会造出 `expired && isGuest` 的不一致组合（外壳按 guest 走、
    //   域层按 expired 走，两边各自得出结论）。不变量：expired ⇒ ¬guest。
    if (_guestMode) {
      return;
    }
    _diagnostics?.warn(
      'AUTH',
      '令牌已失效：$reason',
      code: 'OGL-AUTH-101',
    );
    _setState(GhAuthState.expired, reason: reason);
  }

  /// 标记为游客模式。
  void markGuest() {
    _guestMode = true;
    _setState(GhAuthState.guest, reason: '游客模式');
    // ★ v28.4（审计 C1#5）：进入游客态同样通知订阅者（此前只有 switchTo 发事件，
    //   进入游客态后缓存/页面不刷新）。
    OgLDomainBus.emit(OgLDomainEvents.accountSwitched, <String, Object?>{
      'accountId': null,
      'isGuest': true,
    });
  }

  /// 当前是否处于会话级游客态。
  bool get isGuest => _guestMode;

  /// 标记为未登录。
  void markSignedOut([String? reason]) {
    _guestMode = false;
    _setState(GhAuthState.signedOut, reason: reason);
  }

  /// 切换当前账号。
  ///
  /// **切换前校验令牌存在**：切到一个没有令牌的账号，
  /// 只会让用户以为"登录了"却处处 401。
  ///
  /// ★ 审计 b4c #10：另加两条前置——
  /// ① 拒绝 `pending-*` 占位账号（崩溃残留，外壳按"未登录"处理，切过去会
  ///    出现「已登录却停在登录页」）；只有登录流程自身（`allowPending: true`）
  ///    能切它，且此时状态记 `signingIn` 而不是 `signedIn`；
  /// ② 拒绝元数据缺失的账号（`switchTo` 会宣称 signedIn 而
  ///    `activeAccount()` 返回 null，出现「已登录却处处无账号」）。
  Future<bool> switchTo(String id, {bool allowPending = false}) async {
    if (id.startsWith('pending-') && !allowPending) {
      _diagnostics?.warn(
        'AUTH',
        '拒绝切到登录中的占位账号（pending-*）',
        code: 'OGL-AUTH-103',
        data: <String, Object?>{'accountId': id},
      );
      return false;
    }
    if (!await hasToken(id)) {
      _diagnostics?.warn(
        'AUTH',
        '拒绝切到无令牌的账号',
        code: 'OGL-AUTH-102',
        data: <String, Object?>{'accountId': id},
      );
      return false;
    }
    if (!allowPending && await _store.read('$accountPrefix$id') == null) {
      _diagnostics?.warn(
        'AUTH',
        '拒绝切到元数据缺失的账号',
        code: 'OGL-AUTH-105',
        data: <String, Object?>{'accountId': id},
      );
      return false;
    }
    await _store.write(activeKey, id);
    _guestMode = false; // 持久化成功后才退出游客态
    _diagnostics?.info(
      'AUTH',
      '账号已切换',
      code: 'OGL-AUTH-002',
      data: <String, Object?>{'accountId': id},
    );
    _setState(
      id.startsWith('pending-') ? GhAuthState.signingIn : GhAuthState.signedIn,
    );
    // ★ 审计 b1b #11：已在 signedIn 态切号时 _setState 会同值短路不 notify，
    //   这里无条件通知 ChangeNotifier 订阅者（如 client_shell 的 auth.state 监听）。
    notifyListeners();
    // ★ 架构升级 v2：通知订阅者（缓存/页面据此刷新）——事件不可变、无失败语义。
    OgLDomainBus.emit(OgLDomainEvents.accountSwitched, <String, Object?>{
      'accountId': id,
      'isGuest': false,
    });
    return true;
  }

  /// 取某账号的令牌。
  Future<GhToken?> tokenFor(String id) async {
    final value = await _vault.readSecret('$secretPrefix$id');
    if (value == null || value.isEmpty) {
      return null;
    }
    return GhToken(value);
  }

  /// 当前账号的令牌（最常用）。
  Future<GhToken?> activeToken() async {
    final id = await activeAccountId();
    if (id == null) {
      return null;
    }
    return tokenFor(id);
  }

  /// 是否已保存令牌（**不读取明文**）。
  Future<bool> hasToken(String id) async {
    final value = await _vault.readSecret('$secretPrefix$id');
    return value != null && value.isNotEmpty;
  }

  /// 删除账号：**先删令牌，再删元数据**。
  ///
  /// 顺序很关键：若先删元数据而令牌删除失败，
  /// 就会留下一个"看不见但还在"的令牌——那是安全事故。
  Future<void> removeAccount(String id) async {
    _accountsCache = null; // 写操作：失效缓存
    await _vault.deleteSecret('$secretPrefix$id');
    await _store.remove('$accountPrefix$id');
    // ★ 1批B P3-13：游客态下 activeAccountId() 恒 null，须比对原始 activeKey。
    final String? rawActive = await _store.read(activeKey);
    final bool wasGuest = _guestMode;
    final bool wasActive = rawActive == id || await activeAccountId() == id;
    if (wasActive) {
      await _store.remove(activeKey);
    }
    _diagnostics?.warn(
      'AUTH',
      '账号已删除',
      code: 'OGL-AUTH-003',
      data: <String, Object?>{'accountId': id},
    );
    if (wasActive) {
      if (wasGuest) {
        // ★ 1B P1-1：游客态删除账号后必须留在游客态，绝不自动 switchTo 旧账号。
        _setState(GhAuthState.guest, reason: '游客模式');
        return;
      }
      // 还有其它已登录账号时自动切换到第一个，而不是把用户踢回登录门
      // （switchTo 本就支持——删当前账号不该比切账号代价更大）。
      final remaining = await accounts();
      // 逐个尝试：remaining 里可能有"缺令牌"的账号，switchTo 会返回 false。
      // 此前忽略返回值 → activeKey 已删但 _state 仍是 signedIn，
      // 出现"显示已登录、实际无激活令牌"的不一致。
      for (final account in remaining) {
        if (await switchTo(account.id)) {
          return;
        }
      }
      _setState(GhAuthState.signedOut);
    } else {
      notifyListeners();
    }
  }

  /// 清空所有账号与其令牌（"退出全部"）。
  ///
  /// ★ 审计 b4c #12：不再逐条 `removeAccount`——那会为每个"当前账号"走一次
  ///   自动 switchTo（N 次 `signedIn` + N 条 `accountSwitched` 事件 + 反复清
  ///   缓存，登录门与主壳来回抖动）。这里一次性删干净，只在结尾落一次 signedOut。
  Future<int> removeAll() async {
    final list = await accounts();
    if (list.isEmpty) {
      _accountsCache = null;
      _setState(GhAuthState.signedOut);
      return 0;
    }
    try {
      await _store.remove(activeKey);
      for (final account in list) {
        // 顺序同 removeAccount：先删令牌，再删元数据（失败不留隐形令牌）。
        await _vault.deleteSecret('$secretPrefix${account.id}');
        await _store.remove('$accountPrefix${account.id}');
      }
      _diagnostics?.info(
        'AUTH',
        '已清空全部账号',
        code: 'OGL-AUTH-004',
        data: <String, Object?>{'count': list.length},
      );
    } finally {
      // 即便中途失败：缓存已不可信，下一次读取必须重扫。
      _accountsCache = null;
    }
    _guestMode = false;
    _setState(GhAuthState.signedOut);
    notifyListeners();
    OgLDomainBus.emit(OgLDomainEvents.accountSwitched, <String, Object?>{
      'accountId': null,
      'isGuest': false,
    });
    return list.length;
  }
}

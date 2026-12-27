/// L2 领域级 · Mod 入口沙箱（`ModSandbox`）：Isolate 隔离执行声明式入口。
///
/// ## 声明式入口（Dart Isolate 不能 eval 任意源码）
/// `ModManifest.entry` 指向的文件被当作**数据**读取，由宿主内置小解释器逐条
/// 回传宿主，经 `ModPermGateway`（默认拒绝）裁决后才执行：
///
/// ```json
/// {"protocol": 1, "instructions": [
///   {"op": "log", "msg": "hello"},                       // 能力 log.write
///   {"op": "probe", "capability": "storage.read"},       // 只走 gateway.check
///   {"op": "emit", "event": "mod.entry.ready", "payload": {"k": "v"}}
/// ]}                                                     // emit 能力 ui.slot
/// ```
///
/// ## 协议（纯数据消息；`Isolate.spawn` 不传闭包，入口是顶层函数）
/// 1. 宿主 `Isolate.spawn(modSandboxEntryMain, hostPort)`；
/// 2. 沙箱创建 `ReceivePort`，回报 `{type:'ready', port}`；
/// 3. 宿主下发 `{type:'init', modId, source}`（源码由调用方读好传入）；
/// 4. 沙箱解析脚本：有解析错误 → 直接 `{type:'done', errors}`；否则逐条发
///    `{type:'request', seq, op, ...}`，等宿主 `{type:'reply', seq, allowed,
///    reason}` 后才发下一条；未知指令宿主回 `not_allowed`；
/// 5. 结束发 `{type:'done', errors}`，宿主收敛为 [ModSandboxReport]。
///
/// ## 约束
/// - 纯 Dart，只依赖 `dart:async` / `dart:convert` / `dart:isolate` 与 mod 层
///   （不 import `package:flutter`，也不 import `dart:io`；Web 平台由调用方用
///   `kIsWeb` 传入 `enabled: false`）；
/// - **永不外抛**：spawn/解析/权限/超时/取消/Isolate 异常全部收敛到报告；
/// - 超时（默认 5s）与取消（[ModSandbox.cancel]）都会 `isolate.kill`；
/// - 不定义新的 contract 符号（公开类型仅在 mod 层内使用）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import '../kernel/contract/event_bus.dart';
import '../kernel/log/og_l_log_file.dart';
import 'mod_permission.dart';

/// 入口指令（宿主与沙箱之间传递的只读数据）。
class ModSandboxInstruction {
  /// 创建指令。
  const ModSandboxInstruction({
    required this.index,
    required this.op,
    this.capability,
    this.message,
    this.event,
    this.payload,
    this.resource,
  });

  /// 在脚本中的序号（从 0 开始）。
  final int index;

  /// 指令名（`log` / `probe` / `emit`；未知值由宿主返回 `not_allowed`）。
  final String op;

  /// `probe` 的目标能力。
  final String? capability;

  /// `log` 的消息文本。
  final String? message;

  /// `emit` 的事件名。
  final String? event;

  /// `emit` 的可选负载（JSON 安全值）。
  final Map<String, Object?>? payload;

  /// 可选资源范围（透传给网关 `resource`）。
  final String? resource;

  @override
  String toString() => 'ModSandboxInstruction(#$index, $op)';
}

/// 一条指令的裁决/执行结果（不可变值对象）。
class ModSandboxInstructionOutcome {
  /// 创建结果。
  const ModSandboxInstructionOutcome({
    required this.index,
    required this.op,
    required this.allowed,
    required this.reason,
    this.executed = false,
  });

  /// 对应指令序号。
  final int index;

  /// 指令名。
  final String op;

  /// 是否被允许（网关裁决通过）。
  final bool allowed;

  /// 裁决/失败原因（允许时为 [ModPermReason.allowed]）。
  final String reason;

  /// 是否真正执行了动作（拒绝/仅 probe 时为 `false`）。
  final bool executed;

  /// JSON 安全值。
  Map<String, Object?> toJson() => <String, Object?>{
        'index': index,
        'op': op,
        'allowed': allowed,
        'reason': reason,
        'executed': executed,
      };

  @override
  String toString() =>
      'ModSandboxInstructionOutcome(#$index, $op, allowed=$allowed, '
      'reason=$reason, executed=$executed)';
}

/// Mod 入口 `emit` 是否落在**宿主保留给 Mod 的命名空间**（`mod.<name>`）。
///
/// 契约：事件名必须是 `mod.` 前缀且冒号后至少一段；宿主自有事件
/// （`mod.stateChanged` / `mod.trustWarning` / `account.switched` …）一律拒绝，
/// 防 Mod 伪造宿主事件。
bool isModOwnedEvent(String event) {
  if (!event.startsWith('mod.') || event.length <= 4) {
    return false;
  }
  const Set<String> reserved = <String>{
    OgLDomainEvents.modStateChanged,
    OgLDomainEvents.modTrustWarning,
  };
  return !reserved.contains(event) && !event.contains(' ');
}

/// 沙箱内 `emit` 目标事件名不在 Mod 自有的 `mod.<name>` 命名空间（内部信号）。
class ModSandboxEmitRejected implements Exception {
  /// 创建信号。
  const ModSandboxEmitRejected();
}

/// 沙箱已超时 / 被宿主取消时用于中止在途仲裁的内部信号（审计 b4a #11）。
class ModSandboxCanceled implements Exception {
  /// 创建信号。
  const ModSandboxCanceled();
}

/// 沙箱未登记指令/拒绝时使用的稳定原因。
abstract final class ModSandboxReason {
  /// 未知指令一律拒绝（宿主兜底）。
  static const String notAllowed = 'not_allowed';
}

/// 一次入口沙箱执行的报告（**永不外抛异常**，失败体现在字段上）。
class ModSandboxReport {
  /// 创建报告（防御性复制全部列表）。
  ModSandboxReport({
    this.timedOut = false,
    this.cancelled = false,
    this.disabled = false,
    List<String> errors = const <String>[],
    List<ModSandboxInstructionOutcome> outcomes =
        const <ModSandboxInstructionOutcome>[],
    List<String> logs = const <String>[],
    List<String> emitted = const <String>[],
  })  : errors = List<String>.unmodifiable(errors),
        outcomes = List<ModSandboxInstructionOutcome>.unmodifiable(outcomes),
        logs = List<String>.unmodifiable(logs),
        emitted = List<String>.unmodifiable(emitted);

  /// 是否超时（Isolate 已被 kill）。
  final bool timedOut;

  /// 是否被调用方取消（Isolate 已被 kill）。
  final bool cancelled;

  /// 平台禁用沙箱（Web 等无 Isolate 环境）时为 `true`。
  final bool disabled;

  /// 解析/沙箱错误列表（每条带 `OGL-MOD-54x` 码）。
  final List<String> errors;

  /// 各指令的裁决/执行结果（按序号升序）。
  final List<ModSandboxInstructionOutcome> outcomes;

  /// 宿主实际写入日志的 `log` 指令消息（仅允许的）。
  final List<String> logs;

  /// 宿主实际收到的事件名（仅允许的 `emit`）。
  final List<String> emitted;

  /// 入口指令条数。
  int get instructionCount => outcomes.length;

  /// 是否整体成功：未超时/取消/禁用、无错误、全部指令被允许。
  bool get ok =>
      !timedOut &&
      !cancelled &&
      !disabled &&
      errors.isEmpty &&
      outcomes.every(
        (ModSandboxInstructionOutcome outcome) => outcome.allowed,
      );

  /// 一行诊断摘要（供宿主日志）。
  String get summary {
    final List<String> tail = errors.length > 3 ? errors.sublist(0, 3) : errors;
    return 'ok=$ok timedOut=$timedOut cancelled=$cancelled '
        'disabled=$disabled instructions=${outcomes.length} '
        'logs=${logs.length} emitted=${emitted.length}'
        '${tail.isEmpty ? '' : ' errors=${tail.join(' | ')}'}';
  }

  /// JSON 安全值。
  Map<String, Object?> toJson() => <String, Object?>{
        'ok': ok,
        'timedOut': timedOut,
        'cancelled': cancelled,
        'disabled': disabled,
        'errors': errors,
        'outcomes': <Map<String, Object?>>[
          for (final ModSandboxInstructionOutcome outcome in outcomes)
            outcome.toJson(),
        ],
        'logs': logs,
        'emitted': emitted,
      };

  @override
  String toString() => 'ModSandboxReport($summary)';
}

/// 解析后的入口脚本（指令 + 解析错误；两者互斥：有错即无指令）。
class ModSandboxScript {
  /// 创建脚本。
  ModSandboxScript({
    List<ModSandboxInstruction> instructions = const <ModSandboxInstruction>[],
    List<String> errors = const <String>[],
  })  : instructions = List<ModSandboxInstruction>.unmodifiable(instructions),
        errors = List<String>.unmodifiable(errors);

  /// 指令列表（解析有错时为空）。
  final List<ModSandboxInstruction> instructions;

  /// 解析错误（空表示合法）。
  final List<String> errors;

  /// 解析入口源码；**永不抛出**（任何畸形输入 → `errors` 非空）。
  static ModSandboxScript parse(String source) {
    final List<ModSandboxInstruction> instructions = <ModSandboxInstruction>[];
    final List<String> errors = <String>[];
    if (source.trim().isEmpty) {
      errors.add('OGL-MOD-530 入口内容为空');
      return ModSandboxScript(errors: errors);
    }
    if (source.length > ModSandbox.maxEntryChars) {
      errors.add('OGL-MOD-530 入口内容超过上限 ${ModSandbox.maxEntryChars} 字符');
      return ModSandboxScript(errors: errors);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(source);
    } catch (_) {
      errors.add('OGL-MOD-531 入口不是合法 JSON');
      return ModSandboxScript(errors: errors);
    }
    if (decoded is! Map<Object?, Object?>) {
      errors.add('OGL-MOD-531 入口根节点必须是 JSON 对象');
      return ModSandboxScript(errors: errors);
    }
    final Object? protocol = decoded['protocol'];
    if (protocol is! int || protocol != ModSandbox.protocolVersion) {
      errors.add('OGL-MOD-532 不支持的入口协议版本：$protocol');
    }
    final Object? rawInstructions = decoded['instructions'];
    if (rawInstructions is! List<Object?>) {
      errors.add('OGL-MOD-533 入口缺少 instructions 数组');
      return ModSandboxScript(errors: errors);
    }
    if (rawInstructions.length > ModSandbox.maxInstructions) {
      errors.add(
        'OGL-MOD-533 入口指令数超过上限 ${ModSandbox.maxInstructions}',
      );
      return ModSandboxScript(errors: errors);
    }
    for (int i = 0; i < rawInstructions.length; i++) {
      final Object? raw = rawInstructions[i];
      if (raw is! Map<Object?, Object?>) {
        errors.add('OGL-MOD-534 第 $i 条指令不是对象');
        continue;
      }
      final Object? rawOp = raw['op'];
      if (rawOp is! String || rawOp.isEmpty || rawOp.length > 32) {
        errors.add('OGL-MOD-534 第 $i 条指令缺少合法 op');
        continue;
      }
      final Object? rawCapability = raw['capability'];
      final Object? rawResource = raw['resource'];
      if ((rawCapability != null && rawCapability is! String) ||
          (rawResource != null && rawResource is! String)) {
        errors.add('OGL-MOD-534 第 $i 条指令 capability/resource 类型非法');
        continue;
      }
      String? message;
      String? event;
      Map<String, Object?>? payload;
      bool bad = false;
      if (rawOp == 'log') {
        final Object? rawMsg = raw['msg'];
        if (rawMsg is! String || rawMsg.length > ModSandbox.maxMessageChars) {
          errors.add('OGL-MOD-534 第 $i 条 log 指令缺少合法 msg');
          bad = true;
        } else {
          message = rawMsg;
        }
      } else if (rawOp == 'emit') {
        final Object? rawEvent = raw['event'];
        if (rawEvent is! String || rawEvent.isEmpty || rawEvent.length > 128) {
          errors.add('OGL-MOD-534 第 $i 条 emit 指令缺少合法 event');
          bad = true;
        } else {
          event = rawEvent;
        }
        final Object? rawPayload = raw['payload'];
        if (rawPayload != null) {
          if (rawPayload is! Map<Object?, Object?>) {
            errors.add('OGL-MOD-534 第 $i 条 emit 的 payload 必须是对象');
            bad = true;
          } else {
            payload = <String, Object?>{
              for (final MapEntry<Object?, Object?> entry in rawPayload.entries)
                '${entry.key}': entry.value,
            };
          }
        }
      } else if (rawOp == 'probe') {
        if (rawCapability is! String || rawCapability.isEmpty) {
          errors.add('OGL-MOD-534 第 $i 条 probe 指令缺少 capability');
          bad = true;
        }
      }
      if (bad) {
        continue;
      }
      instructions.add(
        ModSandboxInstruction(
          index: i,
          op: rawOp,
          capability: rawCapability as String?,
          message: message,
          event: event,
          payload: payload,
          resource: rawResource as String?,
        ),
      );
    }
    if (errors.isNotEmpty) {
      return ModSandboxScript(errors: errors);
    }
    return ModSandboxScript(instructions: instructions);
  }

  @override
  String toString() => 'ModSandboxScript(instructions=${instructions.length}, '
      'errors=${errors.length})';
}

/// 允许指令执行时的宿主动作钩子（在网关放行之后调用；测试可注入挂起）。
typedef ModSandboxExecution = Future<void> Function(
  ModSandboxInstruction instruction,
);

/// Mod 入口沙箱（每次执行一个实例；Isolate + 消息协议）。
class ModSandbox {
  /// 创建沙箱；[enabled] 由调用方按平台传入（Web 传 `false`），
  /// [timeout] 默认 5 秒，[onExecute] 可覆盖允许后的执行动作。
  ModSandbox({
    this.timeout = const Duration(seconds: 5),
    this.enabled = true,
    this.onExecute,
  });

  /// 入口协议版本。
  static const int protocolVersion = 1;

  /// 单次入口最多指令数。
  static const int maxInstructions = 64;

  /// 入口源码字符上限（与清单上限同量级）。
  static const int maxEntryChars = 64 * 1024;

  /// 单条日志消息字符上限。
  static const int maxMessageChars = 4096;

  /// 超时上限。
  final Duration timeout;

  /// 沙箱是否可用（Web 平台由宿主传 `false`）。
  final bool enabled;

  /// 允许后的可选执行钩子。
  final ModSandboxExecution? onExecute;

  Isolate? _isolate;
  Completer<ModSandboxReport>? _pending;
  void Function()? _forceFinish;

  /// 当前是否仍在运行。
  bool get isRunning => _pending != null && !(_pending?.isCompleted ?? true);

  /// 取消正在执行的入口（kill Isolate；报告 `cancelled == true`）。
  void cancel() {
    final void Function()? hook = _forceFinish;
    if (hook == null) {
      return;
    }
    hook();
  }

  /// 在隔离 Isolate 中执行入口源码，逐条经 [gateway] 裁决；**永不抛出**。
  Future<ModSandboxReport> run({
    required ModPermGateway gateway,
    required String modId,
    required String entrySource,
  }) async {
    if (!enabled) {
      return ModSandboxReport(
        disabled: true,
        errors: const <String>['OGL-MOD-542 当前平台不支持 Isolate 沙箱（已禁用）'],
      );
    }
    if (_pending != null) {
      return ModSandboxReport(
        errors: const <String>['OGL-MOD-543 同一沙箱实例不能并发运行'],
      );
    }
    final Completer<ModSandboxReport> completer = Completer<ModSandboxReport>();
    // ★ 审计 b4a #11：finish() 先立标志，让已在 `_arbitrate` 里的指令
    //   在下一个 await 之前/之后立刻退出，不再向领域总线发事件或写盘。
    bool finished = false;
    _pending = completer;
    final ReceivePort inbox = ReceivePort();
    final ReceivePort errorPort = ReceivePort();
    final List<String> errors = <String>[];
    final List<ModSandboxInstructionOutcome> outcomes =
        <ModSandboxInstructionOutcome>[];
    final List<String> logs = <String>[];
    final List<String> emitted = <String>[];
    SendPort? isolatePort;
    Timer? timer;

    ModSandboxReport snapshot({bool timedOut = false, bool cancelled = false}) {
      final List<ModSandboxInstructionOutcome> sorted =
          List<ModSandboxInstructionOutcome>.of(outcomes)
            ..sort(
              (ModSandboxInstructionOutcome a,
                      ModSandboxInstructionOutcome b) =>
                  a.index.compareTo(b.index),
            );
      return ModSandboxReport(
        timedOut: timedOut,
        cancelled: cancelled,
        errors: errors,
        outcomes: sorted,
        logs: logs,
        emitted: emitted,
      );
    }

    void finish(ModSandboxReport report) {
      if (finished || completer.isCompleted) {
        return;
      }
      finished = true;
      timer?.cancel();
      _forceFinish = null;
      _isolate?.kill(priority: Isolate.immediate);
      _isolate = null;
      _pending = null;
      inbox.close();
      errorPort.close();
      completer.complete(report);
    }

    _forceFinish = () {
      if (completer.isCompleted) {
        return;
      }
      errors.add('OGL-MOD-541 入口执行已取消');
      finish(snapshot(cancelled: true));
    };

    Future<void> handleRequest(ModSandboxInstruction instruction) async {
      if (finished) {
        return;
      }
      ModSandboxInstructionOutcome outcome;
      try {
        outcome = await _arbitrate(
          gateway: gateway,
          modId: modId,
          instruction: instruction,
          logs: logs,
          emitted: emitted,
          isFinished: () => finished,
        );
      } catch (_) {
        outcome = ModSandboxInstructionOutcome(
          index: instruction.index,
          op: instruction.op,
          allowed: false,
          reason: ModPermReason.internalError,
        );
      }
      if (finished || completer.isCompleted) {
        return;
      }
      outcomes.add(outcome);
      isolatePort?.send(<String, Object?>{
        'type': 'reply',
        'seq': outcome.index,
        'allowed': outcome.allowed,
        'reason': outcome.reason,
      });
    }

    inbox.listen((Object? raw) {
      if (finished || completer.isCompleted) {
        return;
      }
      if (raw is! Map<Object?, Object?>) {
        return;
      }
      final Object? type = raw['type'];
      if (type == 'ready') {
        final Object? port = raw['port'];
        if (port is! SendPort) {
          errors.add('OGL-MOD-544 沙箱握手失败（缺少回传端口）');
          finish(snapshot());
          return;
        }
        isolatePort = port;
        port.send(<String, Object?>{
          'type': 'init',
          'modId': modId,
          'source': entrySource,
        });
        return;
      }
      if (type == 'request') {
        final Object? rawSeq = raw['seq'];
        final Object? rawOp = raw['op'];
        if (rawSeq is! int || rawOp is! String) {
          return;
        }
        final ModSandboxInstruction instruction = _decodeInstruction(
          raw,
          rawSeq,
          rawOp,
        );
        unawaited(handleRequest(instruction));
        return;
      }
      if (type == 'done') {
        final Object? rawErrors = raw['errors'];
        if (rawErrors is List<Object?>) {
          for (final Object? item in rawErrors) {
            if (item is String) {
              errors.add(item);
            }
          }
        }
        finish(snapshot());
      }
    });

    errorPort.listen((Object? raw) {
      if (finished || completer.isCompleted) {
        return;
      }
      String detail = 'unknown';
      if (raw is List<Object?> && raw.isNotEmpty) {
        detail = '${raw.first}';
      } else if (raw != null) {
        detail = '$raw';
      }
      errors.add('OGL-MOD-545 沙箱隔离体异常：$detail');
      finish(snapshot());
    });

    timer = Timer(timeout, () {
      if (finished || completer.isCompleted) {
        return;
      }
      errors.add('OGL-MOD-540 入口执行超时（${timeout.inMilliseconds} ms）');
      finish(snapshot(timedOut: true));
    });

    try {
      final Isolate spawned = await Isolate.spawn<SendPort>(
        modSandboxEntryMain,
        inbox.sendPort,
        onError: errorPort.sendPort,
        errorsAreFatal: true,
        debugName: 'mod-sandbox-$modId',
      );
      if (finished || completer.isCompleted) {
        spawned.kill(priority: Isolate.immediate);
      } else {
        _isolate = spawned;
      }
    } catch (error) {
      if (!finished && !completer.isCompleted) {
        errors.add('OGL-MOD-546 沙箱启动失败：${error.runtimeType}');
        finish(snapshot());
      }
    }
    return completer.future;
  }

  ModSandboxInstruction _decodeInstruction(
    Map<Object?, Object?> raw,
    int seq,
    String op,
  ) {
    final Object? rawCapability = raw['capability'];
    final Object? rawMessage = raw['msg'];
    final Object? rawEvent = raw['event'];
    final Object? rawResource = raw['resource'];
    final Object? rawPayload = raw['payload'];
    Map<String, Object?>? payload;
    if (rawPayload is Map<Object?, Object?>) {
      payload = <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in rawPayload.entries)
          '${entry.key}': entry.value,
      };
    }
    return ModSandboxInstruction(
      index: seq,
      op: op,
      capability: rawCapability is String ? rawCapability : null,
      message: rawMessage is String ? rawMessage : null,
      event: rawEvent is String ? rawEvent : null,
      payload: payload,
      resource: rawResource is String ? rawResource : null,
    );
  }

  Future<ModSandboxInstructionOutcome> _arbitrate({
    required ModPermGateway gateway,
    required String modId,
    required ModSandboxInstruction instruction,
    required List<String> logs,
    required List<String> emitted,
    required bool Function() isFinished,
  }) async {
    if (isFinished()) {
      throw const ModSandboxCanceled();
    }
    final String op = instruction.op;
    if (op == 'log') {
      bool executed = false;
      try {
        await gateway.run<bool>(
          modId,
          ModCapability.logWrite,
          () async {
            final ModSandboxExecution? hook = onExecute;
            if (hook != null) {
              await hook(instruction);
            }
            // ★ 审计 b4a #11：await 钩子期间可能已超时 / 被宿主取消。
            if (isFinished()) {
              throw const ModSandboxCanceled();
            }
            final String line = instruction.message ?? '';
            logs.add(line);
            OgLLogFile.line('MOD', 'entry[$modId] $line');
            executed = true;
            return true;
          },
          resource: instruction.resource,
        );
        return ModSandboxInstructionOutcome(
          index: instruction.index,
          op: op,
          allowed: true,
          reason: ModPermReason.allowed,
          executed: executed,
        );
      } on ModPermissionDenied catch (denied) {
        return ModSandboxInstructionOutcome(
          index: instruction.index,
          op: op,
          allowed: false,
          reason: denied.reason,
        );
      } catch (_) {
        return ModSandboxInstructionOutcome(
          index: instruction.index,
          op: op,
          allowed: false,
          reason: ModPermReason.internalError,
          executed: executed,
        );
      }
    }
    if (op == 'emit') {
      bool executed = false;
      try {
        await gateway.run<bool>(
          modId,
          ModCapability.uiSlot,
          () async {
            final String event = instruction.event ?? '';
            // ★ 批2B #12：此前 emit 只进 `emitted` 列表，宿主什么也收不到。
            //   现在真的发到领域总线——但**只允许 Mod 自己的命名空间**
            //   （`mod.*` 且下划线以外的段），防止 Mod 伪造 `mod.stateChanged`
            //   这类宿主事件（其余宿主事件如 `account.switched` 不受影响）。
            if (!isModOwnedEvent(event)) {
              throw const ModSandboxEmitRejected();
            }
            final ModSandboxExecution? hook = onExecute;
            if (hook != null) {
              await hook(instruction);
            }
            // ★ 审计 b4a #11：await 钩子期间可能已超时 / 被宿主取消，
            //   绝不能再向领域总线发事件（副作用越界承诺）。
            if (isFinished()) {
              throw const ModSandboxCanceled();
            }
            OgLDomainBus.emit(
              OgLDomainEvents.modEntryEmitted,
              <String, Object?>{
                'modId': modId,
                'event': event,
                if (instruction.payload != null) 'payload': instruction.payload,
              },
            );
            emitted.add(event);
            executed = true;
            return true;
          },
          resource: instruction.resource,
        );
        return ModSandboxInstructionOutcome(
          index: instruction.index,
          op: op,
          allowed: true,
          reason: ModPermReason.allowed,
          executed: executed,
        );
      } on ModPermissionDenied catch (denied) {
        return ModSandboxInstructionOutcome(
          index: instruction.index,
          op: op,
          allowed: false,
          reason: denied.reason,
        );
      } catch (_) {
        return ModSandboxInstructionOutcome(
          index: instruction.index,
          op: op,
          allowed: false,
          reason: ModPermReason.internalError,
          executed: executed,
        );
      }
    }
    if (op == 'probe') {
      final ModPermDecision decision = gateway.check(
        modId,
        instruction.capability ?? '',
        resource: instruction.resource,
      );
      return ModSandboxInstructionOutcome(
        index: instruction.index,
        op: op,
        allowed: decision.allowed,
        reason: decision.reason,
      );
    }
    return ModSandboxInstructionOutcome(
      index: instruction.index,
      op: op,
      allowed: false,
      reason: ModSandboxReason.notAllowed,
    );
  }
}

/// 沙箱 Isolate 的顶层入口（**不捕获任何闭包**）：握手/逐条执行/自然退出。
void modSandboxEntryMain(SendPort hostPort) {
  final ReceivePort inbox = ReceivePort();
  Completer<Map<Object?, Object?>>? pendingReply;
  bool started = false;

  Future<Map<Object?, Object?>> request(Map<String, Object?> message) {
    final Completer<Map<Object?, Object?>> completer =
        Completer<Map<Object?, Object?>>();
    pendingReply = completer;
    hostPort.send(message);
    return completer.future;
  }

  inbox.listen((Object? raw) {
    if (raw is! Map<Object?, Object?>) {
      return;
    }
    final Object? type = raw['type'];
    if (type == 'reply') {
      final Completer<Map<Object?, Object?>>? pending = pendingReply;
      if (pending != null && !pending.isCompleted) {
        pendingReply = null;
        pending.complete(raw);
      }
      return;
    }
    if (type == 'init' && !started) {
      started = true;
      final Object? rawSource = raw['source'];
      final String source = rawSource is String ? rawSource : '';
      unawaited(
        _interpret(source, hostPort, request).whenComplete(() {
          inbox.close();
        }),
      );
    }
  });

  hostPort.send(<String, Object?>{'type': 'ready', 'port': inbox.sendPort});
}

Future<void> _interpret(
  String source,
  SendPort hostPort,
  Future<Map<Object?, Object?>> Function(Map<String, Object?>) request,
) async {
  final ModSandboxScript script = ModSandboxScript.parse(source);
  final List<String> errors = <String>[...script.errors];
  if (errors.isEmpty) {
    for (final ModSandboxInstruction instruction in script.instructions) {
      final Map<Object?, Object?> reply = await request(<String, Object?>{
        'type': 'request',
        'seq': instruction.index,
        'op': instruction.op,
        if (instruction.capability != null)
          'capability': instruction.capability,
        if (instruction.message != null) 'msg': instruction.message,
        if (instruction.event != null) 'event': instruction.event,
        if (instruction.payload != null) 'payload': instruction.payload,
        if (instruction.resource != null) 'resource': instruction.resource,
      });
      final Object? reason = reply['reason'];
      if (reason is! String) {
        errors.add('OGL-MOD-547 第 ${instruction.index} 条指令缺少裁决原因');
      }
    }
  }
  hostPort.send(<String, Object?>{
    'type': 'done',
    'errors': errors,
  });
}

/// L3 展示级 · 手动触发工作流（`workflow_dispatch`）。
///
/// R10：选中工作流后，**读取它的 YAML 声明**（`on.workflow_dispatch.inputs`），
/// 把必选参数 / 默认值 / 可选项**渲染成表单**，而不是让用户手写 `key=value`。
/// 仍保留“高级：直接输入”的入口，兼容无法解析（或私有语法）的情况。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yaml/yaml.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/format/gh_format.dart';
import '../controller/notice_center.dart';
import '../controller/state/action_runner.dart';
import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/page_kit.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/forms/og_l_form_padding.dart';
import '../view/widgets/rows/flat_list.dart';

/// 取 `workflow_dispatch_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'workflow_dispatch_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 一个 `workflow_dispatch` 参数声明。
class _WfInput {
  _WfInput({
    required this.name,
    this.description,
    this.required = false,
    this.defaultValue,
    this.type = 'string',
    this.options = const <String>[],
  });

  final String name;
  final String? description;
  final bool required;
  final String? defaultValue;
  final String type;
  final List<String> options;
}

/// 手动触发页。
class WorkflowDispatchPage extends StatefulWidget {
  /// 创建页面。
  const WorkflowDispatchPage({
    required this.surface,
    required this.fullName,
    required this.defaultBranch,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名。
  final String fullName;

  /// 默认分支（作为默认 ref）。
  final String defaultBranch;

  @override
  State<WorkflowDispatchPage> createState() => _WorkflowDispatchPageState();
}

class _WorkflowDispatchPageState extends State<WorkflowDispatchPage> {
  AsyncController<List<Map<String, dynamic>>>? _workflows;
  final TextEditingController _ref = TextEditingController();
  final TextEditingController _inputs = TextEditingController();
  String? _selected;
  String? _selectedPath;

  /// ★ v28.2：触发提交走标准写操作执行器（防重入 + 超时 + 结果分流）。
  ///
  /// ★ 审计 b3a #3：触发工作流**非幂等**（点了就真的在服务端跑一次），
  /// 超时只是「没等到结果」——原请求仍在途。此前超时立刻放开 busy，弱网下
  /// 再点一次会**重复触发同一工作流**。现在 busy 保持到原请求真正落地。
  late final ActionRunner _triggerRunner = ActionRunner(
    label: 'dispatchWorkflow',
    holdBusyOnTimeout: true,
    onLateResult: _onLateDispatch,
  );

  /// 超时后原请求最终落地（审计 b3a #3）：如实告知结果，别让用户以为
  /// 「超时 = 一定没触发」而再点一次。
  void _onLateDispatch(Object? value, Object? error) {
    if (!mounted) {
      return;
    }
    if (error != null) {
      _notifier.warning(
        _t('triggerFailedNoDispatch', {'error': ogLUserError(error)}),
      );
      return;
    }
    OgLAppLog.instance.result('Actions', _t('triggered'), widget.fullName);
    _notifier.success(_t('triggered'));
  }

  /// 提交是否在途：**唯一来源**是 [ActionRunner.busy]（页面不再自持 `_busy`）。
  /// 按钮禁用 / 列表点击锁定 / 「触发中…」态都读这一处。
  bool get _busy => _triggerRunner.busy;

  /// 解析出的参数表单状态。
  List<_WfInput> _form = const <_WfInput>[];
  final Map<String, TextEditingController> _formText =
      <String, TextEditingController>{};
  final Map<String, String> _formChoice = <String, String>{};
  final Map<String, bool> _formBool = <String, bool>{};
  bool _loadingForm = false;
  String? _formError;

  /// 表单请求代次：快速切换工作流时，**过期响应一律丢弃**，
  /// 避免"表单参数与所选工作流不符"。
  int _formRequestId = 0;

  /// 最近一次 `_loadForm` 实际使用的 ref（用于检测「改了 ref 但表单未重载」）。
  String _loadedRef = '';

  /// ref 变化防抖（P1-3：inputs 声明属于目标 ref 上的 YAML）。
  Timer? _refDebounce;

  @override
  void initState() {
    super.initState();
    _ref.text = widget.defaultBranch;
    // 任一输入变化都触发重建：`PopScope.canPop`（以及按钮可用态）依赖表单
    // 内容，否则输入后返回键仍按「未修改」直接放行（静默丢失输入）。
    _ref.addListener(_onFieldChanged);
    _inputs.addListener(_onFieldChanged);
    _triggerRunner.addListener(_onTriggerBusyChanged);
    _workflowsC().loadIfNeeded();
  }

  /// 执行器在途态变化 → 重建（提交按钮禁用 / 「触发中…」文案随 [ActionRunner.busy] 生效）。
  void _onTriggerBusyChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
  }

  /// 任一字段变化 → 重建（脏检查随输入即时生效）。
  void _onFieldChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    // ★ 5A P1-3：ref 文本变化 → 防抖后按新 ref 重新加载参数表单。
    // ui-allow: debounce — 输入防抖不是动画
    _refDebounce?.cancel();
    _refDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) {
        return;
      }
      final String path = _selectedPath ?? '';
      if (path.isEmpty || _ref.text.trim() == _loadedRef) {
        return;
      }
      unawaited(_loadForm(path));
    });
  }

  @override
  void dispose() {
    _refDebounce?.cancel();
    _workflows?.dispose();
    _triggerRunner.removeListener(_onTriggerBusyChanged);
    _triggerRunner.dispose();
    _ref.removeListener(_onFieldChanged);
    _inputs.removeListener(_onFieldChanged);
    _ref.dispose();
    _inputs.dispose();
    for (final TextEditingController c in _formText.values) {
      c.removeListener(_onFieldChanged);
      c.dispose();
    }
    super.dispose();
  }

  AsyncController<List<Map<String, dynamic>>> _workflowsC() {
    final existing = _workflows;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<List<Map<String, dynamic>>>(
      label: _t('title'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      loader: () => widget.surface.domain.api.workflows(widget.fullName),
    );
    _workflows = controller;
    return controller;
  }

  /// 解析 `on.workflow_dispatch.inputs`（YAML 1.2：`on` 作为普通键）。
  ///
  /// 兼容 `on:` 被解析成布尔键 `true` 的情况（部分 YAML 实现）。
  static List<_WfInput> _parseWorkflowInputs(String text) {
    final Object? doc = loadYaml(text);
    if (doc is! Map) {
      return const <_WfInput>[];
    }
    Object? on = doc['on'];
    on ??= doc[true];
    if (on is! Map) {
      // `on: workflow_dispatch`（无参数）或无法识别。
      return const <_WfInput>[];
    }
    Object? wd = on['workflow_dispatch'];
    wd ??= on[true];
    if (wd is! Map) {
      return const <_WfInput>[];
    }
    final Object? inputs = wd['inputs'];
    if (inputs is! Map) {
      return const <_WfInput>[];
    }
    final List<_WfInput> result = <_WfInput>[];
    for (final MapEntry<Object?, Object?> entry in inputs.entries) {
      final String name = '${entry.key}';
      final Object? cfg = entry.value;
      if (cfg is Map) {
        final Object? options = cfg['options'];
        result.add(
          _WfInput(
            name: name,
            description: cfg['description']?.toString(),
            required: cfg['required'] == true,
            defaultValue: cfg['default']?.toString(),
            type: cfg['type']?.toString() ?? 'string',
            options: options is List
                ? options.map((Object? o) => '$o').toList()
                : const <String>[],
          ),
        );
      } else {
        result.add(_WfInput(name: name));
      }
    }
    return result;
  }

  Future<void> _loadForm(String path) async {
    final int requestId = ++_formRequestId;
    setState(() {
      _loadingForm = true;
      _formError = null;
      _form = const <_WfInput>[];
      for (final TextEditingController c in _formText.values) {
        c.removeListener(_onFieldChanged);
        c.dispose();
      }
      _formText.clear();
      _formChoice.clear();
      _formBool.clear();
    });
    final String refUsed = _ref.text.trim();
    try {
      final String? text = await widget.surface.domain.api.rawFileText(
        widget.fullName,
        path,
        branch: refUsed.isEmpty ? null : refUsed,
      );
      if (!mounted || requestId != _formRequestId) {
        // 过期响应：期间用户已切换目标，这份表单不再对应当前所选工作流。
        return;
      }
      if (text == null) {
        setState(() {
          _loadingForm = false;
          _formError = _t('readFileFailed', {'path': path});
        });
        return;
      }
      _loadedRef = refUsed;
      final List<_WfInput> parsed = _parseWorkflowInputs(text);
      setState(() {
        _loadingForm = false;
        _form = parsed;
        for (final _WfInput input in parsed) {
          if (input.type == 'choice') {
            _formChoice[input.name] = input.defaultValue ??
                (input.options.isEmpty ? '' : input.options.first);
          } else if (input.type == 'boolean') {
            _formBool[input.name] = input.defaultValue == 'true';
          } else {
            final TextEditingController controller = TextEditingController(
              text: input.defaultValue ?? '',
            );
            controller.addListener(_onFieldChanged);
            _formText[input.name] = controller;
          }
        }
      });
    } catch (error) {
      if (!mounted || requestId != _formRequestId) {
        return;
      }
      setState(() {
        _loadingForm = false;
        _formError = _t('parseFailed', {'error': ogLUserError(error)});
      });
    }
  }

  /// 从下拉变更工作流时调用。
  ///
  /// 表单已修改（[_dirty]）且换的是**不同**工作流时，先确认放弃改动 ——
  /// 切换会重新加载 YAML 表单、清掉用户填写的参数，不允许静默丢弃。
  Future<void> _selectWorkflow(Map<String, dynamic> wf) async {
    final String nextPath = ghStr(wf, 'path');
    final String nextId = ghInt(wf, 'id').toString();
    if (nextPath == _selectedPath && nextId == _selected) {
      // ★ 5批A P2-4：重复点同一工作流不重载表单（否则清空已填参数）。
      return;
    }
    if (_dirty) {
      final bool? discard = await _confirmDiscard();
      if (discard != true || !mounted) {
        return;
      }
      // ★ 5批A P2-5：确认放弃后真正清掉改过的 ref 与手写 inputs。
      _inputs.clear();
      _ref.text = widget.defaultBranch;
      _loadedRef = '';
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _selected = nextId;
      _selectedPath = nextPath;
    });
    if (nextPath.isNotEmpty) {
      await _loadForm(nextPath);
    }
  }

  /// 表单 → inputs；缺必选即报错。
  Map<String, String> _collectFormInputs() {
    final Map<String, String> result = <String, String>{};
    final List<String> missing = <String>[];
    for (final _WfInput input in _form) {
      String value;
      if (input.type == 'choice') {
        value = _formChoice[input.name] ?? '';
      } else if (input.type == 'boolean') {
        value = (_formBool[input.name] ?? false) ? 'true' : 'false';
      } else {
        value = _formText[input.name]?.text.trim() ?? '';
      }
      if (value.isEmpty && input.required) {
        missing.add(input.name);
        continue;
      }
      if (value.isNotEmpty) {
        result[input.name] = value;
      }
    }
    if (missing.isNotEmpty) {
      throw FormatException(
        _t('missingRequired', {'names': missing.join('、')}),
      );
    }
    return result;
  }

  /// 解析“高级：直接输入”文本框（JSON 或每行 key=value）。
  Map<String, String> _parseManualInputs() {
    final String raw = _inputs.text.trim();
    if (raw.isEmpty) {
      return const <String, String>{};
    }
    if (raw.startsWith('{')) {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw FormatException(_t('inputsNotObject'));
      }
      return <String, String>{
        for (final MapEntry<Object?, Object?> e in decoded.entries)
          '${e.key}': '${e.value}',
      };
    }
    final Map<String, String> result = <String, String>{};
    for (final String line in raw.split('\n')) {
      final String trimmed = line.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      final int eq = trimmed.indexOf('=');
      if (eq <= 0) {
        throw FormatException(_t('eachLineKeyValue'));
      }
      result[trimmed.substring(0, eq).trim()] =
          trimmed.substring(eq + 1).trim();
    }
    return result;
  }

  Future<void> _submit() async {
    final String workflowIdOrFile = _selected ?? '';
    if (workflowIdOrFile.isEmpty) {
      _notifier.warning(_t('selectWorkflow'));
      return;
    }
    final String ref = _ref.text.trim();
    if (ref.isEmpty) {
      _notifier.warning(_t('refRequired'));
      return;
    }
    if (_loadingForm) {
      // 表单还在解析（inputs 声明未就绪）：不能按空表单提交。
      _notifier.info(_t('loadingFormHint'));
      return;
    }
    // ★ 5批A P1-2：YAML 读不到时绝不能按「无参数」提交。
    if (_formError != null) {
      _notifier.warning(_formError!);
      return;
    }
    if (ref != _loadedRef && (_selectedPath ?? '').isNotEmpty) {
      // ★ 批2C #4：目标 ref 变了必须重载表单，而重载会清空已填参数并按
      //   YAML 默认值重建 → 此前静默把用户输入换成默认值后直接触发。
      //   这里先确认（已有输入时），用户拒绝就取消本次触发。
      if (_formHasUserInput) {
        final bool? reload = await ogLConfirmDiscardChanges(context);
        if (reload != true || !mounted) {
          return;
        }
      }
      await _loadForm(_selectedPath!);
      if (!mounted) {
        return;
      }
      if (_loadingForm) {
        _notifier.info(_t('loadingFormHint'));
        return;
      }
      if (_formError != null) {
        _notifier.warning(_formError!);
        return;
      }
    }
    Map<String, String> inputs;
    try {
      inputs = <String, String>{
        ..._collectFormInputs(),
        ..._parseManualInputs(),
      };
    } on FormatException catch (error) {
      _notifier.warning(ogLUserError(error,
          area: '工作流', // i18n-allow: 日志区域名
          action: '解析输入')); // i18n-allow: 日志动作名
      return;
    }
    // 防重入 / 在途 busy / 超时 / 结果分流全部交给 [ActionRunner]：
    // 页面不再自持 `_busy`，也不再手写 try/catch 与错误提示路径。
    final ActionOutcome outcome = await _triggerRunner.run<void>(
      action: () => widget.surface.domain.api.dispatchWorkflow(
        widget.fullName,
        workflowIdOrFile: workflowIdOrFile,
        ref: ref,
        inputs: inputs,
      ),
      onSuccess: (void _) {
        OgLAppLog.instance.result('Actions', _t('triggered'), workflowIdOrFile);
        if (mounted) {
          Navigator.of(context).pop(true);
        }
      },
      onError: (Object error) {
        // ★ 审计 b3c #13：日志与上屏用**同一句**人话（只调一次 ogLUserError，
        //   它自己已落一次 failure 日志），别把同一次失败写两遍。
        final String shownMsg = ogLUserError(error);
        OgLAppLog.instance.add(
          'Actions',
          _t('triggerFailed', {'error': shownMsg}),
          severity: OgLNoticeSeverity.critical,
        );
        if (mounted) {
          _notifier.warning(_t('triggerFailedNoDispatch', {'error': shownMsg}));
        }
      },
    );
    // 已在途（[ActionOutcome.ignored]）：保持 busy 态与界面不变，等前一次结束。
    if (outcome == ActionOutcome.ignored) {
      return;
    }
  }

  /// 统一提示入口（Phase 5 后半收敛）：**提示长什么样、什么语气只有一处定义**
  /// （见 [OgLNotifier]，即 `surface/app/notifier.dart`）—— 本页不再自造 SnackBar。
  ///
  /// 语气分工：[OgLNotifier.success] 操作已生效 / [OgLNotifier.info] 普通说明 /
  /// [OgLNotifier.warning] 失败与"被拦下"（权限不足、目标不存在、写回失败…）。
  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

  /// 动态表单（`_form*`）里是否已有用户输入（与 YAML 默认值不同）。
  bool get _formHasUserInput {
    for (final _WfInput input in _form) {
      switch (input.type) {
        case 'choice':
          final String fallback =
              input.options.isEmpty ? '' : input.options.first;
          final String current = _formChoice[input.name] ?? fallback;
          if (current != (input.defaultValue ?? fallback)) {
            return true;
          }
        case 'boolean':
          final bool current = _formBool[input.name] ?? false;
          if (current != (input.defaultValue == 'true')) {
            return true;
          }
        default:
          final TextEditingController? controller = _formText[input.name];
          if (controller != null &&
              controller.text != (input.defaultValue ?? '')) {
            return true;
          }
      }
    }
    return false;
  }

  /// 表单是否已输入内容（任一输入与初始值不同）。
  bool get _dirty {
    if (_ref.text != widget.defaultBranch || _inputs.text.trim().isNotEmpty) {
      return true;
    }
    for (final _WfInput input in _form) {
      switch (input.type) {
        case 'choice':
          final String fallback =
              input.options.isEmpty ? '' : input.options.first;
          final String current = _formChoice[input.name] ?? fallback;
          final String initial = input.defaultValue ?? fallback;
          if (current != initial) {
            return true;
          }
        case 'boolean':
          final bool current = _formBool[input.name] ?? false;
          final bool initial = input.defaultValue == 'true';
          if (current != initial) {
            return true;
          }
        default:
          final TextEditingController? controller = _formText[input.name];
          if (controller == null) {
            continue;
          }
          if (controller.text != (input.defaultValue ?? '')) {
            return true;
          }
      }
    }
    return false;
  }

  /// 返回前的「放弃确认」（复用 `code_editor_page` 分片的既有文案，语义一致）。
  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return PopScope(
      // 返回时若表单已输入内容，先确认再离开 —— 不允许静默丢弃。
      // ★ 批2C #5：触发请求在途时同样禁止返回（否则结果被丢弃、无提示）。
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          return;
        }
        if (_busy) {
          return;
        }
        final bool? leave = await _confirmDiscard();
        if (leave == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      // ★ v28（PageKit 迁移 · 页面壳）：仅统一页面壳（AppBar / 720 限宽 / 安全区），
      //   状态机仍由本页持有 —— 动态参数表单（YAML 声明 → 文本/枚举/布尔控件）
      //   与 ref 防抖重载耦合，整页迁 [FormController] 风险过高，留待后续单列。
      child: OgLPageScaffold(
        appBar: OgLAppBar(
          title: Text(_t('manualTrigger')),
          actions: <Widget>[
            TextButton(
              onPressed: _busy ? null : _submit,
              // ★ v30 批5-C（AC-26）：「触发 / 触发中」文案淡入切换（不硬换）。
              child: OgLAnim.enabled(context)
                  ? OgLSurfaceSwitch(
                      child: KeyedSubtree(
                        key: ValueKey<bool>(_busy),
                        child: Text(_busy ? _t('triggering') : _t('trigger')),
                      ),
                    )
                  : Text(_busy ? _t('triggering') : _t('trigger')),
            ),
          ],
        ),
        body: AsyncView<List<Map<String, dynamic>>>(
          controller: _workflowsC(),
          emptyIcon: OgLIcons.playCircleOutline,
          emptyText: _t('noWorkflows'),
          emptyAction: FilledButton.tonal(
            onPressed: () => unawaited(_workflowsC().load()),
            child: Text(OgLI18n.instance.t('common', 'emptyActionRetry')),
          ),
          builder:
              (BuildContext context, List<Map<String, dynamic>> workflows) {
            if (_selected == null && workflows.isNotEmpty) {
              // 默认选中第一个工作流——不能在 build 中直接 setState，
              // 放到下一帧执行。
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _selected == null) {
                  unawaited(_selectWorkflow(workflows.first));
                }
              });
            }
            return ListView(
              padding: ogLFormPadding(context),
              children: OgLRevealList.of(context, <Widget>[
                // ★ v30 批6-A（V-14）：区块标题走 [OgLSectionHeader]（T2 + 自带下间距，
                //   故不补 `SizedBox(sm)`）；本页 `titleSmall` 归零。
                OgLSectionHeader(_t('title'), inset: true),
                Card(
                  elevation: 0,
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: OgLRadius.cMd,
                  ),
                  child: Column(
                    children: <Widget>[
                      for (final Map<String, dynamic> wf in workflows)
                        ListTile(
                          leading: Icon(
                            _selected == ghInt(wf, 'id').toString()
                                ? OgLIcons.radioButtonChecked
                                : OgLIcons.radioButtonUnchecked,
                          ),
                          title: Text(
                            ghStr(wf, 'name'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${ghStr(wf, 'path')} · ${ghStr(wf, 'state')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: _busy
                              ? null
                              : () => unawaited(_selectWorkflow(wf)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: OgLSpace.lg),
                // ★ v30 批6-A（V-14）：字段标签走 `labelText`（单行字段唯一形态）。
                TextField(
                  controller: _ref,
                  decoration: InputDecoration(
                    labelText: _t('refLabel'),
                    hintText: 'main',
                  ),
                ),
                const SizedBox(height: OgLSpace.lg),
                Row(
                  children: <Widget>[
                    // ★ v30 批6-A（V-14）：区块标题 → [OgLSectionHeader]。
                    Expanded(
                        child: OgLSectionHeader(_t('inputs'), inset: true)),
                    if (_loadingForm)
                      const SizedBox.square(
                        dimension: OgLIconSize.sm,
                        child: OgLInlineSpinner(size: OgLIconSize.sm),
                      ),
                  ],
                ),
                // ★ v30 批5-C（AC-25）：动态表单字段块作为**一个固定子项**整体
                //   淡入切换（此前 `..._formSection(theme)` 摊进子项列表 →
                //   字段硬出硬入，且后续子项下标漂移、被当成新项重播入场）。
                _formSlot(theme),
                const SizedBox(height: OgLSpace.lg),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  // ★ v30 批6-A（V-14）：折叠头用 T2，不再用 T3 `titleSmall`。
                  title: Text(
                    _t('advanced'),
                    style: theme.textTheme.titleMedium,
                  ),
                  childrenPadding: const EdgeInsets.only(
                    bottom: OgLSpace.sm,
                  ),
                  children: <Widget>[
                    TextField(
                      controller: _inputs,
                      minLines: 3,
                      maxLines: 8,
                      style: const TextStyle(
                        fontFamily: kOglMonoFamily,
                        fontSize: OgLFont.monoMd,
                      ),
                      decoration: InputDecoration(
                        hintText: _t('jsonHint'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: OgLSpace.sm),
                Text(
                  _t('dispatchHint') + _t('dispatchHint2'),
                  style: theme.textTheme.bodySmall,
                ),
              ]),
            );
          },
        ),
      ),
    );
  }

  /// 表单字段块的**固定槽位**：错误卡 / 加载中 / 无参数 / 字段列表作为一个
  /// 子项整体淡入切换（AC-25）；档位 0 / 减少动效时直接返回内容。
  Widget _formSlot(ThemeData theme) {
    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _formSection(theme),
    );
    if (!OgLAnim.enabled(context)) {
      return content;
    }
    return OgLSurfaceSwitch(
      child: KeyedSubtree(
        key: ValueKey<String>(
          '${_selectedPath ?? ''}|${_loadingForm ? -1 : _formRequestId}'
          '|${_formError != null}',
        ),
        child: content,
      ),
    );
  }

  /// 参数表单区：按类型渲染控件；无参数则给出说明。
  List<Widget> _formSection(ThemeData theme) {
    if (_formError != null) {
      return <Widget>[
        Card(
          color: theme.colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(OgLSpace.md),
            child: Text(_formError!, style: theme.textTheme.bodySmall),
          ),
        ),
      ];
    }
    if (_loadingForm) {
      // 解析中不能同时显示「此工作流没有参数」。
      return const <Widget>[];
    }
    if (_form.isEmpty) {
      return <Widget>[Text(_t('noInputs'), style: theme.textTheme.bodySmall)];
    }
    return <Widget>[
      for (final _WfInput input in _form)
        Padding(
          padding: const EdgeInsets.only(bottom: OgLSpace.md),
          child: _fieldFor(theme, input),
        ),
    ];
  }

  Widget _fieldFor(ThemeData theme, _WfInput input) {
    final String label = input.name +
        (input.required ? _t('requiredSuffix') : _t('optionalSuffix'));
    final String? helper = input.description;
    if (input.type == 'choice') {
      final String value = _formChoice[input.name] ?? '';
      return DropdownButtonFormField<String>(
        // ★ 5A P1-2：FormField.initialValue 只读一次——动态表单必须按
        //   「工作流 + 表单代次 + 输入名」给字段身份，否则切工作流串态。
        key: ValueKey<String>(
          '${_selectedPath ?? ''}|${_loadingForm ? -1 : _formRequestId}|${input.name}',
        ),
        initialValue: input.options.contains(value) ? value : null,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
        ),
        items: <DropdownMenuItem<String>>[
          for (final String option in input.options)
            DropdownMenuItem<String>(value: option, child: Text(option)),
        ],
        onChanged: (String? v) =>
            setState(() => _formChoice[input.name] = v ?? ''),
      );
    }
    if (input.type == 'boolean') {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: helper == null ? null : Text(helper),
        value: _formBool[input.name] ?? false,
        onChanged: (bool v) => setState(() => _formBool[input.name] = v),
      );
    }
    return TextField(
      controller: _formText[input.name],
      keyboardType: input.type == 'number'
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      inputFormatters: input.type == 'number'
          ? <TextInputFormatter>[
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]')),
            ]
          : null,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
      ),
    );
  }
}

/// L3 展示级 · 全屏代码编辑器（**库实现**：`re_editor`）。
///
/// ## 相对旧自研版
/// - **编辑与高亮同层**：不再用"高亮图层 + 透明输入层"叠加，光标 / 换行 / 滚动
///   不会错位；
/// - **语法高亮 / 行号 / 查找替换 / 撤销重做 / 折叠 / 快捷键**全部由库提供；
/// - 本项目只保留业务语义：草稿防抖落盘、未保存拦截、加锁保存（D1–D7，基线过期
///   弹冲突对话框），以及来自设置的字号 / 换行 / 配色。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:re_editor/re_editor.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/format/gh_format.dart';
import '../controller/guard/token_scanner.dart';
import '../controller/notice_center.dart';
import '../controller/og_l_diagnostics.dart';
import '../controller/shortcuts.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/og_l_app_bar.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/editor/code_editor_field.dart';
import '../view/widgets/editor/code_editor_toolbar.dart';

/// 取 `code_editor_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'code_editor_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 全屏代码编辑器页。
class CodeEditorPage extends StatefulWidget {
  /// 创建页面。
  const CodeEditorPage({
    required this.surface,
    required this.fullName,
    required this.path,
    required this.initialText,
    required this.baseSha,
    this.initialTextIsRemote = true,
    this.branch,
    this.repoPrivate = false,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名。
  final String fullName;

  /// 文件路径。
  final String path;

  /// 初始内容。
  final String initialText;

  /// **初始内容是否来自远端**（B2-B-01 P0）。
  ///
  /// `true`（默认，仓库页入口）：文本等于 [initialText] 表示「与远端一致」，
  /// 可以清草稿。`false`（草稿箱入口）：[initialText] 本身就是**未提交的
  /// 草稿正文**，相等绝不能触发清草稿——否则用户点「接着改」再直接返回，
  /// 未提交的代码会被静默删除。
  final bool initialTextIsRemote;

  /// 编辑基线（乐观锁）。
  final String baseSha;

  /// 分支。
  final String? branch;

  /// 是否私有仓库：私有仓库的 Token 检测只做底部提示（内容不上公开网络），
  /// 公开仓库则必须二次确认"仍要上传"。
  final bool repoPrivate;

  @override
  State<CodeEditorPage> createState() => _CodeEditorPageState();
}

class _CodeEditorPageState extends State<CodeEditorPage> {
  /// 编辑器内核（库）。在 initState 显式创建：
  /// `late final` 懒初始化时，若页面在首帧前被移除，dispose() 访问未初始化
  /// 字段会抛 LateInitializationError（线上实测崩溃）。
  late final CodeLineEditingController _controller;

  /// 查找 / 替换（库）。
  late final CodeFindController _find;

  /// 草稿自动保存（防抖）。
  Timer? _draftTimer;

  String? _draftBaseSha;
  bool _saving = false;
  bool _saved = false;

  /// 已成功提交到远端的那份文本（F1：_saved 不能是一次性闩锁——
  /// 保存后再编辑时，dirty 判据必须是"与已保存版本不同"，
  /// 否则增量编辑既不进草稿也无一确认，退出即静默丢失）。
  String? _savedText;

  /// 「放弃修改」已确认：真正丢弃（dispose 时不再回写草稿，并删除草稿）。
  bool _abandon = false;
  bool _wrap = false;
  double _fontSize = 13;

  /// 顶部工具栏恒展开（可横向滑动）；AppBar 只留保存按钮。
  static const bool _toolbarExpanded = true;

  // B2-B-01：草稿箱入口的 initialText 是草稿正文，此时「未改动」也仍是
  // 有待提交内容；但 dirty 只用于退出确认，草稿箱入口不该弹「放弃修改」。
  bool get _dirty =>
      _controller.text != widget.initialText && widget.initialTextIsRemote;

  /// 保存按钮高亮：**有未提交的改动就亮**（含草稿箱入口——那里的内容
  /// 本身就是待提交的草稿正文）。
  bool get _saveHighlighted {
    if (_saving) {
      return false;
    }
    return widget.initialTextIsRemote
        ? _controller.text != widget.initialText
        : true;
  }

  @override
  void initState() {
    super.initState();
    _controller = CodeLineEditingController.fromText(widget.initialText);
    _find = CodeFindController(_controller);
    _controller.addListener(_onEdit);
    // ★ 5B P1-1：字号/自动换行从设置取初值（此前恒 13/不换行，忽略了
    //   外观设置里的代码字号与自动换行）。
    final initial = widget.surface.settings.settings;
    _fontSize = initial.codeFontSize;
    _wrap = initial.codeWrap;
    unawaited(_restoreDraft());
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    // 只在「未保存且未放弃」时回写草稿：
    // - 保存成功后再回写会把**已提交内容**残留成草稿；
    // - 「放弃修改」后再回写等于把被放弃的改动又救回来，与操作语义相反。
    final bool savedClean =
        _savedText != null && _controller.text == _savedText;
    if (!savedClean && !_abandon) {
      unawaited(_persistDraft());
    }
    _controller.removeListener(_onEdit);
    _find.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 内容变化：草稿落盘防抖 + 重建（撤销 / 重做可用态与"未保存"标记）。
  void _onEdit() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 900), _persistDraft);
    if (_saved && _controller.text != _savedText) {
      // 保存之后又有新改动：保存态作废（dirty 判据回归"与已存版本比对"）。
      _saved = false;
    }
    if (mounted) {
      // re_editor 会在 initState 换绑 delegate 时同步触发 notifyListeners，
      // 此刻处于 build 期，直接 setState 会炸 "called during build"。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {});
        }
      });
    }
  }

  /// 进入编辑器时尝试恢复上次未提交的草稿。
  Future<void> _restoreDraft() async {
    try {
      final GhDraftRecord? draft =
          await widget.surface.domain.api.loadDraftRecord(
        widget.fullName,
        widget.path,
        branch: widget.branch,
      );
      if (!mounted || draft == null) {
        return;
      }
      // B2-B-01：只有「initialText 来自远端」时，文本相等才代表
      // 「与远端一致、可清草稿」；草稿箱入口传的是草稿正文，恒等不能清。
      if (widget.initialTextIsRemote && draft.content == widget.initialText) {
        await widget.surface.domain.api.discardDraft(
          widget.fullName,
          widget.path,
          branch: widget.branch,
        );
        return;
      }
      // 草稿读取是异步的：期间用户若已开始输入，就**不再用旧草稿覆盖**
      // 他的内容（旧草稿留待下一次编辑落盘时自然被覆盖）。
      if (_controller.text != widget.initialText) {
        return;
      }
      _controller.text = draft.content;
      _draftBaseSha = draft.baseSha;
      _notifier.info(_t('draftRestored'));
    } catch (error) {
      // 草稿读取失败不影响编辑，但**必须留痕**（B2-B-08）：
      // 静默吞掉会让用户以为草稿还在，实际已无法恢复。
      OgLAppLog.instance.add(
        'editor',
        '草稿恢复失败：$error',
        severity: OgLNoticeSeverity.warning,
      );
    }
  }

  /// 把当前文本写入草稿（与远端一致则清掉草稿）。
  Future<void> _persistDraft() async {
    // 已放弃的改动绝不落草稿（编辑器审计 F4）：「放弃修改」与在途的
    // 防抖写入并发时，写入晚于 discard 会让被放弃的内容"复活"。
    if (_abandon) {
      return;
    }
    try {
      if (widget.initialTextIsRemote &&
          _controller.text == widget.initialText) {
        await widget.surface.domain.api.discardDraft(
          widget.fullName,
          widget.path,
          branch: widget.branch,
        );
        return;
      }
      await widget.surface.domain.api.saveDraft(
        widget.fullName,
        widget.path,
        _controller.text,
        branch: widget.branch,
        baseSha: _draftBaseSha ?? widget.baseSha,
      );
    } catch (error) {
      // 草稿落盘失败不阻断编辑，但**必须留痕**（B2-B-08）：
      // 这里是用户未提交内容的最后防线，静默失败等于数据丢失。
      OgLAppLog.instance.add(
        'editor',
        '草稿落盘失败：$error',
        severity: OgLNoticeSeverity.warning,
      );
    }
  }

  void _changeFont(double delta) {
    setState(
        () => _fontSize = (_fontSize + delta).clamp(10.0, 24.0).toDouble());
  }

  /// 保存：**乐观提交**。
  ///
  /// 点保存后立即入待同步队列并返回（页面可离开），写链路在后台走完：
  /// · 成功 → 通知中心报「已提交」；
  /// · 冲突 → 通知中心报原因，草稿保留原内容，重新进入编辑器即可处理；
  /// · 网络失败 → 队列保留 pending，启动 / 周期重放自动补交。
  ///
  /// 此前 UI 同步等完整写链路（4 个 API 往返 × 各 60s 超时），网络稍慢
  /// 用户就要在页面里干等几十秒——"提交入队"本来就该异步。
  Future<void> _save() async {
    if (_saving) {
      return;
    }
    // ★ 5B P3-5：令牌确认框弹出前就置 _saving，连点不会弹两个确认框。
    _saving = true;
    if (mounted) {
      setState(() {});
    }
    // 提交前 Token 检测（设置默认开启；私有仓库只提示、公开仓库需确认）。
    if (widget.surface.settings.settings.tokenScanEnabled) {
      final List<OgLTokenHit> hits = ogLScanTokens(_controller.text);
      if (hits.isNotEmpty) {
        final String where = ogLTokenSummary(hits);
        OgLAppLog.instance.add(
          _t('editTitle'),
          '提交前检测到疑似密钥 $where（${widget.repoPrivate ? '私有仓库仅提示' : '公开仓库需确认'}）', // i18n-allow: 日志正文
          severity: OgLNoticeSeverity.warning,
          logLevel: 'WARN',
        );
        if (widget.repoPrivate) {
          // 私有仓库：内容本就不对外公开，只做底部 toast 提醒。
          _notifier.warning(_t('tokenScanFoundHint', {'where': where}));
        } else {
          final bool proceed =
              await _confirmTokenUpload(hits.length, where) ?? false;
          if (!proceed) {
            // 用户取消：不提交、不落草稿之外的任何东西；复位防重入。
            _saving = false;
            if (mounted) {
              setState(() {});
            }
            return;
          }
        }
      }
    }
    final String text = _controller.text;
    final String baseSha = _draftBaseSha ?? widget.baseSha;
    // 先落草稿（幂等）：后台写期间离开页面，内容也不会丢。
    unawaited(_persistDraft());
    // 标记"已提交态"以放行退出：内容与草稿一致，dispose 不再回写。
    _saved = true;
    _savedText = text;
    if (mounted) {
      setState(() {});
      _notifier.info(_t('queuedInBackground'));
      // 写链路在页面退出后继续（不依赖 context）。
      unawaited(_submitInBackground(text, baseSha));
      Navigator.of(context).pop(true);
    }
  }

  /// 后台提交：不持有页面 context，结果只走通知中心与日志。
  Future<void> _submitInBackground(String text, String baseSha) async {
    final String title = _t('editTitle');
    try {
      GhWriteResult result = await widget.surface.domain.api.putContentLocked(
        widget.fullName,
        widget.path,
        content: text,
        message: 'docs: update ${widget.path}',
        baseSha: baseSha,
        branch: widget.branch,
      );
      if (!result.ok && result.canForceOverwrite) {
        // 后台没有对话框可用：冲突如实上报，等用户重新进入处理。
        final String conflict = ghWriteConflictText(result.conflict);
        OgLAppLog.instance.add(
          title,
          ogLDiagnoseWrite(result), // 结构化诊断：基线/远端 sha、差异可用性
          severity: OgLNoticeSeverity.warning,
        );
        if (_notifierMounted) {
          _notifier.warning(
            _t('commitFailedConflict', {
              'conflict': conflict,
              'detail': result.detail ?? conflict,
            }),
          );
        }
        return;
      }
      if (!result.ok) {
        final String conflict = ghWriteConflictText(result.conflict);
        OgLAppLog.instance.add(
          title,
          ogLDiagnoseWrite(result), // 结构化诊断：基线/远端 sha、差异可用性
          severity: OgLNoticeSeverity.critical,
        );
        if (_notifierMounted) {
          _notifier.warning(
            _t('commitFailedDetail', {'detail': result.detail ?? conflict}),
          );
        }
        return;
      }
      OgLAppLog.instance.result(title, _t('committed'), widget.path);
      try {
        await widget.surface.domain.api.discardDraft(
          widget.fullName,
          widget.path,
          branch: widget.branch,
        );
      } catch (_) {
        // 草稿清理失败不影响"提交已成功"的事实。
      }
      if (_notifierMounted) {
        _notifier.success(_t('committedPath', {'path': widget.path}));
      }
    } catch (error) {
      OgLAppLog.instance.add(
        title,
        _t('commitFailedDetail', {'detail': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (_notifierMounted) {
        _notifier
            .warning(_t('commitFailedDetail', {'detail': ogLUserError(error)}));
      }
    }
  }

  /// 后台回调可用性：页面 State 已 dispose 后不再弹 UI（日志仍会记录）。
  /// 公开仓库发现疑似密钥时的二次确认（取消则不上传）。
  /// ★ v29 B7（M0-5）：改走 `ogLShowDialog`（档位统一，档位 0 / 减少动效
  /// 时无过渡帧），不再用裸 `showDialog` 吃 Material 默认 150ms 淡入。
  Future<bool?> _confirmTokenUpload(int count, String where) =>
      ogLShowDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          icon: const Icon(
            OgLIcons.warningAmberRounded,
            size: OgLIconSize.xl,
          ),
          title: Text(_t('tokenFoundTitle')),
          content: Text(
            _t('tokenFoundBody', {'count': '$count', 'where': where}),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(_t('cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(_t('uploadAnyway')),
            ),
          ],
        ),
      );

  bool get _notifierMounted => mounted;

  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);

  /// 统一提示入口（Phase 5 后半收敛）：**提示长什么样、什么语气只有一处定义**
  /// （见 [OgLNotifier]，即 `surface/app/notifier.dart`）—— 本页不再自造 SnackBar。
  ///
  /// 语气分工：[OgLNotifier.success] 操作已生效 / [OgLNotifier.info] 普通说明 /
  /// [OgLNotifier.warning] 失败与"被拦下"（权限不足、目标不存在、写回失败…）。
  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

  /// 只读预览（弹层）：与编辑器同一套库渲染，便于核对排版与高亮。
  void _previewSheet() {
    final _EditorPrefs settings = _EditorPrefs(widget.surface);
    ogLShowSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // 底部让位：弹层延伸到屏幕底边（useSafeArea 只管顶部 / 左右），
      // 编辑器最后一屏不会被手势条 / 浏览器下沿盖住。
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.8,
          child: OgLCodeViewer(
            code: _controller.text,
            path: widget.path,
            fontSize: _fontSize,
            wrap: _wrap,
            highlight: settings.highlight,
            codeTheme: settings.theme(sheetContext),
          ),
        ),
      ),
    );
  }

  Widget _buildToolbar(BuildContext context) {
    // ★ 修复「顶栏漏缝」：工具栏背景与代码区背景同色，视觉连成一体
    //   （此前用 surfaceContainerHighest，与代码配色主题之间出现色带）。
    //   ★ 但**同色不等于对齐**：横向 SingleChildScrollView 的内容
    //   `Row(mainAxisSize: min)` 只有图标那么宽，Material 于是按内容
    //   收缩——真机实测灰带只覆盖 x=43..978，两端各露 43/71px 的
    //   surface 白缝，而下方代码区满宽 x=0..1038。
    //   [OgLCodeEditorToolbar] 内部用 `SizedBox(width: double.infinity)`
    //   铺满宽度（内容仍可横向滑动），保证边界与代码区齐平。
    final Color toolbarColor =
        _EditorPrefs(widget.surface).theme(context).background;
    return ValueListenableBuilder<CodeFindValue?>(
      valueListenable: _find,
      builder: (BuildContext context, CodeFindValue? value, Widget? _) =>
          OgLCodeEditorToolbar(
        backgroundColor: toolbarColor,
        canUndo: _controller.canUndo,
        canRedo: _controller.canRedo,
        wrap: _wrap,
        onUndo: _controller.undo,
        onRedo: _controller.redo,
        onToggleFind: () => value == null ? _find.findMode() : _find.close(),
        onToggleWrap: () => setState(() => _wrap = !_wrap),
        onFontSmaller: () => _changeFont(-1),
        onFontLarger: () => _changeFont(1),
        onPreview: _previewSheet,
        undoTooltip: _t('undo'),
        redoTooltip: _t('redo'),
        findTooltip: _t('findReplace'),
        wrapOnTooltip: _t('wrapOn'),
        wrapOffTooltip: _t('wrapOff'),
        fontSmallerTooltip: _t('fontSmaller'),
        fontLargerTooltip: _t('fontLarger'),
        previewTooltip: _t('preview'),
      ),
    );
  }

  /// ★ MT 式「跳转到行」：输入行号（1..lineCount），光标直达并滚动到可见区。
  Future<void> _showGoToLineDialog() async {
    // ★ 5B P3-4：controller 提升到对话框外，关闭后 dispose（此前每次泄漏）。
    final TextEditingController controller =
        TextEditingController(text: '${_controller.selection.extentIndex + 1}');
    // ★ v29 B10 批2-A（P0-2）：改走 `ogLShowDialog`（进出场时长取档位表：
    //   档位 0 / 系统「减少动效」时零时长直出），不再用裸 `showDialog` 吃
    //   Material 默认的 150ms 淡入（同文件 `_confirmTokenUpload` 已是此写法）。
    final String? input = await ogLShowDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(_t('goToLine')),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
            style: const TextStyle(fontFamily: kOglMonoFamily),
            onSubmitted: (String value) =>
                Navigator.of(dialogContext).pop(value),
            decoration: InputDecoration(
              hintText: _t('goToLineHint'),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(controller.text),
              child: Text(_t('go')),
            ),
          ],
        );
      },
    );
    // ★ 5批B P2-4：等退场动画结束再释放（showDialog 在 didPop 即完成）。
    // ui-allow: debounce；motion-allow: 等待路由退场（非动画）
    unawaited(Future<void>.delayed(
      const Duration(milliseconds: 350),
      controller.dispose,
    ));
    if (input == null || !mounted) return;
    final int? target = int.tryParse(input);
    if (target == null) return;
    final int line = target.clamp(1, _controller.lineCount) - 1;
    // re_editor 在 selection 变化时自动滚动到光标可见区（库内置行为），
    // 无需手动估算行高滚动。
    _controller.selection = CodeLineSelection(
      baseIndex: line,
      baseOffset: 0,
      extentIndex: line,
      extentOffset: 0,
    );
  }

  Widget _statusBar(ThemeData theme) {
    final CodeLineSelection selection = _controller.selection;
    // 光标位置（行:列，1 起）；光标失去焦点时保留上次位置（selection 恒有值）。
    final int line = selection.extentIndex + 1;
    final int column = selection.extentOffset + 1;
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            OgLSpace.md, OgLSpace.xxs, OgLSpace.md, OgLSpace.xxs),
        // ★ 320dp / 3.2× 大字号：状态栏内容可横向滚动，不溢出裁切。
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                _t('stats', {
                  'lines': _controller.lineCount,
                  'chars': _controller.text.length,
                }),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(width: OgLSpace.md),
              // ★ MT 式快捷跳转：点击行:列弹出行号输入，直达定位。
              // M3 原生 TextButton 替代手写 InkWell 文本按钮壳（视觉多 pill hover，M3 正统）。
              TextButton(
                onPressed: _showGoToLineDialog,
                child: Text(
                  '${_t('line')} $line · ${_t('column')} $column',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: OgLSpace.md),
              Text(
                _t('encoding'),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(width: OgLSpace.md),
              // 未保存标记：dirty 时亮"●"（色板里最醒目的警示位），干净时不占位。
              if (_dirty || !widget.initialTextIsRemote)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      _t('unsavedDot'),
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: theme.colorScheme.error),
                    ),
                    const SizedBox(width: OgLSpace.xxs),
                    Text(
                      _t('unsaved'),
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final _EditorPrefs prefs = _EditorPrefs(widget.surface);
    // 与已提交版本一致（或从未编辑）才算"干净"：保存后的增量编辑仍是 dirty。
    final bool savedClean =
        _savedText != null && _controller.text == _savedText;
    return PopScope(
      canPop: !_dirty || savedClean,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          return;
        }
        final bool? leave = await _confirmDiscard();
        if (leave == true && context.mounted) {
          // 「放弃修改」= 真正丢弃：置位后 dispose 不再回写，并主动删除草稿
          //（否则被放弃的内容会当成草稿留在本机，下次进来"复活"）。
          _abandon = true;
          unawaited(widget.surface.domain.api.discardDraft(
            widget.fullName,
            widget.path,
            branch: widget.branch,
          ));
          Navigator.of(context).pop(_saved);
        }
      },
      child: OgLShortcutHandler(
        onShortcut: (OgLShortcutIntent intent) {
          switch (intent) {
            case OgLShortcutIntent.save:
              unawaited(_save());
            case OgLShortcutIntent.find:
              _find.findMode();
            case OgLShortcutIntent.escape:
              if (_find.value != null) {
                _find.close();
              }
            case OgLShortcutIntent.refresh:
              break; // 编辑器无刷新语义
          }
        },
        child: Scaffold(
          appBar: OgLAppBar(
            title: Text(
              widget.path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontFamily: kOglMonoFamily,
              ),
            ),
            actions: <Widget>[
              // 其余全部动作收进可横向滑动的工具栏：窄屏不挤压、不重叠。
              // 保存：FilledButton.tonalIcon —— 有未提交改动时用 primaryContainer
              // 高亮（tonal 底色在 AppBar 上明显区别于 IconButton），干净时淡显。
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OgLSpace.sm,
                  vertical: OgLSpace.xxs,
                ),
                child: FilledButton.tonalIcon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: OgLIconSize.sm,
                          height: OgLIconSize.sm,
                          child: OgLInlineSpinner(),
                        )
                      : const Icon(OgLIcons.saveOutlined, size: OgLIconSize.md),
                  label: Text(_t('save')),
                  // ★ v29 B6：去掉 `VisualDensity.compact`（会把 48dp 按钮削到
                  //   40dp 命中区）；高度由 filledButtonTheme 的 minButton(64×48) 兜底。
                  style: FilledButton.styleFrom(
                    backgroundColor: _saveHighlighted
                        ? theme.colorScheme.primaryContainer
                        : theme.colorScheme.surfaceContainerHighest,
                    foregroundColor: _saveHighlighted
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          body: Column(
            // ★ 修复「顶栏漏缝」：Column 默认 crossAxisAlignment.center，
            //   非 Expanded 子项（工具栏 / 状态栏）会按**内容固有宽度收缩**
            //   再居中 —— 工具栏于是比下方满宽的代码区窄一截，两端露出
            //   surface 白边（实测 x=43..978，两侧各白 43/71px）。
            //   stretch 让所有横向子项撑满，与代码区严格对齐。
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // ── 紧凑工具栏：低频操作一行收纳（带 tooltip；可收起）──────
              if (_toolbarExpanded) _buildToolbar(context),
              Expanded(
                child: OgLCodeField(
                  controller: _controller,
                  path: widget.path,
                  fontSize: _fontSize,
                  wrap: _wrap,
                  highlight: prefs.highlight,
                  findController: _find,
                  codeTheme: prefs.theme(context),
                ),
              ),
              _statusBar(theme),
            ],
          ),
        ),
      ),
    );
  }
}

/// 读取当前设置的小助手（避免在多处重复取 settings）。
class _EditorPrefs {
  /// 创建。
  const _EditorPrefs(this.surface);

  /// 表面桥。
  final SurfaceBridge surface;

  /// 代码字号。
  double get fontSize => surface.settings.settings.codeFontSize;

  /// 是否启用高亮。
  bool get highlight => surface.settings.settings.codeHighlight;

  /// 解析代码配色。
  OgLCodeTheme theme(BuildContext context) => ogLCodeThemeFor(
        preset: surface.settings.settings.codeThemePreset,
        scheme: Theme.of(context).colorScheme,
        customBackground: surface.settings.settings.codeColorBackground,
        customForeground: surface.settings.settings.codeColorForeground,
        customKeyword: surface.settings.settings.codeColorKeyword,
        customTypeName: surface.settings.settings.codeColorTypeName,
        customString: surface.settings.settings.codeColorString,
        customComment: surface.settings.settings.codeColorComment,
        customNumber: surface.settings.settings.codeColorNumber,
      );
}

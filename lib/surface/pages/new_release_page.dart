/// L3 展示级 · 新建发布（表单）。
///
/// - 标签必填（如 `v1.0.0`）；名称 / 说明可选；可勾选"预发布"；
/// - 目标提交点使用仓库默认分支；
/// - 成功后把新发布对象带回上一页（pop 值）。
///
/// ★ v28（PageKit 迁移）：表单状态改用 [FormController]（字段错误/提交错误/防重入/脏检查），
///   页面壳改用 [OgLPageScaffold]；主按钮保留 [ScrollAwareAction] 的「下滑收边」交互。
library;

import 'package:flutter/material.dart';

import '../../kernel/contract/domain_result.dart';
import '../../kernel/contract/error_model.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/overlays.dart';
import '../controller/notice_center.dart';
import '../controller/state/form_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/page_kit.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/actions/scroll_aware_action.dart';
import '../view/widgets/forms/og_l_form_error.dart';
import '../view/widgets/forms/og_l_form_padding.dart';

/// 取 `new_release_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'new_release_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 表单值（record 自带结构相等，供脏检查）。
typedef _ReleaseForm = ({
  String tag,
  String name,
  String body,
  bool draft,
  bool prerelease,
});

/// 新建发布页。
class NewReleasePage extends StatefulWidget {
  /// 创建页面。
  const NewReleasePage({
    required this.surface,
    required this.fullName,
    required this.defaultBranch,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名（`owner/repo`）。
  final String fullName;

  /// 仓库默认分支（作为目标提交点）。
  final String defaultBranch;

  @override
  State<NewReleasePage> createState() => _NewReleasePageState();
}

class _NewReleasePageState extends State<NewReleasePage> {
  final TextEditingController _tag = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _body = TextEditingController();

  /// 表单滚动位置：发布按钮（页面主操作）靠它做"下滑收边 / 上滑弹回"。
  final ScrollController _scroll = ScrollController();

  /// 表单控制器（字段校验 / 提交错误 / 防重入 / 脏检查统一由 StateKit 承载）。
  late final FormController<_ReleaseForm> _form = FormController<_ReleaseForm>(
    initial: (
      tag: '',
      name: '',
      body: '',
      draft: false,
      prerelease: false,
    ),
    validators: <String, String? Function(_ReleaseForm)>{
      'tag': (_ReleaseForm v) =>
          v.tag.trim().isEmpty ? _t('tagRequired') : null,
    },
    onSubmit: _onSubmit,
  );

  /// 最近一次成功创建的发布（供提交成功后 pop 回传）。
  GhRelease? _created;

  /// 返回前的「放弃确认」（复用 `code_editor_page` 分片的既有文案，语义一致）。
  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);

  /// 文本控件 → 表单控制器；标签补全后清掉过期的必填错误。
  void _onFieldChanged() {
    _form.update((
      tag: _tag.text,
      name: _name.text,
      body: _body.text,
      draft: _form.value.draft,
      prerelease: _form.value.prerelease,
    ));
    if (_form.fieldErrors['tag'] != null && _tag.text.trim().isNotEmpty) {
      _form.clearFieldError('tag');
    }
  }

  @override
  void initState() {
    super.initState();
    _tag.addListener(_onFieldChanged);
    _name.addListener(_onFieldChanged);
    _body.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _tag.removeListener(_onFieldChanged);
    _name.removeListener(_onFieldChanged);
    _body.removeListener(_onFieldChanged);
    _tag.dispose();
    _name.dispose();
    _body.dispose();
    _scroll.dispose();
    _form.dispose();
    super.dispose();
  }

  /// 提交回调（本地校验通过后由 [FormController] 调用）。
  ///
  /// ★ v28.3：经 `RepoPorts.createRelease` 取 `DomainResult<GhRelease>`，
  ///   异常已由 `guardDomain` 收口为 `DomainFailed`，页面按三分支穷举处理。
  Future<FormSubmitResult> _onSubmit(_ReleaseForm v) async {
    final String tag = v.tag.trim();
    final String name = v.name.trim();
    final String body = v.body.trim();
    final DomainResult<GhRelease> result =
        await widget.surface.domain.repoPorts.createRelease(
      widget.fullName,
      tagName: tag,
      name: name.isEmpty ? null : name,
      body: body.isEmpty ? null : body,
      prerelease: v.prerelease,
      draft: v.draft,
      targetCommitish:
          widget.defaultBranch.isEmpty ? null : widget.defaultBranch,
    );
    return result.when<FormSubmitResult>(
      ok: (GhRelease release) {
        OgLAppLog.instance.result(_t('title'), _t('created'), release.tagName);
        _created = release;
        return const FormSubmitOk();
      },
      // 业务拒绝与执行失败（含异常收口）走同一提示 + 日志口径。
      conflict: (OgLError error) => _onSubmitFailed(error),
      failed: (OgLError error) => _onSubmitFailed(error),
    );
  }

  /// 提交失败：用户文案 + 严重级日志（保持原 `createFailed` 文案与日志字段）。
  FormSubmitResult _onSubmitFailed(OgLError error) {
    final String message =
        _t('createFailed', <String, Object?>{'error': ogLUserError(error)});
    OgLAppLog.instance.add(
      _t('title'),
      message,
      severity: OgLNoticeSeverity.critical,
    );
    return FormSubmitRejected(message);
  }

  /// 提交按钮 → 成功即把新发布带回上一页。
  Future<void> _submit() async {
    _created = null;
    final FormSubmitResult? result = await _form.submitForResult();
    if (!mounted) {
      return;
    }
    if (result is FormSubmitOk && _created != null) {
      Navigator.of(context).pop(_created);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _form,
      builder: (BuildContext context, Widget? _) {
        final bool busy = _form.busy;
        return PopScope(
          // 返回时若表单已输入内容，先确认再离开 —— 不允许静默丢弃。
          // ★ 7批C P2-3：提交中禁止返回。
          canPop: !_form.dirty && !busy,
          onPopInvokedWithResult: (bool didPop, Object? result) async {
            if (didPop || busy) {
              return;
            }
            final bool? leave = await _confirmDiscard();
            if (leave == true && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: OgLPageScaffold(
            appBar: OgLAppBar(title: Text(_t('title'))),
            body: ListView(
              controller: _scroll,
              padding: ogLFormPadding(context),
              children: OgLRevealList.of(context, <Widget>[
                TextField(
                  controller: _tag,
                  autofocus: true,
                  enabled: !busy,
                  decoration: InputDecoration(
                    labelText: _t('tagLabel'),
                    hintText: 'v1.0.0',
                    errorText: _form.fieldErrors['tag'],
                    prefixIcon: const Icon(OgLIcons.localOfferOutlined),
                  ),
                ),
                const SizedBox(height: OgLSpace.md),
                TextField(
                  controller: _name,
                  enabled: !busy,
                  decoration: InputDecoration(
                    labelText: _t('titleLabel'),
                    prefixIcon: const Icon(OgLIcons.title),
                  ),
                ),
                const SizedBox(height: OgLSpace.md),
                TextField(
                  controller: _body,
                  enabled: !busy,
                  maxLines: MediaQuery.sizeOf(context).height < 500 ? 4 : 6,
                  decoration: InputDecoration(
                    labelText: _t('bodyLabel'),
                    alignLabelWithHint: true,
                    // ★ v29 P1（V2-09）：同 new_issue —— 多行框的 prefixIcon 会被
                    //   垂直居中，与首行标签错位；去掉图标，标签贴首行。
                  ),
                ),
                const SizedBox(height: OgLSpace.md),
                SwitchListTile(
                  title: Text(_t('draft')),
                  subtitle: Text(_t('draftDesc')),
                  value: _form.value.draft,
                  onChanged: busy
                      ? null
                      : (bool value) => _form.update((
                            tag: _form.value.tag,
                            name: _form.value.name,
                            body: _form.value.body,
                            draft: value,
                            prerelease: _form.value.prerelease,
                          )),
                ),
                SwitchListTile(
                  title: Text(_t('prerelease')),
                  subtitle: Text(_t('prereleaseDesc')),
                  value: _form.value.prerelease,
                  onChanged: busy
                      ? null
                      : (bool value) => _form.update((
                            tag: _form.value.tag,
                            name: _form.value.name,
                            body: _form.value.body,
                            draft: _form.value.draft,
                            prerelease: value,
                          )),
                ),
                // ★ 固定槽位（不是 `if ...`）：提交错误出现时后续子项下标必须
                //   保持不变，否则包在 `OgLRevealList` 里的主按钮会被当成新项
                //   重播一次入场。
                // ★ v30 批5-B（AB-19）：槽位此前硬换（`SizedBox.shrink` ↔ 卡片）；
                //   现在槽外 `AnimatedSize` 平滑长高、槽内淡入（档位 0 瞬时）。
                AnimatedSize(
                  duration: OgLAnim.medium(context),
                  curve: OgLAnim.curve(context),
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: OgLAnim.fast(context),
                    switchInCurve: OgLAnim.curve(context),
                    switchOutCurve: OgLAnim.curve(context),
                    child: _form.submitError == null
                        ? const SizedBox(
                            key: ValueKey<String>('submit-error-none'),
                            width: double.infinity,
                          )
                        : Padding(
                            key: const ValueKey<String>('submit-error-on'),
                            padding: const EdgeInsets.only(top: OgLSpace.md),
                            child: OgLFormErrorCard(_form.submitError!),
                          ),
                  ),
                ),
                const SizedBox(height: OgLSpace.lg),
                // 「发布」按钮跟着滚动"让路"：下滑时向屏外收起（只露约 1/4，点击即弹回），
                // 上滑自动完全弹回。
                //
                // 该按钮本身就在内容**末尾**（滚到底才出现），若再叠加"近底部半屏收起"，
                // 等于把页面主操作藏起来 —— 按用户「收起按照那个页面」的要求，
                // 本页关闭该规则（bottomReserve: 0），只保留方向规则。
                ScrollAwareAction(
                  controller: _scroll,
                  edge: AxisDirection.down,
                  bottomReserve: 0,
                  child: SizedBox(
                    width: double.infinity,
                    // ★ v30 批5-B（AB-21）：提交中此前只有文案变化（无进度
                    //   指示、无过渡）；现在补行内转圈 + 两态淡入。
                    child: FilledButton(
                      onPressed: busy ? null : _submit,
                      child: AnimatedSwitcher(
                        duration: OgLAnim.fast(context),
                        switchInCurve: OgLAnim.curve(context),
                        switchOutCurve: OgLAnim.curve(context),
                        layoutBuilder:
                            (Widget? current, List<Widget> previous) => Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            ...previous,
                            if (current != null) current,
                          ],
                        ),
                        child: busy
                            ? Row(
                                key: const ValueKey<String>('busy'),
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const SizedBox(
                                    width: OgLIconSize.sm,
                                    height: OgLIconSize.sm,
                                    child: OgLInlineSpinner(
                                      size: OgLIconSize.sm,
                                    ),
                                  ),
                                  const SizedBox(width: OgLSpace.sm),
                                  Text(_t('publishing')),
                                ],
                              )
                            : Text(
                                _t('publish'),
                                key: const ValueKey<String>('idle'),
                              ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

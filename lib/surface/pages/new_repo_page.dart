/// L3 展示级 · 新建仓库（表单）。
///
/// - 只保留必要字段：名称 / 描述 / 是否私有；
/// - 提交失败**保留输入**并给出可读错误（不是"点了没反应"）；
/// - 成功后把新仓库对象带回上一页（pop 值）。
///
/// ★ v28（PageKit 迁移）：表单状态改用 [FormController]（字段错误/提交错误/防重入/脏检查），
///   页面壳改用 [OgLPageScaffold]；主按钮保留 [ScrollAwareAction] 的「下滑收边」交互。
library;

import 'package:flutter/material.dart';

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

/// 取 `new_repo_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'new_repo_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 表单值（record 自带结构相等，供脏检查）。
typedef _RepoForm = ({String name, String description, bool private});

/// 新建仓库页。
class NewRepoPage extends StatefulWidget {
  /// 创建页面。
  const NewRepoPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<NewRepoPage> createState() => _NewRepoPageState();
}

class _NewRepoPageState extends State<NewRepoPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _description = TextEditingController();

  /// 表单一滚动位置：提交按钮（页面主操作）靠它做"下滑收边 / 上滑弹回"。
  final ScrollController _scroll = ScrollController();

  late final FormController<_RepoForm> _form = FormController<_RepoForm>(
    initial: (name: '', description: '', private: false),
    validators: <String, String? Function(_RepoForm)>{
      'name': (_RepoForm v) =>
          v.name.trim().isEmpty ? _t('nameRequired') : null,
    },
    onSubmit: _onSubmit,
  );

  /// 返回前的「放弃确认」（复用 `code_editor_page` 分片的既有文案，语义一致）。
  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);

  /// 文本控件 → 表单控制器；输入后清掉名称字段的过期错误。
  void _onFieldChanged() {
    _form.update((
      name: _name.text,
      description: _description.text,
      private: _form.value.private,
    ));
    if (_form.fieldErrors['name'] != null && _name.text.trim().isNotEmpty) {
      _form.clearFieldError('name');
    }
  }

  @override
  void initState() {
    super.initState();
    _name.addListener(_onFieldChanged);
    _description.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _name.removeListener(_onFieldChanged);
    _description.removeListener(_onFieldChanged);
    _name.dispose();
    _description.dispose();
    _scroll.dispose();
    _form.dispose();
    super.dispose();
  }

  /// 提交回调（本地校验通过后由 [FormController] 调用）。
  Future<FormSubmitResult> _onSubmit(_RepoForm v) async {
    final String name = v.name.trim();
    final String desc = v.description.trim();
    // ★ v28.4（审计 A#12）：改走领域端口（与 new_release_page 同一结果形状）。
    final r = await widget.surface.domain.repoPorts.createRepo(
      name: name,
      description: desc.isEmpty ? null : desc,
      private: v.private,
    );
    if (r.isOk) {
      final GhRepo repo = r.valueOrNull as GhRepo;
      OgLAppLog.instance.result(_t('title'), _t('created'), repo.fullName);
      _created = repo;
      return const FormSubmitOk();
    }
    final String message = _t('createFailed',
        <String, Object?>{'error': ogLUserError(r.errorOrNull ?? r)});
    OgLAppLog.instance.add(
      _t('title'),
      message,
      severity: OgLNoticeSeverity.critical,
    );
    return FormSubmitRejected(message);
  }

  /// 最近一次成功创建的仓库（供提交成功后 pop 回传）。
  GhRepo? _created;

  /// 提交按钮 → 成功即把新仓库带回上一页。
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
                  controller: _name,
                  autofocus: true,
                  enabled: !busy,
                  decoration: InputDecoration(
                    labelText: _t('nameLabel'),
                    hintText: 'my-project',
                    errorText: _form.fieldErrors['name'],
                    prefixIcon: const Icon(OgLIcons.folderOutlined),
                  ),
                ),
                const SizedBox(height: OgLSpace.md),
                TextField(
                  controller: _description,
                  enabled: !busy,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: _t('description'),
                    prefixIcon: const Icon(OgLIcons.notes),
                  ),
                ),
                const SizedBox(height: OgLSpace.md),
                SwitchListTile(
                  title: Text(_t('private')),
                  subtitle: Text(_t('privateDesc')),
                  value: _form.value.private,
                  onChanged: busy
                      ? null
                      : (bool value) => _form.update((
                            name: _form.value.name,
                            description: _form.value.description,
                            private: value,
                          )),
                ),
                // ★ 错误卡占一个**固定槽位**：若用 `if ... ...[]` 展开，
                //   错误出现时后续子项下标整体后移，包在 `OgLRevealList` 里的
                //   主按钮会被当成新项、重播一次入场。固定槽位让下标稳定。
                // ★ v30 批5-B（AB-19）：槽位本身此前是硬换（`SizedBox.shrink`
                //   ↔ 卡片）；现在槽外 `AnimatedSize` 平滑长高、槽内淡入
                //   （档位 0 瞬时）。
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
                // 「创建」按钮跟着滚动"让路"：下滑时向屏外收起（只露约 1/4，点击即弹回），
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
                                  Text(_t('creating')),
                                ],
                              )
                            : Text(
                                _t('create'),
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

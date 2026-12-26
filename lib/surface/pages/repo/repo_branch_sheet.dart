/// L3 展示级 · 仓库页「分支选择」底部面板切片（`lib/surface/pages/repo/`）。
///
/// 由 `repo_page.dart` 拆出：只依赖 [repo_shared] 与公共层。
library;

import 'package:flutter/material.dart';

import '../../controller/format/gh_format.dart';
import '../../types.dart';
import '../../view/async/async_view.dart';
import '../../view/theme.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/rows/og_l_list.dart';
import './repo_shared.dart';

class RepoBranchSheet extends StatefulWidget {
  const RepoBranchSheet({
    required this.branches,
    required this.current,
    required this.defaultBranch,
    super.key,
  });

  final List<GhBranch> branches;
  final String current;
  final String defaultBranch;

  @override
  State<RepoBranchSheet> createState() => _RepoBranchSheetState();
}

class _RepoBranchSheetState extends State<RepoBranchSheet> {
  String _filter = '';
  final TextEditingController _branchFilter = TextEditingController();

  @override
  void dispose() {
    _branchFilter.dispose();
    super.dispose();
  }

  /// 过滤结果缓存：分支可能有上千条，`build` 里每帧全量 where + toLowerCase
  /// 是纯浪费（输入框每敲一个字也只该过滤一次）。
  List<GhBranch>? _shownCache;
  String? _shownForFilter;
  List<GhBranch>? _shownForBranches;

  List<GhBranch> _shown() {
    final List<GhBranch>? cached = _shownCache;
    if (cached != null &&
        _shownForFilter == _filter &&
        identical(_shownForBranches, widget.branches)) {
      return cached;
    }
    final String needle = _filter.trim().toLowerCase();
    final List<GhBranch> out = needle.isEmpty
        ? widget.branches
        : widget.branches
            .where((GhBranch b) => b.name.toLowerCase().contains(needle))
            .toList();
    _shownCache = out;
    _shownForFilter = _filter;
    _shownForBranches = widget.branches;
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<GhBranch> shown = _shown();
    final String current =
        widget.current.isEmpty ? widget.defaultBranch : widget.current;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: OgLSpace.sm),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: OgLRadius.cPill,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.md,
                OgLSpace.sm,
                OgLSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  const OgLTonalIcon(OgLIcons.accountTreeOutlined),
                  const SizedBox(width: OgLSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(repoT('selectBranch'),
                            style: theme.textTheme.titleMedium),
                        Text(
                          '${repoT('branches')} · ${widget.branches.length}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: repoT('close'),
                    icon: const Icon(OgLIcons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.sm),
              child: TextFormField(
                controller: _branchFilter,
                onChanged: (String value) => setState(() => _filter = value),
                decoration: InputDecoration(
                  labelText: repoT('searchBranch'),
                  prefixIcon: const Icon(OgLIcons.search, size: OgLIconSize.sm),
                  suffixIcon: _filter.isEmpty
                      ? null
                      : IconButton(
                          tooltip: repoT('close'),
                          icon:
                              const Icon(OgLIcons.close, size: OgLIconSize.sm),
                          onPressed: () {
                            _branchFilter.clear();
                            setState(() => _filter = '');
                          },
                        ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: shown.isEmpty
                  ? OgLAsyncEmptyPane(
                      icon: OgLIcons.accountTreeOutlined,
                      text: repoT('noMatchingBranch'),
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: shown.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const Divider(
                        height: 1,
                        indent: OgLSpace.lg + 40,
                        endIndent: OgLSpace.lg,
                      ),
                      itemBuilder: (BuildContext context, int index) {
                        final GhBranch branch = shown[index];
                        final bool isCurrent = branch.name == current;
                        final bool isDefault =
                            branch.name == widget.defaultBranch;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: OgLSpace.lg,
                          ),
                          leading: OgLTonalIcon(
                            branch.isProtected
                                ? OgLIcons.lockOutline
                                : OgLIcons.accountTreeOutlined,
                            tone: isCurrent ? OgLTone.primary : OgLTone.neutral,
                          ),
                          title: Row(
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  branch.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    fontWeight: isCurrent
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              if (isDefault) ...<Widget>[
                                const SizedBox(width: OgLSpace.sm),
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: OgLStatusPill(repoT('defaultLabel')),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            ghShortSha(branch.sha),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontFamily: kOglMonoFamily,
                            ),
                          ),
                          trailing: isCurrent
                              ? Icon(OgLIcons.check,
                                  color: theme.colorScheme.primary)
                              : null,
                          onTap: () => Navigator.of(context).pop(branch.name),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

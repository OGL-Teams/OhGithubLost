/// L3 展示级 · 仓库页 `actions` 段（`repo_page.dart` 的 part）。
///
/// v28.8：按方法边界机械切出；以 extension on `_RepoPageState` 访问私有成员（不含 setState/override/protected）。
part of '../repo_page.dart';

extension on _RepoPageState {
  void _openInBrowser() {
    final String url = _repo.htmlUrl ?? 'https://github.com/${_repo.fullName}';
    unawaited(openLinkOrCopy(context, url, tag: '仓库'));
  }
}

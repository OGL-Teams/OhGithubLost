# 这个目录是做什么的

拆分规划中的页面子目录（见 `docs/plans/API_EXPANSION_3STEPS.md`）。

- `pages/repo/`：仓库页（`repo_page.dart` 5240 行）按 Tab 拆出的文件将放在这里
  （`code_tab.dart` / `issues_tab.dart` / `pulls_tab.dart` / `releases_tab.dart` / …）。
- `pages/settings/`：设置页（`settings_page.dart` 2858 行）按分组拆出的文件将放在这里。

现在这里只有说明，拆分时把文件移进来；每个文件头要写 `/// L3 展示级 · …`（`contract_audit` 校验）。

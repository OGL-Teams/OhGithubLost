# `view/widgets/` — 展示层通用件（并列分组）

| 子目录 | 内容（并列同组） |
|---|---|
| `editor/` | 代码编辑器字段与工具栏（`code_editor_field` `code_editor_toolbar`） |
| `content/` | 内容渲染与搜索（`readme_view` `log_body` `log_search` `diff_file_tile`） |
| `rows/` | 列表行与扁平列表（`og_l_list` `og_l_md3_row` `discover_rows` `flat_list`） |
| `forms/` | 表单外壳（`og_l_form_error` `og_l_form_padding`） |
| `actions/` | 滚动感知动作（`scroll_aware_action`） |
| `anim/` | 动画预加载（`anim_preload`） |
| `settings/` | 设置分组容器（`settings_group`） |

约定：子目录间不得反向 import（唯一方向为 `widgets/* → view/tokens`、`view/motion`）；新增件先归入现有组；文件头写 `/// L3 展示级 · …`。

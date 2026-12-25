# `surface/controller/` — 交互控制层（并列分组 + 根目录主件）

根目录只放**跨组主件 / 门禁按路径登记过的装配件**；子目录是**并列**的职责分组，
组内文件互不依赖对方的私有实现，跨组依赖只能走根目录主件。

| 子目录 | 职责（并列） | 文件 |
| --- | --- | --- |
| `state/` | 状态与执行：表单、动作、选择、异步、分页 | `form_controller` `action_runner` `selection_controller` `async_controller` `paged_controller` |
| `format/` | 纯格式化 / 规则 / 信息（无状态、无 IO） | `gh_format` `path_rules` `project_info` |
| `feedback/` | 用户反馈与外部交互（含唯一异常→文案边界 `error_presenter`、触觉 `haptics`） | `notifier` `overlays` `choice_dialog` `clipboard_x` `link_opener` `file_preview` `download_proxy` `error_presenter` `haptics`（`system_notifier` 见根目录表） |
| `theme/` | 主题编译（订阅 + 缓存，产出 `ThemeData`） | `theme_compiler` |
| `guard/` | 守门、安全与系统能力入口（返回守卫 / 策略，不持页面状态） | `back_guard` `token_exit_warning` `token_scanner` `permission_selftest` `star_signal` `accel` `app_update` `startup_idle`（`keyboard_guard` `shortcuts` `desktop_window` `permissions` 见根目录表） |

根目录保留（跨组主件 / 门禁路径白名单，勿移）：

| 文件 | 角色 / 为何在根 |
| --- | --- |
| `notice_center.dart` | 通知宿主 `OgLNoticeHost`（跨组主件）；`surface_audit` R9_ALLOW 与 `perf_audit` ALLOW 按根路径登记 |
| `og_l_diagnostics.dart` | 日志专用诊断格式化；`i18n_scan` ALLOW_FILES 按根路径登记（有意保留中文日志串） |
| `font_loader.dart` / `font_pick.dart` | 字体落盘 / 选盘（`theme/` 主件）；`contract_audit` SURFACE_DART_IO_ALLOW 按根路径登记 |
| `permissions.dart` / `system_notifier.dart` | 权限网关 / 系统通知适配（`guard/`、`feedback/` 主件）；`contract_audit` PLATFORM_ALLOW 按根路径登记 |
| `desktop_window.dart` | 标题栏壳；`surface_audit` R9_ALLOW 按根路径登记 |
| `keyboard_guard.dart` / `shortcuts.dart` | 交互包装壳；`surface_audit` R9_ALLOW（`keyboard_guard` 另有 `perf_audit` ALLOW） |

约定：`view/**` 不得 import `controller/**`（`surface_audit` R1）；`controller/**` 只依赖 `kernel`、`platform`、`surface` 与白名单 `types.dart`；
`controller/**` 不得 import `pages/`（R4）、不得实例化 `view/` 组件（R5）、不得定义 Widget 类（R9，存量已登记见上表）。

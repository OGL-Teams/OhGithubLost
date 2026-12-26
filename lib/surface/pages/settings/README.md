# `pages/settings/` — 设置页的分段 part 与附属组件

`settings_page.dart`（主壳，~918 行）通过 `part` 引入下列**并列分段**（同一库内的 part：可共享私有成员，零 import 改写）。part 的入口是 `part of '../settings_page.dart';`。

| 文件 | 段 | 行数 | 内容 |
|---|---|---|---|
| `settings_appearance_part.dart` | 界面 | ~250 | 明暗/主题色/密度/缩放/动效档位/减少动效/语言 |
| `settings_code_part.dart` | 代码与文件 | ~275 | 高亮主题/自定义配色/换行/代码字号/排序 |
| `settings_fonts_part.dart` | 字体 | ~240 | UI 字体与代码字体：内置下载/本地/链接/私有字体管理 |
| `settings_network_part.dart` | 网络 | ~241 | DNS 方式/自定义 DNS/DoH 优先/网络设置页入口 |
| `settings_storage_part.dart` | 存储与网络 | ~197 | 存储位置与 SAF/下载线程数 |
| `settings_accel_part.dart` | 下载加速 | ~474 | 加速总开关/适用范围/通道/协议与知情同意 |
| `settings_about_part.dart` | 关于与帮助 | ~451 | 账户条/关于/捐赠/许可/法律文本/日志/小标题 |
| `mod_slot_section.dart` | Mod 贡献槽 | 69 | 设置页 Mod 贡献分组（普通库，非 part，独立 import） |

约定：
- 分段 part 只写 `part of` + 本段方法（`_xxx` 私有函数照旧），**不要 import**、不要 class 声明；
- 需要新增设置项：先在主壳找 `build` 的分组入口，再在对应 part 加方法；
- 门禁：`size_audit` 主壳 ≤918（只降不升）、part 文件 ≤1500；`perf_audit` 对 accel part 的 MarkdownBody 已登记例外。

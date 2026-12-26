# `base/disk/storage/` — 存储位置与 SAF（并列组）

| 文件 | 职责 |
|---|---|
| `og_l_storage.dart` | 存储位置选择（内部 / SAF 目录 / 权限档位） |
| `og_l_storage_saf_io.dart` | SAF 目录读写实现（仅 IO 平台；`Platform.isXxx` 走白名单） |

依赖方向：本组 → `base/disk/app_dirs.dart`（目录规划）与 `kernel/log`。

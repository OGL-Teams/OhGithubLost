# `domain/ix/` — 下载 / 网络助手领域

| 位置 | 角色 |
| --- | --- |
| `ix_download.dart` | **主件**（下载管理器，`BASELINE` 大文件，留在根） |
| `download/` | 下载的类型 / 错误 / 后端 / 完整性（`ix_download_types` `ix_download_error` `ix_download_backend_io` `ix_download_integrity`） |
| `logs/` | 动作日志（`ix_action_logs*`） |
| `presign/` | 预签名（`ix_presign*`） |
| 根 | `ix_notify`（通知中心） `ix_session` `ix_task` `ix_conflict` |

约定：同 `domain` 分层规则。

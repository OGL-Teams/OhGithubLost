# `base/disk/draft/` — 草稿存储（并列组）

| 文件 | 职责 |
|---|---|
| `disk_draft.dart` | 草稿持久化（DraftStore，防线 D9） |
| `draft_adapter.dart` | `DraftRepository` 适配器（把 DraftStore 适配为契约） |

依赖方向：本组 → `base/disk/disk_store.dart`、`disk_types.dart`（根级转发）与 `kernel/contract`。

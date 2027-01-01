# test · 测试目录

按四层架构分目录；默认**离线运行**（不依赖网络 / 真机；截屏矩阵仅在显式设置 `OGL_SCREENSHOT_TOKEN` 时才会请求真实数据）。
实测规模（2026-12-22）：**71 个 `_test.dart`，约 14,300 行（`rg --files test -g '*_test.dart' | wc -l` 实测）**。

| 目录 | 文件数 | 覆盖 |
| --- | --- | --- |
| `kernel/` | 8 | 引导清单签名 / 信任链 / 装配 / 生命周期 / 环境自检 / **桥注册表封存守卫**（批 9 新增） |
| `base/` | 16 | 磁盘（原子写 / 路径 / 三档分级 / 缓存一致性 D1–D9 / 持久化 / 破坏性测试）、网络（重试 / 镜像 / 分片） |
| `domain/` | 19 | GitHub 客户端与端点语义（空 / 无 / 未启用 ⇒ "没有"）、OAuth 流、冲突编排、下载、写入端点、本地深层信息守门 |
| `surface/` | 27 | 设置容错 / i18n 完整性 / 动效分级 / 页面过渡 / 返回键 / 权限网关 / README 渲染 / 冒烟 / **UI 布局/接线源码回归锁**（批 9/批 12 扩展） |
| `screenshots/` | 1 | UI 截屏矩阵：默认冒烟不落盘；`OGL_SCREENSHOTS=1` + `OGL_SCREENSHOT_DIR` 落盘；`OGL_SCREENSHOT_TOKEN` 合法时取真实数据（失败回落假件） |
| `flows/` | 2 | 用户流程模拟（`ui_flow_test.dart` + 共享夹具 `flow_harness.dart`）：12 个交互最密页面（dashboard/repo/issue/pull/search/settings/notifications/profile/gists/download_manager/workflow_dispatch 等）把可交互控件逐个点一遍（每页 4 个抽样），断言不崩不溢出；`OGL_FLOW_SHOTS=1` 落页面 PNG + `ui_detail_report.txt`（可点目标尺寸 / 无 tooltip 的 IconButton） |

## 与门禁的关系

- `flutter test` 是 CI 质量门之一（`.github/workflows/ci.yml` 严格模式：
  每步失败只记录，终审统一 fail）。
- 纯 Dart/Python 层的结构契约由 `tool/gate_of_gates.py` 统一自检：
  13 支门禁在临时 CWD 下仍须有能力，且能拦下人为注入的缺陷。
- 新增测试后请同步本表；覆盖表过期本身就是批 9 交叉审查点名的
  「文档数字静默腐烂」（C-18）之一。

运行：`flutter test`。

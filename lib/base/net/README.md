# `base/net/` — 网络底座

| 位置 | 角色 |
| --- | --- |
| `net_bridge.dart` `net_transport.dart` `net_types.dart` `net_sensitive.dart` `net_dns.dart` `net_retry.dart` | 契约与主件（`net_dns.dart` 在 `BASELINE`；`net_retry.dart` 是 `ui_audit` 白名单路径，均留在根） |
| `dns/` | 平台 DNS 实现（`net_dns_platform_io`） |
| `transport/` | 传输实现（`io_net_transport` `net_mirror` `net_read_cache` `net_guard` `net_self_test` `net_self_test_impl_io` `range_download` `range_download_io`） |

约定：`base` 只依赖 `kernel`、`platform`、`base`。

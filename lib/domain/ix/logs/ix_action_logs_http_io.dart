/// L2 中枢级 · Actions 日志的**字节获取**（`dart:io HttpClient`）。
///
/// 只做一件事：带令牌 GET 一段字节（自带超时与"不复用连接"策略）。
/// 解压仍由 `ix_action_logs.dart` 统一负责。
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../presign/ix_presign.dart';
import 'ix_action_logs.dart';

/// 日志字节获取。
abstract final class IxActionLogsHttp {
  static const Duration _connectTimeout = Duration(seconds: 20);

  /// 日志响应体大小上限（防 zip bomb / 超大响应 OOM）。
  static const int _maxLogBytes = 200 * 1024 * 1024;

  static const Duration _receiveTimeout = Duration(minutes: 5);

  /// 发起 GET，返回响应字节；非 2xx/3xx 抛 [IxActionLogsException]。
  static Future<List<int>> fetchBytes(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final HttpClient client = _defaultClient();
    try {
      final HttpClientRequest request =
          await client.getUrl(uri).timeout(_connectTimeout);
      // 原则 40（令牌只在必要的跳使用一次）：日志接口是「302 → 签名 URL」
      // 结构，第二跳在**另一台主机**上且不需要任何令牌。dart:io 的自动重定向
      // 会原样重发全部请求头（含 Authorization）——跨主机 302 等于把令牌送出
      // 设备。改为手动跟随：第一跳带令牌、不跟随；拿到 Location 校验后
      // **不带凭证**请求签名地址。
      request.followRedirects = false;
      request.maxRedirects = 0;
      // 不用连接复用（与底座传输保持同一策略）。
      request.persistentConnection = false;
      headers.forEach((String key, String value) {
        request.headers.set(key, value);
      });
      HttpClientResponse response = await request.close().timeout(
            _receiveTimeout,
          );
      var hops = 0;
      while (
          response.statusCode >= 300 && response.statusCode < 400 && hops < 5) {
        final String? location = response.headers.value(
          HttpHeaders.locationHeader,
        );
        await response.drain<void>();
        if (location == null || location.isEmpty) {
          break;
        }
        Uri? next = Uri.tryParse(location);
        if (next != null && !next.hasScheme) {
          next = uri.resolveUri(next); // 相对 Location
        }
        // ★ 2批C P2-5：只允许 https 且拒绝回环/私网/元数据主机（防 SSRF 与降级）。
        if (next == null ||
            next.scheme != 'https' ||
            IxPresign.isForbiddenHost(next.host)) {
          throw IxActionLogsException(
            '日志重定向目标不安全（$location）',
            statusCode: response.statusCode,
          );
        }
        final HttpClientRequest followUp =
            await client.getUrl(next).timeout(_connectTimeout);
        followUp.persistentConnection = false;
        // ★ 批2B #3：后续跳同样**禁自动跟随**。此前只设了 persistentConnection，
        //   followRedirects 是默认 true → 第 2 跳起 dart:io 会自己跟 Location，
        //   绕开本循环的「只允许 https + 拒绝回环/私网/元数据主机」校验
        //   （第一跳校验过的地址再回一个 302 即可把请求打到内网/降级）。
        followUp.followRedirects = false;
        followUp.maxRedirects = 0;
        // 重定向后续跳**不携带任何凭证头**（签名地址自带授权）。
        followUp.headers.set('accept', '*/*');
        response = await followUp.close().timeout(_receiveTimeout);
        hops++;
      }
      // ★ 5 跳后仍在 3xx：此前 `<200 || >=400` 的判断会放它过去，
      //   把重定向的 HTML 当成日志 zip 去解压，异常难以理解。
      if (response.statusCode >= 300 && response.statusCode < 400) {
        throw IxActionLogsException(
          '日志重定向次数过多（HTTP ${response.statusCode}）',
          statusCode: response.statusCode,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 400) {
        throw IxActionLogsException(
          '拉取日志失败（HTTP ${response.statusCode}）',
          statusCode: response.statusCode,
        );
      }
      // ★ 大小上限：日志 zip 无上限会被 zip bomb / 超大响应直接 OOM
      //   （威胁模型本身假定代理可替换内容）。先看 Content-Length，
      //   读取时再按累计字节兜底。
      final String? declaredLength =
          response.headers.value(HttpHeaders.contentLengthHeader);
      final int? declared = int.tryParse(declaredLength ?? '');
      if (declared != null && declared > _maxLogBytes) {
        throw IxActionLogsException(
          '日志响应过大（${declared ~/ (1024 * 1024)} MB，上限 '
          '${_maxLogBytes ~/ (1024 * 1024)} MB）',
          statusCode: response.statusCode,
        );
      }
      // ★ 1C P2：用 BytesBuilder 累积（List<int> 每元素 8B，200MiB 实占 ~1.6GB）。
      final BytesBuilder bytes = BytesBuilder(copy: false);
      // ★ 读体阶段同样要受超时约束：`.timeout()` 只包在 request.close()
      //   （拿到响应头）上，不覆盖后续 Stream 订阅 —— 服务端发完头挂起会
      //   让这里永久等待。
      await for (final List<int> chunk in response.timeout(
        _receiveTimeout,
        onTimeout: (EventSink<List<int>> sink) => sink.addError(
          IxActionLogsException('读取日志响应超时'),
        ),
      )) {
        bytes.add(chunk);
        if (bytes.length > _maxLogBytes) {
          throw IxActionLogsException(
            '日志响应过大（超过 ${_maxLogBytes ~/ (1024 * 1024)} MB 上限）',
          );
        }
      }
      return bytes.takeBytes();
    } on IxActionLogsException {
      rethrow;
    } on Object catch (error) {
      throw IxActionLogsException('拉取日志异常：$error');
    } finally {
      // 即用即关：不复用、不泄漏。
      client.close(force: true);
    }
  }

  /// 发起 POST（空 body，写操作），非 2xx/3xx 抛 [IxActionLogsException]。
  ///
  /// 与 [fetchBytes] 同策略：手动重定向（后续跳不携带凭证）、不复用连接、
  /// 即用即关。响应体被丢弃（GitHub 的写操作端点返回 2xx + 空体）。
  static Future<void> postEmpty(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final HttpClient client = _defaultClient();
    try {
      final HttpClientRequest request =
          await client.postUrl(uri).timeout(_connectTimeout);
      request.followRedirects = false;
      request.maxRedirects = 0;
      request.persistentConnection = false;
      headers.forEach((String key, String value) {
        request.headers.set(key, value);
      });
      final HttpClientResponse response =
          await request.close().timeout(_receiveTimeout);
      await response.drain<void>();
      // 手动重定向：POST 被远端 302 时（罕见）按失败处理，不跟随——
      // 跟随可能把写操作变成对另一台主机的第二次写。
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw IxActionLogsException(
          '写操作失败（HTTP ${response.statusCode}）',
          statusCode: response.statusCode,
        );
      }
    } on IxActionLogsException {
      rethrow;
    } on Object catch (error) {
      throw IxActionLogsException('写操作异常：$error');
    } finally {
      client.close(force: true);
    }
  }

  static HttpClient _defaultClient() {
    final HttpClient client = HttpClient();
    // 空闲连接存活时间压短（是否复用由每个请求的 persistentConnection 决定）。
    client.idleTimeout = const Duration(seconds: 3);
    client.connectionTimeout = _connectTimeout;
    client.userAgent = 'OhGithubLost';
    return client;
  }
}

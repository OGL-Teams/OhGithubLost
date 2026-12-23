/// 内核契约：统一错误模型（`OgLError`）与领域事件总线（`EventBus`）的行为测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/gh/gh_client.dart';
import 'package:ohgithublost/kernel/contract/error_model.dart';
import 'package:ohgithublost/kernel/contract/event_bus.dart';
import 'package:ohgithublost/kernel/contract/net_types.dart';

void main() {
  group('OgLError 统一错误模型', () {
    test('OgLPlainError 满足契约并可被安全转换', () {
      final OgLPlainError e = OgLPlainError(
        code: 'OGL-GH-422',
        message: '请求被拒绝',
        errorDomain: OgLErrorDomain.gh,
        userKey: 'errorRejected',
        retryable: false,
        data: <String, Object?>{'status': 422},
      );
      expect(ogLIsOgLError(e), isTrue);
      expect(ogLAsOgLError(e), same(e));
      expect(ogLErrorCode(e), 'OGL-GH-422');
      expect(ogLErrorUserKey(e), 'errorRejected');
      expect(e.retryable, isFalse);
      expect(e.toString(), contains('OGL-GH-422'));
    });

    test('errorDomain 由错误码反推；未知码落 unknown', () {
      expect(OgLErrorDomain.fromCode('OGL-GH-401'), OgLErrorDomain.gh);
      expect(OgLErrorDomain.fromCode('OGL-MOD-201'), OgLErrorDomain.mod);
      expect(OgLErrorDomain.fromCode('OGL-NET-101'), OgLErrorDomain.net);
      expect(OgLErrorDomain.fromCode('XYZ-1'), OgLErrorDomain.unknown);
      expect(OgLErrorDomain.fromName('disk'), OgLErrorDomain.disk);
      expect(OgLErrorDomain.fromName('nope'), OgLErrorDomain.unknown);
    });

    test('非 OgLError 的转换返回 null（不抛）', () {
      expect(ogLAsOgLError(StateError('x')), isNull);
      expect(ogLErrorCode('str'), isNull);
      expect(ogLErrorUserKey(Exception('x')), isNull);
    });
  });

  group('EventBus 事件总线', () {
    test('按类型分发；cancel 后不再收到', () {
      final EventBus bus = EventBus();
      final List<String> got = <String>[];
      final OgLEventSubscription sub = bus.on(OgLDomainEvents.accountSwitched,
          (DomainEvent e) => got.add('${e.payload['id']}'));
      bus.on(OgLDomainEvents.settingsChanged,
          (DomainEvent e) => got.add('settings'));
      bus.emit(DomainEvent(
          type: OgLDomainEvents.accountSwitched,
          payload: <String, Object?>{'id': 'u1'}));
      sub.cancel();
      sub.cancel(); // 幂等
      bus.emit(DomainEvent(
          type: OgLDomainEvents.accountSwitched,
          payload: <String, Object?>{'id': 'u2'}));
      bus.emit(DomainEvent(type: OgLDomainEvents.settingsChanged));
      expect(got, <String>['u1', 'settings']);
      expect(bus.listenerCount(OgLDomainEvents.accountSwitched), 0);
    });

    test('通配符 * 收到全部事件', () {
      final EventBus bus = EventBus();
      final List<String> types = <String>[];
      bus.on('*', (DomainEvent e) => types.add(e.type));
      bus.emit(DomainEvent(type: 'a.one'));
      bus.emit(DomainEvent(type: 'b.two'));
      expect(types, <String>['a.one', 'b.two']);
    });

    test('订阅者抛错不影响其他订阅者，也不向 emit 抛出', () {
      final EventBus bus = EventBus();
      final List<Object> errors = <Object>[];
      bus.onError = (Object e, StackTrace s, String t) => errors.add(e);
      final List<String> got = <String>[];
      bus.on('x', (DomainEvent e) => throw StateError('boom'));
      bus.on('x', (DomainEvent e) => got.add('ok'));
      expect(() => bus.emit(DomainEvent(type: 'x')), returnsNormally);
      expect(got, <String>['ok']);
      expect(errors.length, 1);
    });

    test('once 只触发一次；回调内取消/新增订阅不破坏本轮分发', () {
      final EventBus bus = EventBus();
      int onceCount = 0;
      bus.once('t', (DomainEvent e) => onceCount++);
      final List<String> got = <String>[];
      late OgLEventSubscription added;
      bus.on('t', (DomainEvent e) {
        got.add('a');
        added = bus.on('t', (DomainEvent e2) => got.add('late'));
      });
      bus.emit(DomainEvent(type: 't'));
      bus.emit(DomainEvent(type: 't'));
      expect(onceCount, 1);
      // 第一次 emit：a；第二次 emit：a + late（late 是第一次回调里新增的）
      expect(got, <String>['a', 'a', 'late']);
      added.cancel();
    });

    test('clear 后无订阅', () {
      final EventBus bus = EventBus();
      bus.on('u', (DomainEvent e) {});
      bus.clear();
      expect(bus.listenerCount('u'), 0);
    });
  });

  group('现有异常实现 OgLError 契约', () {
    test('GhAuthException 的状态码 → userKey 与 code 映射', () {
      expect(const GhAuthException('x', statusCode: 401).userKey, 'errorAuth');
      expect(const GhAuthException('x', statusCode: 405).userKey,
          'errorNotMergeable');
      expect(const GhAuthException('x', statusCode: 499).userKey,
          'errorCancelled');
      expect(
          const GhAuthException('x', statusCode: 408).userKey, 'errorTimeout');
      expect(
          const GhAuthException('x', statusCode: 490).userKey, 'errorBrowser');
      expect(
          const GhAuthException('x', statusCode: 422).userKey, 'errorRejected');
      expect(
          const GhAuthException('x', statusCode: 503).userKey, 'errorServer');
      expect(const GhAuthException('x', statusCode: 503).retryable, isTrue);
      expect(const GhAuthException('x', statusCode: 503).code, 'OGL-GH-503');
      expect(const GhAuthException('x').errorDomain, OgLErrorDomain.gh);
    });

    test('GhUnmergeable / GhRateLimit / GhNotFound 的契约字段', () {
      const GhUnmergeableException u = GhUnmergeableException('conflict');
      expect(u.code, 'OGL-GH-405');
      expect(u.userKey, 'errorNotMergeable');
      const GhRateLimitException r =
          GhRateLimitException(message: 'slow down', secondary: true);
      expect(r.code, 'OGL-GH-429');
      expect(r.userKey, 'errorRateLimited');
      expect(r.retryable, isTrue);
      const GhNotFoundException n = GhNotFoundException('a/b');
      expect(n.code, 'OGL-GH-404');
      expect(n.userKey, 'errorNotFound');
    });

    test('NetException 的 code / userKey / retryable', () {
      const NetException t = NetException(NetErrorKind.timeout, 't');
      expect(t.code, 'OGL-NET-101');
      expect(t.errorDomain, OgLErrorDomain.net);
      expect(t.userKey, 'errorNetwork');
      expect(t.retryable, isTrue);
      const NetException h =
          NetException(NetErrorKind.server, 'h', statusCode: 502);
      expect(h.code, 'OGL-NET-502');
    });
  });

  group('OgLDomainBus（进程级默认总线）', () {
    tearDown(() => OgLDomainBus.instance.clear());

    test('emit 分发到订阅者；类型常量一致', () {
      final List<DomainEvent> got = <DomainEvent>[];
      OgLDomainBus.instance.on(OgLDomainEvents.settingsChanged, got.add);
      OgLDomainBus.emit(OgLDomainEvents.settingsChanged, <String, Object?>{
        'changedKeys': <String>['mode'],
      });
      expect(got, hasLength(1));
      expect(got.single.payload['changedKeys'], <String>['mode']);
      OgLDomainBus.instance.clear();
      expect(
          OgLDomainBus.instance.listenerCount(OgLDomainEvents.settingsChanged),
          0);
    });
  });
}

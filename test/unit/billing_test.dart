import 'dart:async';
import 'dart:convert';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/billing/billing_service.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/billing/usage_client.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../support/billing_fakes.dart';

void main() {
  group('entitlement', () {
    test('reads the backend answer', () {
      final e = Entitlement.fromJson({
        'premium': true,
        'premiumUntil': DateTime.utc(2027).millisecondsSinceEpoch,
        'productId': 'premium_yearly',
        'freeSeconds': 300,
        'freeSecondsLeft': 120,
      });
      expect(e.premium, isTrue);
      expect(e.yearly, isTrue);
      expect(e.exhausted, isFalse);
      expect(e.premiumUntil!.toUtc().year, 2027);
    });

    test('a free user is exhausted at zero, a premium one never', () {
      expect(free(0).exhausted, isTrue);
      expect(free(1).exhausted, isFalse);
      expect(
        const Entitlement(
          premium: true,
          freeSeconds: 300,
          freeSecondsLeft: 0,
        ).exhausted,
        isFalse,
      );
    });

    test('formats minutes and seconds', () {
      expect(formatClock(245), '4:05');
      expect(formatClock(300), '5:00');
      expect(formatClock(9), '0:09');
      expect(formatClock(-3), '0:00');
    });
  });

  group('plans', () {
    test('yearly savings compare with twelve months', () {
      final s = yearlySavings(monthlyPlan(), yearlyPlan())!;
      expect(s, closeTo(0.285, 0.005));
    });

    test('no savings figure when the prices cannot be compared', () {
      const euro = Plan(
        productId: yearlyProductId,
        period: PlanPeriod.yearly,
        price: '59,99 €',
        rawPrice: 59.99,
        currencyCode: 'EUR',
      );
      expect(yearlySavings(monthlyPlan(), euro), isNull);
      expect(yearlySavings(monthlyPlan(), yearlyPlan(raw: 90)), isNull);
    });
  });

  group('BackendUsageClient', () {
    MockClient server(
      Future<http.Response> Function(http.Request) chat, {
      List<String>? registrations,
    }) {
      var count = 0;
      return MockClient((req) async {
        if (req.url.path == '/v1/register') {
          registrations?.add(req.body);
          count++;
          return http.Response(jsonEncode({'token': 'tok$count'}), 200);
        }
        return chat(req);
      });
    }

    BackendUsageClient client(MockClient mock) => BackendUsageClient(
      auth: DeviceAuth(
        baseUrl: 'https://api.test',
        store: MemorySecretStore(),
        httpClient: mock,
      ),
      httpClient: mock,
    );

    test('posts with the token and the time zone, and reads the status', () async {
      late http.Request seen;
      final mock = server((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'premium': false,
            'freeSeconds': 300,
            'freeSecondsLeft': 280,
          }),
          200,
        );
      });
      final e = await client(mock).beat();
      expect(e.freeSecondsLeft, 280);
      expect(seen.url.path, '/v1/session/beat');
      expect(seen.headers['Authorization'], 'Bearer tok1');
      expect(
        (jsonDecode(seen.body) as Map)['tzOffsetMin'],
        DateTime.now().timeZoneOffset.inMinutes,
      );
    });

    test('sends the purchase to be verified', () async {
      late http.Request seen;
      final mock = server((req) async {
        seen = req;
        return http.Response(
          jsonEncode({'premium': true, 'freeSeconds': 300, 'freeSecondsLeft': 300}),
          200,
        );
      });
      final e = await client(mock).verifyPurchase(
        productId: 'premium_monthly',
        purchaseToken: 'abc-token-123456',
      );
      expect(e.premium, isTrue);
      expect(seen.url.path, '/v1/purchase/verify');
      expect(jsonDecode(seen.body), containsPair('purchaseToken', 'abc-token-123456'));
    });

    test('registers again once when the token is refused', () async {
      final registrations = <String>[];
      var chats = 0;
      final mock = server((req) async {
        chats++;
        return chats == 1
            ? http.Response('{"error":{"kind":"unauthorized"}}', 401)
            : http.Response(
                jsonEncode({'premium': false, 'freeSeconds': 300, 'freeSecondsLeft': 10}),
                200,
              );
      }, registrations: registrations);
      expect((await client(mock).status()).freeSecondsLeft, 10);
      expect(registrations, hasLength(2));
    });

    test('maps a 402 to the paywall error', () async {
      final mock = server(
        (_) async => http.Response(
          '{"error":{"kind":"paywall","message":"Today\'s free practice time is used up"}}',
          402,
        ),
      );
      await expectLater(
        client(mock).start(),
        throwsA(
          isA<LlmException>().having((e) => e.kind, 'kind', LlmErrorKind.paywall),
        ),
      );
    });

    test('reports a network failure', () async {
      final mock = server((_) async => throw http.ClientException('down'));
      await expectLater(
        client(mock).status(),
        throwsA(
          isA<LlmException>().having((e) => e.kind, 'kind', LlmErrorKind.network),
        ),
      );
    });
  });

  group('StoreBillingService', () {
    late FakeStore store;
    late FakeUsage usage;
    late StoreBillingService service;
    late List<BillingEvent> events;

    setUp(() {
      store = FakeStore()
        ..products = [
          product(monthlyProductId, r'$6.99', 6.99),
          product(yearlyProductId, r'$59.99', 59.99),
        ];
      usage = FakeUsage(free(300));
      service = StoreBillingService(usage: usage, store: store);
      events = [];
      service.events.listen(events.add);
    });

    tearDown(() => service.dispose());

    test('lists the plans with the store prices, yearly first', () async {
      final plans = await service.loadPlans();
      expect(plans.map((p) => p.productId), [yearlyProductId, monthlyProductId]);
      expect(plans.first.price, r'$59.99');
      expect(plans.first.period, PlanPeriod.yearly);
    });

    test('lists nothing when Google Play is not available', () async {
      store.available = false;
      expect(await service.loadPlans(), isEmpty);
    });

    test('starts the purchase of the chosen plan', () async {
      final plans = await service.loadPlans();
      await service.buy(plans.last);
      expect(store.bought.single.id, monthlyProductId);
    });

    test('a purchase is verified by the backend, then completed', () async {
      usage.verifyResult = premium();
      store.controller.add([purchase(PurchaseStatus.purchased)]);
      await pumpEventQueue();
      expect(usage.calls, ['verify:premium_monthly:purchase-token-123456']);
      expect(store.completed, hasLength(1));
      expect(events.single.kind, BillingEventKind.purchased);
      expect(events.single.entitlement!.premium, isTrue);
    });

    test('a purchase the backend does not accept is not completed', () async {
      usage.verifyResult = free(300);
      store.controller.add([purchase(PurchaseStatus.purchased)]);
      await pumpEventQueue();
      expect(store.completed, isEmpty);
      expect(events.single.kind, BillingEventKind.error);
    });

    test('a purchase is left open when the backend cannot be reached', () async {
      usage.failWith = const LlmException(LlmErrorKind.network, 'offline');
      store.controller.add([purchase(PurchaseStatus.purchased)]);
      await pumpEventQueue();
      expect(store.completed, isEmpty, reason: 'Google hands it over again');
      expect(events.single.kind, BillingEventKind.error);
    });

    test('on iPhone the transaction id is sent, marked as the App Store', () async {
      final apple = StoreBillingService(usage: usage, store: store, isApple: true);
      addTearDown(apple.dispose);
      final seen = <BillingEvent>[];
      apple.events.listen(seen.add);
      usage.verifyResult = premium();
      final p = purchase(PurchaseStatus.purchased, token: 'ignored-receipt-blob');
      store.controller.add([
        PurchaseDetails(
          purchaseID: '2000000123456789',
          productID: p.productID,
          verificationData: p.verificationData,
          transactionDate: '',
          status: PurchaseStatus.purchased,
        )..pendingCompletePurchase = true,
      ]);
      await pumpEventQueue();
      expect(usage.calls, contains('verify:premium_monthly:2000000123456789:apple'));
      expect(seen.map((e) => e.kind), contains(BillingEventKind.purchased));
    });

    test('on iPhone a purchase without a transaction id is not accepted', () async {
      final apple = StoreBillingService(usage: usage, store: store, isApple: true);
      addTearDown(apple.dispose);
      final seen = <BillingEvent>[];
      apple.events.listen(seen.add);
      store.controller.add([purchase(PurchaseStatus.purchased)]);
      await pumpEventQueue();
      // (The Android-mode service in this group also hears the purchase.)
      expect(usage.calls.where((c) => c.endsWith(':apple')), isEmpty);
      expect(seen.single.kind, BillingEventKind.error);
    });

    test('a restored purchase goes through the same check', () async {
      usage.verifyResult = premium(productId: yearlyProductId);
      store.controller.add([
        purchase(PurchaseStatus.restored, productId: yearlyProductId),
      ]);
      await pumpEventQueue();
      expect(events.single.kind, BillingEventKind.purchased);
      expect(usage.calls.single, startsWith('verify:premium_yearly'));
    });

    test('reports pending, cancelled and failed payments', () async {
      store.controller.add([
        purchase(PurchaseStatus.pending),
        purchase(PurchaseStatus.canceled),
        purchase(PurchaseStatus.error),
      ]);
      await pumpEventQueue();
      expect(events.map((e) => e.kind), [
        BillingEventKind.pending,
        BillingEventKind.cancelled,
        BillingEventKind.error,
      ]);
    });

    test('says so when there is nothing to restore', () {
      fakeAsync((async) {
        final local = StoreBillingService(usage: usage, store: store);
        final seen = <BillingEvent>[];
        local.events.listen(seen.add);
        unawaited(local.restore());
        async.flushMicrotasks();
        expect(store.restoreCalls, 1);
        expect(seen, isEmpty);
        async.elapse(const Duration(seconds: 7));
        expect(seen.single.kind, BillingEventKind.nothingToRestore);
        local.dispose();
      });
    });
  });
}

import 'dart:async';

import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/billing/billing_service.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/billing/usage_client.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:flutter_test/flutter_test.dart' show Fake;
import 'package:in_app_purchase/in_app_purchase.dart';

Entitlement free(int left, {int total = 300}) => Entitlement(
  premium: false,
  freeSeconds: total,
  freeSecondsLeft: left,
);

Entitlement premium({String productId = monthlyProductId}) => Entitlement(
  premium: true,
  freeSeconds: 300,
  freeSecondsLeft: 300,
  premiumUntil: DateTime(2030),
  productId: productId,
);

/// A backend that answers with whatever [current] is, and records calls.
class FakeUsage implements UsageClient {
  FakeUsage([Entitlement? initial]) : current = initial ?? free(300);

  Entitlement current;
  final calls = <String>[];

  /// Thrown by every call while set.
  Exception? failWith;

  /// What a purchase check answers; defaults to [current].
  Entitlement? verifyResult;

  Future<Entitlement> _answer(String name) async {
    calls.add(name);
    final error = failWith;
    if (error != null) throw error;
    return current;
  }

  @override
  Future<Entitlement> start() => _answer('start');

  @override
  Future<Entitlement> beat() => _answer('beat');

  @override
  Future<Entitlement> status() => _answer('status');

  @override
  Future<Entitlement> verifyPurchase({
    required String productId,
    required String purchaseToken,
    String store = 'google',
  }) async {
    calls.add(
      store == 'google'
          ? 'verify:$productId:$purchaseToken'
          : 'verify:$productId:$purchaseToken:$store',
    );
    final error = failWith;
    if (error != null) throw error;
    return verifyResult ?? current;
  }

  /// Codes [redeem] accepts, and what each answers.
  final codes = <String, Entitlement>{};

  @override
  Future<Entitlement> redeem(String code) async {
    calls.add('redeem:$code');
    final error = failWith;
    if (error != null) throw error;
    final granted = codes[code.trim().toUpperCase()];
    if (granted == null) {
      throw const LlmException(
        LlmErrorKind.badRequest,
        'This access code is not valid',
      );
    }
    return current = granted;
  }
}

/// A store with two plans, driven by the test.
class FakeBilling implements BillingService {
  FakeBilling({this.plans = const []});

  List<Plan> plans;
  final bought = <Plan>[];
  var restoreCalls = 0;
  final _events = StreamController<BillingEvent>.broadcast();

  @override
  Stream<BillingEvent> get events => _events.stream;

  void emit(BillingEvent event) => _events.add(event);

  @override
  Future<List<Plan>> loadPlans() async => plans;

  @override
  Future<void> buy(Plan plan) async => bought.add(plan);

  @override
  Future<void> restore() async => restoreCalls++;

  @override
  void dispose() => unawaited(_events.close());
}

Plan monthlyPlan({String price = r'$6.99', double raw = 6.99}) => Plan(
  productId: monthlyProductId,
  period: PlanPeriod.monthly,
  price: price,
  rawPrice: raw,
  currencyCode: 'USD',
);

Plan yearlyPlan({
  String price = r'$59.99',
  double raw = 59.99,
  int? trialDays,
}) => Plan(
  productId: yearlyProductId,
  period: PlanPeriod.yearly,
  price: price,
  rawPrice: raw,
  currencyCode: 'USD',
  trialDays: trialDays,
);

Plan sprintPlan({String price = r'$14.99', double raw = 14.99}) => Plan(
  productId: sprintProductId,
  period: PlanPeriod.sprint,
  price: price,
  rawPrice: raw,
  currencyCode: 'USD',
);

/// An entitlement provider that never touches the network.
class FixedEntitlement extends EntitlementNotifier {
  FixedEntitlement([this.value]);

  final Entitlement? value;

  @override
  Future<Entitlement> build() async => value ?? free(300);

  @override
  Future<void> refresh() async {}
}

/// The Google Play store, as far as the billing service uses it.
class FakeStore extends Fake implements InAppPurchase {
  final controller = StreamController<List<PurchaseDetails>>.broadcast();
  final completed = <PurchaseDetails>[];
  final bought = <ProductDetails>[];
  var restoreCalls = 0;
  var available = true;
  var products = <ProductDetails>[];

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async =>
      ProductDetailsResponse(
        productDetails: [
          for (final p in products)
            if (ids.contains(p.id)) p,
        ],
        notFoundIDs: const [],
      );

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    bought.add(purchaseParam.productDetails);
    return true;
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async =>
      restoreCalls++;

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async =>
      completed.add(purchase);
}

ProductDetails product(String id, String price, double raw) => ProductDetails(
  id: id,
  title: id,
  description: '',
  price: price,
  rawPrice: raw,
  currencyCode: 'USD',
);

PurchaseDetails purchase(
  PurchaseStatus status, {
  String productId = monthlyProductId,
  String token = 'purchase-token-123456',
  bool pendingComplete = true,
}) => PurchaseDetails(
  productID: productId,
  verificationData: PurchaseVerificationData(
    localVerificationData: '',
    serverVerificationData: token,
    source: 'google_play',
  ),
  transactionDate: '',
  status: status,
)..pendingCompletePurchase = pendingComplete;

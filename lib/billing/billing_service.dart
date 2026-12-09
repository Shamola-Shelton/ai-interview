import 'dart:async';
import 'dart:io' show Platform;

import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/billing/usage_client.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

/// Subscription product ids, as created in Google Play Console.
const monthlyProductId = 'premium_monthly';
const yearlyProductId = 'premium_yearly';

/// 30 days of premium that does not renew: a Play subscription with one
/// prepaid base plan, so the server checks it like the others.
const sprintProductId = 'premium_sprint';

const allProductIds = {monthlyProductId, yearlyProductId, sprintProductId};

enum PlanPeriod {
  monthly,
  yearly,

  /// 30 days before an interview, paid once, no renewal.
  sprint;

  static PlanPeriod ofProduct(String productId) => switch (productId) {
    yearlyProductId => yearly,
    sprintProductId => sprint,
    _ => monthly,
  };

  /// Order on the paywall: best value first, the one-off pass last.
  int get rank => switch (this) {
    yearly => 0,
    monthly => 1,
    sprint => 2,
  };
}

/// One price phase of a store offer: what is charged and for how long
/// (ISO 8601, e.g. "P1W").
typedef PricePhase = ({int priceMicros, String billingPeriod});

/// Days of free trial an offer starts with, or null when it has none.
int? trialDays(List<PricePhase> phases) {
  if (phases.isEmpty || phases.first.priceMicros != 0) return null;
  final m = RegExp(r'^P(?:(\d+)Y)?(?:(\d+)M)?(?:(\d+)W)?(?:(\d+)D)?$')
      .firstMatch(phases.first.billingPeriod);
  if (m == null) return null;
  int part(int i) => int.tryParse(m.group(i) ?? '') ?? 0;
  final days = part(1) * 365 + part(2) * 30 + part(3) * 7 + part(4);
  return days > 0 ? days : null;
}

/// One thing the user can buy, with the price Google Play shows for their
/// country and currency.
class Plan {
  const new({
    required this.productId,
    required this.period,
    required this.price,
    required this.rawPrice,
    required this.currencyCode,
    this.details,
    this.trialDays,
  });

  final String productId;
  final PlanPeriod period;

  /// Formatted by the store, e.g. "$6.99".
  final String price;
  final double rawPrice;
  final String currencyCode;

  /// The store's own object, needed to start the purchase.
  final ProductDetails? details;

  /// Free days before the first charge, when the store offers a trial this
  /// user is eligible for.
  final int? trialDays;
}

/// Share of the monthly price saved by paying yearly (0.30 for 30%), or
/// null when the two prices cannot be compared.
double? yearlySavings(Plan monthly, Plan yearly) {
  if (monthly.currencyCode != yearly.currencyCode || monthly.rawPrice <= 0) {
    return null;
  }
  final saved = 1 - yearly.rawPrice / (monthly.rawPrice * 12);
  return saved > 0.005 ? saved : null;
}

enum BillingEventKind {
  /// The store is handling the payment (for example a slow card).
  pending,

  /// Paid and confirmed by the backend; [BillingEvent.entitlement] is set.
  purchased,

  /// The user closed the store without buying.
  cancelled,

  /// Restore found no subscription on this Google account.
  nothingToRestore,
  error,
}

class BillingEvent {
  const new(this.kind, {this.message, this.entitlement});

  final BillingEventKind kind;
  final String? message;
  final Entitlement? entitlement;
}

abstract interface class BillingService {
  Stream<BillingEvent> get events;

  /// The plans on offer, yearly first. Empty when the store is not available
  /// (for example on a phone without Google Play, or a sideloaded build).
  Future<List<Plan>> loadPlans();

  Future<void> buy(Plan plan);

  /// Looks for a subscription on this Google account, for a new phone or a
  /// reinstall.
  Future<void> restore();

  void dispose();
}

/// Google Play on Android, the App Store on iPhone: the `in_app_purchase`
/// plugin hides the difference, and the backend checks the purchase with the
/// right store.
class StoreBillingService implements BillingService {
  StoreBillingService({
    required this._usage,
    InAppPurchase? store,
    bool? isApple,
  }) : _store = store ?? InAppPurchase.instance,
       _isApple = isApple ?? Platform.isIOS {
    _sub = _store.purchaseStream.listen(
      (purchases) => unawaited(_onPurchases(purchases)),
      onError: (Object e) => _emit(BillingEvent(BillingEventKind.error, message: '$e')),
    );
  }

  final UsageClient _usage;
  final InAppPurchase _store;
  final bool _isApple;
  final _events = StreamController<BillingEvent>.broadcast();
  late final StreamSubscription<List<PurchaseDetails>> _sub;
  Timer? _restoreTimer;

  @override
  Stream<BillingEvent> get events => _events.stream;

  void _emit(BillingEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  @override
  Future<List<Plan>> loadPlans() async {
    if (!await _store.isAvailable()) return const [];
    final response = await _store.queryProductDetails(allProductIds);
    // Google lists a subscription once per offer: keep one per product,
    // preferring an offer with a free trial (Google only lists offers this
    // user is eligible for), then the plain base plan.
    final byProduct = <String, Plan>{};
    for (final d in response.productDetails) {
      final offer = _offerOf(d);
      final plan = Plan(
        productId: d.id,
        period: PlanPeriod.ofProduct(d.id),
        price: offer?.price ?? d.price,
        rawPrice: offer?.rawPrice ?? d.rawPrice,
        currencyCode: d.currencyCode,
        details: d,
        trialDays: offer?.trialDays,
      );
      final seen = byProduct[d.id];
      if (seen == null ||
          (plan.trialDays != null && seen.trialDays == null) ||
          (seen.trialDays == null && offer?.basePlan == true)) {
        byProduct[d.id] = plan;
      }
    }
    return byProduct.values.toList()
      ..sort((a, b) => a.period.rank.compareTo(b.period.rank));
  }

  /// Google Play offer details: the recurring price (after any trial) and
  /// the trial length. Null on the App Store.
  static ({String price, double rawPrice, int? trialDays, bool basePlan})?
  _offerOf(ProductDetails d) {
    if (d is! GooglePlayProductDetails) return null;
    final index = d.subscriptionIndex;
    final offers = d.productDetails.subscriptionOfferDetails;
    if (index == null || offers == null || index >= offers.length) {
      return null;
    }
    final offer = offers[index];
    final phases = offer.pricingPhases;
    if (phases.isEmpty) return null;
    final recurring = phases.last;
    return (
      price: recurring.formattedPrice,
      rawPrice: recurring.priceAmountMicros / 1e6,
      trialDays: trialDays([
        for (final p in phases)
          (priceMicros: p.priceAmountMicros, billingPeriod: p.billingPeriod),
      ]),
      basePlan: offer.offerId == null,
    );
  }

  @override
  Future<void> buy(Plan plan) async {
    final details = plan.details;
    if (details == null) return;
    try {
      await _store.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: details),
      );
    } on Object catch (e) {
      _emit(BillingEvent(BillingEventKind.error, message: '$e'));
    }
  }

  @override
  Future<void> restore() async {
    // Google sends restored purchases through the stream; when there are
    // none, nothing arrives at all, so wait a moment and say so.
    _restoreTimer?.cancel();
    _restoreTimer = Timer(const Duration(seconds: 6), () {
      _emit(const BillingEvent(BillingEventKind.nothingToRestore));
    });
    try {
      await _store.restorePurchases();
    } on Object catch (e) {
      _restoreTimer?.cancel();
      _emit(BillingEvent(BillingEventKind.error, message: '$e'));
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      switch (p.status) {
        case PurchaseStatus.pending:
          _emit(const BillingEvent(BillingEventKind.pending));
        case PurchaseStatus.canceled:
          _emit(const BillingEvent(BillingEventKind.cancelled));
        case PurchaseStatus.error:
          if (p.pendingCompletePurchase) await _store.completePurchase(p);
          _emit(
            BillingEvent(
              BillingEventKind.error,
              message: p.error?.message ?? 'The purchase did not go through.',
            ),
          );
        case PurchaseStatus.purchased || PurchaseStatus.restored:
          _restoreTimer?.cancel();
          await _confirm(p);
      }
    }
  }

  /// The backend checks the purchase with Google. Only when it agrees is the
  /// purchase completed with the store; if the backend cannot be reached it
  /// is left open, and Google hands it over again next time.
  Future<void> _confirm(PurchaseDetails p) async {
    // Google Play proves a purchase with its token; the App Store with the
    // transaction id, which the backend looks up with Apple.
    final proof = _isApple
        ? (p.purchaseID ?? '')
        : p.verificationData.serverVerificationData;
    if (proof.isEmpty) {
      _emit(
        const BillingEvent(
          BillingEventKind.error,
          message: 'The store did not return a receipt. Try Restore purchases.',
        ),
      );
      return;
    }
    try {
      final entitlement = await _usage.verifyPurchase(
        productId: p.productID,
        purchaseToken: proof,
        store: _isApple ? 'apple' : 'google',
      );
      if (!entitlement.premium) {
        _emit(
          const BillingEvent(
            BillingEventKind.error,
            message: 'This subscription is not active.',
          ),
        );
        return;
      }
      if (p.pendingCompletePurchase) await _store.completePurchase(p);
      _emit(BillingEvent(BillingEventKind.purchased, entitlement: entitlement));
    } on LlmException catch (e) {
      _emit(BillingEvent(BillingEventKind.error, message: e.userMessage));
    } on Object catch (e) {
      _emit(BillingEvent(BillingEventKind.error, message: '$e'));
    }
  }

  @override
  void dispose() {
    _restoreTimer?.cancel();
    unawaited(_sub.cancel());
    unawaited(_events.close());
  }
}

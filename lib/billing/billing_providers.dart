import 'dart:async';

import 'package:ai_interview/billing/billing_service.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/billing/usage_client.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final usageClientProvider = Provider<UsageClient>(
  (ref) => BackendUsageClient(auth: ref.watch(deviceAuthProvider)),
);

/// The user's premium status and today's free time, from the backend.
class EntitlementNotifier extends AsyncNotifier<Entitlement> {
  @override
  Future<Entitlement> build() => ref.watch(usageClientProvider).status();

  /// Reads the latest from the backend. A failed read keeps what is shown.
  Future<void> refresh() async {
    try {
      state = AsyncData(await ref.read(usageClientProvider).status());
    } on Object {
      // Keep the previous value.
    }
  }

  void apply(Entitlement entitlement) => state = AsyncData(entitlement);
}

final entitlementProvider =
    AsyncNotifierProvider<EntitlementNotifier, Entitlement>(
      EntitlementNotifier.new,
    );

final billingServiceProvider = Provider<BillingService>((ref) {
  final service = StoreBillingService(usage: ref.watch(usageClientProvider));
  // A purchase confirmed at any time, including one Google hands over again
  // after the app was closed mid-payment, updates the premium status.
  final sub = service.events.listen((event) {
    final entitlement = event.entitlement;
    if (entitlement != null) {
      ref.read(entitlementProvider.notifier).apply(entitlement);
      if (event.kind == BillingEventKind.purchased) {
        ref.read(telemetryProvider).event(Events.subscribed, {
          'plan': entitlement.sprint
              ? 'sprint'
              : entitlement.yearly
              ? 'yearly'
              : 'monthly',
        });
      }
    }
  });
  ref.onDispose(() {
    unawaited(sub.cancel());
    service.dispose();
  });
  return service;
});

/// Starts listening for purchases as soon as the app is up. Failing to reach
/// the store (no Google Play, tests) must never break the app.
final billingBootstrapProvider = Provider<void>((ref) {
  try {
    ref.read(billingServiceProvider);
  } on Object {
    // Purchases are simply unavailable.
  }
});

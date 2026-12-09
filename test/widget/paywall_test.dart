import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/billing/billing_service.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';
import '../support/telemetry_fakes.dart';

void main() {
  /// Opens the paywall from a button, the way the app does, and records how
  /// it closed.
  Future<({FakeBilling billing, List<bool> results})> open(
    WidgetTester tester, {
    FakeBilling? billing,
    Telemetry? telemetry,
  }) async {
    final fake = billing ?? FakeBilling(plans: [yearlyPlan(), monthlyPlan()]);
    final results = <bool>[];
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          billingServiceProvider.overrideWithValue(fake),
          entitlementProvider.overrideWith(FixedEntitlement.new),
          if (telemetry != null) telemetryProvider.overrideWithValue(telemetry),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async =>
                      results.add(await showPaywall(context)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (billing: fake, results: results);
  }

  testWidgets('shows both plans with the store prices and the saving', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Practise without limits'), findsOneWidget);
    expect(find.textContaining('5 minutes a day'), findsOneWidget);
    expect(find.text(r'$59.99 / year'), findsOneWidget);
    expect(find.text(r'$6.99 / month'), findsOneWidget);
    expect(find.text('Save 28%'), findsOneWidget);
    expect(find.textContaining(r'about $5.00 a month'), findsOneWidget);
    // Yearly is preselected.
    expect(find.text(r'Subscribe for $59.99 / year'), findsOneWidget);
  });

  testWidgets('choosing monthly changes the button', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('plan_monthly')));
    await tester.pump();
    expect(find.text(r'Subscribe for $6.99 / month'), findsOneWidget);
  });

  testWidgets('the 30-day sprint is offered as a one-off pass', (
    tester,
  ) async {
    final r = await open(
      tester,
      billing: FakeBilling(plans: [yearlyPlan(), monthlyPlan(), sprintPlan()]),
    );
    expect(find.text(r'$14.99 for 30 days'), findsOneWidget);
    expect(find.textContaining('does not renew'), findsOneWidget);
    await tester.tap(find.byKey(const Key('plan_sprint')));
    await tester.pump();
    expect(find.text(r'Get 30 days for $14.99'), findsOneWidget);
    await tester.tap(find.byKey(const Key('subscribe')));
    await tester.pump();
    expect(r.billing.bought.single.productId, sprintProductId);
  });

  testWidgets('a free trial is said up front, with the price after it', (
    tester,
  ) async {
    await open(
      tester,
      billing: FakeBilling(plans: [yearlyPlan(trialDays: 7), monthlyPlan()]),
    );
    expect(find.text('Start 7-day free trial'), findsOneWidget);
    expect(find.textContaining(r'7 days free, then $59.99'), findsOneWidget);
  });

  testWidgets('subscribing starts the purchase of the chosen plan', (
    tester,
  ) async {
    final r = await open(tester);
    await tester.tap(find.byKey(const Key('plan_monthly')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('subscribe')));
    await tester.pump();
    expect(r.billing.bought.single.productId, monthlyProductId);
  });

  testWidgets('a confirmed purchase closes the paywall as premium', (
    tester,
  ) async {
    final r = await open(tester);
    await tester.tap(find.byKey(const Key('subscribe')));
    await tester.pump();
    r.billing.emit(
      BillingEvent(BillingEventKind.purchased, entitlement: premium()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Practise without limits'), findsNothing);
    expect(r.results, [true]);
  });

  testWidgets('a failed or slow payment explains itself and stays open', (
    tester,
  ) async {
    final r = await open(tester);
    r.billing.emit(
      const BillingEvent(
        BillingEventKind.error,
        message: 'The card was declined.',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The card was declined.'), findsOneWidget);
    r.billing.emit(const BillingEvent(BillingEventKind.pending));
    await tester.pumpAndSettle();
    expect(find.textContaining('being processed'), findsOneWidget);
    expect(r.results, isEmpty);
  });

  testWidgets('restore asks the store and reports when nothing is found', (
    tester,
  ) async {
    final r = await open(tester);
    await tester.tap(find.byKey(const Key('restore')));
    await tester.pump();
    expect(r.billing.restoreCalls, 1);
    r.billing.emit(const BillingEvent(BillingEventKind.nothingToRestore));
    await tester.pumpAndSettle();
    expect(find.textContaining('No subscription was found'), findsOneWidget);
  });

  testWidgets('Maybe later and the close button return false', (tester) async {
    var r = await open(tester);
    await tester.tap(find.byKey(const Key('notNow')));
    await tester.pumpAndSettle();
    expect(r.results, [false]);

    r = await open(tester);
    await tester.tap(find.byKey(const Key('closePaywall')));
    await tester.pumpAndSettle();
    expect(r.results, [false]);
  });

  testWidgets('opening and leaving are reported, with the reason', (
    tester,
  ) async {
    final log = EventLog();
    await open(tester, telemetry: log);
    expect(log.named(Events.paywallShown), [
      {'reason': 'manual'},
    ]);
    expect(log.names, isNot(contains(Events.paywallClosed)));

    await tester.tap(find.byKey(const Key('notNow')));
    await tester.pumpAndSettle();
    expect(log.named(Events.paywallClosed), [
      {'premium': 0},
    ]);
  });

  testWidgets('closing after a purchase is reported as premium', (
    tester,
  ) async {
    final log = EventLog();
    final r = await open(tester, telemetry: log);
    await tester.tap(find.byKey(const Key('subscribe')));
    await tester.pump();
    r.billing.emit(
      BillingEvent(BillingEventKind.purchased, entitlement: premium()),
    );
    await tester.pumpAndSettle();
    expect(log.named(Events.paywallClosed), [
      {'premium': 1},
    ]);
  });

  testWidgets('says so when Google Play is not available', (tester) async {
    await open(tester, billing: FakeBilling());
    expect(find.byKey(const Key('storeUnavailable')), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('subscribe')),
    );
    expect(button.onPressed, isNull);
    // Closing still works.
    expect(find.byKey(const Key('notNow')), findsOneWidget);
  });

  testWidgets('carries the subscription terms and the legal links', (
    tester,
  ) async {
    await open(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('termsLink')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('renews'), findsOneWidget);
    expect(find.textContaining('Cancel'), findsWidgets);
    expect(find.byKey(const Key('termsLink')), findsOneWidget);
    expect(find.byKey(const Key('privacyLink')), findsOneWidget);
  });

  testWidgets('shows the reason it opened', (tester) async {
    final fake = FakeBilling(plans: [yearlyPlan(), monthlyPlan()]);
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          billingServiceProvider.overrideWithValue(fake),
          entitlementProvider.overrideWith(FixedEntitlement.new),
        ],
        child: const MaterialApp(
          home: PaywallScreen(reason: 'Because reasons'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Because reasons'), findsOneWidget);
  });
}

import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/settings/settings_screen.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';
import '../support/fakes.dart';
import '../support/telemetry_fakes.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('an access code unlocks premium from Settings', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    addTearDown(db.close);
    final usage = FakeUsage()..codes['UNI-SPRING'] = premium();
    final log = EventLog();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          usageClientProvider.overrideWithValue(usage),
          telemetryProvider.overrideWithValue(log),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('accessCodeTile')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('accessCodeTile')));
    await tester.pumpAndSettle();

    // A wrong code says why and keeps the dialog open.
    await tester.enterText(find.byKey(const Key('accessCodeField')), 'nope');
    await tester.tap(find.byKey(const Key('redeemAccessCode')));
    await tester.pumpAndSettle();
    expect(find.text('This access code is not valid'), findsOneWidget);
    expect(log.names, isNot(contains(Events.codeRedeemed)));

    await tester.enterText(
      find.byKey(const Key('accessCodeField')),
      'uni-spring',
    );
    await tester.tap(find.byKey(const Key('redeemAccessCode')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('accessCodeField')), findsNothing);
    expect(find.textContaining('Premium unlocked'), findsOneWidget);
    expect(log.names, contains(Events.codeRedeemed));
    // No code in the event.
    expect(log.named(Events.codeRedeemed), [<String, Object>{}]);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    expect(container.read(entitlementProvider).value?.premium, isTrue);
  });
}

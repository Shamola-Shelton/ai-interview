import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/home/home_screen.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';
import '../support/fakes.dart';

void main() {
  /// The home screen on one of the two practice tabs, where the setup lives.
  Future<void> pumpTab(
    WidgetTester tester, {
    required String tab,
    Map<String, String> saved = const {},
  }) async {
    final db = memoryDb();
    addTearDown(db.close);
    final seeded = await seedProfile(db);
    final settings = AppSettings(
      rehearsalAcknowledged: true,
      activeProfileId: seeded.profileId,
    );
    for (final e in {...settings.toMap(), ...saved}.entries) {
      await db.writeSetting(e.key, e.value);
    }
    tester.view.physicalSize = const Size(800, 2800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          micPermissionCheckProvider.overrideWithValue(() async => true),
          billingServiceProvider.overrideWithValue(FakeBilling()),
          entitlementProvider.overrideWith(FixedEntitlement.new),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    // Drift streams must be gone before the database closes.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(tab)));
    await tester.pumpAndSettle();
  }

  SegmentedButton<bool> toggle(WidgetTester tester) => tester
      .widget<SegmentedButton<bool>>(find.byKey(const Key('groundingToggle')));

  for (final tab in const ['tab_coach', 'tab_model']) {
    testWidgets('$tab: answers start grounded in the real CV', (tester) async {
      await pumpTab(tester, tab: tab);
      expect(find.text('Answer source'), findsOneWidget);
      expect(find.text('My real CV'), findsOneWidget);
      expect(find.text('Creative examples'), findsOneWidget);
      expect(toggle(tester).selected, {true});
      expect(find.textContaining('Nothing is invented'), findsOneWidget);
    });
  }

  testWidgets('creative examples is one tap away and says what it does', (
    tester,
  ) async {
    await pumpTab(tester, tab: 'tab_model');
    await tester.tap(find.text('Creative examples'));
    await tester.pumpAndSettle();
    expect(toggle(tester).selected, {false});
    expect(
      find.textContaining('may invent believable examples'),
      findsOneWidget,
    );
    expect(find.textContaining('Nothing is invented'), findsNothing);

    await tester.tap(find.text('My real CV'));
    await tester.pumpAndSettle();
    expect(toggle(tester).selected, {true});
  });

  testWidgets('a saved creative choice is respected', (tester) async {
    await pumpTab(tester, tab: 'tab_coach', saved: {'grounding': 'creative'});
    expect(toggle(tester).selected, {false});
  });
}

import 'dart:io';

import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/common/ai_consent.dart';
import 'package:ai_interview/features/settings/settings_screen.dart';
import 'package:ai_interview/session/session_providers.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/transcription/model_store.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';
import '../support/fakes.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  setUp(() => db = memoryDb());
  tearDown(() => db.close());

  Future<void> drive(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> save(WidgetTester tester, AppSettings s) async {
    await tester.runAsync(() async {
      for (final e in s.toMap().entries) {
        await db.writeSetting(e.key, e.value);
      }
    });
  }

  Future<bool> savedConsent(WidgetTester tester) async {
    late bool value;
    await tester.runAsync(() async {
      value = AppSettings.fromMap(await db.readSettings()).aiConsent;
    });
    return value;
  }

  /// A button that asks for consent, like the start of a practice session.
  Future<void> pumpAsk(
    WidgetTester tester,
    void Function(bool) onResult,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              key: const Key('ask'),
              onPressed: () async =>
                  onResult(await ensureAiConsent(context, ref)),
              child: const Text('ask'),
            ),
          ),
        ),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('nothing is sent until the user agrees, and it is remembered', (
    tester,
  ) async {
    await save(tester, const AppSettings(rehearsalAcknowledged: true));
    bool? result;
    await pumpAsk(tester, (v) => result = v);
    await tester.tap(find.byKey(const Key('ask')));
    await drive(tester);

    // The dialog names the providers and says what is sent.
    expect(find.text(AiConsentText.title), findsOneWidget);
    expect(find.textContaining('Google Gemini'), findsOneWidget);
    expect(find.textContaining('your CV and notes'), findsOneWidget);

    await tester.tap(find.byKey(const Key('declineAiConsent')));
    await drive(tester);
    expect(result, isFalse);
    expect(await savedConsent(tester), isFalse);

    await tester.tap(find.byKey(const Key('ask')));
    await drive(tester);
    await tester.tap(find.byKey(const Key('agreeAiConsent')));
    await drive(tester);
    expect(result, isTrue);
    expect(await savedConsent(tester), isTrue);

    // Once agreed, it does not ask again.
    result = null;
    await tester.tap(find.byKey(const Key('ask')));
    await drive(tester);
    expect(find.text(AiConsentText.title), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('Settings can withdraw it, and asks again to turn it back on', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await save(
      tester,
      const AppSettings(rehearsalAcknowledged: true, aiConsent: true),
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          usageClientProvider.overrideWithValue(FakeUsage()),
          // Speech models live in a temp folder, not the plugin's.
          modelStoreProvider.overrideWithValue(
            ModelStore(root: Directory.systemTemp.createTempSync()),
          ),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
    await drive(tester);
    final tile = find.byKey(const Key('aiConsentSwitch'));
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await drive(tester);
    expect(await savedConsent(tester), isFalse);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await drive(tester);
    expect(find.text(AiConsentText.title), findsOneWidget);
    await tester.tap(find.byKey(const Key('agreeAiConsent')));
    await drive(tester);
    expect(await savedConsent(tester), isTrue);
  });
}

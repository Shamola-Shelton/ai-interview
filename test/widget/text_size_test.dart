import 'package:ai_interview/app/app.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('only the offered sizes are read back', () {
    expect(AppSettings.fromMap({'textScale': '1.3'}).textScale, 1.3);
    expect(AppSettings.fromMap({'textScale': '9'}).textScale, 1);
    expect(AppSettings.fromMap({'textScale': 'x'}).textScale, 1);
    expect(AppSettings.fromMap(const {}).textScale, 1);
    const s = AppSettings(textScale: 1.15);
    expect(AppSettings.fromMap(s.toMap()).textScale, 1.15);
  });

  test('theme choices round-trip and fall back to system', () {
    const s = AppSettings(themeMode: 'dark', highContrast: true);
    final back = AppSettings.fromMap(s.toMap());
    expect(back.themeMode, 'dark');
    expect(back.highContrast, isTrue);
    expect(AppSettings.fromMap({'themeMode': 'neon'}).themeMode, 'system');
  });

  testWidgets('the chosen size, theme and contrast apply across the app', (
    tester,
  ) async {
    final db = memoryDb();
    addTearDown(db.close);
    for (final e in const AppSettings(
      rehearsalAcknowledged: true,
      textScale: 1.3,
      themeMode: 'dark',
      highContrast: true,
    ).toMap().entries) {
      await db.writeSetting(e.key, e.value);
    }
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const InterviewRehearsalApp(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    // The theme change animates.
    await tester.pump(const Duration(seconds: 1));
    final scale = MediaQuery.of(tester.element(find.byType(Scaffold).first))
        .textScaler
        .scale(10);
    expect(scale, closeTo(13, 0.01));
    final theme = Theme.of(tester.element(find.byType(Scaffold).first));
    expect(theme.brightness, Brightness.dark);
    expect(theme.colorScheme.surface, Colors.black);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}

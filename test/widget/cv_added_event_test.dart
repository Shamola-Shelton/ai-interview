import 'package:ai_interview/features/profile/document_edit_screen.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';
import '../support/telemetry_fakes.dart';

void main() {
  late AppDatabase db;
  late EventLog log;

  setUp(() {
    db = memoryDb();
    log = EventLog();
  });
  tearDown(() => db.close());

  /// Opens a document with [body] already in it and [kind].
  Future<void> openDocument(
    WidgetTester tester, {
    required String kind,
    required String body,
  }) async {
    final profileId = await db.createProfile(name: 'Sam');
    final id = await db.addDocument(
      profileId: profileId,
      title: 'CV',
      kind: kind,
      sourceFormat: 'pasted',
      body: body,
    );
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          telemetryProvider.overrideWithValue(log),
        ],
        child: MaterialApp(home: DocumentEditScreen(documentId: id)),
      ),
    );
    await tester.pumpAndSettle();
    // Drift streams must be gone before the database closes.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  Future<void> typeAndSave(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).last, text);
    await tester.pump();
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('the first text saved into a pasted CV is reported', (
    tester,
  ) async {
    await openDocument(tester, kind: 'cv', body: '');
    await typeAndSave(tester, 'Led a migration to Postgres at Acme.');
    expect(log.named(Events.cvAdded), [
      {'via': 'paste'},
    ]);
  });

  testWidgets('editing a CV that already had text is not a new CV', (
    tester,
  ) async {
    await openDocument(tester, kind: 'cv', body: 'Existing CV text.');
    await typeAndSave(tester, 'Existing CV text, edited.');
    expect(log.names, isNot(contains(Events.cvAdded)));
  });

  testWidgets('saving nothing, or a notes document, is not a CV', (
    tester,
  ) async {
    await openDocument(tester, kind: 'prep', body: '');
    await typeAndSave(tester, 'Remember to ask about the team.');
    expect(log.names, isNot(contains(Events.cvAdded)));
  });
}

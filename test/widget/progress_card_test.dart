import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/features/home/practise_again_card.dart';
import 'package:ai_interview/features/home/progress_card.dart';
import 'package:ai_interview/features/home/question_packs_card.dart';
import 'package:ai_interview/features/home/share_progress.dart';
import 'package:ai_interview/progress/practice_progress.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late int profileId;
  // Attempts are stamped with the real clock, so the card runs on it too.
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  setUp(() async {
    db = memoryDb();
    profileId = (await seedProfile(db)).profileId;
  });
  tearDown(() => db.close());

  Future<void> save(AppSettings s) async {
    for (final e in s.toMap().entries) {
      await db.writeSetting(e.key, e.value);
    }
  }

  Future<void> answer(
    String mode,
    String feedback, {
    String question = 'Why us?',
  }) async {
    final session = await db.createSession(
      profileId: profileId,
      jobDescriptionId: null,
      mode: mode,
      input: 'typed',
      questionCap: 5,
    );
    final q = await db.addQuestion(
      sessionId: session,
      body: question,
      source: 'typed',
    );
    await db.addAttempt(questionId: q, attemptNo: 1, feedback: feedback);
  }

  final shared = <(int, String)>[];

  Future<void> pump(WidgetTester tester, {DateTime? interview}) async {
    await save(
      AppSettings(
        rehearsalAcknowledged: true,
        activeProfileId: profileId,
        interviewDate: interview,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          micPermissionCheckProvider.overrideWithValue(() async => false),
          shareImageProvider.overrideWithValue(
            (png, text) async => shared.add((png.length, text)),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Column(children: [ProgressCard(), PractiseAgainCard()]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('a new user sees no score and how to get one', (tester) async {
    await pump(tester);
    expect(text(tester, 'practiceScore'), '–');
    expect(text(tester, 'streak'), '0');
    expect(text(tester, 'dailyGoal'), '0');
    expect(find.text('of 3 today'), findsOneWidget);
    expect(text(tester, 'progressCaption'), contains('3 more questions'));
    expect(find.text('Set interview date'), findsOneWidget);
  });

  testWidgets('shows score, streak, goal and the countdown', (tester) async {
    for (var i = 0; i < 3; i++) {
      await answer('coach', 'Score: 8/10 Good.');
    }
    await pump(tester, interview: today.add(const Duration(days: 5)));
    expect(text(tester, 'practiceScore'), '80');
    expect(text(tester, 'streak'), '1');
    expect(text(tester, 'dailyGoal'), '3');
    expect(find.text('goal met'), findsOneWidget);
    expect(find.text('5 days to your interview'), findsOneWidget);
    expect(text(tester, 'progressCaption'), contains('does not predict'));
  });

  testWidgets('Mode 2 practice counts toward the goal, not the score', (
    tester,
  ) async {
    await answer('model', '');
    await pump(tester);
    expect(text(tester, 'practiceScore'), '–');
  });

  testWidgets('a passed interview date offers a new one', (tester) async {
    await pump(tester, interview: today.subtract(const Duration(days: 9)));
    expect(find.text('Interview passed. Change date'), findsOneWidget);
  });

  testWidgets('the date is saved to settings and read back', (tester) async {
    await pump(tester, interview: DateTime(2026, 12, 24));
    final back = AppSettings.fromMap(await db.readSettings());
    expect(back.interviewDate, DateTime(2026, 12, 24));
    await save(back.copyWith(clearInterviewDate: true));
    expect(AppSettings.fromMap(await db.readSettings()).interviewDate, isNull);
  });

  testWidgets('weak answers come back with the skill to work on', (
    tester,
  ) async {
    await answer(
      'coach',
      'Score: 4/10 Thin.\nSpecificity: 3/10 vague\nStructure: 6/10 ok',
      question: 'Tell me about yourself',
    );
    await answer(
      'coach',
      'Score: 5/10 Fine.\nSpecificity: 4/10 vague\nStructure: 7/10 ok',
    );
    await answer(
      'coach',
      'Score: 9/10 Great.\nSpecificity: 8/10 good\nStructure: 9/10 ok',
      question: 'Strengths?',
    );
    await pump(tester);
    expect(find.text('Work on specificity'), findsOneWidget);
    expect(find.text('Tell me about yourself'), findsOneWidget);
    expect(find.text('Why us?'), findsOneWidget);
    expect(find.text('Strengths?'), findsNothing);
  });

  testWidgets('nothing to suggest before any coach scores', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('practiseAgainCard')), findsNothing);
  });

  testWidgets('question packs open on the pack for the target role', (
    tester,
  ) async {
    await save(
      AppSettings(rehearsalAcknowledged: true, activeProfileId: profileId),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          micPermissionCheckProvider.overrideWithValue(() async => false),
        ],
        child: const MaterialApp(
          home: Scaffold(body: QuestionPacksCard(mode: PracticeMode.model)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Backend Engineer'), findsOneWidget);
    await tester.tap(find.text('Question packs'));
    await tester.pumpAndSettle();
    // The role's pack is open first.
    expect(
      find.text('Walk me through the most complex system you have built.'),
      findsOneWidget,
    );
  });

  testWidgets('progress can be shared as a picture, numbers only', (
    tester,
  ) async {
    shared.clear();
    for (var i = 0; i < 3; i++) {
      await answer(
        'coach',
        'Score: 8/10 Good.',
        question: 'Secret question $i',
      );
    }
    await pump(tester);
    await tester.tap(find.byKey(const Key('shareProgress')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('shareCard')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('shareProgressNow')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(shared, hasLength(1));
    expect(shared.single.$1, greaterThan(1000), reason: 'a real PNG');
    expect(shared.single.$2, contains('practice score 80'));
    expect(shared.single.$2, isNot(contains('Secret')));
  });

  test('the shared text holds numbers only', () {
    const p = PracticeProgress(
      readiness: null,
      scoredAnswers: 0,
      streakDays: 0,
      answersToday: 0,
      dailyGoal: 3,
      daysToInterview: null,
    );
    expect(shareText(p), contains('getting ready'));
  });
}

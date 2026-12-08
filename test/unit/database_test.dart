import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = memoryDb());
  tearDown(() => db.close());

  Future<int> fullProfile(String name) async {
    final seeded = await seedProfile(db);
    await db.updateProfile(seeded.profileId, name: name);
    final session = await db.createSession(
      profileId: seeded.profileId,
      jobDescriptionId: seeded.jobId,
      mode: 'coach',
      input: 'typed',
      questionCap: 5,
    );
    final q = await db.addQuestion(
      sessionId: session,
      body: 'Why us?',
      source: 'typed',
    );
    await db.addAttempt(questionId: q, attemptNo: 1, transcript: 'because');
    await db.addTranscriptSegment(
      sessionId: session,
      speaker: 'user',
      body: 'hello',
      startMs: 0,
      endMs: 1000,
    );
    return seeded.profileId;
  }

  Future<Map<String, int>> counts() async => {
    'profiles': (await db.select(db.profiles).get()).length,
    'documents': (await db.select(db.documents).get()).length,
    'jobs': (await db.select(db.jobDescriptions).get()).length,
    'sessions': (await db.select(db.practiceSessions).get()).length,
    'questions': (await db.select(db.questions).get()).length,
    'attempts': (await db.select(db.attempts).get()).length,
    'transcripts': (await db.select(db.transcriptSegments).get()).length,
  };

  test(
    'deleting a profile cascades to ALL related data in one action',
    () async {
      final a = await fullProfile('A');
      await fullProfile('B');
      expect((await counts()).values.every((v) => v == 2), isTrue);

      await db.deleteProfile(a);
      final c = await counts();
      expect(c.values.every((v) => v == 1), isTrue, reason: '$c');
    },
  );

  test('deleting the last profile leaves nothing behind', () async {
    final a = await fullProfile('A');
    await db.deleteProfile(a);
    expect((await counts()).values.every((v) => v == 0), isTrue);
  });

  test('deleteEverything wipes every table including settings', () async {
    await fullProfile('A');
    await db.writeSetting('x', 'y');
    await db.deleteEverything();
    expect((await counts()).values.every((v) => v == 0), isTrue);
    expect(await db.readSettings(), isEmpty);
  });

  test('deleting a job description keeps past sessions', () async {
    final a = await fullProfile('A');
    final job = (await db.watchJobs(a).first).single;
    await db.deleteJob(job.id);
    final c = await counts();
    expect(c['sessions'], 1);
    expect((await db.watchSessions(a).first).single.jobDescriptionId, isNull);
  });

  test('deleting a session removes its questions and attempts', () async {
    final a = await fullProfile('A');
    final s = (await db.watchSessions(a).first).single;
    await db.deleteSession(s.id);
    final c = await counts();
    expect(c['questions'], 0);
    expect(c['attempts'], 0);
    expect(c['transcripts'], 0);
    expect(c['documents'], 1, reason: 'documents belong to the profile');
  });

  test('settings round-trip through the table', () async {
    const s = AppSettings(
      rehearsalAcknowledged: true,
      activeProfileId: 7,
      speechModelId: 'accurate',
      silenceWindowMs: 900,
      questionCap: 3,
      responseStyle: ResponseStyle.bullets,
      customInstructions: 'Keep it natural.',
      guideDismissed: true,
    );
    for (final e in s.toMap().entries) {
      await db.writeSetting(e.key, e.value);
    }
    final back = AppSettings.fromMap(await db.readSettings());
    expect(back.rehearsalAcknowledged, isTrue);
    expect(back.activeProfileId, 7);
    expect(back.speechModelId, 'accurate');
    expect(back.silenceWindowMs, 900);
    expect(back.questionCap, 3);
    expect(back.responseStyle, ResponseStyle.bullets);
    expect(back.customInstructions, 'Keep it natural.');
    expect(back.cvOnly, isTrue);
    expect(back.guideDismissed, isTrue);
    expect(AppSettings.fromMap({}).guideDismissed, isFalse);
    expect(AppSettings.fromMap({}).cvOnly, isTrue);
    // Settings saved by older versions wrote cvOnly=false by default, which
    // must not switch users to creative mode.
    expect(AppSettings.fromMap({'cvOnly': 'false'}).cvOnly, isTrue);
    expect(AppSettings.fromMap({'grounding': 'creative'}).cvOnly, isFalse);
    expect(AppSettings.fromMap({}).silenceWindowMs, 700);
    expect(AppSettings.fromMap({}).speechModelId, 'fast');
    expect(AppSettings.fromMap({}).responseStyle, ResponseStyle.short);
  });

  test('old whisper-era timings are reset to the faster defaults', () {
    final old = AppSettings.fromMap({
      'silenceWindowMs': '1200',
      'answerEndSilenceMs': '3000',
      'questionCap': '7',
    });
    expect(old.silenceWindowMs, 700);
    expect(old.answerEndSilenceMs, 2000);
    expect(old.questionCap, 7, reason: 'other choices are kept');

    final current = AppSettings.fromMap(
      const AppSettings(silenceWindowMs: 900, answerEndSilenceMs: 2500).toMap(),
    );
    expect(current.silenceWindowMs, 900);
    expect(current.answerEndSilenceMs, 2500);
  });

  test('no audio column exists anywhere in the schema', () {
    final columns = [
      for (final t in db.allTables) ...t.$columns.map((c) => c.name),
    ];
    expect(
      columns.where((c) => RegExp('audio|wav|pcm|recording').hasMatch(c)),
      isEmpty,
    );
  });

  test("practice records cover only one profile's attempts", () async {
    final mine = (await seedProfile(db)).profileId;
    final other = await db.createProfile(name: 'Other', targetRole: 'x');
    Future<void> attempt(int profile, String mode, String feedback) async {
      final session = await db.createSession(
        profileId: profile,
        jobDescriptionId: null,
        mode: mode,
        input: 'typed',
        questionCap: 5,
      );
      final q = await db.addQuestion(
        sessionId: session,
        body: 'Q',
        source: 'typed',
      );
      await db.addAttempt(questionId: q, attemptNo: 1, feedback: feedback);
    }

    await attempt(mine, 'coach', 'Score: 7/10 ok');
    await attempt(other, 'coach', 'Score: 2/10 no');
    await attempt(mine, 'model', '');
    final records = await db.watchPracticeRecords(mine).first;
    expect(records.map((r) => r.mode), ['coach', 'model']);
    expect(records.first.feedback, contains('7/10'));
  });
}

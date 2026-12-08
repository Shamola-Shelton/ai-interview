import 'package:ai_interview/progress/practice_progress.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// Text-only local storage. No audio is ever written to this database.

class Profiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get targetRole => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// CVs and preparation notes, stored as extracted (and user-edited) text.
class Documents extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  TextColumn get title => text()();

  /// 'cv' or 'prep'.
  TextColumn get kind => text()();

  /// 'pdf', 'docx', 'txt' or 'pasted'.
  TextColumn get sourceFormat => text()();
  TextColumn get body => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class JobDescriptions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  TextColumn get title => text()();
  TextColumn get body => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class PracticeSessions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get jobDescriptionId => integer().nullable().references(
    JobDescriptions,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// 'coach' (Mode 1) or 'model' (Mode 2).
  TextColumn get mode => text()();

  /// 'mic' or 'typed'.
  TextColumn get input => text()();
  IntColumn get questionCap => integer()();
  IntColumn get llmCalls => integer().withDefault(const Constant(0))();
  DateTimeColumn get startedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get endedAt => dateTime().nullable()();
}

class Questions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get sessionId => integer().references(
    PracticeSessions,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get body => text()();

  /// 'detected', 'manual' (treat-as-question button) or 'typed'.
  TextColumn get source => text()();
  DateTimeColumn get askedAt => dateTime().withDefault(currentDateAndTime)();
}

/// One try at answering a question.
class Attempts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get questionId =>
      integer().references(Questions, #id, onDelete: KeyAction.cascade)();
  IntColumn get attemptNo => integer()();
  TextColumn get transcript => text().withDefault(const Constant(''))();
  TextColumn get modelAnswer => text().nullable()();
  TextColumn get feedback => text().withDefault(const Constant(''))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get wordCount => integer().withDefault(const Constant(0))();
  IntColumn get fillerCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Finalized transcript lines for a session (interviewer or user).
class TranscriptSegments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get sessionId => integer().references(
    PracticeSessions,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// 'interviewer', 'user' or 'unknown'. Assigned by time-based turn-taking.
  TextColumn get speaker => text()();
  TextColumn get body => text()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
}

/// Model answers the user kept, per profile and (optionally) job: a
/// reusable cheat sheet for the real interview.
class SavedAnswers extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get profileId =>
      integer().references(Profiles, #id, onDelete: KeyAction.cascade)();
  IntColumn get jobDescriptionId => integer().nullable().references(
    JobDescriptions,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get question => text()();
  TextColumn get answer => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Simple key/value app settings.
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Profiles,
    Documents,
    JobDescriptions,
    PracticeSessions,
    Questions,
    Attempts,
    TranscriptSegments,
    Settings,
    SavedAnswers,
  ],
)
class AppDatabase extends _$AppDatabase {
  new(super.e);

  factory open() => AppDatabase(driftDatabase(name: 'interview_rehearsal'));

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.createTable(savedAnswers);
    },
    beforeOpen: (details) async {
      // Required for ON DELETE CASCADE to work in SQLite.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  // ---- Profiles ----

  Stream<List<Profile>> watchProfiles() =>
      (select(profiles)..orderBy([(p) => OrderingTerm.asc(p.name)])).watch();

  Future<Profile?> getProfile(int id) =>
      (select(profiles)..where((p) => p.id.equals(id))).getSingleOrNull();

  Stream<Profile?> watchProfile(int id) =>
      (select(profiles)..where((p) => p.id.equals(id))).watchSingleOrNull();

  Future<int> createProfile({required String name, String targetRole = ''}) =>
      into(profiles).insert(
        ProfilesCompanion.insert(name: name, targetRole: Value(targetRole)),
      );

  Future<void> updateProfile(int id, {String? name, String? targetRole}) =>
      (update(profiles)..where((p) => p.id.equals(id))).write(
        ProfilesCompanion(
          name: name == null ? const Value.absent() : Value(name),
          targetRole: targetRole == null
              ? const Value.absent()
              : Value(targetRole),
        ),
      );

  /// Deletes a profile and, via cascades, all its documents, job
  /// descriptions, sessions, questions, attempts and transcripts.
  Future<void> deleteProfile(int id) =>
      (delete(profiles)..where((p) => p.id.equals(id))).go();

  /// Wipes every table.
  Future<void> deleteEverything() => transaction(() async {
    for (final table in allTables.toList().reversed) {
      await delete(table).go();
    }
  });

  // ---- Documents ----

  Stream<List<Document>> watchDocuments(int profileId) =>
      (select(documents)
            ..where((d) => d.profileId.equals(profileId))
            ..orderBy([(d) => OrderingTerm.asc(d.createdAt)]))
          .watch();

  Future<List<Document>> getDocuments(int profileId) =>
      (select(documents)..where((d) => d.profileId.equals(profileId))).get();

  Future<Document?> getDocument(int id) =>
      (select(documents)..where((d) => d.id.equals(id))).getSingleOrNull();

  Future<int> addDocument({
    required int profileId,
    required String title,
    required String kind,
    required String sourceFormat,
    required String body,
  }) => into(documents).insert(
    DocumentsCompanion.insert(
      profileId: profileId,
      title: title,
      kind: kind,
      sourceFormat: sourceFormat,
      body: body,
    ),
  );

  Future<void> updateDocument(
    int id, {
    String? title,
    String? kind,
    String? body,
  }) => (update(documents)..where((d) => d.id.equals(id))).write(
    DocumentsCompanion(
      title: title == null ? const Value.absent() : Value(title),
      kind: kind == null ? const Value.absent() : Value(kind),
      body: body == null ? const Value.absent() : Value(body),
    ),
  );

  Future<void> deleteDocument(int id) =>
      (delete(documents)..where((d) => d.id.equals(id))).go();

  // ---- Job descriptions ----

  Stream<List<JobDescription>> watchJobs(int profileId) =>
      (select(jobDescriptions)
            ..where((j) => j.profileId.equals(profileId))
            ..orderBy([(j) => OrderingTerm.desc(j.createdAt)]))
          .watch();

  Future<JobDescription?> getJob(int id) => (select(
    jobDescriptions,
  )..where((j) => j.id.equals(id))).getSingleOrNull();

  Future<int> addJob({
    required int profileId,
    required String title,
    required String body,
  }) => into(jobDescriptions).insert(
    JobDescriptionsCompanion.insert(
      profileId: profileId,
      title: title,
      body: body,
    ),
  );

  Future<void> updateJob(int id, {String? title, String? body}) =>
      (update(jobDescriptions)..where((j) => j.id.equals(id))).write(
        JobDescriptionsCompanion(
          title: title == null ? const Value.absent() : Value(title),
          body: body == null ? const Value.absent() : Value(body),
        ),
      );

  Future<void> deleteJob(int id) =>
      (delete(jobDescriptions)..where((j) => j.id.equals(id))).go();

  // ---- Sessions ----

  Future<int> createSession({
    required int profileId,
    required int? jobDescriptionId,
    required String mode,
    required String input,
    required int questionCap,
  }) => into(practiceSessions).insert(
    PracticeSessionsCompanion.insert(
      profileId: profileId,
      jobDescriptionId: Value(jobDescriptionId),
      mode: mode,
      input: input,
      questionCap: questionCap,
    ),
  );

  Future<void> setSessionLlmCalls(int id, int calls) =>
      (update(practiceSessions)..where((s) => s.id.equals(id))).write(
        PracticeSessionsCompanion(llmCalls: Value(calls)),
      );

  Future<void> endSession(int id) =>
      (update(practiceSessions)..where((s) => s.id.equals(id))).write(
        PracticeSessionsCompanion(endedAt: Value(DateTime.now())),
      );

  Stream<List<PracticeSession>> watchSessions(int profileId) =>
      (select(practiceSessions)
            ..where((s) => s.profileId.equals(profileId))
            ..orderBy([(s) => OrderingTerm.desc(s.startedAt)]))
          .watch();

  /// Every attempt the profile has made, oldest first, for the progress card.
  Stream<List<PracticeRecord>> watchPracticeRecords(int profileId) {
    final query =
        select(attempts).join([
            innerJoin(questions, questions.id.equalsExp(attempts.questionId)),
            innerJoin(
              practiceSessions,
              practiceSessions.id.equalsExp(questions.sessionId),
            ),
          ])
          ..where(practiceSessions.profileId.equals(profileId))
          ..orderBy([OrderingTerm.asc(attempts.createdAt)]);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          PracticeRecord(
            questionId: r.readTable(questions).id,
            question: r.readTable(questions).body,
            mode: r.readTable(practiceSessions).mode,
            at: r.readTable(attempts).createdAt,
            feedback: r.readTable(attempts).feedback,
          ),
      ],
    );
  }

  Future<PracticeSession?> getSession(int id) => (select(
    practiceSessions,
  )..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<void> deleteSession(int id) =>
      (delete(practiceSessions)..where((s) => s.id.equals(id))).go();

  // ---- Questions & attempts ----

  Future<int> addQuestion({
    required int sessionId,
    required String body,
    required String source,
  }) => into(questions).insert(
    QuestionsCompanion.insert(sessionId: sessionId, body: body, source: source),
  );

  Stream<List<Question>> watchQuestions(int sessionId) =>
      (select(questions)
            ..where((q) => q.sessionId.equals(sessionId))
            ..orderBy([(q) => OrderingTerm.asc(q.askedAt)]))
          .watch();

  Future<int> countQuestions(int sessionId) async {
    final count = questions.id.count();
    final row =
        await (selectOnly(questions)
              ..addColumns([count])
              ..where(questions.sessionId.equals(sessionId)))
            .getSingle();
    return row.read(count) ?? 0;
  }

  Future<int> addAttempt({
    required int questionId,
    required int attemptNo,
    String transcript = '',
    String? modelAnswer,
    String feedback = '',
    int durationMs = 0,
    int wordCount = 0,
    int fillerCount = 0,
  }) => into(attempts).insert(
    AttemptsCompanion.insert(
      questionId: questionId,
      attemptNo: attemptNo,
      transcript: Value(transcript),
      modelAnswer: Value(modelAnswer),
      feedback: Value(feedback),
      durationMs: Value(durationMs),
      wordCount: Value(wordCount),
      fillerCount: Value(fillerCount),
    ),
  );

  Future<void> updateAttempt(
    int id, {
    String? transcript,
    String? modelAnswer,
    String? feedback,
    int? durationMs,
    int? wordCount,
    int? fillerCount,
  }) => (update(attempts)..where((a) => a.id.equals(id))).write(
    AttemptsCompanion(
      transcript: transcript == null ? const Value.absent() : Value(transcript),
      modelAnswer: modelAnswer == null
          ? const Value.absent()
          : Value(modelAnswer),
      feedback: feedback == null ? const Value.absent() : Value(feedback),
      durationMs: durationMs == null ? const Value.absent() : Value(durationMs),
      wordCount: wordCount == null ? const Value.absent() : Value(wordCount),
      fillerCount: fillerCount == null
          ? const Value.absent()
          : Value(fillerCount),
    ),
  );

  Stream<List<Attempt>> watchAttempts(int questionId) =>
      (select(attempts)
            ..where((a) => a.questionId.equals(questionId))
            ..orderBy([(a) => OrderingTerm.asc(a.attemptNo)]))
          .watch();

  // ---- Transcript ----

  Future<void> addTranscriptSegment({
    required int sessionId,
    required String speaker,
    required String body,
    required int startMs,
    required int endMs,
  }) => into(transcriptSegments).insert(
    TranscriptSegmentsCompanion.insert(
      sessionId: sessionId,
      speaker: speaker,
      body: body,
      startMs: startMs,
      endMs: endMs,
    ),
  );

  Future<List<TranscriptSegment>> getTranscript(int sessionId) =>
      (select(transcriptSegments)
            ..where((t) => t.sessionId.equals(sessionId))
            ..orderBy([(t) => OrderingTerm.asc(t.startMs)]))
          .get();

  // ---- Saved answers ----

  Future<int> addSavedAnswer({
    required int profileId,
    required int? jobDescriptionId,
    required String question,
    required String answer,
  }) => into(savedAnswers).insert(
    SavedAnswersCompanion.insert(
      profileId: profileId,
      jobDescriptionId: Value(jobDescriptionId),
      question: question,
      answer: answer,
    ),
  );

  /// Answers saved for [jobDescriptionId], newest first.
  Stream<List<SavedAnswer>> watchSavedAnswers(int jobDescriptionId) =>
      (select(savedAnswers)
            ..where((a) => a.jobDescriptionId.equals(jobDescriptionId))
            ..orderBy([(a) => OrderingTerm.desc(a.createdAt)]))
          .watch();

  /// All answers saved for [profileId] across all jobs, newest first.
  Stream<List<SavedAnswer>> watchProfileSavedAnswers(int profileId) =>
      (select(savedAnswers)
            ..where((a) => a.profileId.equals(profileId))
            ..orderBy([(a) => OrderingTerm.desc(a.createdAt)]))
          .watch();

  Future<void> deleteSavedAnswer(int id) =>
      (delete(savedAnswers)..where((a) => a.id.equals(id))).go();

  // ---- Settings ----

  Future<String?> readSetting(String key) async => (await (select(
    settings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<Map<String, String>> readSettings() async {
    final rows = await select(settings).get();
    return {for (final r in rows) r.key: r.value};
  }

  Future<void> writeSetting(String key, String value) => into(settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}

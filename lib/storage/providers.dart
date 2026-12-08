import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/backend/secure_secret_store.dart';
import 'package:ai_interview/progress/practice_progress.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.open();
  ref.onDispose(db.close);
  return db;
});

/// Install id and backend token (no API keys live on the phone).
final secretStoreProvider = Provider<SecretStore>((ref) => SecureSecretStore());

final deviceAuthProvider = Provider<DeviceAuth>(
  (ref) => DeviceAuth(
    baseUrl: backendUrlFromBuild,
    store: ref.watch(secretStoreProvider),
  ),
);

class SettingsNotifier extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() async =>
      AppSettings.fromMap(await ref.watch(databaseProvider).readSettings());

  Future<void> save(AppSettings next) async {
    final db = ref.read(databaseProvider);
    await db.transaction(() async {
      for (final e in next.toMap().entries) {
        await db.writeSetting(e.key, e.value);
      }
    });
    state = AsyncData(next);
  }

  Future<void> edit(AppSettings Function(AppSettings) change) async {
    final current = state.value ?? await future;
    await save(change(current));
  }
}

final settingsProvider = AsyncNotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

final activeProfileIdProvider = Provider<int?>(
  (ref) => ref.watch(settingsProvider).value?.activeProfileId,
);

final profilesProvider = StreamProvider<List<Profile>>(
  (ref) => ref.watch(databaseProvider).watchProfiles(),
);

final activeProfileProvider = StreamProvider<Profile?>((ref) {
  final id = ref.watch(activeProfileIdProvider);
  if (id == null) return Stream.value(null);
  return ref.watch(databaseProvider).watchProfile(id);
});

final documentsProvider = StreamProvider.family<List<Document>, int>(
  (ref, profileId) => ref.watch(databaseProvider).watchDocuments(profileId),
);

final jobsProvider = StreamProvider.family<List<JobDescription>, int>(
  (ref, profileId) => ref.watch(databaseProvider).watchJobs(profileId),
);

final sessionsProvider = StreamProvider.family<List<PracticeSession>, int>(
  (ref, profileId) => ref.watch(databaseProvider).watchSessions(profileId),
);

final questionsProvider = StreamProvider.family<List<Question>, int>(
  (ref, sessionId) => ref.watch(databaseProvider).watchQuestions(sessionId),
);

final attemptsProvider = StreamProvider.family<List<Attempt>, int>(
  (ref, questionId) => ref.watch(databaseProvider).watchAttempts(questionId),
);

final profileSavedAnswersProvider =
    StreamProvider.family<List<SavedAnswer>, int>(
      (ref, profileId) =>
          ref.watch(databaseProvider).watchProfileSavedAnswers(profileId),
    );

final practiceRecordsProvider =
    StreamProvider.family<List<PracticeRecord>, int>(
      (ref, profileId) =>
          ref.watch(databaseProvider).watchPracticeRecords(profileId),
    );

/// The current time; tests override it.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Practice score, streak, daily goal and interview countdown for the
/// active profile.
final practiceProgressProvider = Provider<PracticeProgress>((ref) {
  final id = ref.watch(activeProfileIdProvider);
  final records = id == null
      ? const <PracticeRecord>[]
      : ref.watch(practiceRecordsProvider(id)).value ??
            const <PracticeRecord>[];
  return PracticeProgress.compute(
    records: records,
    now: ref.watch(clockProvider)(),
    interviewDate: ref.watch(settingsProvider).value?.interviewDate,
  );
});

/// Deletes all local data and this install's anonymous id and token.
Future<void> deleteAllData(WidgetRef ref) async {
  await ref.read(databaseProvider).deleteEverything();
  final secrets = ref.read(secretStoreProvider);
  await secrets.delete(DeviceAuth.tokenKey);
  await secrets.delete(DeviceAuth.installIdKey);
  ref.invalidate(settingsProvider);
}

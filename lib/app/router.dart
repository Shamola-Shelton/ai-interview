import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/features/history/history_screen.dart';
import 'package:ai_interview/features/history/session_detail_screen.dart';
import 'package:ai_interview/features/home/home_screen.dart';
import 'package:ai_interview/features/job_description/job_description_screen.dart';
import 'package:ai_interview/features/job_description/jobs_screen.dart';
import 'package:ai_interview/features/live_session/live_session_screen.dart';
import 'package:ai_interview/features/onboarding/onboarding_screen.dart';
import 'package:ai_interview/features/practice_setup/practice_setup_screen.dart';
import 'package:ai_interview/features/profile/document_edit_screen.dart';
import 'package:ai_interview/features/profile/profile_screen.dart';
import 'package:ai_interview/features/profile/profiles_screen.dart';
import 'package:ai_interview/features/settings/privacy_screen.dart';
import 'package:ai_interview/features/settings/settings_screen.dart';
import 'package:ai_interview/features/settings/transcription_test_screen.dart';
import 'package:ai_interview/features/splash/splash_screen.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Re-evaluates redirects when onboarding state changes.
class _RouterRefresh extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh();
  ref
    ..listen(settingsProvider, (_, _) => refresh.refresh())
    ..onDispose(refresh.dispose);

  int id(GoRouterState s) => int.parse(s.pathParameters['id']!);

  return GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: refresh,
    redirect: (context, state) {
      // The splash decides for itself when to move on.
      if (state.matchedLocation == Routes.splash) return null;
      final settings = ref.read(settingsProvider);
      if (settings.isLoading) return null;
      final onboarded = settings.value?.rehearsalAcknowledged ?? false;
      final atOnboarding = state.matchedLocation == Routes.onboarding;
      final allowedBeforeOnboarding =
          atOnboarding || state.matchedLocation == Routes.privacy;
      if (!onboarded && !allowedBeforeOnboarding) return Routes.onboarding;
      if (onboarded && atOnboarding) return Routes.home;
      return null;
    },
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: Routes.home, builder: (_, _) => const HomeScreen()),
      GoRoute(
        path: Routes.tour,
        builder: (_, _) => const OnboardingScreen(replay: true),
      ),
      GoRoute(
        path: Routes.onboarding,
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: Routes.profiles,
        builder: (_, _) => const ProfilesScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) => ProfileScreen(profileId: id(s)),
          ),
        ],
      ),
      GoRoute(
        path: '/documents/:id',
        builder: (_, s) => DocumentEditScreen(documentId: id(s)),
      ),
      GoRoute(
        path: Routes.jobs,
        builder: (_, _) => const JobsScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) => JobDescriptionScreen(jobId: id(s)),
          ),
        ],
      ),
      GoRoute(
        path: '/setup/:mode',
        builder: (_, s) => PracticeSetupScreen(
          mode: PracticeMode.fromName(s.pathParameters['mode']),
        ),
      ),
      GoRoute(
        path: Routes.liveSession,
        // `extra` is lost when the OS restores the app or the route is
        // reopened without it; go home instead of crashing on a null check.
        redirect: (_, s) => s.extra is SessionConfig ? null : Routes.home,
        builder: (_, s) => LiveSessionScreen(config: s.extra! as SessionConfig),
      ),
      GoRoute(
        path: Routes.history,
        builder: (_, _) => const HistoryScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) => SessionDetailScreen(sessionId: id(s)),
          ),
        ],
      ),
      GoRoute(path: Routes.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(path: Routes.privacy, builder: (_, _) => const PrivacyScreen()),
      GoRoute(
        path: Routes.transcriptionTest,
        builder: (_, _) => const TranscriptionTestScreen(),
      ),
    ],
  );
});

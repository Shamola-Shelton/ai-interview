import 'package:ai_interview/session/session_state.dart';

/// Route paths, kept in one place so screens never hard-code strings.
abstract final class Routes {
  static const splash = '/splash';
  static const onboarding = '/onboarding';

  /// The welcome tour again, from Settings.
  static const tour = '/tour';
  static const home = '/';
  static const profiles = '/profiles';
  static String profile(int id) => '/profiles/$id';
  static String document(int id) => '/documents/$id';
  static const jobs = '/jobs';
  static String job(int id) => '/jobs/$id';
  static String practiceSetup(PracticeMode mode) => '/setup/${mode.name}';
  static const liveSession = '/session';
  static const history = '/history';
  static String sessionDetail(int id) => '/history/$id';
  static const settings = '/settings';
  static const privacy = '/privacy';
  static const transcriptionTest = '/transcription-test';
}

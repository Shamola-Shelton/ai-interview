/// Every analytics event the app sends, in one place, so the names cannot
/// drift apart and the funnel in `docs/analytics-funnel.md` stays true.
///
/// Parameters are short labels or counts only: never CV text, questions,
/// answers or feedback.
abstract final class Events {
  // Funnel, in the order a new user meets it.
  /// The welcome tour was finished.
  static const onboardingDone = 'onboarding_done';

  /// A CV with text in it was added (imported, or saved after pasting).
  static const cvAdded = 'cv_added';

  /// A job description was added.
  static const jobAdded = 'job_added';

  /// Start was tapped on the practice setup screen.
  /// Parameters: mode, input, cv_only, source.
  static const practiceStarted = 'practice_started';

  /// The AI finished an answer (Mode 2) or feedback (Mode 1). The first
  /// occurrence per user is the "first value" step of the funnel.
  /// Parameters: mode, kind (answer, refined, feedback), grounded, qtype.
  static const answerReceived = 'answer_received';

  /// A session ended. Parameters: mode, questions, llm_calls.
  static const sessionFinished = 'session_finished';

  /// The paywall opened. Parameters: reason (manual, limit).
  static const paywallShown = 'paywall_shown';

  /// The paywall closed. Parameters: premium (1 if the user is now premium).
  static const paywallClosed = 'paywall_closed';

  /// A purchase was confirmed. Parameters: plan (monthly, yearly, sprint).
  static const subscribed = 'subscribed';

  // Health and guidance.
  /// An AI request failed. Parameters: kind (the error kind, no message).
  static const llmError = 'llm_error';

  /// The home checklist was hidden. Parameters: steps_done.
  static const guideHidden = 'guide_hidden';

  /// The LLM was asked whether an interviewer line the rules missed was a
  /// question. Parameters: result (yes, no). Yes/no ratio shows how much
  /// the rules miss.
  static const questionCheck = 'question_check';

  /// The user fixed the transcript of an answer and had it coached again.
  /// Parameters: mode. A high rate means speech recognition needs work.
  static const answerCorrected = 'answer_corrected';

  /// A progress card was shared. Parameters: none (the card holds only
  /// the practice score, streak and countdown).
  static const progressShared = 'progress_shared';

  /// An access code from a coach or university unlocked Premium.
  /// Parameters: none (codes are not logged).
  static const codeRedeemed = 'code_redeemed';

  static const all = [
    onboardingDone,
    cvAdded,
    jobAdded,
    practiceStarted,
    answerReceived,
    sessionFinished,
    paywallShown,
    paywallClosed,
    subscribed,
    llmError,
    guideHidden,
    questionCheck,
    answerCorrected,
    progressShared,
    codeRedeemed,
  ];

  /// Names Firebase reserves: logging one is refused (this is how
  /// `session_start` once crashed the app).
  static const reserved = {
    'ad_activeview',
    'ad_click',
    'ad_exposure',
    'ad_impression',
    'ad_query',
    'adunit_exposure',
    'app_clear_data',
    'app_exception',
    'app_remove',
    'app_store_refund',
    'app_store_subscription_cancel',
    'app_store_subscription_convert',
    'app_store_subscription_renew',
    'app_update',
    'app_upgrade',
    'dynamic_link_app_open',
    'dynamic_link_app_update',
    'dynamic_link_first_open',
    'error',
    'first_open',
    'first_visit',
    'in_app_purchase',
    'notification_dismiss',
    'notification_foreground',
    'notification_open',
    'notification_receive',
    'os_update',
    'screen_view',
    'session_start',
    'user_engagement',
  };

  /// Why Firebase would refuse this event, or null if it is fine.
  static String? problemWith(String name, [Map<String, Object>? parameters]) {
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,39}$').hasMatch(name)) {
      return '"$name" must start with a letter, use only letters, digits and '
          'underscores, and be at most 40 characters';
    }
    for (final prefix in const ['firebase_', 'google_', 'ga_']) {
      if (name.startsWith(prefix)) return '"$name" uses the reserved $prefix';
    }
    if (reserved.contains(name)) return '"$name" is a reserved event name';
    final p = parameters ?? const {};
    if (p.length > 25) return '"$name" has more than 25 parameters';
    for (final e in p.entries) {
      if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,39}$').hasMatch(e.key)) {
        return 'parameter "${e.key}" of "$name" has an invalid name';
      }
      final v = e.value;
      if (v is! num && v is! String) {
        return 'parameter "${e.key}" of "$name" must be a number or text';
      }
      if (v is String && v.length > 100) {
        return 'parameter "${e.key}" of "$name" is longer than 100 characters';
      }
    }
    return null;
  }
}

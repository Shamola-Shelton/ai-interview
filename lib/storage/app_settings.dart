import 'package:ai_interview/llm/practice_language.dart';
import 'package:ai_interview/session/session_state.dart';

/// User-tunable settings, persisted as text in the settings table.
class AppSettings {
  const new({
    this.rehearsalAcknowledged = false,
    this.aiConsent = false,
    this.activeProfileId,
    this.speechModelId = 'fast',
    this.silenceWindowMs = 700,
    this.answerEndSilenceMs = 2000,
    this.questionCap = 30,
    this.energyThresholdDb = -45,
    this.responseStyle = ResponseStyle.short,
    this.customInstructions = '',
    this.cvOnly = true,
    this.crashReports = true,
    this.guideDismissed = false,
    this.interviewDate,
    this.textScale = 1,
    this.themeMode = 'system',
    this.highContrast = false,
    this.language = PracticeLanguage.english,
  });

  factory fromMap(Map<String, String> m) {
    int? i(String k) => int.tryParse(m[k] ?? '');
    // Settings saved before version 2 used the slower whisper-era timings
    // (1.2 s / 3 s); drop them so the faster streaming defaults apply.
    final current = m['settingsVersion'] == '$settingsVersion';
    return AppSettings(
      rehearsalAcknowledged: m['rehearsalAcknowledged'] == 'true',
      aiConsent: m['aiConsent'] == 'true',
      activeProfileId: i('activeProfileId'),
      speechModelId: m['speechModelId'] ?? 'fast',
      silenceWindowMs: (current ? i('silenceWindowMs') : null) ?? 700,
      answerEndSilenceMs: (current ? i('answerEndSilenceMs') : null) ?? 2000,
      questionCap: i('questionCap') ?? 30,
      energyThresholdDb: i('energyThresholdDb') ?? -45,
      responseStyle: ResponseStyle.fromName(m['responseStyle']),
      customInstructions: m['customInstructions'] ?? '',
      // Grounded unless the user chose creative examples. The older
      // 'cvOnly' key is ignored on purpose: it defaulted to off, so every
      // saved value was 'false' and says nothing about what the user chose.
      cvOnly: m['grounding'] != 'creative',
      crashReports: m['crashReports'] != 'false',
      guideDismissed: m['guideDismissed'] == 'true',
      interviewDate: DateTime.tryParse(m['interviewDate'] ?? ''),
      themeMode: const ['light', 'dark'].contains(m['themeMode'])
          ? m['themeMode']!
          : 'system',
      highContrast: m['highContrast'] == 'true',
      language: PracticeLanguage.fromCode(m['language']),
      textScale: _clampScale(double.tryParse(m['textScale'] ?? '')),
    );
  }

  /// Text sizes the user can choose, as multiples of the system size.
  static const textScales = [0.9, 1.0, 1.15, 1.3];

  static double _clampScale(double? v) =>
      v != null && textScales.contains(v) ? v : 1;

  /// Bump when stored defaults change in a way that should reset them.
  static const settingsVersion = 2;

  final bool rehearsalAcknowledged;

  /// The user agreed to send their text (CV, job, questions, answers) to the
  /// AI service and the AI providers behind it. Nothing is sent without it.
  final bool aiConsent;
  final int? activeProfileId;

  /// Speech model id ('fast' or 'accurate'), see speech_models.dart.
  final String speechModelId;

  /// Pause that ends a spoken sentence (recognizer endpoint).
  final int silenceWindowMs;

  /// Silence that ends the user's answer turn (Mode 1).
  final int answerEndSilenceMs;
  final int questionCap;

  /// Minimum level (dBFS) treated as possible speech by the energy VAD.
  final int energyThresholdDb;

  /// Preferred format for model responses.
  final ResponseStyle responseStyle;

  /// User-defined general rules / custom prompt on how the model should respond.
  final String customInstructions;

  /// Grounded (the default): answers may only use facts from the CV and
  /// notes. False is the opt-in "creative examples" mode, where the AI may
  /// invent believable details to fill gaps.
  final bool cvOnly;

  /// Send anonymous crash reports and usage statistics (on by default).
  final bool crashReports;

  /// The home screen's getting-started checklist was hidden by the user.
  final bool guideDismissed;

  /// Day of the user's real interview, for the home-screen countdown.
  final DateTime? interviewDate;

  /// App-wide text size, on top of the system font size.
  final double textScale;

  /// 'system', 'light' or 'dark'.
  final String themeMode;

  /// Stronger colours and outlines, also used when the system asks for it.
  final bool highContrast;

  /// Language of model answers and coaching.
  final PracticeLanguage language;

  Map<String, String> toMap() => {
    'settingsVersion': '$settingsVersion',
    'rehearsalAcknowledged': '$rehearsalAcknowledged',
    'aiConsent': '$aiConsent',
    'activeProfileId': activeProfileId?.toString() ?? '',
    'speechModelId': speechModelId,
    'silenceWindowMs': '$silenceWindowMs',
    'answerEndSilenceMs': '$answerEndSilenceMs',
    'questionCap': '$questionCap',
    'energyThresholdDb': '$energyThresholdDb',
    'responseStyle': responseStyle.name,
    'customInstructions': customInstructions,
    'grounding': cvOnly ? 'grounded' : 'creative',
    'crashReports': '$crashReports',
    'guideDismissed': '$guideDismissed',
    'textScale': '$textScale',
    'themeMode': themeMode,
    'highContrast': '$highContrast',
    'language': language.code,
    'interviewDate': interviewDate == null
        ? ''
        : interviewDate!.toIso8601String().substring(0, 10),
  };

  AppSettings copyWith({
    bool? rehearsalAcknowledged,
    bool? aiConsent,
    int? activeProfileId,
    bool clearActiveProfile = false,
    String? speechModelId,
    int? silenceWindowMs,
    int? answerEndSilenceMs,
    int? questionCap,
    int? energyThresholdDb,
    ResponseStyle? responseStyle,
    String? customInstructions,
    bool? cvOnly,
    bool? crashReports,
    bool? guideDismissed,
    DateTime? interviewDate,
    bool clearInterviewDate = false,
    double? textScale,
    String? themeMode,
    bool? highContrast,
    PracticeLanguage? language,
  }) => AppSettings(
    rehearsalAcknowledged: rehearsalAcknowledged ?? this.rehearsalAcknowledged,
    aiConsent: aiConsent ?? this.aiConsent,
    activeProfileId: clearActiveProfile
        ? null
        : activeProfileId ?? this.activeProfileId,
    speechModelId: speechModelId ?? this.speechModelId,
    silenceWindowMs: silenceWindowMs ?? this.silenceWindowMs,
    answerEndSilenceMs: answerEndSilenceMs ?? this.answerEndSilenceMs,
    questionCap: questionCap ?? this.questionCap,
    energyThresholdDb: energyThresholdDb ?? this.energyThresholdDb,
    responseStyle: responseStyle ?? this.responseStyle,
    customInstructions: customInstructions ?? this.customInstructions,
    cvOnly: cvOnly ?? this.cvOnly,
    crashReports: crashReports ?? this.crashReports,
    guideDismissed: guideDismissed ?? this.guideDismissed,
    interviewDate: clearInterviewDate
        ? null
        : interviewDate ?? this.interviewDate,
    textScale: textScale ?? this.textScale,
    themeMode: themeMode ?? this.themeMode,
    highContrast: highContrast ?? this.highContrast,
    language: language ?? this.language,
  );
}

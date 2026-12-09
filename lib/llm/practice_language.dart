/// The language model answers and coaching are written in. Speech
/// recognition is English-only for now, so other languages are practised by
/// typing.
enum PracticeLanguage {
  english('en', 'English', 'English'),
  spanish('es', 'Spanish', 'Español'),
  portuguese('pt', 'Portuguese', 'Português'),
  french('fr', 'French', 'Français'),
  hindi('hi', 'Hindi', 'हिन्दी');

  PracticeLanguage(this.code, this.englishName, this.nativeName);

  final String code;
  final String englishName;
  final String nativeName;

  static PracticeLanguage fromCode(String? code) =>
      values.where((l) => l.code == code).firstOrNull ?? english;

  /// Whether the on-device speech recognition understands it.
  bool get speechSupported => this == english;

  /// The prompt rule, or empty for English (the prompts' own language).
  String get promptRule => this == english
      ? ''
      : 'LANGUAGE\n'
            'Write every answer, rewrite and piece of feedback in '
            '$englishName, as a fluent native speaker would say it in a job '
            'interview. Keep any line labels the task asks for (Score:, '
            'Structure:, Quote:, Rewrite: and so on) exactly as written, in '
            "English, and quote the candidate's words exactly as they wrote "
            'them.';
}

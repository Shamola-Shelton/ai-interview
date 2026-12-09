import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/llm/practice_language.dart';
import 'package:ai_interview/llm/prompt_builder.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PromptBuilder builder(PracticeLanguage language) => PromptBuilder(
    candidateName: 'Sam',
    targetRole: 'Engineer',
    context: const ContextBudget().apply(
      documents: const [],
      jobDescription: '',
    ),
    language: language,
  );

  test('English adds nothing to the prompts', () {
    expect(
      builder(PracticeLanguage.english).cachedPrefix,
      isNot(contains('LANGUAGE')),
    );
  });

  test('another language is asked for, with labels kept for the parser', () {
    final prefix = builder(PracticeLanguage.spanish).cachedPrefix;
    expect(prefix, contains('LANGUAGE'));
    expect(prefix, contains('in Spanish'));
    expect(prefix, contains('Score:'));
    expect(prefix, contains('exactly as written, in English'));
  });

  test('only English is understood by speech recognition', () {
    expect(PracticeLanguage.english.speechSupported, isTrue);
    for (final l in PracticeLanguage.values.skip(1)) {
      expect(l.speechSupported, isFalse);
    }
  });

  test('the setting round-trips and falls back to English', () {
    const s = AppSettings(language: PracticeLanguage.hindi);
    expect(AppSettings.fromMap(s.toMap()).language, PracticeLanguage.hindi);
    expect(
      AppSettings.fromMap({'language': 'xx'}).language,
      PracticeLanguage.english,
    );
    expect(AppSettings.fromMap(const {}).language, PracticeLanguage.english);
  });
}

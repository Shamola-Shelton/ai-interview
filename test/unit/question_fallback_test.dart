import 'package:ai_interview/llm/prompt_builder.dart';
import 'package:ai_interview/session/question_fallback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const s = Duration(seconds: 1);

  test('a long missed line is due once the interviewer is quiet', () {
    final f = QuestionFallback()
      ..missed('your experience with Kafka please', s);
    expect(f.due(now: s * 2, inSpeech: false), isNull);
    expect(f.due(now: s * 4, inSpeech: true), isNull);
    expect(f.due(now: s * 4, inSpeech: false), contains('Kafka'));
    expect(f.due(now: s * 9, inSpeech: false), isNull, reason: 'only once');
  });

  test('short lines and cleared lines are never checked', () {
    final f = QuestionFallback()..missed('Okay, great.', s);
    expect(f.due(now: s * 9, inSpeech: false), isNull);
    f
      ..missed('your experience with Kafka please', s)
      ..clear();
    expect(f.due(now: s * 9, inSpeech: false), isNull);
  });

  test('a later line replaces the earlier one', () {
    final f = QuestionFallback()
      ..missed('your experience with Kafka please', s)
      ..missed('ok', s * 2);
    expect(f.due(now: s * 9, inSpeech: false), isNull);
  });

  test('the check is tiny and reads YES or NO', () {
    final r = PromptBuilder.questionCheck('your experience with Kafka');
    expect(r.maxOutputTokens, PromptBuilder.questionCheckMaxTokens);
    expect(PromptBuilder.saysYes(' yes.'), isTrue);
    expect(PromptBuilder.saysYes('NO'), isFalse);
    expect(PromptBuilder.saysYes(''), isFalse);
  });
}

import 'package:ai_interview/llm/question_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cases = {
    'How was your commute?': QuestionType.smallTalk,
    'Tell me about yourself.': QuestionType.introduction,
    'Walk me through your CV': QuestionType.introduction,
    'Tell me about a time you failed.': QuestionType.setback,
    'What is a mistake you made?': QuestionType.setback,
    'What is your biggest weakness?': QuestionType.growth,
    'Why do you want to work here?': QuestionType.fit,
    'Why should we hire you?': QuestionType.fit,
    'Describe a conflict with a colleague.': QuestionType.behavioural,
    'Give me an example of leading a team.': QuestionType.behavioural,
    'How would you design a rate limiter?': QuestionType.technical,
    'Explain the trade-offs of caching.': QuestionType.technical,
    'Where do you see yourself in five years?': QuestionType.direct,
  };
  cases.forEach((question, type) {
    test('"$question" is ${type.label}', () {
      expect(QuestionType.of(question), type);
    });
  });

  test('every type has a sensible length and a yardstick', () {
    for (final t in QuestionType.values) {
      expect(t.minSeconds, lessThan(t.maxSeconds));
      expect(t.judgeBy, isNotEmpty);
    }
    expect(QuestionType.behavioural.lengthHint, '90–120 s');
  });
}

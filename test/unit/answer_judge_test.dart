import 'package:ai_interview/eval/answer_judge.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads the three lines, in any case and spacing', () {
    final j = AnswerJudgement.parse(
      'relevance: 5\nNaturalness : 3\nNote: reads like a list',
    )!;
    expect(j.relevance, 5);
    expect(j.natural, 3);
    expect(j.note, 'reads like a list');
    expect(j.relevant, isTrue);
    expect(j.soundsNatural, isFalse);
  });

  test('a reply that ignores the format gives nothing', () {
    expect(AnswerJudgement.parse('Great answer!'), isNull);
    expect(AnswerJudgement.parse('Relevance: 9\nNatural: 4'), isNull);
    expect(AnswerJudgement.parse('Relevance: 4'), isNull);
  });

  test(
    'the request holds the question and answer and asks the quality tier',
    () {
      final r = const AnswerJudge().request(
        question: 'Why this role?',
        answer: 'Because I build payment systems.',
      );
      expect(r.userTurn, contains('Why this role?'));
      expect(r.userTurn, contains('payment systems'));
      expect(r.cachedPrefix, contains('Relevance'));
      expect(r.tier, LlmTier.quality);
    },
  );
}

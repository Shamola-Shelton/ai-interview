import 'package:ai_interview/eval/answer_scorer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cv = '''
Northwind Payments, Senior Software Engineer, 2021 - present
- Moved the ledger from MySQL to PostgreSQL, cutting p99 latency from 480ms to 120ms.
- Reduced pages by 35% with better alerting.
''';
  const scorer = AnswerScorer();

  test('a specific, grounded answer scores full marks', () {
    final s = scorer.score(
      answer:
          'At Northwind Payments I moved our ledger to PostgreSQL and cut p99 '
          'latency from 480ms to 120ms.',
      cv: cv,
      maxWords: 65,
    );
    expect(s.cvAnchors, containsAll(['Northwind Payments', 'PostgreSQL']));
    expect(s.groundedNumbers, containsAll(['480ms', '120ms']));
    expect(s.ungroundedNumbers, isEmpty);
    expect(s.total, AnswerScore.maxTotal);
  });

  test('generic, padded, invented answers lose points', () {
    final s = scorer.score(
      answer:
          "That's a great question. I spearheaded many initiatives and "
          'improved efficiency by 60% in a fast-paced environment.',
      cv: cv,
      maxWords: 10,
    );
    expect(s.namesCv, isFalse);
    expect(s.ungroundedNumbers, ['60%']);
    expect(
      s.bannedPhrases,
      containsAll(['spearheaded', 'fast-paced environment']),
    );
    expect(s.directOpening, isFalse);
    expect(s.withinLimit, isFalse);
    expect(s.total, 0);
  });

  test('off-CV questions are not marked down for skipping the CV', () {
    final s = scorer.score(
      answer: "In five years I'd like to be leading a payments platform team.",
      cv: cv,
      maxWords: 65,
      cvExpected: false,
    );
    expect(s.namesCv, isFalse);
    expect(s.total, AnswerScore.maxTotal);
  });

  test('numbers from the question are not claims', () {
    final s = scorer.score(
      answer: 'In the first 90 days I would map the payouts flow.',
      cv: cv,
      maxWords: 65,
      question: 'What does success look like in your first 90 days?',
    );
    expect(s.ungroundedNumbers, isEmpty);
  });

  test('years are not treated as claims', () {
    final s = scorer.score(
      answer: 'Since 2021 I have owned it.',
      cv: '',
      maxWords: 65,
    );
    expect(s.ungroundedNumbers, isEmpty);
  });

  test('outcomes written in words are checked against the CV', () {
    final s = scorer.score(
      answer: 'At Cobalt we got the product back online within an hour.',
      cv: cv,
      maxWords: 65,
    );
    expect(s.ungroundedNumbers, ['within an hour']);
    final ok = scorer.score(
      answer: 'We reached 1,200 teams in six months.',
      cv: 'Reached 1,200 paying teams in 6 months.',
      maxWords: 65,
    );
    expect(ok.ungroundedNumbers, isEmpty);
  });
}

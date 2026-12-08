import 'package:ai_interview/eval/feedback_scorer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/eval/dataset.dart';
import '../../tool/eval/feedback_cases.dart';

const answer = 'We moved the ledger to Postgres and p99 dropped to 120 ms.';
const known =
    'Moved ledger from MySQL to PostgreSQL. p99 480ms to 120ms. $answer';

const good = '''
Score: 7/10 Solid.
Structure: 6/10 No clear result.
Specificity: 8/10 Names Postgres.
Relevance: 7/10 On topic.
Delivery: 5/10 Fast.
Quote: "moved the ledger to Postgres" -> owns it
Rewrite: We moved the ledger to Postgres and cut p99 to 120 ms.
Next: Lead with the result.
''';

void main() {
  const scorer = FeedbackScorer();

  test('a reply in the format with real quotes scores clean', () {
    final s = scorer.score(reply: good, answer: answer, known: known);
    expect(s.followsFormat, isTrue);
    expect((s.quotes, s.verifiedQuotes), (1, 1));
    expect(s.quoteAccuracy, 1);
    expect(s.rewriteGrounded, isTrue);
    expect(s.dimensionsDiffer, isTrue);
    expect(s.overall, 7);
  });

  test('a missing line breaks the format', () {
    final s = scorer.score(
      reply: good.replaceFirst('Next: Lead with the result.', ''),
      answer: answer,
      known: known,
    );
    expect(s.followsFormat, isFalse);
  });

  test('plain text does not follow the format', () {
    expect(
      scorer
          .score(reply: 'Score: 6/10 fine', answer: answer, known: known)
          .followsFormat,
      isFalse,
    );
  });

  test('an invented quote lowers quote accuracy', () {
    final s = scorer.score(
      reply: '$good\nQuote: "we saved millions" -> huge impact',
      answer: answer,
      known: known,
    );
    expect((s.quotes, s.verifiedQuotes), (2, 1));
    expect(s.quoteAccuracy, 0.5);
  });

  test('a figure in the rewrite from nowhere is reported', () {
    final s = scorer.score(
      reply: good.replaceFirst('cut p99 to 120 ms', 'cut errors by 40%'),
      answer: answer,
      known: known,
    );
    expect(s.rewriteGrounded, isFalse);
    expect(s.ungroundedInRewrite.join(' '), contains('40'));
  });

  test('the same grade four times is flagged', () {
    final flat = good
        .replaceAll('6/10', '7/10')
        .replaceAll('8/10', '7/10')
        .replaceAll('5/10', '7/10');
    expect(
      scorer.score(reply: flat, answer: answer, known: known).dimensionsDiffer,
      isFalse,
    );
  });

  group('separatesQuality', () {
    test('strong answers well above weak ones', () {
      expect(
        separatesQuality([
          (quality: AnswerQuality.strong, overall: 8),
          (quality: AnswerQuality.strong, overall: 7),
          (quality: AnswerQuality.weak, overall: 4),
          (quality: AnswerQuality.weak, overall: 3),
        ]),
        isTrue,
      );
    });

    test('a coach that gives everyone the same grade fails', () {
      expect(
        separatesQuality([
          (quality: AnswerQuality.strong, overall: 7),
          (quality: AnswerQuality.weak, overall: 6),
        ]),
        isFalse,
      );
    });

    test('missing scores cannot separate anything', () {
      expect(
        separatesQuality([
          (quality: AnswerQuality.strong, overall: null),
          (quality: AnswerQuality.weak, overall: 3),
        ]),
        isFalse,
      );
    });
  });

  group('the feedback cases', () {
    test('every case names a real candidate and has both qualities', () {
      final ids = {for (final c in evalCandidates) c.id};
      expect({
        for (final c in feedbackCases) c.id,
      }, hasLength(feedbackCases.length));
      for (final c in feedbackCases) {
        expect(ids, contains(c.candidateId), reason: c.id);
        expect(c.answer.split(' ').length, greaterThan(20), reason: c.id);
      }
      expect({
        for (final c in feedbackCases) c.quality,
      }, AnswerQuality.values.toSet());
    });

    test("strong answers only use facts from their candidate's CV", () {
      // A strong sample answer must not itself invent figures: it is the
      // reference the coach is judged against.
      for (final c in feedbackCases.where(
        (c) => c.quality == AnswerQuality.strong,
      )) {
        final who = evalCandidates.firstWhere((p) => p.id == c.candidateId);
        final scored = scorer.score(
          reply: 'Rewrite: ${c.answer}',
          answer: c.answer,
          known: '${who.cv}\n${who.job}\n${c.question}',
        );
        expect(scored.ungroundedInRewrite, isEmpty, reason: c.id);
      }
    });
  });
}

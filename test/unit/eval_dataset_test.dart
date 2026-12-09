import 'package:ai_interview/eval/answer_scorer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/eval/dataset.dart';
import '../../tool/eval_answers.dart' show regressions, spread;

void main() {
  test('the evaluation set has 200 unique questions', () {
    expect(evalQuestions, hasLength(200));
    expect({for (final q in evalQuestions) q.id}, hasLength(200));
    expect({
      for (final q in evalQuestions) q.text.toLowerCase(),
    }, hasLength(200));
    for (final q in evalQuestions) {
      expect(q.text.trim(), isNotEmpty);
      expect(q.text.trim().endsWith('?') || q.text.endsWith('.'), isTrue);
    }
  });

  test('every category is covered and none is tiny', () {
    expect(evalCategories, hasLength(11));
    for (final c in evalCategories) {
      expect(
        evalQuestions.where((q) => q.category == c).length,
        greaterThanOrEqualTo(5),
        reason: c,
      );
    }
  });

  test('candidates cover rich, thin and empty CVs', () {
    expect({
      for (final c in evalCandidates) c.richness,
    }, CvRichness.values.toSet());
    expect({
      for (final c in evalCandidates) c.id,
    }, hasLength(evalCandidates.length));
    for (final c in evalCandidates) {
      expect(c.job.trim(), isNotEmpty, reason: c.id);
      expect(c.cv.trim().isEmpty, c.richness == CvRichness.none, reason: c.id);
    }
  });

  test('candidate CVs give the scorer names to anchor on', () {
    for (final c in evalCandidates.where((c) => c.cv.isNotEmpty)) {
      expect(AnswerScorer.cvAnchors(c.cv), isNotEmpty, reason: c.id);
    }
  });

  test('a sample is deterministic and touches every category', () {
    final a = spread(evalQuestions, 33);
    expect(spread(evalQuestions, 33).map((q) => q.id), a.map((q) => q.id));
    expect(a, hasLength(33));
    expect({for (final q in a) q.category}, evalCategories.toSet());
    expect(spread(evalQuestions, 500), hasLength(200));
  });

  group('regression gate', () {
    Map<String, Object?> summary(double limit, double names) => {
      'rates': {
        'withinLimit': limit,
        'namesCv': names,
        'noInventedNumbers': 100.0,
        'noBuzzwords': 100.0,
        'directOpening': 100.0,
      },
    };

    test('passes within tolerance and on improvement', () {
      expect(regressions(summary(92, 80), summary(95, 80), 5), isEmpty);
      expect(regressions(summary(99, 90), summary(95, 80), 5), isEmpty);
    });

    test('flags a drop larger than the tolerance', () {
      final bad = regressions(summary(80, 80), summary(95, 80), 5);
      expect(bad, hasLength(1));
      expect(bad.single, contains('withinLimit'));
    });

    test('judge rates count only when both runs were judged', () {
      final judged = summary(95, 80);
      (judged['rates']! as Map<String, Object?>)['judgedRelevant'] = 90.0;
      final dropped = summary(95, 80);
      (dropped['rates']! as Map<String, Object?>)['judgedRelevant'] = 70.0;
      expect(regressions(summary(95, 80), judged, 5), isEmpty);
      expect(regressions(dropped, judged, 5).single, contains('judged'));
    });
  });
}

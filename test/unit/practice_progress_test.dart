import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/progress/practice_progress.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 10, 15, 30);

PracticeRecord coach(
  int question,
  int daysAgo,
  double? score, {
  int hour = 10,
  String mode = 'coach',
}) => PracticeRecord(
  questionId: question,
  mode: mode,
  at: DateTime(now.year, now.month, now.day - daysAgo, hour),
  feedback: score == null ? '' : 'Score: ${score.toStringAsFixed(0)}/10 ok',
);

PracticeProgress compute(
  List<PracticeRecord> records, {
  DateTime? interview,
  int goal = 3,
}) => PracticeProgress.compute(
  records: records,
  now: now,
  interviewDate: interview,
  dailyGoal: goal,
);

void main() {
  test('no practice gives no score and no streak', () {
    final p = compute(const []);
    expect(p.readiness, isNull);
    expect(p.scoredAnswers, 0);
    expect(p.streakDays, 0);
    expect(p.answersToday, 0);
    expect(p.dailyGoalMet, isFalse);
    expect(p.daysToInterview, isNull);
  });

  group('streak', () {
    test('counts consecutive days ending today', () {
      final p = compute([coach(1, 0, 5), coach(2, 1, 5), coach(3, 2, 5)]);
      expect(p.streakDays, 3);
    });

    test('several attempts on one day are one day', () {
      final p = compute([coach(1, 0, 5), coach(2, 0, 6), coach(3, 0, 7)]);
      expect(p.streakDays, 1);
    });

    test('a missed day ends it', () {
      final p = compute([coach(1, 0, 5), coach(2, 1, 5), coach(3, 3, 5)]);
      expect(p.streakDays, 2);
    });

    test('stays alive until the end of today when yesterday was practised', () {
      expect(compute([coach(1, 1, 5), coach(2, 2, 5)]).streakDays, 2);
    });

    test('is over once a whole day has been missed', () {
      expect(compute([coach(1, 2, 5), coach(2, 3, 5)]).streakDays, 0);
    });

    test('counts either mode', () {
      expect(compute([coach(1, 0, null, mode: 'model')]).streakDays, 1);
    });

    test('runs across a month boundary', () {
      final p = PracticeProgress.compute(
        records: [
          PracticeRecord(
            questionId: 1,
            mode: 'coach',
            at: DateTime(2026, 2, 28, 9),
            feedback: '',
          ),
          PracticeRecord(
            questionId: 2,
            mode: 'coach',
            at: DateTime(2026, 3, 1, 9),
            feedback: '',
          ),
        ],
        now: DateTime(2026, 3, 1, 20),
      );
      expect(p.streakDays, 2);
    });
  });

  group('daily goal', () {
    test('counts every attempt made today', () {
      final p = compute([
        coach(1, 0, 5),
        coach(2, 0, null, mode: 'model'),
        coach(3, 1, 5),
      ]);
      expect(p.answersToday, 2);
      expect(p.dailyGoalMet, isFalse);
    });

    test('is met at the goal', () {
      final p = compute([coach(1, 0, 5), coach(2, 0, 5), coach(3, 0, 5)]);
      expect(p.dailyGoalMet, isTrue);
    });
  });

  group('practice score', () {
    test('needs three scored questions', () {
      expect(compute([coach(1, 2, 8), coach(2, 1, 8)]).readiness, isNull);
      expect(
        compute([coach(1, 2, 8), coach(2, 1, 8), coach(3, 0, 8)]).readiness,
        80,
      );
    });

    test('newer answers count more', () {
      // Oldest to newest 4, 6, 8 with weights 1, 2, 3: (4 + 12 + 24) / 6.
      final rising = compute([coach(1, 2, 4), coach(2, 1, 6), coach(3, 0, 8)]);
      expect(rising.readiness, 67);
      final falling = compute([coach(1, 2, 8), coach(2, 1, 6), coach(3, 0, 4)]);
      expect(falling.readiness, 53);
    });

    test('only the latest attempt at a question counts', () {
      final p = compute([
        coach(1, 3, 2, hour: 9),
        coach(1, 3, 9, hour: 11),
        coach(2, 2, 9),
        coach(3, 1, 9),
      ]);
      expect(p.scoredAnswers, 3);
      expect(p.readiness, 90);
    });

    test('Mode 2, unscored and old attempts do not count', () {
      final p = compute([
        coach(1, 0, 9, mode: 'model'),
        coach(2, 0, null),
        coach(3, 40, 9),
        coach(4, 0, 6),
      ]);
      expect(p.scoredAnswers, 1);
      expect(p.readiness, isNull);
    });

    test('only the latest ten questions count', () {
      final records = [
        for (var i = 0; i < 12; i++) coach(i, 12 - i, i < 2 ? 1 : 9),
      ];
      final p = compute(records);
      expect(p.scoredAnswers, 10);
      expect(p.readiness, 90);
    });

    test('reads the structured format too', () {
      final p = compute([
        for (var i = 1; i <= 3; i++)
          PracticeRecord(
            questionId: i,
            mode: 'coach',
            at: DateTime(now.year, now.month, now.day - i, 10),
            feedback:
                'Score: 6/10 Fine.\nStructure: 6/10 ok\nQuote: "a" -> b\n'
                'Rewrite: A better one.',
          ),
      ]);
      expect(p.readiness, 60);
    });

    test('stays between 0 and 100', () {
      expect(
        compute([coach(1, 2, 10), coach(2, 1, 10), coach(3, 0, 10)]).readiness,
        100,
      );
      expect(
        compute([coach(1, 2, 0), coach(2, 1, 0), coach(3, 0, 0)]).readiness,
        0,
      );
    });
  });

  group('interview countdown', () {
    test('counts calendar days and ignores the time of day', () {
      expect(
        compute(const [], interview: DateTime(2026, 12, 22, 9)).daysToInterview,
        12,
      );
      expect(
        compute(
          const [],
          interview: DateTime(2026, 12, 10, 23),
        ).daysToInterview,
        0,
      );
    });

    test('goes negative once it has passed', () {
      final p = compute(const [], interview: DateTime(2026, 12, 8));
      expect(p.daysToInterview, -2);
      expect(p.interviewPassed, isTrue);
    });

    test('no date means no countdown and not passed', () {
      final p = compute(const []);
      expect(p.daysToInterview, isNull);
      expect(p.interviewPassed, isFalse);
    });
  });

  group('what to practise next', () {
    PracticeRecord rated(
      int id,
      String question,
      int daysAgo,
      double overall, {
      double structure = 7,
      double specificity = 7,
    }) => PracticeRecord(
      questionId: id,
      question: question,
      mode: 'coach',
      at: DateTime(now.year, now.month, now.day - daysAgo, 10),
      feedback:
          'Score: ${overall.toStringAsFixed(0)}/10 ok\n'
          'Structure: ${structure.toStringAsFixed(0)}/10 a\n'
          'Specificity: ${specificity.toStringAsFixed(0)}/10 b',
    );

    test('names the weakest skill once there is enough to go on', () {
      final two = [
        rated(1, 'A', 2, 6, specificity: 4),
        rated(2, 'B', 1, 6, specificity: 5),
      ];
      expect(compute(two).weakestSkill, isNull);
      final p = compute([...two, rated(3, 'C', 0, 6, specificity: 5)]);
      expect(p.weakestSkill, FeedbackDimension.specificity);
      expect(PracticeProgress.tipFor(p.weakestSkill!), contains('number'));
    });

    test('no weakest skill when everything is strong', () {
      final p = compute([
        for (var i = 0; i < 3; i++)
          rated(i, 'Q$i', i, 8, structure: 8, specificity: 9),
      ]);
      expect(p.weakestSkill, isNull);
    });

    test('low scores come back to practise, lowest first', () {
      final p = compute([
        rated(1, 'Why us?', 3, 5),
        rated(2, 'Tell me about yourself', 2, 3),
        rated(3, 'Biggest failure?', 1, 9),
        rated(4, 'Conflict?', 0, 6),
        rated(5, 'Strengths?', 0, 4),
      ]);
      expect(p.retryQuestions.map((q) => q.question), [
        'Tell me about yourself',
        'Strengths?',
        'Why us?',
      ]);
    });

    test('a later good answer to the same question takes it off', () {
      final p = compute([
        rated(1, 'Why us?', 3, 4),
        rated(2, 'why us? ', 1, 8),
        rated(3, 'Conflict?', 0, 5),
      ]);
      expect(p.retryQuestions.map((q) => q.question), ['Conflict?']);
    });
  });
}

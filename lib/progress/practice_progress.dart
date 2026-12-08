/// Practice score, streak, daily goal and the interview countdown, worked out
/// from what the user has practised. Pure Dart: the clock is passed in.
library;

import 'package:ai_interview/llm/coach_feedback.dart';

/// One attempt at a question, as stored.
class PracticeRecord {
  const PracticeRecord({
    required this.questionId,
    required this.mode,
    required this.at,
    required this.feedback,
    this.question = '',
  });

  final int questionId;

  /// The question's text.
  final String question;

  /// 'coach' or 'model'.
  final String mode;
  final DateTime at;

  /// The coach's feedback text (empty in Mode 2).
  final String feedback;
}

class PracticeProgress {
  const PracticeProgress({
    required this.readiness,
    required this.scoredAnswers,
    required this.streakDays,
    required this.answersToday,
    required this.dailyGoal,
    required this.daysToInterview,
    this.weakestSkill,
    this.retryQuestions = const [],
  });

  /// Worked out at [now] from [records], with an optional [interviewDate].
  factory compute({
    required List<PracticeRecord> records,
    required DateTime now,
    DateTime? interviewDate,
    int dailyGoal = defaultDailyGoal,
  }) {
    final today = _day(now);
    final days = {for (final r in records) _day(r.at)};

    // Streak: consecutive days with practice, ending today, or yesterday when
    // nothing has been done yet today (the streak is still alive).
    var cursor = days.contains(today) ? today : _before(today);
    var streak = 0;
    while (days.contains(cursor)) {
      streak++;
      cursor = _before(cursor);
    }

    final latest = _latestPerQuestion(records, now);
    final recentLatest = latest.length > window
        ? latest.sublist(latest.length - window)
        : latest;
    final recent = [for (final e in recentLatest) e.feedback.overall!];

    int? readiness;
    if (recent.length >= minScoredAnswers) {
      // Newer answers count more: weights 1, 2, 3, ... oldest to newest.
      var sum = 0.0;
      var weights = 0;
      for (var i = 0; i < recent.length; i++) {
        sum += recent[i] * (i + 1);
        weights += i + 1;
      }
      readiness = (sum / weights * 10).round().clamp(0, 100);
    }

    return PracticeProgress(
      readiness: readiness,
      scoredAnswers: recent.length,
      streakDays: streak,
      answersToday: records.where((r) => _day(r.at) == today).length,
      dailyGoal: dailyGoal,
      daysToInterview: interviewDate == null
          ? null
          : _day(interviewDate).difference(today).inDays,
      weakestSkill: _weakest(recentLatest),
      retryQuestions: _retry(recentLatest),
    );
  }

  /// The dimension with the lowest average across recent answers, once
  /// [minScoredAnswers] answers have dimension scores and it is clearly
  /// below the rest (or below 7).
  static FeedbackDimension? _weakest(List<_Latest> recent) {
    final withDims = recent.where((e) => e.feedback.dimensions.isNotEmpty);
    if (withDims.length < minScoredAnswers) return null;
    final sums = <FeedbackDimension, (double, int)>{};
    for (final e in withDims) {
      e.feedback.dimensions.forEach((d, v) {
        final (sum, n) = sums[d] ?? (0, 0);
        sums[d] = (sum + v.score, n + 1);
      });
    }
    FeedbackDimension? weakest;
    var low = double.infinity;
    for (final MapEntry(key: d, value: (sum, n)) in sums.entries) {
      final avg = sum / n;
      if (avg < low) {
        low = avg;
        weakest = d;
      }
    }
    return low < 7 ? weakest : null;
  }

  /// Recent questions that scored below 7, lowest first.
  static List<RetryQuestion> _retry(List<_Latest> recent) {
    // The same question asked in several sessions counts once, at its
    // latest score: a later good answer takes it off the list.
    final byText = <String, RetryQuestion>{};
    for (final e in recent) {
      final text = e.question.trim();
      if (text.isEmpty) continue;
      byText[text.toLowerCase()] = RetryQuestion(text, e.feedback.overall!);
    }
    final weak = byText.values.where((q) => q.score < 7).toList()
      ..sort((a, b) => a.score.compareTo(b.score));
    return weak.take(maxRetryQuestions).toList();
  }

  /// One short, concrete tip per skill.
  static String tipFor(FeedbackDimension d) => switch (d) {
    FeedbackDimension.structure =>
      'Give the situation, what you did and the result, in that order.',
    FeedbackDimension.specificity =>
      'Name a number, a tool or a decision that was yours.',
    FeedbackDimension.relevance =>
      'Answer the exact question in your first sentence.',
    FeedbackDimension.delivery =>
      'Slow down and pause instead of using fillers.',
  };

  static const maxRetryQuestions = 3;

  /// How many scored questions are needed before a practice score is shown.
  static const minScoredAnswers = 3;

  /// The latest answers a practice score is based on.
  static const window = 10;

  /// Scores older than this stop counting.
  static const maxAgeDays = 30;

  static const defaultDailyGoal = 3;

  /// 0-100, or null until [minScoredAnswers] questions have been scored.
  final int? readiness;

  /// How many answers the practice score is based on.
  final int scoredAnswers;

  final int streakDays;

  /// Attempts made today, in either mode.
  final int answersToday;
  final int dailyGoal;

  /// Days until the interview: 0 is today, negative once it has passed, null
  /// when no date is set.
  final int? daysToInterview;

  /// The skill to work on next, or null when there is not enough to go on.
  final FeedbackDimension? weakestSkill;

  /// Recent low-scoring questions worth another try, lowest first.
  final List<RetryQuestion> retryQuestions;

  bool get dailyGoalMet => answersToday >= dailyGoal;

  bool get interviewPassed => (daysToInterview ?? 0) < 0;

  /// The latest scored attempt at each question, oldest question first, from
  /// the last [maxAgeDays] days.
  static List<_Latest> _latestPerQuestion(
    List<PracticeRecord> records,
    DateTime now,
  ) {
    final cutoff = now.subtract(const Duration(days: maxAgeDays));
    final latest = <int, _Latest>{};
    for (final r in records) {
      if (r.mode != 'coach' || r.at.isBefore(cutoff)) continue;
      final feedback = CoachFeedback.parse(r.feedback);
      if (feedback.overall == null) continue;
      final seen = latest[r.questionId];
      if (seen == null || !r.at.isBefore(seen.at)) {
        latest[r.questionId] = (
          at: r.at,
          feedback: feedback,
          question: r.question,
        );
      }
    }
    return latest.values.toList()..sort((a, b) => a.at.compareTo(b.at));
  }

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  /// The day before [d]. Calendar arithmetic: a day is not always 24 hours.
  static DateTime _before(DateTime d) => DateTime(d.year, d.month, d.day - 1);
}

typedef _Latest = ({DateTime at, CoachFeedback feedback, String question});

/// A question to practise again, with its latest score.
class RetryQuestion {
  const RetryQuestion(this.question, this.score);
  final String question;
  final double score;
}

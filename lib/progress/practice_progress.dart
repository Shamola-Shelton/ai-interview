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
  });

  final int questionId;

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

    final scores = _latestScorePerQuestion(records, now);
    final recent = scores.length > window
        ? scores.sublist(scores.length - window)
        : scores;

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
    );
  }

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

  bool get dailyGoalMet => answersToday >= dailyGoal;

  bool get interviewPassed => (daysToInterview ?? 0) < 0;

  /// The latest scored attempt at each question, oldest question first, from
  /// the last [maxAgeDays] days.
  static List<double> _latestScorePerQuestion(
    List<PracticeRecord> records,
    DateTime now,
  ) {
    final cutoff = now.subtract(const Duration(days: maxAgeDays));
    final latest = <int, ({DateTime at, double score})>{};
    for (final r in records) {
      if (r.mode != 'coach' || r.at.isBefore(cutoff)) continue;
      final score = CoachFeedback.parse(r.feedback).overall;
      if (score == null) continue;
      final seen = latest[r.questionId];
      if (seen == null || !r.at.isBefore(seen.at)) {
        latest[r.questionId] = (at: r.at, score: score);
      }
    }
    final ordered = latest.values.toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    return [for (final e in ordered) e.score];
  }

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  /// The day before [d]. Calendar arithmetic: a day is not always 24 hours.
  static DateTime _before(DateTime d) => DateTime(d.year, d.month, d.day - 1);
}

import 'package:ai_interview/detection/question_detector.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/eval/detector_cases.dart';

/// Precision: of the lines it answered, how many were questions (a false
/// positive interrupts the user). Recall: of the questions, how many it
/// caught (a miss falls to the LLM check or the "Treat as question" button).
void main() {
  test('keyword detector precision and recall', () {
    const detector = RuleBasedQuestionDetector();
    var tp = 0;
    var fp = 0;
    var fn = 0;
    final misses = <String>[];
    for (final (line, isQuestion) in detectorCases) {
      final found = detector.detect(line) != null;
      if (found && isQuestion) tp++;
      if (found && !isQuestion) {
        fp++;
        misses.add('false positive: $line');
      }
      if (!found && isQuestion) {
        fn++;
        misses.add('missed: $line');
      }
    }
    final precision = tp / (tp + fp);
    final recall = tp / (tp + fn);
    // The numbers are the point of this test; print them on every run.
    // ignore: avoid_print
    print(
      'precision ${(precision * 100).toStringAsFixed(0)}% '
      'recall ${(recall * 100).toStringAsFixed(0)}%\n${misses.join('\n')}',
    );
    expect(precision, greaterThanOrEqualTo(baselinePrecision));
    expect(recall, greaterThanOrEqualTo(baselineRecall));
  });
}

/// Raise these when the detector improves; never lower them to pass.
const baselinePrecision = 1.0;
// 25 of 28: the three misses are noun phrases with no question words,
// which the LLM check after a pause is there to catch.
const baselineRecall = 0.89;

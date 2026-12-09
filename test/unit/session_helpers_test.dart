import 'package:ai_interview/session/answer_capture.dart';
import 'package:ai_interview/session/session_config.dart';
import 'package:ai_interview/session/session_helpers.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/turn_assigner.dart';
import 'package:flutter_test/flutter_test.dart';

TranscriptLine line(Speaker who, String text) =>
    TranscriptLine(who, text, Duration.zero);

void main() {
  group('recentInterviewerContext', () {
    test('is null before the interviewer has spoken', () {
      expect(recentInterviewerContext(const []), isNull);
      expect(
        recentInterviewerContext([line(Speaker.user, 'Hello there')]),
        isNull,
      );
    });

    test('joins the last two interviewer lines and skips the user', () {
      final lines = [
        line(Speaker.interviewer, 'Welcome.'),
        line(Speaker.interviewer, 'Tell me about yourself.'),
        line(Speaker.user, 'Sure, I am a developer.'),
        line(Speaker.interviewer, 'And why this role?'),
      ];
      expect(
        recentInterviewerContext(lines),
        'Tell me about yourself. And why this role?',
      );
    });

    test('drops empty lines', () {
      expect(
        recentInterviewerContext([
          line(Speaker.interviewer, 'Why us?'),
          line(Speaker.interviewer, '   '),
        ]),
        'Why us?',
      );
    });
  });

  group('heardIfDifferent', () {
    test('null when nothing was heard', () {
      expect(heardIfDifferent(null, 'Why us?'), isNull);
    });

    test('ignores case and punctuation', () {
      expect(heardIfDifferent('why us', 'Why us?'), isNull);
    });

    test('keeps a genuinely different reading', () {
      expect(heardIfDifferent('Why join us?', 'Why us?'), 'Why join us?');
    });
  });

  group('withReviewItem', () {
    const a = QuestionReviewItem(question: 'Q1', modelAnswer: 'first');
    const b = QuestionReviewItem(question: 'Q2', modelAnswer: 'second');
    const a2 = QuestionReviewItem(question: 'Q1', modelAnswer: 'rewritten');

    test('adds a new question', () {
      expect(withReviewItem([a], b, attemptNo: 1), [a, b]);
    });

    test('a retry of the same question replaces it', () {
      expect(withReviewItem([a], a2, attemptNo: 2), [a2]);
    });

    test('the first attempt never replaces, even with the same text', () {
      expect(withReviewItem([a], a2, attemptNo: 1), [a, a2]);
    });

    test('a retry of an older question is added, not swapped in', () {
      expect(withReviewItem([a, b], a2, attemptNo: 2), [a, b, a2]);
    });

    test('does not change the list it was given', () {
      final items = [a];
      withReviewItem(items, b, attemptNo: 1);
      expect(items, [a]);
    });
  });

  group('AnswerCapture', () {
    test('is empty and zero-length at first', () {
      final c = AnswerCapture();
      expect(c.text, isEmpty);
      expect(c.duration, Duration.zero);
    });

    test('joins parts and spans first start to last end', () {
      final c = AnswerCapture()
        ..add(
          'I led',
          start: const Duration(seconds: 2),
          end: const Duration(seconds: 4),
        )
        ..add(
          'the migration.',
          start: const Duration(seconds: 5),
          end: const Duration(seconds: 9),
        );
      expect(c.text, 'I led the migration.');
      expect(c.duration, const Duration(seconds: 7));
    });

    test('clear starts a fresh answer', () {
      final c = AnswerCapture()
        ..add('old', start: Duration.zero, end: const Duration(seconds: 1))
        ..clear();
      expect(c.text, isEmpty);
      expect(c.duration, Duration.zero);
    });
  });

  test('a session is grounded in the CV unless creative is chosen', () {
    const config = SessionConfig(
      profileId: 1,
      jobId: null,
      mode: PracticeMode.model,
      input: InputKind.typed,
      questionCap: 5,
    );
    expect(config.cvOnly, isTrue);
  });

  group('soundsLikeInterviewer', () {
    test('the question repeated inside the answer', () {
      expect(
        soundsLikeInterviewer(
          'um tell me about the hardest bug you fixed so I think',
          'Tell me about the hardest bug you fixed.',
        ),
        isTrue,
      );
    });

    test('a phrase only the interviewer says', () {
      expect(
        soundsLikeInterviewer(
          'I led the migration. Do you have any questions for us',
          'Why us?',
        ),
        isTrue,
      );
    });

    test(
      'an ordinary answer is fine, even one that echoes a short question',
      () {
        expect(
          soundsLikeInterviewer('Why us? Because of the mission.', 'Why us?'),
          isFalse,
        );
        expect(
          soundsLikeInterviewer(
            'I led a migration to Postgres with zero downtime.',
            'Tell me about a project you are proud of.',
          ),
          isFalse,
        );
      },
    );
  });
}

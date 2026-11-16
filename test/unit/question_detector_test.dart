import 'package:ai_interview/detection/question_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const d = RuleBasedQuestionDetector();

  group('detects questions', () {
    final positives = <String, QuestionRule>{
      'Why do you want to work here?': QuestionRule.questionMark,
      'What is your biggest weakness?': QuestionRule.questionMark,
      'How would you handle a missed deadline': QuestionRule.interrogative,
      'Why did you leave your last job.': QuestionRule.interrogative,
      'Describe a time you led a team.': QuestionRule.imperative,
      'Tell me about yourself.': QuestionRule.imperative,
      'Tell me about a time you failed': QuestionRule.imperative,
      'Walk me through your CV.': QuestionRule.imperative,
      'Give me an example of a conflict you resolved.': QuestionRule.imperative,
      'Give an example of a time you showed initiative.':
          QuestionRule.imperative,
      'Can you explain how you prioritise work': QuestionRule.auxiliary,
      'Could you tell me about a project you are proud of?':
          QuestionRule.questionMark,
      'Have you worked with distributed teams?': QuestionRule.questionMark,
      "I'd like to hear about your leadership style.": QuestionRule.leadIn,
      "I'm curious how you approach testing.": QuestionRule.leadIn,
      'Okay, great, so tell me about your experience with Flutter.':
          QuestionRule.imperative,
      'Thanks. Next, how do you deal with ambiguity?':
          QuestionRule.questionMark,
      'You said you led a team, so what was the outcome?':
          QuestionRule.questionMark,
      'Please describe your approach to code review.': QuestionRule.imperative,
    };
    positives.forEach((text, rule) {
      test(text, () {
        final found = d.detect(text);
        expect(found, isNotNull, reason: text);
        expect(found!.rule, rule, reason: text);
      });
    });
  });

  group('ignores statements', () {
    for (final text in [
      'Welcome to the interview.',
      'My name is Sam and I will be interviewing you today.',
      'What we look for is someone who owns their work.',
      'How I see it, the team is growing quickly.',
      'We are a fast growing startup.',
      'Tell me if you need a break.',
      'Okay.',
      'Right?',
      'Makes sense?',
      'Thank you.',
      '',
      '   ',
      'Hello?',
    ]) {
      test('"$text"', () => expect(d.detect(text), isNull));
    }
  });

  group('run-on text without punctuation (streaming recognizer output)', () {
    final cases = <String, String>{
      'thanks for coming in today tell me about yourself':
          'tell me about yourself',
      'welcome my name is sam why do you want this job':
          'why do you want this job',
      'okay so describe a time you led a team':
          'describe a time you led a team',
      'great next question how would you handle conflict':
          'how would you handle conflict',
      'so can you walk me through your cv': 'can you walk me through your cv',
      'Thanks for that Tell me about a time you failed':
          'Tell me about a time you failed',
      'in your last role what challenges did you face':
          'what challenges did you face',
      'looking at your resume tell me a little bit about your current role':
          'tell me a little bit about your current role',
      'for a senior engineer how often do you push back':
          'how often do you push back',
    };
    cases.forEach((text, expected) {
      test(text, () {
        expect(d.detect(text)?.text, expected);
      });
    });

    for (final text in [
      'i do not know what you mean by that',
      'this is how we do it here',
      'we are looking for someone who can lead',
      'the team will tell me if there is a problem',
      'thanks for coming in today',
    ]) {
      test('no false positive: "$text"', () => expect(d.detect(text), isNull));
    }
  });

  test('returns the last question in a multi-sentence segment', () {
    final found = d.detect(
      'Thanks for that. Why this company? And how do you handle stress?',
    );
    expect(found?.text, 'how do you handle stress?');
  });

  test('returns the question sentence from a long segment', () {
    final found = d.detect(
      'Great. We value ownership here. Describe a project you owned end to end.',
    );
    expect(found?.text, 'Describe a project you owned end to end.');
  });

  test('curly apostrophes are handled', () {
    expect(d.detect('I’d like to hear about your last role.'), isNotNull);
  });

  test('splitSentences keeps punctuation', () {
    expect(RuleBasedQuestionDetector.splitSentences('One. Two? Three!'), [
      'One.',
      'Two?',
      'Three!',
    ]);
  });

  test('minWords is configurable', () {
    expect(
      const RuleBasedQuestionDetector(minWords: 1).detect('Why?'),
      isNotNull,
    );
    expect(d.detect('Why?'), isNull);
  });
}

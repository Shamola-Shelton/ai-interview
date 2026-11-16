import 'package:ai_interview/llm/grounding.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cv = '''
Quality Assistant, Kilimani Supplies, 2022 - present
- Checked about 300 product listings a week.
- Answered 60 chats a day; held a 95% satisfaction score.
- Reached the target in 6 months.
''';

  List<String> bad(String answer, {String known = cv}) =>
      Grounding.unsupported(answer, known: known);

  test('figures from the materials are fine, invented ones are flagged', () {
    expect(bad('I check about 300 listings a week.'), isEmpty);
    expect(bad('I cut review time by 20%.'), ['20%']);
    expect(
      bad('I held a 95% accuracy rate.'),
      isEmpty,
      reason: 'the figure is in the CV; attaching it to the wrong thing is '
          'left to the prompt',
    );
  });

  test('spelled-out numbers match their digits', () {
    expect(bad('We got there in six months.'), isEmpty);
    expect(bad('We got there in nine months.'), ['in nine months']);
  });

  test('results in words are claims', () {
    expect(bad('It got fixed within an hour.'), ['within an hour']);
    expect(bad('We cut mislabel incidents to zero.'), ['to zero']);
    expect(bad('Our catalogue is now error-free.'), ['error-free']);
    expect(
      bad('We cut incidents to zero.', known: '$cv\ncut incidents to zero'),
      isEmpty,
    );
  });

  test('figures repeated from the question or job text are not claims', () {
    expect(
      bad(
        'In the first 90 days I would learn the catalogue.',
        known: '$cv\nWhat does success look like in your first 90 days?',
      ),
      isEmpty,
    );
  });

  test('years and single digits are ignored', () {
    expect(bad('Since 2022 I have owned 3 checklists.'), isEmpty);
  });

  test('plain approach answers raise nothing', () {
    expect(
      bad('I break the work into small chunks and flag blockers early.'),
      isEmpty,
    );
  });
}

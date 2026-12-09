import 'package:ai_interview/llm/question_type.dart';
import 'package:ai_interview/questions/question_packs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the pack for the target role comes first', () {
    expect(
      QuestionPack.forRole('Senior Backend Engineer').first.id,
      'software',
    );
    expect(QuestionPack.forRole('Registered Nurse').first.id, 'healthcare');
    expect(QuestionPack.forRole('').first.id, 'core');
  });

  test('every pack is listed once, whatever the role', () {
    final ids = QuestionPack.forRole('Product Manager').map((p) => p.id);
    expect(ids.toSet().length, packs.length);
  });

  test('packs are well formed', () {
    expect(packs.map((p) => p.id).toSet().length, packs.length);
    for (final p in packs) {
      expect(p.questions.length, greaterThanOrEqualTo(6), reason: p.id);
      expect(p.questions.toSet().length, p.questions.length, reason: p.id);
      for (final q in p.questions) {
        expect(q.trim(), q);
        expect(q, matches(RegExp(r'[.?]$')), reason: q);
      }
    }
  });

  test('the core pack covers the main question types', () {
    final core = packs.firstWhere((p) => p.id == 'core');
    final types = core.questions.map(QuestionType.of).toSet();
    expect(
      types,
      containsAll([
        QuestionType.introduction,
        QuestionType.fit,
        QuestionType.growth,
        QuestionType.setback,
        QuestionType.behavioural,
      ]),
    );
  });
}

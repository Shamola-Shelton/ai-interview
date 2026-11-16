import 'package:ai_interview/session/turn_assigner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Duration s(num v) => Duration(milliseconds: (v * 1000).round());

  TurnAssigner make() => TurnAssigner(
    answerEndSilence: s(3),
    noAnswerTimeout: s(10),
    maxAnswer: s(60),
  );

  test('speech before the user turn belongs to the interviewer', () {
    final t = make();
    expect(t.assign(s(1)), Speaker.interviewer);
    t.beginUserTurn(s(5));
    expect(t.assign(s(4.9)), Speaker.interviewer);
  });

  test('speech starting at or after the turn start is the user', () {
    final t = make()..beginUserTurn(s(5));
    expect(t.assign(s(5)), Speaker.user);
    expect(t.assign(s(9)), Speaker.user);
    t.endUserTurn();
    expect(t.assign(s(20)), Speaker.interviewer);
  });

  test('turn ends after silence following speech', () {
    final t = make()..beginUserTurn(s(5));
    t.onSpeechStarted(s(6));
    expect(t.tick(now: s(7), inSpeech: true, lastSpeechEnd: s(7)), isNull);
    expect(t.tick(now: s(8), inSpeech: false, lastSpeechEnd: s(8)), isNull);
    expect(t.tick(now: s(10.9), inSpeech: false, lastSpeechEnd: s(8)), isNull);
    expect(
      t.tick(now: s(11.1), inSpeech: false, lastSpeechEnd: s(8)),
      TurnEndReason.silence,
    );
  });

  test('pauses shorter than the window do not end the turn', () {
    final t = make()..beginUserTurn(s(0));
    t.onSpeechStarted(s(1));
    t.tick(now: s(2), inSpeech: true, lastSpeechEnd: s(2));
    t.tick(now: s(3), inSpeech: false, lastSpeechEnd: s(2.5));
    expect(t.tick(now: s(4), inSpeech: true, lastSpeechEnd: s(4)), isNull);
    expect(t.tick(now: s(6), inSpeech: false, lastSpeechEnd: s(4.5)), isNull);
  });

  test('no-answer timeout when the user never speaks', () {
    final t = make()..beginUserTurn(s(0));
    expect(
      t.tick(now: s(9), inSpeech: false, lastSpeechEnd: Duration.zero),
      isNull,
    );
    expect(
      t.tick(now: s(10), inSpeech: false, lastSpeechEnd: Duration.zero),
      TurnEndReason.noAnswer,
    );
  });

  test('speech from before the turn does not count as the answer', () {
    final t = make()..beginUserTurn(s(5));
    expect(t.tick(now: s(9), inSpeech: false, lastSpeechEnd: s(4)), isNull);
    expect(t.userHasSpoken, isFalse);
  });

  test('max answer length ends a long turn', () {
    final t = make()..beginUserTurn(s(0));
    t.onSpeechStarted(s(1));
    expect(
      t.tick(now: s(60), inSpeech: true, lastSpeechEnd: s(60)),
      TurnEndReason.maxLength,
    );
  });

  test('tick is a no-op outside a user turn', () {
    expect(
      make().tick(now: s(5), inSpeech: false, lastSpeechEnd: s(1)),
      isNull,
    );
  });
}

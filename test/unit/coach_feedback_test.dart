import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:flutter_test/flutter_test.dart';

const full = '''
Score: 7/10 Clear and specific, but the result comes late.
Structure: 6/10 Situation and action are clear, the result is missing.
Specificity: 8/10 Named the Postgres migration and the 120ms figure.
Relevance: 7/10 Fits the payments focus of the role.
Delivery: 5/10 About 190 words per minute with four fillers.
Quote: "we moved the ledger to Postgres" -> names the project and the owner
Quote: "um I think it went well" -> vague, and the filler weakens it
Missing: The p99 latency drop from 480ms to 120ms is on your CV.
Missing: Mentoring the three junior engineers.
Rewrite: "We moved the ledger service to Postgres with no downtime.
That cut p99 latency from 480 to 120 milliseconds."
Next: End on the latency result instead of "I think it went well".
Change: The result is clearer than your last attempt.
''';

const spoken =
    'So um we moved the ledger to Postgres and I think it went well. '
    'It was a big project.';

void main() {
  group('a complete reply', () {
    final f = CoachFeedback.parse(full);

    test('reads the scores and what follows them', () {
      expect(f.overall, 7);
      expect(f.summary, 'Clear and specific, but the result comes late.');
      expect(f.dimensions, hasLength(4));
      expect(f.dimensions[FeedbackDimension.structure]!.score, 6);
      expect(f.dimensions[FeedbackDimension.delivery]!.score, 5);
      expect(
        f.dimensions[FeedbackDimension.specificity]!.note,
        'Named the Postgres migration and the 120ms figure.',
      );
    });

    test('reads quotes, gaps, rewrite, next step and change', () {
      expect(f.quotes, hasLength(2));
      expect(f.quotes.first.text, 'we moved the ledger to Postgres');
      expect(f.quotes.first.note, startsWith('names the project'));
      expect(f.missing, hasLength(2));
      expect(f.next, startsWith('End on the latency result'));
      expect(f.change, startsWith('The result is clearer'));
    });

    test('keeps the rewrite on its lines and drops its quotation marks', () {
      expect(f.rewrite, startsWith('We moved the ledger service'));
      expect(f.rewrite, contains('\n'));
      expect(f.rewrite, endsWith('120 milliseconds.'));
      expect(f.rewrite, isNot(startsWith('"')));
    });

    test('counts as structured', () => expect(f.isStructured, isTrue));
  });

  group('a reply that ignores the format', () {
    test('plain feedback is not structured and keeps its score', () {
      final f = CoachFeedback.parse('Score: 6/10 Decent answer overall.');
      expect(f.isStructured, isFalse);
      expect(f.overall, 6);
      expect(f.summary, 'Decent answer overall.');
    });

    test('free text and empty text give nothing', () {
      expect(CoachFeedback.parse('You did well. Keep going.').overall, isNull);
      expect(CoachFeedback.parse('').isStructured, isFalse);
    });

    test('a score out of range or without /10 is ignored', () {
      expect(CoachFeedback.parse('Score: 12/10').overall, isNull);
      expect(CoachFeedback.parse('Score: great').overall, isNull);
      expect(CoachFeedback.parse('Structure: fine').dimensions, isEmpty);
    });
  });

  group('tolerates how models really write', () {
    test('bullets, case and odd spacing in labels', () {
      final f = CoachFeedback.parse(
        '- score : 8/10\n* STRUCTURE: 7 / 10 tidy\n• Quote: "a b c" -> ok',
      );
      expect(f.overall, 8);
      expect(f.dimensions[FeedbackDimension.structure]!.score, 7);
      expect(f.dimensions[FeedbackDimension.structure]!.note, 'tidy');
      expect(f.quotes.single.text, 'a b c');
    });

    test('curly quotes and different arrows', () {
      final f = CoachFeedback.parse(
        'Quote: “we shipped it” — owns the outcome\n'
        'Quote: "we tested it" → shows care',
      );
      expect(f.quotes.map((q) => q.text), ['we shipped it', 'we tested it']);
      expect(f.quotes.first.note, 'owns the outcome');
      expect(f.quotes.last.note, 'shows care');
    });

    test('a quote with no quotation marks still reads', () {
      final f = CoachFeedback.parse('Quote: we shipped it -> owns it');
      expect(f.quotes.single.text, 'we shipped it');
      expect(f.quotes.single.note, 'owns it');
    });

    test('a note that wraps onto the next line joins its item', () {
      final f = CoachFeedback.parse(
        'Missing: The migration figures\nfrom your CV.\nNext: Lead with them.',
      );
      expect(f.missing.single, 'The migration figures from your CV.');
      expect(f.next, 'Lead with them.');
    });

    test('the first score wins when the label repeats', () {
      expect(CoachFeedback.parse('Score: 5/10\nScore: 9/10').overall, 5);
    });
  });

  group('streaming', () {
    test('every prefix of a reply parses without error', () {
      for (var i = 0; i <= full.length; i++) {
        expect(
          () => CoachFeedback.parse(full.substring(0, i)),
          returnsNormally,
        );
      }
    });

    test('what has arrived is shown, and only grows', () {
      var scores = 0;
      var quotes = 0;
      for (var i = 0; i <= full.length; i += 7) {
        final f = CoachFeedback.parse(full.substring(0, i));
        expect(f.dimensions.length, greaterThanOrEqualTo(scores));
        expect(f.quotes.length, greaterThanOrEqualTo(quotes));
        scores = f.dimensions.length;
        quotes = f.quotes.length;
      }
      expect(scores, 4);
      expect(quotes, 2);
    });

    test('a half-written score line is not read as a score', () {
      expect(CoachFeedback.parse('Score: 7/').overall, isNull);
      expect(CoachFeedback.parse('Score: 7/10').overall, 7);
    });
  });

  group('checking quotes against what was said', () {
    final f = CoachFeedback.parse(full);

    test('a real quote is verified, a made-up one is not', () {
      final r = f.checkQuotes(spoken);
      expect(r.verified.map((q) => q.text), [
        'we moved the ledger to Postgres',
      ]);
      expect(r.unverified, 1);
    });

    test('case, punctuation and spacing do not matter', () {
      expect(
        CoachFeedback.quoteAppearsIn('We MOVED the ledger,', spoken),
        isTrue,
      );
    });

    test('pieces joined by an ellipsis must each appear', () {
      expect(
        CoachFeedback.quoteAppearsIn('we moved ... it went well', spoken),
        isTrue,
      );
      expect(
        CoachFeedback.quoteAppearsIn('we moved ... nothing like it', spoken),
        isFalse,
      );
    });

    test('an empty quote proves nothing', () {
      expect(CoachFeedback.quoteAppearsIn('', spoken), isFalse);
      expect(CoachFeedback.quoteAppearsIn('...', spoken), isFalse);
    });
  });
}

/// Checks that the figures and durations in a model answer come from the
/// candidate's own materials. Language models invent plausible numbers
/// ("cut review time by 20%") however firmly the prompt forbids it, so the
/// app checks after the fact and asks for a rewrite when one slips through.
/// Pure Dart, no network.
library;

abstract final class Grounding {
  static const _words = {
    'one': '1',
    'two': '2',
    'three': '3',
    'four': '4',
    'five': '5',
    'six': '6',
    'seven': '7',
    'eight': '8',
    'nine': '9',
    'ten': '10',
    'twelve': '12',
  };

  /// Figures and durations stated in [answer] that are not in [known], the
  /// text of everything the answer may legitimately repeat (the CV and
  /// notes, the job description, the question).
  static List<String> unsupported(String answer, {required String known}) {
    final knownLower = known.toLowerCase();
    final knownNumbers = numbers(known).toSet();
    return [
      for (final c in claims(answer, question: known))
        if (!isSupported(c, knownNumbers, knownLower)) c,
    ];
  }

  /// Claim-like figures in [answer]: numbers with their unit, and results
  /// stated in words ("within an hour"). Anything repeated from [question]
  /// is not a claim ("first 90 days").
  static Set<String> claims(String answer, {String question = ''}) => {
    ...numbers(answer),
    ...wordDurations(answer),
    ...absolutes(answer),
  }..removeAll({
    ...numbers(question),
    ...wordDurations(question),
    ...absolutes(question),
  });

  /// Outcomes stated without a digit ("cut incidents to zero", "error-free",
  /// "doubled"), as invented as a made-up percentage.
  static Iterable<String> absolutes(String text) => RegExp(
    r'\b(?:to zero|by half|in half|halved|doubled|tripled|quadrupled|'
    'error-free|never (?:missed|made)|zero (?:errors|incidents|mistakes|'
    r'misses|defects|returns))\b',
    caseSensitive: false,
  ).allMatches(text).map((m) => m.group(0)!.toLowerCase());

  /// Whether the materials state [claim], in digits or words ("in six
  /// months" matches "in 6 months").
  static bool isSupported(
    String claim,
    Set<String> knownNumbers,
    String knownLower,
  ) {
    if (knownNumbers.contains(claim) || knownLower.contains(claim)) {
      return true;
    }
    final asDigits = claim.replaceAllMapped(
      RegExp(r'\b(one|two|three|four|five|six|seven|eight|nine|ten|twelve)\b'),
      (m) => _words[m.group(1)]!,
    );
    return asDigits != claim && knownLower.contains(asDigits);
  }

  /// Results stated in words ("within an hour", "in two weeks"), which the
  /// digit check misses.
  static Iterable<String> wordDurations(String text) => RegExp(
    r'\b(?:within|in|under|after) (?:an?|one|two|three|four|five|six|seven|'
    'eight|nine|ten|twelve|a few|a couple of) '
    r'(?:minutes?|hours?|days?|weeks?|months?)\b',
    caseSensitive: false,
  ).allMatches(text).map((m) => m.group(0)!.toLowerCase());

  /// Numbers with their unit, normalised ("40 %" -> "40%"), ignoring years
  /// and single digits, which are rarely claims.
  static Iterable<String> numbers(String text) sync* {
    for (final m in RegExp(
      r'(?<![A-Za-z])(\$?\d[\d,.]*)\s?(%|percent|(?:ms|k|m|x)(?![A-Za-z]))?',
      caseSensitive: false,
    ).allMatches(text)) {
      final raw = m.group(1)!.replaceAll(RegExp(r'[.,]$'), '');
      final digits = raw.replaceAll(RegExp(r'[^\d]'), '');
      if (digits.length < 2) continue;
      final value = int.tryParse(digits) ?? 0;
      if (raw == digits && value >= 1950 && value <= 2100) continue;
      final unit = switch (m.group(2)?.toLowerCase()) {
        'percent' => '%',
        final u? => u,
        null => '',
      };
      yield '$raw$unit'.replaceAll(',', '');
    }
  }
}

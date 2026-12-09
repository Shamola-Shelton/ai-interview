/// What the user may do today: premium, or the free practice time left.
class Entitlement {
  const new({
    required this.premium,
    required this.freeSeconds,
    required this.freeSecondsLeft,
    this.premiumUntil,
    this.productId,
  });

  factory fromJson(Map<String, dynamic> json) => Entitlement(
    premium: json['premium'] == true,
    freeSeconds: (json['freeSeconds'] as num?)?.toInt() ?? 300,
    freeSecondsLeft: (json['freeSecondsLeft'] as num?)?.toInt() ?? 0,
    premiumUntil: switch (json['premiumUntil']) {
      final num ms => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
      _ => null,
    },
    productId: json['productId'] as String?,
  );

  final bool premium;

  /// The daily free allowance and what is left of it today.
  final int freeSeconds;
  final int freeSecondsLeft;

  /// When the paid period ends (premium users).
  final DateTime? premiumUntil;
  final String? productId;

  /// A free user with no time left today.
  bool get exhausted => !premium && freeSecondsLeft <= 0;

  bool get yearly => (productId ?? '').contains('yearly');

  /// The 30-day pass, which does not renew.
  bool get sprint => (productId ?? '').contains('sprint');
}

/// "4:05" for 245 seconds.
String formatClock(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

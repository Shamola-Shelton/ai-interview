import 'dart:math' as math;
import 'dart:typed_data';

/// Synthetic "speech": a loud tone burst stands in for voiced audio.
Float32List tone(double seconds, {double amp = 0.3, double freq = 220}) {
  final n = (seconds * 16000).round();
  return Float32List.fromList([
    for (var i = 0; i < n; i++) amp * math.sin(2 * math.pi * freq * i / 16000),
  ]);
}

Float32List silence(double seconds) => Float32List((seconds * 16000).round());

Float32List concat(List<Float32List> parts) {
  final out = Float32List(parts.fold(0, (s, p) => s + p.length));
  var o = 0;
  for (final p in parts) {
    out.setRange(o, o + p.length, p);
    o += p.length;
  }
  return out;
}

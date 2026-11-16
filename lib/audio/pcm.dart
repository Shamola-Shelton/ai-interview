import 'dart:math' as math;
import 'dart:typed_data';

/// Converts little-endian signed 16-bit PCM bytes to float32 in [-1, 1].
///
/// [carry] holds a dangling odd byte from the previous chunk, since platform
/// streams do not guarantee sample-aligned chunks.
class Pcm16Decoder {
  int? _carry;

  Float32List convert(Uint8List bytes) {
    var data = bytes;
    if (_carry != null) {
      data = Uint8List(bytes.length + 1)
        ..[0] = _carry!
        ..setRange(1, bytes.length + 1, bytes);
      _carry = null;
    }
    final usable = data.length & ~1;
    if (usable != data.length) _carry = data[data.length - 1];
    final view = ByteData.sublistView(data, 0, usable);
    final out = Float32List(usable ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = view.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }
}

/// Linear-interpolation resampler for mono audio.
Float32List resampleLinear(Float32List input, int fromRate, int toRate) {
  if (fromRate == toRate || input.isEmpty) return input;
  final outLength = (input.length * toRate / fromRate).floor();
  final out = Float32List(outLength);
  final step = fromRate / toRate;
  for (var i = 0; i < outLength; i++) {
    final pos = i * step;
    final idx = pos.floor();
    final frac = pos - idx;
    final a = input[idx];
    final b = idx + 1 < input.length ? input[idx + 1] : a;
    out[i] = a + (b - a) * frac;
  }
  return out;
}

/// Root-mean-square level of [samples] in dBFS (−inf → −120).
double rmsDb(Float32List samples, [int start = 0, int? end]) {
  final stop = end ?? samples.length;
  if (stop <= start) return -120;
  var sum = 0.0;
  for (var i = start; i < stop; i++) {
    sum += samples[i] * samples[i];
  }
  final rms = math.sqrt(sum / (stop - start));
  if (rms <= 1e-6) return -120;
  return 20 * math.log(rms) / math.ln10;
}

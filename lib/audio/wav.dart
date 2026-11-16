import 'dart:typed_data';

import 'package:ai_interview/audio/audio_source.dart';
import 'package:ai_interview/audio/pcm.dart';

/// Minimal RIFF/WAVE reader and writer.
abstract final class Wav {
  /// Decodes 16-bit integer or 32-bit float WAV data to mono 16 kHz float32.
  static Float32List decodeTo16kMono(Uint8List bytes) {
    try {
      return _decode(bytes);
      // ignore: avoid_catching_errors, malformed headers surface as RangeError.
    } on RangeError {
      throw const FormatException('WAV file is truncated or corrupt.');
    }
  }

  static Float32List _decode(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    if (bytes.length < 12 ||
        String.fromCharCodes(bytes, 0, 4) != 'RIFF' ||
        String.fromCharCodes(bytes, 8, 12) != 'WAVE') {
      throw const FormatException('Not a WAV file.');
    }
    int? format;
    int? channels;
    int? rate;
    int? bits;
    int? dataStart;
    int? dataLength;
    var offset = 12;
    while (offset + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes, offset, offset + 4);
      final size = data.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ') {
        format = data.getUint16(body, Endian.little);
        channels = data.getUint16(body + 2, Endian.little);
        rate = data.getUint32(body + 4, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
        if (format == 0xFFFE && size >= 26) {
          // WAVE_FORMAT_EXTENSIBLE: real format is in the sub-format GUID.
          format = data.getUint16(body + 24, Endian.little);
        }
      } else if (id == 'data') {
        dataStart = body;
        dataLength = size.clamp(0, bytes.length - body);
        break;
      }
      offset = body + size + (size.isOdd ? 1 : 0);
    }
    if (format == null || channels == null || rate == null || bits == null) {
      throw const FormatException('WAV has no fmt chunk.');
    }
    if (dataStart == null || dataLength == null) {
      throw const FormatException('WAV has no data chunk.');
    }
    final int bytesPerSample;
    final double Function(int) read;
    if (format == 1 && bits == 16) {
      bytesPerSample = 2;
      read = (o) => data.getInt16(o, Endian.little) / 32768.0;
    } else if (format == 3 && bits == 32) {
      bytesPerSample = 4;
      read = (o) => data.getFloat32(o, Endian.little);
    } else {
      throw FormatException(
        'Unsupported WAV encoding (format $format, $bits-bit). '
        'Use 16-bit PCM or 32-bit float.',
      );
    }
    final frames = dataLength ~/ (bytesPerSample * channels);
    final mono = Float32List(frames);
    for (var f = 0; f < frames; f++) {
      var sum = 0.0;
      for (var c = 0; c < channels; c++) {
        sum += read(dataStart + (f * channels + c) * bytesPerSample);
      }
      mono[f] = sum / channels;
    }
    return resampleLinear(mono, rate, AudioSource.sampleRate);
  }

  /// Encodes mono float32 samples as 16-bit PCM WAV.
  static Uint8List encodePcm16(Float32List samples, {int sampleRate = 16000}) {
    final dataBytes = samples.length * 2;
    final out = ByteData(44 + dataBytes);
    void ascii(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        out.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    out.setUint32(4, 36 + dataBytes, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    out
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(28, sampleRate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    ascii(36, 'data');
    out.setUint32(40, dataBytes, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
      out.setInt16(44 + i * 2, v, Endian.little);
    }
    return out.buffer.asUint8List();
  }
}

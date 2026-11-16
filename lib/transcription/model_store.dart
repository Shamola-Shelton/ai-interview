import 'dart:async';
import 'dart:io';

import 'package:ai_interview/transcription/speech_models.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class ModelProgress {
  const ModelProgress(this.received, this.total);
  final int received;
  final int total;
  double get fraction => total == 0 ? 0 : (received / total).clamp(0, 1);
}

/// Downloads and locates on-device speech models. Every file is verified
/// against its pinned SHA-256 before it is installed; a mismatch is deleted
/// and reported, never used.
class ModelStore {
  ModelStore({http.Client? client, this._root})
    : _client = client ?? http.Client();

  final http.Client _client;
  final Directory? _root;

  Future<Directory> _modelDir(SpeechModel model) async {
    final base =
        _root ??
        Directory('${(await getApplicationSupportDirectory()).path}/speech');
    final dir = Directory('${base.path}/${model.id}');
    await dir.create(recursive: true);
    return dir;
  }

  File _marker(Directory dir) => File('${dir.path}/.verified');

  /// True if every file was downloaded and verified for this exact model
  /// version.
  Future<bool> isInstalled(SpeechModel model) async {
    final dir = await _modelDir(model);
    final marker = _marker(dir);
    if (!await marker.exists()) return false;
    if (await marker.readAsString() != model.fingerprint) return false;
    for (final f in model.files) {
      if (!await File('${dir.path}/${f.name}').exists()) return false;
    }
    return true;
  }

  Future<SpeechModelPaths?> pathsOf(SpeechModel model) async {
    if (!await isInstalled(model)) return null;
    final dir = (await _modelDir(model)).path;
    return SpeechModelPaths(
      encoder: '$dir/${model.encoder.name}',
      decoder: '$dir/${model.decoder.name}',
      joiner: '$dir/${model.joiner.name}',
      tokens: '$dir/${model.tokens.name}',
    );
  }

  /// Downloads (skipping files that are already present and valid).
  /// Throws [FormatException] on a checksum mismatch.
  Stream<ModelProgress> download(SpeechModel model) async* {
    final dir = await _modelDir(model);
    final marker = _marker(dir);
    if (await marker.exists()) await marker.delete();
    var done = 0;
    final total = model.totalBytes;
    yield ModelProgress(0, total);
    for (final file in model.files) {
      final target = File('${dir.path}/${file.name}');
      if (await target.exists() && await _sha256(target) == file.sha256) {
        done += file.bytes;
        yield ModelProgress(done, total);
        continue;
      }
      final part = File('${target.path}.part');
      final sink = part.openWrite();
      var fileBytes = 0;
      try {
        final response = await _client.send(
          http.Request('GET', Uri.parse(file.url)),
        );
        if (response.statusCode != 200) {
          throw HttpException(
            'Download failed (HTTP ${response.statusCode}) for ${file.name}',
          );
        }
        var lastYield = 0;
        await for (final chunk in response.stream) {
          sink.add(chunk);
          fileBytes += chunk.length;
          if (fileBytes - lastYield > 512 * 1024) {
            lastYield = fileBytes;
            yield ModelProgress(done + fileBytes, total);
          }
        }
        await sink.close();
      } on Object {
        await sink.close();
        if (await part.exists()) await part.delete();
        rethrow;
      }
      final actual = await _sha256(part);
      if (actual != file.sha256) {
        await part.delete();
        throw FormatException(
          'Checksum mismatch for ${file.name}: expected ${file.sha256}, '
          'got $actual. The file was discarded.',
        );
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      done += file.bytes;
      yield ModelProgress(done, total);
    }
    await marker.writeAsString(model.fingerprint);
  }

  /// Returns the installed paths, downloading first if needed.
  Future<SpeechModelPaths> ensure(
    SpeechModel model, {
    void Function(ModelProgress)? onProgress,
  }) async {
    final existing = await pathsOf(model);
    if (existing != null) return existing;
    await download(model).forEach((p) => onProgress?.call(p));
    final paths = await pathsOf(model);
    if (paths == null) {
      throw StateError('Model ${model.id} missing after download');
    }
    return paths;
  }

  Future<void> delete(SpeechModel model) async {
    final dir = await _modelDir(model);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<String> _sha256(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();
}

String formatBytes(int bytes) {
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(0)} MB';
  if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).toStringAsFixed(0)} KB';
  return '$bytes B';
}

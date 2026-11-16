import 'dart:convert';
import 'dart:io';

import 'package:ai_interview/transcription/model_store.dart';
import 'package:ai_interview/transcription/speech_models.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String sha(List<int> bytes) => sha256.convert(bytes).toString();

SpeechModelFile file(String name, List<int> bytes, {String? shaOverride}) =>
    SpeechModelFile(
      name: name,
      url: 'https://models.test/$name',
      sha256: shaOverride ?? sha(bytes),
      bytes: bytes.length,
    );

void main() {
  late Directory tmp;
  final encoder = utf8.encode('e' * 3000);
  final decoder = utf8.encode('d' * 100);
  final joiner = utf8.encode('j' * 50);
  final tokens = utf8.encode('tok');

  SpeechModel model({String? badEncoderSha}) => SpeechModel(
    id: 'test',
    label: 'Test',
    description: 'Test model',
    encoder: file('encoder.onnx', encoder, shaOverride: badEncoderSha),
    decoder: file('decoder.onnx', decoder),
    joiner: file('joiner.onnx', joiner),
    tokens: file('tokens.txt', tokens),
  );

  final bodies = {
    '/encoder.onnx': encoder,
    '/decoder.onnx': decoder,
    '/joiner.onnx': joiner,
    '/tokens.txt': tokens,
  };

  MockClient server({List<String>? log, int status = 200}) =>
      MockClient.streaming((req, _) async {
        log?.add(req.url.path);
        final body = bodies[req.url.path];
        if (body == null || status != 200) {
          return http.StreamedResponse(const Stream.empty(), 404);
        }
        return http.StreamedResponse(Stream.value(body), 200);
      });

  setUp(() => tmp = Directory.systemTemp.createTempSync('model_store_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('downloads, verifies and installs every file', () async {
    final store = ModelStore(client: server(), root: tmp);
    expect(await store.isInstalled(model()), isFalse);
    expect(await store.pathsOf(model()), isNull);

    final progress = await store.download(model()).toList();
    expect(progress.first.fraction, 0);
    expect(progress.last.fraction, 1);
    expect(progress.last.total, model().totalBytes);

    expect(await store.isInstalled(model()), isTrue);
    final paths = (await store.pathsOf(model()))!;
    expect(File(paths.encoder).readAsBytesSync(), encoder);
    expect(File(paths.tokens).readAsBytesSync(), tokens);
    expect(
      tmp.listSync(recursive: true).where((f) => f.path.endsWith('.part')),
      isEmpty,
    );
  });

  test('a checksum mismatch is rejected and nothing is installed', () async {
    final store = ModelStore(client: server(), root: tmp);
    final bad = model(badEncoderSha: 'f' * 64);
    await expectLater(
      store.download(bad).toList(),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Checksum mismatch'),
        ),
      ),
    );
    expect(await store.isInstalled(bad), isFalse);
    expect(
      File('${tmp.path}/test/encoder.onnx').existsSync(),
      isFalse,
      reason: 'the corrupt file must not be left in place',
    );
    expect(File('${tmp.path}/test/encoder.onnx.part').existsSync(), isFalse);
  });

  test('an HTTP error is reported and leaves no partial file', () async {
    final store = ModelStore(client: server(status: 404), root: tmp);
    await expectLater(
      store.download(model()).toList(),
      throwsA(isA<HttpException>()),
    );
    expect(await store.isInstalled(model()), isFalse);
  });

  test('already-downloaded valid files are not fetched again', () async {
    final log = <String>[];
    final store = ModelStore(
      client: server(log: log),
      root: tmp,
    );
    await store.download(model()).toList();
    expect(log, hasLength(4));
    log.clear();
    // Simulate an interrupted install: marker gone, files still there.
    File('${tmp.path}/test/.verified').deleteSync();
    await store.download(model()).toList();
    expect(log, isEmpty);
    expect(await store.isInstalled(model()), isTrue);
  });

  test('a corrupted existing file is re-downloaded', () async {
    final log = <String>[];
    final store = ModelStore(
      client: server(log: log),
      root: tmp,
    );
    await store.download(model()).toList();
    log.clear();
    File('${tmp.path}/test/decoder.onnx').writeAsStringSync('garbage');
    await store.download(model()).toList();
    expect(log, ['/decoder.onnx']);
    expect(File('${tmp.path}/test/decoder.onnx').readAsBytesSync(), decoder);
  });

  test('ensure downloads once and then reuses the install', () async {
    final log = <String>[];
    final store = ModelStore(
      client: server(log: log),
      root: tmp,
    );
    final seen = <double>[];
    await store.ensure(model(), onProgress: (p) => seen.add(p.fraction));
    expect(seen.last, 1);
    log.clear();
    await store.ensure(model());
    expect(log, isEmpty);
  });

  test('delete removes the model', () async {
    final store = ModelStore(client: server(), root: tmp);
    await store.download(model()).toList();
    await store.delete(model());
    expect(await store.isInstalled(model()), isFalse);
  });

  test('a changed model version invalidates an old install', () async {
    final store = ModelStore(client: server(), root: tmp);
    await store.download(model()).toList();
    final newer = SpeechModel(
      id: 'test',
      label: 'Test',
      description: 'v2',
      encoder: file('encoder.onnx', utf8.encode('different')),
      decoder: file('decoder.onnx', decoder),
      joiner: file('joiner.onnx', joiner),
      tokens: file('tokens.txt', tokens),
    );
    expect(await store.isInstalled(newer), isFalse);
  });

  group('pinned catalog', () {
    test('every file has a 64-char SHA-256, a pinned HTTPS URL and a size', () {
      for (final m in speechModels) {
        for (final f in m.files) {
          expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')), reason: f.name);
          expect(f.url, startsWith('https://huggingface.co/'));
          expect(
            f.url,
            matches(RegExp('/resolve/[0-9a-f]{40}/')),
            reason: 'pinned to a commit, not a moving branch',
          );
          expect(f.bytes, greaterThan(0));
        }
      }
    });

    test(
      'model ids are unique and unknown ids fall back to the fast model',
      () {
        expect(
          speechModels.map((m) => m.id).toSet(),
          hasLength(speechModels.length),
        );
        expect(speechModelById('nope').id, fastSpeechModel.id);
        expect(speechModelById('accurate').id, accurateSpeechModel.id);
      },
    );

    test('fingerprints differ between models', () {
      expect(
        fastSpeechModel.fingerprint,
        isNot(accurateSpeechModel.fingerprint),
      );
    });
  });
}

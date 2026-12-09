import 'dart:convert';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/llm/backend_llm_client.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/sse_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String sse(String content, {String? finish}) =>
    'data: ${jsonEncode({
      'choices': [
        {
          'delta': {'content': content},
          'finish_reason': finish,
        },
      ],
    })}\n\n';

const request = LlmRequest(
  cachedPrefix: 'PREFIX',
  userTurn: 'TURN',
  maxOutputTokens: 300,
);

MemorySecretStore secrets() => MemorySecretStore();

BackendLlmClient client(
  MockClient mock, {
  MemorySecretStore? store,
  void Function(String)? onFallback,
}) => BackendLlmClient(
  baseUrl: 'https://api.test',
  auth: DeviceAuth(
    baseUrl: 'https://api.test',
    store: store ?? secrets(),
    httpClient: mock,
  ),
  httpClient: mock,
  onFallback: onFallback,
);

/// Answers /v1/register with a fresh token, and /v1/chat with [chat].
MockClient backend(
  Future<http.StreamedResponse> Function(http.BaseRequest req, String body)
  chat, {
  List<String>? registrations,
}) {
  var count = 0;
  return MockClient.streaming((req, bodyStream) async {
    final body = await bodyStream.bytesToString();
    if (req.url.path == '/v1/register') {
      registrations?.add(body);
      count++;
      return streamed(jsonEncode({'token': 'tok$count'}), 200);
    }
    return chat(req, body);
  });
}

http.StreamedResponse streamed(
  String body,
  int status, [
  Map<String, String>? h,
]) => http.StreamedResponse(
  Stream.value(utf8.encode(body)),
  status,
  headers: h ?? {},
);

void main() {
  group('SSE parser', () {
    test('parses deltas, ignores reasoning, stops at [DONE]', () async {
      final input = Stream.fromIterable([
        sse('Hel'),
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'reasoning': 'thinking'},
            },
          ],
        })}\n\n',
        sse('lo'),
        'data: [DONE]\n\n',
        sse('ignored'),
      ]);
      final out = await parseChatSse(input).map((d) => d.content).join();
      expect(out, 'Hello');
    });

    test('handles events split across chunks and CRLF', () async {
      final whole = sse('split') + sse('ok');
      final chunks = [
        for (var i = 0; i < whole.length; i += 7)
          whole
              .substring(i, (i + 7).clamp(0, whole.length))
              .replaceAll('\n', '\r\n'),
      ];
      final out = await parseChatSse(Stream.fromIterable(chunks))
          .map((d) => d.content)
          .join();
      expect(out, 'splitok');
    });

    test('skips comments and malformed JSON', () async {
      final out = await parseChatSse(
        Stream.fromIterable([': keepalive\n', 'data: {oops\n', sse('fine')]),
      ).map((d) => d.content).join();
      expect(out, 'fine');
    });

    test('error events throw', () {
      expect(
        parseChatSse(Stream.value('data: {"error":{"message":"bad"}}\n'))
            .toList(),
        throwsA(isA<SseErrorEvent>()),
      );
    });
  });

  group('BackendLlmClient', () {
    test('registers once, then streams with the token', () async {
      final registrations = <String>[];
      late Map<String, dynamic> body;
      late http.BaseRequest sent;
      final mock = backend((req, b) async {
        sent = req;
        body = jsonDecode(b) as Map<String, dynamic>;
        return streamed(sse('A') + sse('B') + 'data: [DONE]\n\n', 200);
      }, registrations: registrations);
      final store = secrets();
      final c = client(mock, store: store);
      expect(await c.stream(request).join(), 'AB');
      expect(await c.stream(request).join(), 'AB');
      expect(registrations, hasLength(1));
      final installId =
          (jsonDecode(registrations.single) as Map)['installId'] as String;
      expect(installId, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(store.values[DeviceAuth.installIdKey], installId);
      expect(sent.headers['Authorization'], 'Bearer tok1');
      expect(sent.url.path, '/v1/chat');
      expect(body, {
        'system': 'PREFIX',
        'user': 'TURN',
        'maxOutputTokens': 300,
        'reasoningEffort': 'low',
        'tier': 'fast',
      });
    });

    test('401 re-registers once and retries', () async {
      final registrations = <String>[];
      final tokens = <String?>[];
      final mock = backend((req, _) async {
        tokens.add(req.headers['Authorization']);
        return tokens.length == 1
            ? streamed('{"error":{"kind":"unauthorized"}}', 401)
            : streamed(sse('ok'), 200);
      }, registrations: registrations);
      expect(await client(mock).stream(request).join(), 'ok');
      expect(tokens, ['Bearer tok1', 'Bearer tok2']);
      expect(registrations, hasLength(2));
    });

    test('daily quota maps to a quota error with the reset time', () async {
      final mock = backend(
        (_, _) async => streamed(
          '{"error":{"kind":"quota","message":"limit"}}',
          429,
          {'retry-after': '3600'},
        ),
      );
      await expectLater(
        client(mock).stream(request).toList(),
        throwsA(
          isA<LlmException>()
              .having((e) => e.kind, 'kind', LlmErrorKind.quota)
              .having((e) => e.userMessage, 'msg', contains('1 h')),
        ),
      );
    });

    test('busy maps to rateLimited with retry-after', () async {
      final mock = backend(
        (_, _) async => streamed(
          '{"error":{"kind":"rateLimited"}}',
          429,
          {'retry-after': '2.5'},
        ),
      );
      await expectLater(
        client(mock).stream(request).toList(),
        throwsA(
          isA<LlmException>()
              .having((e) => e.kind, 'kind', LlmErrorKind.rateLimited)
              .having(
                (e) => e.retryAfter,
                'retryAfter',
                const Duration(milliseconds: 2500),
              ),
        ),
      );
    });

    test('fallback header is reported', () async {
      String? model;
      final mock = backend(
        (_, _) async => streamed(sse('ok'), 200, {
          'x-model': 'openai/gpt-oss-120b',
          'x-fallback': '1',
        }),
      );
      await client(mock, onFallback: (m) => model = m).stream(request).join();
      expect(model, 'openai/gpt-oss-120b');
    });

    test('finish_reason length appends a cut-off notice', () async {
      final mock = backend(
        (_, _) async => streamed(sse('abc', finish: 'length'), 200),
      );
      final out = await client(mock).stream(request).join();
      expect(out, endsWith(BackendLlmClient.lengthCutNotice));
    });

    test('no backend URL is a clear error, with no request', () async {
      var called = false;
      final mock = MockClient((_) async {
        called = true;
        return http.Response('', 200);
      });
      final c = BackendLlmClient(
        baseUrl: '',
        auth: DeviceAuth(baseUrl: '', store: secrets(), httpClient: mock),
        httpClient: mock,
      );
      await expectLater(
        c.stream(request).toList(),
        throwsA(
          isA<LlmException>().having(
            (e) => e.kind,
            'kind',
            LlmErrorKind.notConfigured,
          ),
        ),
      );
      expect(called, isFalse);
    });

    test('mid-stream error event becomes a server error', () async {
      final mock = backend(
        (_, _) async =>
            streamed('${sse('a')}data: {"error":{"message":"drop"}}\n\n', 200),
      );
      await expectLater(
        client(mock).stream(request).toList(),
        throwsA(
          isA<LlmException>().having(
            (e) => e.kind,
            'kind',
            LlmErrorKind.server,
          ),
        ),
      );
    });

    test('a failure before any text is retried once', () async {
      var chats = 0;
      final mock = backend((_, _) async {
        chats++;
        if (chats == 1) throw http.ClientException('Connection closed');
        return streamed(sse('ok'), 200);
      });
      expect(await client(mock).stream(request).join(), 'ok');
      expect(chats, 2);
    });

    test('it gives up after one retry, and never retries after text', () async {
      var chats = 0;
      final dead = backend((_, _) async {
        chats++;
        throw http.ClientException('down');
      });
      await expectLater(
        client(dead).stream(request).toList(),
        throwsA(
          isA<LlmException>().having(
            (e) => e.kind,
            'kind',
            LlmErrorKind.network,
          ),
        ),
      );
      expect(chats, 2);

      var calls = 0;
      final midway = backend((_, _) async {
        calls++;
        return streamed('${sse('a')}data: {"error":{"message":"drop"}}\n\n', 200);
      });
      await expectLater(
        client(midway).stream(request).toList(),
        throwsA(isA<LlmException>()),
      );
      expect(calls, 1, reason: 'text had already reached the screen');
    });

    test('tidyLengthCut drops the notice and the unfinished sentence', () {
      expect(tidyLengthCut('All good.'), 'All good.');
      expect(
        tidyLengthCut('I led the migration. Then we mov$llmLengthCutNotice'),
        'I led the migration.',
      );
      expect(tidyLengthCut('Done here.$llmLengthCutNotice'), 'Done here.');
      expect(
        tidyLengthCut('No boundary yet$llmLengthCutNotice'),
        'No boundary yet…',
      );
    });
  });

  test('LlmException user messages are readable', () {
    for (final k in LlmErrorKind.values) {
      expect(LlmException(k, 'x').userMessage, isNotEmpty);
    }
  });
}

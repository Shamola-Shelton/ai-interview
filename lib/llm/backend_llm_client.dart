import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/sse_parser.dart';
import 'package:http/http.dart' as http;

/// Streams answers from the app's backend (backend/ in this repo). The
/// backend holds the Gemini and Groq keys, picks the model, falls back when
/// one is busy, and returns OpenAI-format chunks. No key is on the phone.
class BackendLlmClient implements LlmClient {
  new({
    required this.baseUrl,
    required this.auth,
    http.Client? httpClient,
    this.onFallback,
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final DeviceAuth auth;
  final void Function(String model)? onFallback;
  final http.Client _http;

  static const lengthCutNotice = llmLengthCutNotice;

  /// Pause before the one automatic retry.
  static const retryDelay = Duration(milliseconds: 600);

  @override
  Stream<String> stream(LlmRequest request) async* {
    // A network blip or a server hiccup before any text arrived is retried
    // once, so the user does not have to tap Retry for a one-off drop.
    var emitted = false;
    for (var attempt = 0; ; attempt++) {
      try {
        await for (final text in _once(request)) {
          emitted = true;
          yield text;
        }
        return;
      } on LlmException catch (e) {
        final transient =
            e.kind == LlmErrorKind.network || e.kind == LlmErrorKind.server;
        if (emitted || !transient || attempt >= 1) rethrow;
        await Future<void>.delayed(retryDelay);
      }
    }
  }

  Stream<String> _once(LlmRequest request) async* {
    if (baseUrl.isEmpty) {
      throw const LlmException(
        LlmErrorKind.notConfigured,
        'BACKEND_URL was not set at build time',
      );
    }
    var res = await _send(request, await auth.token());
    if (res.statusCode == 401) {
      // Token expired or the server secret rotated: register again, once.
      await res.stream.drain<void>();
      await auth.invalidate();
      res = await _send(request, await auth.token());
    }
    if (res.statusCode != 200) {
      throw backendError(
        res.statusCode,
        await res.stream.bytesToString(),
        res.headers['retry-after'],
      );
    }
    if (res.headers['x-fallback'] == '1') {
      onFallback?.call(res.headers['x-model'] ?? 'backup model');
    }

    var cut = false;
    try {
      await for (final delta in parseChatSse(
        res.stream.transform(utf8.decoder),
      )) {
        if (delta.content.isNotEmpty) yield delta.content;
        if (delta.finishReason == 'length') cut = true;
      }
    } on SseErrorEvent catch (e) {
      throw LlmException(LlmErrorKind.server, e.message);
    } on SocketException catch (e) {
      throw LlmException(LlmErrorKind.network, e.message);
    } on http.ClientException catch (e) {
      throw LlmException(LlmErrorKind.network, e.message);
    }
    if (cut) yield lengthCutNotice;
  }

  Future<http.StreamedResponse> _send(LlmRequest request, String token) async {
    final req = http.Request('POST', Uri.parse('$baseUrl/v1/chat'))
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
      })
      ..body = jsonEncode(body(request));
    try {
      // The backend may try up to four models before the first byte.
      return await _http.send(req).timeout(const Duration(seconds: 60));
    } on TimeoutException {
      throw const LlmException(LlmErrorKind.network, 'Timed out');
    } on SocketException catch (e) {
      throw LlmException(LlmErrorKind.network, e.message);
    } on http.ClientException catch (e) {
      throw LlmException(LlmErrorKind.network, e.message);
    }
  }

  static Map<String, Object?> body(LlmRequest request) => {
    'system': request.cachedPrefix,
    'user': request.userTurn,
    'maxOutputTokens': request.maxOutputTokens,
    'reasoningEffort': request.reasoningEffort.name,
    'tier': request.tier.name,
  };
}

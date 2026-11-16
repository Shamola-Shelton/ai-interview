import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ai_interview/llm/llm_client.dart';
import 'package:http/http.dart' as http;

/// The backend's base URL, set at build time:
///   flutter build apk --dart-define=BACKEND_URL=https://WORKER.workers.dev
const backendUrlFromBuild = String.fromEnvironment('BACKEND_URL');

/// Small key/value store for the install id and token.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// In-memory store for tests and the eval tool.
class MemorySecretStore implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Anonymous identity for this install. No account or personal data: a
/// random id is registered once with the backend in exchange for a signed
/// token, which the backend uses for per-install daily limits.
class DeviceAuth {
  new({required this.baseUrl, required this.store, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final String baseUrl;
  final SecretStore store;
  final http.Client _http;

  static const installIdKey = 'install_id';
  static const tokenKey = 'install_token';

  Future<String>? _pending;

  /// A valid token, registering this install first if needed.
  Future<String> token() async {
    final saved = await store.read(tokenKey);
    if (saved != null && saved.isNotEmpty) return saved;
    // Share one registration between concurrent callers.
    return _pending ??= _register().whenComplete(() => _pending = null);
  }

  /// Drops the saved token (after a 401) so the next call registers again.
  Future<void> invalidate() => store.delete(tokenKey);

  Future<String> _installId() async {
    final saved = await store.read(installIdKey);
    if (saved != null && saved.isNotEmpty) return saved;
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await store.write(installIdKey, id);
    return id;
  }

  Future<String> _register() async {
    final http.Response res;
    try {
      res = await _http
          .post(
            Uri.parse('$baseUrl/v1/register'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'installId': await _installId()}),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const LlmException(LlmErrorKind.network, 'Timed out');
    } on SocketException catch (e) {
      throw LlmException(LlmErrorKind.network, e.message);
    } on http.ClientException catch (e) {
      throw LlmException(LlmErrorKind.network, e.message);
    }
    if (res.statusCode != 200) {
      throw backendError(res.statusCode, res.body, res.headers['retry-after']);
    }
    final token = (jsonDecode(res.body) as Map<String, dynamic>)['token'];
    if (token is! String || token.isEmpty) {
      throw const LlmException(LlmErrorKind.server, 'No token in response');
    }
    await store.write(tokenKey, token);
    return token;
  }
}

/// Maps a backend error response (`{"error":{"kind","message"}}`) to an
/// [LlmException].
LlmException backendError(int status, String body, String? retryAfter) {
  var kind = '';
  var message = body;
  try {
    final json = jsonDecode(body);
    if (json is Map<String, dynamic> && json['error'] is Map) {
      final error = json['error'] as Map;
      kind = error['kind']?.toString() ?? '';
      message = error['message']?.toString() ?? body;
    }
  } on FormatException {
    // Keep the raw body.
  }
  final wait = switch (double.tryParse(retryAfter ?? '')) {
    final s? => Duration(milliseconds: (s * 1000).round()),
    null => null,
  };
  final errorKind = switch (kind) {
    'quota' => LlmErrorKind.quota,
    'paywall' => LlmErrorKind.paywall,
    'rateLimited' => LlmErrorKind.rateLimited,
    'unauthorized' => LlmErrorKind.unauthorized,
    'network' => LlmErrorKind.network,
    'badRequest' => LlmErrorKind.badRequest,
    'server' => LlmErrorKind.server,
    _ => switch (status) {
      401 || 403 => LlmErrorKind.unauthorized,
      402 => LlmErrorKind.paywall,
      429 => LlmErrorKind.rateLimited,
      >= 500 => LlmErrorKind.server,
      _ => LlmErrorKind.badRequest,
    },
  };
  return LlmException(errorKind, message, retryAfter: wait);
}

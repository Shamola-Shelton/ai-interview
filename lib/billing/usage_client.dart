import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:http/http.dart' as http;

/// Practice time and purchases, as kept by the backend. The backend is the
/// authority: it decides how much free time is left and whether a purchase
/// is real, so the app cannot be edited to get around the daily limit.
abstract interface class UsageClient {
  /// Opens a practice session (the first heartbeat).
  Future<Entitlement> start();

  /// Heartbeat while a practice screen is open in the foreground.
  Future<Entitlement> beat();

  /// Reads the status without charging time.
  Future<Entitlement> status();

  /// Tells the backend about a Google Play purchase so it can verify it.
  ///
  /// [store] is `google` (a Google Play purchase token) or `apple` (an App
  /// Store transaction id).
  Future<Entitlement> verifyPurchase({
    required String productId,
    required String purchaseToken,
    String store = 'google',
  });

  /// Redeems an access code from a coach, bootcamp or university, which
  /// unlocks Premium for a set time.
  Future<Entitlement> redeem(String code);
}

class BackendUsageClient implements UsageClient {
  new({required this.auth, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final DeviceAuth auth;
  final http.Client _http;

  @override
  Future<Entitlement> start() => _post('/v1/session/start');

  @override
  Future<Entitlement> beat() => _post('/v1/session/beat');

  @override
  Future<Entitlement> status() => _post('/v1/entitlement');

  @override
  Future<Entitlement> verifyPurchase({
    required String productId,
    required String purchaseToken,
    String store = 'google',
  }) => _post('/v1/purchase/verify', {
    'productId': productId,
    'purchaseToken': purchaseToken,
    'store': store,
  });

  @override
  Future<Entitlement> redeem(String code) =>
      _post('/v1/redeem', {'code': code.trim()});

  Future<Entitlement> _post(String path, [Map<String, Object?>? extra]) async {
    final body = jsonEncode({
      'tzOffsetMin': DateTime.now().timeZoneOffset.inMinutes,
      ...?extra,
    });
    var res = await _send(path, body, await auth.token());
    if (res.statusCode == 401) {
      // Token expired or the server secret rotated: register again, once.
      await auth.invalidate();
      res = await _send(path, body, await auth.token());
    }
    if (res.statusCode != 200) {
      throw backendError(res.statusCode, res.body, res.headers['retry-after']);
    }
    return Entitlement.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<http.Response> _send(String path, String body, String token) async {
    try {
      return await _http
          .post(
            Uri.parse('${auth.baseUrl}$path'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const LlmException(LlmErrorKind.network, 'Timed out');
    } on SocketException catch (e) {
      throw LlmException(LlmErrorKind.network, e.message);
    } on http.ClientException catch (e) {
      throw LlmException(LlmErrorKind.network, e.message);
    }
  }
}

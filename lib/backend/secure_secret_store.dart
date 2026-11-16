import 'package:ai_interview/backend/device_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keystore-backed [SecretStore] for the app. Kept apart from device_auth.dart
/// so command-line tools can use [DeviceAuth] without Flutter.
class SecureSecretStore implements SecretStore {
  new([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

import 'dart:convert';
import 'dart:io';

import 'package:ai_interview/backend/device_auth.dart';

/// Keeps the install id and token between runs of the command-line tools, so
/// each run reuses one install instead of registering a new one. Not for the
/// app: it stores the values in a plain file under build/.
class FileSecretStore implements SecretStore {
  FileSecretStore([String path = 'build/eval/.tool_install.json'])
    : _file = File(path);

  final File _file;

  Map<String, String> _load() {
    if (!_file.existsSync()) return {};
    try {
      final json = jsonDecode(_file.readAsStringSync());
      return {
        if (json is Map<String, dynamic>)
          for (final e in json.entries) e.key: '${e.value}',
      };
    } on FormatException {
      return {};
    }
  }

  void _save(Map<String, String> values) => _file
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(values));

  @override
  Future<String?> read(String key) async => _load()[key];

  @override
  Future<void> write(String key, String value) async =>
      _save(_load()..[key] = value);

  @override
  Future<void> delete(String key) async => _save(_load()..remove(key));
}

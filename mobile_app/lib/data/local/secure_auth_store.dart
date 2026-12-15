import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/services/server_config_service.dart';

class StoredCredentials {
  final String email;
  final String password;

  const StoredCredentials({required this.email, required this.password});
}

class StoredHcmutCredentials {
  final String username;
  final String password;
  final String? semester;

  const StoredHcmutCredentials({
    required this.username,
    required this.password,
    this.semester,
  });
}

class SecureAuthStore {
  static String get defaultServerUrl =>
      ServerConfigProtocol.compileTimeDefaultUrl.isNotEmpty
          ? ServerConfigProtocol.compileTimeDefaultUrl
          : 'https://bkcal-api.bkcal.workers.dev';

  static const String _keyEmail = 'auth_email';
  static const String _keyPassword = 'auth_password';
  static const String _keyToken = 'auth_token';
  static const String _keyDeviceId = 'device_id';
  static const String _keyCachedUser = 'cached_user_json';
  static const String _keyServerUrl = 'server_url';
  static const String _keyCustomServerOverride = 'custom_server_override';
  static const String _keyPermissionsPrompted = 'permissions_prompted_v1';
  static const String _prefixHcmutCreds = 'hcmut_creds_';
  static const String _prefixMyBkSnapshotHash = 'mybk_snapshot_hash_';

  final FlutterSecureStorage _storage;
  final Uuid _uuid;
  final Map<String, String?> _cache = {};

  SecureAuthStore({FlutterSecureStorage? storage, Uuid? uuid})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            ),
        _uuid = uuid ?? const Uuid();

  Future<String?> _read(String key) async {
    if (_cache.containsKey(key)) {
      return _cache[key];
    }
    final value = await _storage.read(key: key);
    _cache[key] = value;
    return value;
  }

  Future<void> _write(String key, String value) async {
    await _storage.write(key: key, value: value);
    _cache[key] = value;
  }

  Future<void> _delete(String key) async {
    await _storage.delete(key: key);
    _cache[key] = null;
  }

  Future<void> saveSessionBundle({
    required String email,
    String? password,
    required String token,
    required UserSession user,
  }) async {
    await Future.wait([
      _write(_keyEmail, email.trim().toLowerCase()),
      if (password != null && password.isNotEmpty)
        _write(_keyPassword, password)
      else
        _delete(_keyPassword),
      _write(_keyToken, token),
      saveCachedUser(user),
    ]);
  }

  Future<void> saveAuthBundle({
    required String email,
    required String password,
    required String token,
    required UserSession user,
  }) async {
    await saveSessionBundle(
      email: email,
      password: password,
      token: token,
      user: user,
    );
  }

  Future<void> saveCachedUser(UserSession user) async {
    await _write(_keyCachedUser, jsonEncode(user.toJson()));
  }

  Future<StoredCredentials?> getCredentials() async {
    final results = await Future.wait<String?>([
      _read(_keyEmail),
      _read(_keyPassword),
    ]);
    final email = results[0];
    final password = results[1];
    if (email == null ||
        email.trim().isEmpty ||
        password == null ||
        password.isEmpty) {
      return null;
    }
    return StoredCredentials(email: email.trim(), password: password);
  }

  Future<String?> getToken() async {
    final token = await _read(_keyToken);
    if (token == null || token.isEmpty) return null;
    return token;
  }

  Future<UserSession?> getCachedUser() async {
    final raw = await _read(_keyCachedUser);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return UserSession.fromJson(decoded, isOffline: true);
    } catch (_) {
      return null;
    }
  }

  Future<String> getOrCreateDeviceId() async {
    final existing = await _read(_keyDeviceId);
    if (existing != null && existing.trim().isNotEmpty) {
      return existing.trim();
    }
    final generated = _uuid.v4();
    await _write(_keyDeviceId, generated);
    return generated;
  }

  Future<String> getServerUrl() async {
    final url = await _read(_keyServerUrl);
    if (url == null || url.trim().isEmpty) {
      return defaultServerUrl;
    }
    return _normalizeUrl(url);
  }

  Future<void> setServerUrl(String url) async {
    await Future.wait([
      _write(_keyServerUrl, _normalizeUrl(url)),
      _write(_keyCustomServerOverride, 'true'),
    ]);
  }

  Future<bool> hasCustomServerOverride() async {
    return (await _read(_keyCustomServerOverride)) == 'true';
  }

  Future<void> saveAutoServerUrl(String url) async {
    await Future.wait([
      _write(_keyServerUrl, _normalizeUrl(url)),
      _write(_keyCustomServerOverride, 'false'),
    ]);
  }

  Future<void> clearCustomServerOverride() async {
    await Future.wait([
      _delete(_keyCustomServerOverride),
      _delete(_keyServerUrl),
    ]);
  }

  Future<bool> hasPromptedPermissions() async {
    return (await _read(_keyPermissionsPrompted)) == 'true';
  }

  Future<void> markPermissionsPrompted() async {
    await _write(_keyPermissionsPrompted, 'true');
  }

  Future<void> clearCredentialsAndSession() async {
    await Future.wait([
      _delete(_keyEmail),
      _delete(_keyPassword),
      _delete(_keyToken),
      _delete(_keyCachedUser),
    ]);
  }

  String _normEmail(String userEmail) => userEmail.trim().toLowerCase();

  Future<void> saveHcmutCredentials(
    String userEmail, {
    required String username,
    required String password,
    String? semester,
  }) async {
    final norm = _normEmail(userEmail);
    final trimmedSem = semester?.trim();
    final payload = jsonEncode({
      'username': username.trim(),
      'password': password,
      'semester':
          (trimmedSem == null || trimmedSem.isEmpty) ? null : trimmedSem,
    });
    await _write('$_prefixHcmutCreds$norm', payload);
  }

  Future<StoredHcmutCredentials?> getHcmutCredentials(String userEmail) async {
    final norm = _normEmail(userEmail);
    final raw = await _read('$_prefixHcmutCreds$norm');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final username = (decoded['username'] ?? '').toString().trim();
      final password = (decoded['password'] ?? '').toString();
      if (username.isEmpty || password.isEmpty) return null;
      final semRaw = decoded['semester']?.toString().trim();
      return StoredHcmutCredentials(
        username: username,
        password: password,
        semester: (semRaw == null || semRaw.isEmpty) ? null : semRaw,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clearHcmutCredentials(String userEmail) async {
    final norm = _normEmail(userEmail);
    await _delete('$_prefixHcmutCreds$norm');
  }

  Future<String?> getMyBkSnapshotHash(String userEmail) async {
    final norm = _normEmail(userEmail);
    final hash = await _read('$_prefixMyBkSnapshotHash$norm');
    if (hash == null || hash.trim().isEmpty) return null;
    return hash.trim();
  }

  Future<void> saveMyBkSnapshotHash(String userEmail, String hash) async {
    final norm = _normEmail(userEmail);
    await _write('$_prefixMyBkSnapshotHash$norm', hash.trim());
  }

  Future<void> clearMyBkSnapshotHash(String userEmail) async {
    final norm = _normEmail(userEmail);
    await _delete('$_prefixMyBkSnapshotHash$norm');
  }

  String _normalizeUrl(String url) {
    var trimmed = url.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isEmpty) return defaultServerUrl;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    return trimmed;
  }
}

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

  SecureAuthStore({FlutterSecureStorage? storage, Uuid? uuid})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          ),
      _uuid = uuid ?? const Uuid();

  Future<void> saveSessionBundle({
    required String email,
    String? password,
    required String token,
    required UserSession user,
  }) async {
    await _storage.write(key: _keyEmail, value: email.trim().toLowerCase());
    if (password != null && password.isNotEmpty) {
      await _storage.write(key: _keyPassword, value: password);
    } else {
      await _storage.delete(key: _keyPassword);
    }
    await _storage.write(key: _keyToken, value: token);
    await saveCachedUser(user);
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
    await _storage.write(key: _keyCachedUser, value: jsonEncode(user.toJson()));
  }

  Future<StoredCredentials?> getCredentials() async {
    final email = await _storage.read(key: _keyEmail);
    final password = await _storage.read(key: _keyPassword);
    if (email == null ||
        email.trim().isEmpty ||
        password == null ||
        password.isEmpty) {
      return null;
    }
    return StoredCredentials(email: email.trim(), password: password);
  }

  Future<String?> getToken() async {
    final token = await _storage.read(key: _keyToken);
    if (token == null || token.isEmpty) return null;
    return token;
  }

  Future<UserSession?> getCachedUser() async {
    final raw = await _storage.read(key: _keyCachedUser);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return UserSession.fromJson(decoded, isOffline: true);
    } catch (_) {
      return null;
    }
  }

  Future<String> getOrCreateDeviceId() async {
    final existing = await _storage.read(key: _keyDeviceId);
    if (existing != null && existing.trim().isNotEmpty) {
      return existing.trim();
    }
    final generated = _uuid.v4();
    await _storage.write(key: _keyDeviceId, value: generated);
    return generated;
  }

  Future<String> getServerUrl() async {
    final url = await _storage.read(key: _keyServerUrl);
    if (url == null || url.trim().isEmpty) {
      return defaultServerUrl;
    }
    return _normalizeUrl(url);
  }

  Future<void> setServerUrl(String url) async {
    await _storage.write(key: _keyServerUrl, value: _normalizeUrl(url));
    await _storage.write(key: _keyCustomServerOverride, value: 'true');
  }

  Future<bool> hasCustomServerOverride() async {
    return (await _storage.read(key: _keyCustomServerOverride)) == 'true';
  }

  Future<void> saveAutoServerUrl(String url) async {
    await _storage.write(key: _keyServerUrl, value: _normalizeUrl(url));
    await _storage.write(key: _keyCustomServerOverride, value: 'false');
  }

  Future<void> clearCustomServerOverride() async {
    await _storage.delete(key: _keyCustomServerOverride);
    await _storage.delete(key: _keyServerUrl);
  }

  Future<bool> hasPromptedPermissions() async {
    return (await _storage.read(key: _keyPermissionsPrompted)) == 'true';
  }

  Future<void> markPermissionsPrompted() async {
    await _storage.write(key: _keyPermissionsPrompted, value: 'true');
  }

  Future<void> clearCredentialsAndSession() async {
    await _storage.delete(key: _keyEmail);
    await _storage.delete(key: _keyPassword);
    await _storage.delete(key: _keyToken);
    await _storage.delete(key: _keyCachedUser);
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
      'semester': (trimmedSem == null || trimmedSem.isEmpty)
          ? null
          : trimmedSem,
    });
    await _storage.write(key: '$_prefixHcmutCreds$norm', value: payload);
  }

  Future<StoredHcmutCredentials?> getHcmutCredentials(String userEmail) async {
    final norm = _normEmail(userEmail);
    final raw = await _storage.read(key: '$_prefixHcmutCreds$norm');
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
    await _storage.delete(key: '$_prefixHcmutCreds$norm');
  }

  Future<String?> getMyBkSnapshotHash(String userEmail) async {
    final norm = _normEmail(userEmail);
    final hash = await _storage.read(key: '$_prefixMyBkSnapshotHash$norm');
    if (hash == null || hash.trim().isEmpty) return null;
    return hash.trim();
  }

  Future<void> saveMyBkSnapshotHash(String userEmail, String hash) async {
    final norm = _normEmail(userEmail);
    await _storage.write(
      key: '$_prefixMyBkSnapshotHash$norm',
      value: hash.trim(),
    );
  }

  Future<void> clearMyBkSnapshotHash(String userEmail) async {
    final norm = _normEmail(userEmail);
    await _storage.delete(key: '$_prefixMyBkSnapshotHash$norm');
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

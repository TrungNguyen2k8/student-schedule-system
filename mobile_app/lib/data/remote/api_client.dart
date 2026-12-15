import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:student_schedule_app/data/models/passkey_info.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';

class ApiException implements Exception {
  final int? statusCode;
  final String message;
  final bool isNetworkError;

  const ApiException({
    this.statusCode,
    required this.message,
    this.isNetworkError = false,
  });

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() =>
      'ApiException(statusCode: $statusCode, isNetworkError: $isNetworkError, message: $message)';
}

class AuthApiResult {
  final String accessToken;
  final UserSession user;

  const AuthApiResult({required this.accessToken, required this.user});
}

class HcmutLinkApiResult {
  final UserSession user;
  final Map<String, dynamic>? syncResult;

  const HcmutLinkApiResult({required this.user, this.syncResult});
}

class ServerSyncResponse {
  final int scheduleVersion;
  final bool changed;
  final List<ScheduleItem>? schedules;
  final bool mybkChanged;
  final String? mybkError;
  final DateTime? lastSyncAt;

  const ServerSyncResponse({
    required this.scheduleVersion,
    required this.changed,
    this.schedules,
    this.mybkChanged = false,
    this.mybkError,
    this.lastSyncAt,
  });
}

class ApiClient {
  static const Duration defaultTimeout = Duration(seconds: 8);
  static const Duration fastTimeout = Duration(seconds: 4);
  static const Duration healthTimeout = Duration(seconds: 4);
  static const Duration scrapeTimeout = Duration(seconds: 30);

  final http.Client _client;
  String _baseUrl;

  ApiClient({
    http.Client? client,
    String baseUrl = 'https://bkcal-api.bkcal.workers.dev',
  }) : _client = client ?? http.Client(),
       _baseUrl = _stripTrailingSlash(baseUrl);

  String get baseUrl => _baseUrl;

  void setBaseUrl(String url) {
    _baseUrl = _stripTrailingSlash(url);
  }

  static String _stripTrailingSlash(String url) {
    var trimmed = url.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Map<String, String> _headers({String? token}) {
    final map = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'ngrok-skip-browser-warning': 'true',
    };
    if (token != null && token.isNotEmpty) {
      map['Authorization'] = 'Bearer $token';
    }
    return map;
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Future<http.Response> _send(
    Future<http.Response> Function() requestFn, {
    Duration timeout = defaultTimeout,
  }) async {
    try {
      return await requestFn().timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        message: 'Connection timed out',
        isNetworkError: true,
      );
    } on SocketException catch (e) {
      throw ApiException(
        message: 'Network error: ${e.message}',
        isNetworkError: true,
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        message: 'Client network error: ${e.message}',
        isNetworkError: true,
      );
    }
  }

  dynamic _decodeOrThrow(http.Response response) {
    final dynamic body = response.body.isNotEmpty
        ? jsonDecode(response.body)
        : null;
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }
    String detail = 'HTTP ${response.statusCode}';
    if (body is Map<String, dynamic> && body['detail'] != null) {
      detail = body['detail'].toString();
    }
    throw ApiException(
      statusCode: response.statusCode,
      message: detail,
      isNetworkError: false,
    );
  }

  Future<bool> checkHealth() async {
    final res = await _send(
      () => _client.get(_uri('/health'), headers: _headers()),
      timeout: healthTimeout,
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return true;
    }
    throw ApiException(
      statusCode: res.statusCode,
      message: 'Health check failed: HTTP ${res.statusCode}',
      isNetworkError: true,
    );
  }

  AuthApiResult _parseAuthApiResult(
    http.Response response, {
    String? fallbackToken,
  }) {
    final data = _decodeOrThrow(response) as Map<String, dynamic>;
    final parsedToken = (data['access_token'] ?? '').toString();
    final effectiveToken = parsedToken.isNotEmpty
        ? parsedToken
        : (fallbackToken ?? '');
    final user = UserSession.fromJson(
      data['user'] as Map<String, dynamic>,
      token: effectiveToken,
      isOffline: false,
    );
    return AuthApiResult(accessToken: effectiveToken, user: user);
  }

  Future<AuthApiResult> register({
    required String email,
    required String username,
    required String password,
    String? deviceId,
  }) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/register'),
        headers: _headers(),
        body: jsonEncode({
          'email': email.trim(),
          'username': username.trim(),
          'password': password,
          'device_id': deviceId,
        }),
      ),
    );
    return _parseAuthApiResult(res);
  }

  Future<AuthApiResult> login({
    required String identifier,
    required String password,
    String? deviceId,
    Duration? timeout,
  }) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/login'),
        headers: _headers(),
        body: jsonEncode({
          'identifier': identifier.trim(),
          'password': password,
          'device_id': deviceId,
        }),
      ),
      timeout: timeout ?? defaultTimeout,
    );
    return _parseAuthApiResult(res);
  }

  Future<AuthApiResult> hcmutLogin({
    required String email,
    required String fullName,
    String? hcmutUsername,
    String? deviceId,
  }) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/hcmut-login'),
        headers: _headers(),
        body: jsonEncode({
          'email': email.trim(),
          'full_name': fullName.trim(),
          if (hcmutUsername != null && hcmutUsername.trim().isNotEmpty)
            'hcmut_username': hcmutUsername.trim(),
          'device_id': deviceId,
        }),
      ),
    );
    return _parseAuthApiResult(res);
  }

  Future<AuthApiResult> completeGoogleLogin({
    required String pendingToken,
    required String fullName,
    String? deviceId,
  }) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/google/complete'),
        headers: _headers(),
        body: jsonEncode({
          'pending_token': pendingToken,
          'full_name': fullName.trim(),
          'device_id': deviceId,
        }),
      ),
    );
    return _parseAuthApiResult(res);
  }

  Future<AuthApiResult> refreshToken(String token, {Duration? timeout}) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/refresh'),
        headers: _headers(token: token),
      ),
      timeout: timeout ?? defaultTimeout,
    );
    return _parseAuthApiResult(res, fallbackToken: token);
  }

  Future<UserSession> getMe(String token, {Duration? timeout}) async {
    final res = await _send(
      () => _client.get(_uri('/api/auth/me'), headers: _headers(token: token)),
      timeout: timeout ?? defaultTimeout,
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    return UserSession.fromJson(data, token: token, isOffline: false);
  }

  Future<UserSession> updateProfile(
    String token, {
    String? fullName,
    String? avatarUrl,
  }) async {
    final payload = <String, dynamic>{};
    if (fullName != null) {
      payload['full_name'] = fullName.trim();
    }
    if (avatarUrl != null) {
      payload['avatar_url'] = avatarUrl;
    }
    final res = await _send(
      () => _client.patch(
        _uri('/api/auth/profile'),
        headers: _headers(token: token),
        body: jsonEncode(payload),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    return UserSession.fromJson(data, token: token, isOffline: false);
  }

  Future<({String code, int expiresInSeconds})> generateWebLoginCode(
    String token,
  ) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/web-code'),
        headers: _headers(token: token),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    final code = (data['code'] ?? '').toString();
    final expiresIn = (data['expires_in_seconds'] as int?) ?? 180;
    return (code: code, expiresInSeconds: expiresIn);
  }

  Future<AuthApiResult> changePassword(
    String token, {
    required String currentPassword,
    required String newPassword,
  }) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/change-password'),
        headers: _headers(token: token),
        body: jsonEncode({
          'current_password': currentPassword,
          'new_password': newPassword,
        }),
      ),
    );
    return _parseAuthApiResult(res, fallbackToken: token);
  }

  Future<HcmutLinkApiResult> linkHcmutCredentials(
    String token, {
    required String hcmutUsername,
    required String hcmutPassword,
    String? hcmutSemester,
    bool syncNow = true,
  }) async {
    final res = await _send(
      () => _client.put(
        _uri('/api/auth/hcmut-credentials'),
        headers: _headers(token: token),
        body: jsonEncode({
          'hcmut_username': hcmutUsername.trim(),
          'hcmut_password': hcmutPassword,
          'hcmut_semester': hcmutSemester?.trim().isEmpty == true
              ? null
              : hcmutSemester?.trim(),
          'sync_now': syncNow,
        }),
      ),
      timeout: syncNow ? scrapeTimeout : defaultTimeout,
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    final user = UserSession.fromJson(
      data['user'] as Map<String, dynamic>,
      token: token,
      isOffline: false,
    );
    return HcmutLinkApiResult(
      user: user,
      syncResult: data['sync_result'] as Map<String, dynamic>?,
    );
  }

  Future<UserSession> unlinkHcmutCredentials(String token) async {
    final res = await _send(
      () => _client.delete(
        _uri('/api/auth/hcmut-credentials'),
        headers: _headers(token: token),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    return UserSession.fromJson(data, token: token, isOffline: false);
  }

  Future<({String challengeId, Map<String, dynamic> options})>
  getPasskeyRegisterOptions(String token) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/passkey/register/options'),
        headers: _headers(token: token),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    final challengeId = (data['challenge_id'] ?? '').toString();
    final rawOptions = data['options'];
    final options = rawOptions is Map
        ? Map<String, dynamic>.from(rawOptions)
        : <String, dynamic>{};
    return (challengeId: challengeId, options: options);
  }

  Future<PasskeyInfo> verifyPasskeyRegister(
    String token, {
    required String challengeId,
    required Map<String, dynamic> credential,
    String? deviceName,
  }) async {
    final trimmedName = deviceName?.trim();
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/passkey/register/verify'),
        headers: _headers(token: token),
        body: jsonEncode({
          'challenge_id': challengeId,
          'credential': credential,
          if (trimmedName != null && trimmedName.isNotEmpty)
            'device_name': trimmedName,
        }),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    final rawPasskey = data['passkey'];
    final passkeyJson = rawPasskey is Map
        ? Map<String, dynamic>.from(rawPasskey)
        : data;
    return PasskeyInfo.fromJson(passkeyJson);
  }

  Future<({String challengeId, Map<String, dynamic> options})>
  getPasskeyLoginOptions({String? identifier}) async {
    final trimmed = identifier?.trim();
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/passkey/login/options'),
        headers: _headers(),
        body: jsonEncode({
          if (trimmed != null && trimmed.isNotEmpty) 'identifier': trimmed,
        }),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    final challengeId = (data['challenge_id'] ?? '').toString();
    final rawOptions = data['options'];
    final options = rawOptions is Map
        ? Map<String, dynamic>.from(rawOptions)
        : <String, dynamic>{};
    return (challengeId: challengeId, options: options);
  }

  Future<AuthApiResult> verifyPasskeyLogin({
    required String challengeId,
    required Map<String, dynamic> credential,
    String? deviceId,
  }) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/auth/passkey/login/verify'),
        headers: _headers(),
        body: jsonEncode({
          'challenge_id': challengeId,
          'credential': credential,
          if (deviceId != null && deviceId.trim().isNotEmpty)
            'device_id': deviceId.trim(),
        }),
      ),
    );
    return _parseAuthApiResult(res);
  }

  Future<List<PasskeyInfo>> listPasskeys(String token) async {
    final res = await _send(
      () => _client.get(
        _uri('/api/auth/passkeys'),
        headers: _headers(token: token),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    final rawList = data['passkeys'] as List<dynamic>? ?? const [];
    return rawList
        .map((e) => PasskeyInfo.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> deletePasskey(String token, String passkeyId) async {
    final res = await _send(
      () => _client.delete(
        _uri('/api/auth/passkeys/$passkeyId'),
        headers: _headers(token: token),
      ),
    );
    _decodeOrThrow(res);
  }

  Future<({int scheduleVersion, List<ScheduleItem> schedules})> listSchedules(
    String token,
  ) async {
    final res = await _send(
      () =>
          _client.get(_uri('/api/schedules'), headers: _headers(token: token)),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    final version = (data['schedule_version'] as int?) ?? 1;
    final list = (data['schedules'] as List<dynamic>? ?? const [])
        .map((e) => ScheduleItem.fromJson(e as Map<String, dynamic>))
        .toList();
    return (scheduleVersion: version, schedules: list);
  }

  Future<ScheduleItem> createSchedule(String token, ScheduleItem item) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/schedules'),
        headers: _headers(token: token),
        body: jsonEncode(item.toApiJson()),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    return ScheduleItem.fromJson(data);
  }

  Future<ScheduleItem> updateSchedule(
    String token,
    String id,
    Map<String, dynamic> updates,
  ) async {
    final res = await _send(
      () => _client.patch(
        _uri('/api/schedules/$id'),
        headers: _headers(token: token),
        body: jsonEncode(updates),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    return ScheduleItem.fromJson(data);
  }

  Future<int> deleteSchedule(String token, String id) async {
    final res = await _send(
      () => _client.delete(
        _uri('/api/schedules/$id'),
        headers: _headers(token: token),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    return (data['schedule_version'] as int?) ?? 1;
  }

  Future<ScheduleItem> deleteScheduleWeek(
    String token,
    String id,
    int week,
  ) async {
    final res = await _send(
      () => _client.delete(
        _uri('/api/schedules/$id/weeks/$week'),
        headers: _headers(token: token),
      ),
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    return ScheduleItem.fromJson(data);
  }

  Future<ServerSyncResponse> syncSchedules(
    String token, {
    required int clientScheduleVersion,
    required bool runMybkScrape,
    required List<Map<String, dynamic>> dirtyChanges,
  }) async {
    final res = await _send(
      () => _client.post(
        _uri('/api/schedules/sync'),
        headers: _headers(token: token),
        body: jsonEncode({
          'client_schedule_version': clientScheduleVersion,
          'run_mybk_scrape': runMybkScrape,
          'dirty_changes': dirtyChanges,
        }),
      ),
      timeout: runMybkScrape ? scrapeTimeout : fastTimeout,
    );
    final data = _decodeOrThrow(res) as Map<String, dynamic>;
    final rawSchedules = data['schedules'] as List<dynamic>?;
    return ServerSyncResponse(
      scheduleVersion: (data['schedule_version'] as int?) ?? 1,
      changed: data['changed'] == true,
      schedules: rawSchedules
          ?.map((e) => ScheduleItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      mybkChanged: data['mybk_changed'] == true,
      mybkError: data['mybk_error']?.toString(),
      lastSyncAt: data['last_sync_at'] != null
          ? DateTime.tryParse(data['last_sync_at'].toString())
          : null,
    );
  }
}

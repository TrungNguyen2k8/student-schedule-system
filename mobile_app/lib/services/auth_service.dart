import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/passkey_info.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/services/mybk_api_client.dart';
import 'package:student_schedule_app/services/server_config_service.dart';

enum AutoLoginStatus {
  authenticatedOnline,
  authenticatedOffline,
  credentialsInvalid,
  noCredentials,
}

class AutoLoginResult {
  final AutoLoginStatus status;
  final UserSession? session;
  final String? error;

  const AutoLoginResult({required this.status, this.session, this.error});
}

class GoogleOAuthResult {
  final bool isOnboarding;
  final UserSession? session;
  final String? pendingToken;
  final String? email;
  final String? defaultName;
  final String? avatarUrl;

  const GoogleOAuthResult({
    required this.isOnboarding,
    this.session,
    this.pendingToken,
    this.email,
    this.defaultName,
    this.avatarUrl,
  });
}

typedef MyBkProfileAuthenticator
    = Future<({String fullName, String casUsername})> Function({
  required String casUsername,
  required String password,
});

typedef GoogleOAuthLauncher = Future<String?> Function(String url);

typedef AvatarImagePicker = Future<String?> Function();

typedef PasskeyCreator = Future<String> Function(String requestJson);

typedef PasskeyGetter = Future<String> Function(String requestJson);

class AuthService {
  static const String _mybkScraperChannelName =
      'com.student.schedule/mybk_scraper';
  static const String _oauthChannelName = 'com.student.schedule/oauth';
  static const String _profileMediaChannelName =
      'com.student.schedule/profile_media';
  static const String _passkeyChannelName = 'com.student.schedule/passkey';

  final SecureAuthStore _authStore;
  final ApiClient _apiClient;
  final ServerConfigService? _serverConfigService;
  final MyBkApiClient? _mybkApiClient;
  final MyBkProfileAuthenticator? _mybkProfileAuthenticator;
  final GoogleOAuthLauncher? _googleOAuthLauncher;
  final AvatarImagePicker? _avatarImagePicker;
  final PasskeyCreator? _passkeyCreator;
  final PasskeyGetter? _passkeyGetter;

  AuthService({
    required SecureAuthStore authStore,
    required ApiClient apiClient,
    ServerConfigService? serverConfigService,
    MyBkApiClient? mybkApiClient,
    MyBkProfileAuthenticator? mybkProfileAuthenticator,
    GoogleOAuthLauncher? googleOAuthLauncher,
    AvatarImagePicker? avatarImagePicker,
    PasskeyCreator? passkeyCreator,
    PasskeyGetter? passkeyGetter,
  })  : _authStore = authStore,
        _apiClient = apiClient,
        _serverConfigService = serverConfigService,
        _mybkApiClient = mybkApiClient,
        _mybkProfileAuthenticator = mybkProfileAuthenticator,
        _googleOAuthLauncher = googleOAuthLauncher,
        _avatarImagePicker = avatarImagePicker,
        _passkeyCreator = passkeyCreator,
        _passkeyGetter = passkeyGetter;

  Future<String> getServerUrl() => _authStore.getServerUrl();

  Future<bool> hasCustomServerOverride() =>
      _authStore.hasCustomServerOverride();

  Future<void> setServerUrl(String url) async {
    await _authStore.setServerUrl(url);
    final normalized = await _authStore.getServerUrl();
    _apiClient.setBaseUrl(normalized);
  }

  Future<String> resetToAutoServerUrl() async {
    await _authStore.clearCustomServerOverride();
    _serverConfigService?.clearCache();
    return resolveServerUrl(forceRefresh: true);
  }

  bool _backgroundConfigRefreshScheduled = false;

  static bool isStaticProductionUrl(String url) {
    final trimmed = url.trim();
    if (trimmed == SecureAuthStore.defaultServerUrl) return true;
    final uri = Uri.tryParse(trimmed);
    final host = uri?.host.toLowerCase() ?? '';
    return host.endsWith('.workers.dev');
  }

  Future<void> _refreshServerUrlInBackground(String currentUrl) async {
    final service = _serverConfigService;
    if (service == null) return;
    try {
      final remote = await service.fetchRemoteServerUrl();
      if (remote != null &&
          remote.isNotEmpty &&
          remote != currentUrl &&
          !(await _authStore.hasCustomServerOverride())) {
        await _authStore.saveAutoServerUrl(remote);
        _apiClient.setBaseUrl(remote);
      }
    } catch (_) {
      // Best-effort background refresh
    }
  }

  Future<String> resolveServerUrl({bool forceRefresh = false}) async {
    final meta = await Future.wait<dynamic>([
      _authStore.hasCustomServerOverride(),
      _authStore.getServerUrl(),
    ]);
    final hasCustom = meta[0] as bool;
    final cached = meta[1] as String;

    if (hasCustom) {
      _apiClient.setBaseUrl(cached);
      return cached;
    }

    if (!forceRefresh && isStaticProductionUrl(cached)) {
      _apiClient.setBaseUrl(cached);
      if (_serverConfigService != null && !_backgroundConfigRefreshScheduled) {
        _backgroundConfigRefreshScheduled = true;
        unawaited(_refreshServerUrlInBackground(cached));
      }
      return cached;
    }

    if (_serverConfigService != null) {
      final remote = await _serverConfigService.fetchRemoteServerUrl(
        forceRefresh: forceRefresh,
      );
      if (remote != null && remote.isNotEmpty) {
        await _authStore.saveAutoServerUrl(remote);
        _apiClient.setBaseUrl(remote);
        return remote;
      }
    }

    _apiClient.setBaseUrl(cached);
    return cached;
  }

  static bool _isPrivateLanUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    final host = uri?.host.toLowerCase() ?? '';
    if (host.isEmpty) return false;
    if (host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '10.0.2.2' ||
        host.endsWith('.local')) {
      return true;
    }
    if (host.startsWith('10.') || host.startsWith('192.168.')) {
      return true;
    }
    return RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(host);
  }

  Future<T> _withAutoServerRetry<T>(Future<T> Function() action) async {
    final beforeUrl = await resolveServerUrl();
    try {
      return await action();
    } on ApiException catch (e) {
      if (!e.isNetworkError) rethrow;

      final hasCustom = await _authStore.hasCustomServerOverride();
      if (hasCustom && _isPrivateLanUrl(beforeUrl)) {
        String? candidate;
        if (_serverConfigService != null) {
          candidate = await _serverConfigService.fetchRemoteServerUrl(
            forceRefresh: true,
          );
        }
        candidate = (candidate != null && candidate.isNotEmpty)
            ? candidate
            : SecureAuthStore.defaultServerUrl;

        if (candidate != beforeUrl) {
          _apiClient.setBaseUrl(candidate);
          try {
            final healthy = await _apiClient.checkHealth();
            if (healthy) {
              await _authStore.clearCustomServerOverride();
              if (candidate != SecureAuthStore.defaultServerUrl) {
                await _authStore.saveAutoServerUrl(candidate);
              }
              _apiClient.setBaseUrl(candidate);
              return await action();
            }
          } catch (_) {
            _apiClient.setBaseUrl(beforeUrl);
          }
        }
      } else if (!hasCustom && _serverConfigService != null) {
        final refreshed = await resolveServerUrl(forceRefresh: true);
        if (refreshed != beforeUrl) {
          return await action();
        }
      }
      rethrow;
    }
  }

  Future<UserSession?> getInstantCachedSession() async {
    try {
      final initial = await Future.wait<dynamic>([
        _authStore.getCachedUser(),
        _authStore.getToken(),
      ]);
      final cached = initial[0] as UserSession?;
      if (cached == null) return null;
      final token = initial[1] as String?;
      if (token != null && token.isNotEmpty) {
        return cached.copyWith(token: token, isOffline: true);
      }
      final creds = await _authStore.getCredentials();
      if (creds != null) {
        return cached.copyWith(isOffline: true);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Attempts automatic login on startup:
  /// - Stored token -> verifies via `GET /api/auth/me` + best-effort refresh
  /// - 401 with SSO credentials -> falls back to credential login
  /// - 401 without fallback -> clears session -> [AutoLoginStatus.credentialsInvalid]
  /// - Network/timeout error -> falls back to cached [UserSession] (`isOffline: true`) -> [AutoLoginStatus.authenticatedOffline]
  /// - No token and no credentials -> [AutoLoginStatus.noCredentials]
  Future<AutoLoginResult> tryAutoLogin() async {
    final stored = await Future.wait<dynamic>([
      _authStore.getToken(),
      _authStore.getCredentials(),
      _authStore.getCachedUser(),
    ]);
    final token = stored[0] as String?;
    final creds = stored[1] as StoredCredentials?;
    final cached = stored[2] as UserSession?;

    if (token != null && token.isNotEmpty) {
      try {
        var user = await _withAutoServerRetry(
          () => _apiClient.getMe(token, timeout: ApiClient.fastTimeout),
        );
        var effectiveToken = token;
        try {
          final refreshed = await _apiClient.refreshToken(
            token,
            timeout: ApiClient.fastTimeout,
          );
          if (refreshed.accessToken.isNotEmpty) {
            effectiveToken = refreshed.accessToken;
          }
          user = refreshed.user;
        } catch (_) {
          // Best-effort refresh; keep getMe user and current token.
        }
        final verifiedUser = user.copyWith(
          token: effectiveToken,
          isOffline: false,
        );
        await _authStore.saveSessionBundle(
          email: verifiedUser.email,
          password: creds?.password,
          token: effectiveToken,
          user: verifiedUser,
        );
        return AutoLoginResult(
          status: AutoLoginStatus.authenticatedOnline,
          session: verifiedUser,
        );
      } on ApiException catch (e) {
        if (e.isUnauthorized) {
          if (creds != null && (cached?.authProvider ?? 'sso') == 'sso') {
            return _loginWithStoredCredentials(creds, cached: cached);
          }
          await _authStore.clearCredentialsAndSession();
          return AutoLoginResult(
            status: AutoLoginStatus.credentialsInvalid,
            error: e.message,
          );
        }

        if (cached != null) {
          return AutoLoginResult(
            status: AutoLoginStatus.authenticatedOffline,
            session: cached.copyWith(token: token, isOffline: true),
            error: e.message,
          );
        }
        return AutoLoginResult(
          status: AutoLoginStatus.noCredentials,
          error: e.message,
        );
      } catch (e) {
        if (cached != null) {
          return AutoLoginResult(
            status: AutoLoginStatus.authenticatedOffline,
            session: cached.copyWith(token: token, isOffline: true),
            error: e.toString(),
          );
        }
        return AutoLoginResult(
          status: AutoLoginStatus.noCredentials,
          error: e.toString(),
        );
      }
    }

    if (creds == null) {
      return const AutoLoginResult(status: AutoLoginStatus.noCredentials);
    }

    return _loginWithStoredCredentials(creds, cached: cached);
  }

  Future<AutoLoginResult> _loginWithStoredCredentials(
    StoredCredentials creds, {
    UserSession? cached,
  }) async {
    final deviceId = await _authStore.getOrCreateDeviceId();

    try {
      final result = await _withAutoServerRetry(
        () => _apiClient.login(
          identifier: creds.email,
          password: creds.password,
          deviceId: deviceId,
          timeout: ApiClient.fastTimeout,
        ),
      );
      await _authStore.saveAuthBundle(
        email: result.user.email,
        password: creds.password,
        token: result.accessToken,
        user: result.user,
      );
      return AutoLoginResult(
        status: AutoLoginStatus.authenticatedOnline,
        session: result.user,
      );
    } on ApiException catch (e) {
      if (e.isUnauthorized || e.statusCode == 403) {
        await _authStore.clearCredentialsAndSession();
        return AutoLoginResult(
          status: AutoLoginStatus.credentialsInvalid,
          error: e.message,
        );
      }

      if (cached != null) {
        return AutoLoginResult(
          status: AutoLoginStatus.authenticatedOffline,
          session: cached.copyWith(isOffline: true),
          error: e.message,
        );
      }
      return AutoLoginResult(
        status: AutoLoginStatus.noCredentials,
        error: e.message,
      );
    } catch (e) {
      if (cached != null) {
        return AutoLoginResult(
          status: AutoLoginStatus.authenticatedOffline,
          session: cached.copyWith(isOffline: true),
          error: e.toString(),
        );
      }
      return AutoLoginResult(
        status: AutoLoginStatus.noCredentials,
        error: e.toString(),
      );
    }
  }

  Future<UserSession> login({
    required String identifier,
    required String password,
    String? serverUrl,
  }) async {
    final deviceId = await _authStore.getOrCreateDeviceId();
    late final AuthApiResult res;
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      await setServerUrl(serverUrl);
      res = await _apiClient.login(
        identifier: identifier,
        password: password,
        deviceId: deviceId,
      );
    } else {
      res = await _withAutoServerRetry(
        () => _apiClient.login(
          identifier: identifier,
          password: password,
          deviceId: deviceId,
        ),
      );
    }
    await _authStore.saveAuthBundle(
      email: res.user.email,
      password: password,
      token: res.accessToken,
      user: res.user,
    );
    return res.user;
  }

  Future<UserSession> loginWithHcmut({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim().toLowerCase();
    final parts = trimmedEmail.split('@');
    if (parts.length != 2 ||
        parts[0].isEmpty ||
        parts[1] != 'hcmut.edu.vn' ||
        password.isEmpty) {
      throw const ApiException(
        statusCode: 422,
        message: 'Please enter a valid @hcmut.edu.vn email and password.',
      );
    }

    final casUsername = parts[0].toLowerCase();
    late final ({String fullName, String casUsername}) profile;
    try {
      profile = await _authenticateMyBkProfile(
        casUsername: casUsername,
        password: password,
      );
    } on MissingPluginException {
      throw const ApiException(
        message: 'HCMUT sign-in is only available on Android.',
      );
    } on PlatformException catch (e) {
      if (e.code == 'AUTH_FAILED') {
        throw ApiException(
          statusCode: 401,
          message: e.message ?? 'Invalid HCMUT username or password.',
        );
      }
      if (e.code == 'NETWORK_ERROR' || e.code == 'TIMEOUT') {
        throw ApiException(
          message: e.message ?? 'Could not connect to HCMUT MyBK.',
          isNetworkError: true,
        );
      }
      throw ApiException(message: e.message ?? 'HCMUT authentication failed.');
    }

    final deviceId = await _authStore.getOrCreateDeviceId();
    final res = await _withAutoServerRetry(
      () => _apiClient.hcmutLogin(
        email: trimmedEmail,
        fullName: profile.fullName,
        hcmutUsername: profile.casUsername,
        deviceId: deviceId,
      ),
    );

    await _authStore.saveSessionBundle(
      email: res.user.email,
      token: res.accessToken,
      user: res.user,
    );
    await _authStore.saveHcmutCredentials(
      res.user.email,
      username: profile.casUsername,
      password: password,
    );
    return res.user;
  }

  Future<GoogleOAuthResult> startGoogleLogin() async {
    final serverUrl = await resolveServerUrl();
    final deviceId = await _authStore.getOrCreateDeviceId();
    final startUri = Uri.parse('$serverUrl/api/auth/google/start').replace(
      queryParameters: <String, String>{
        'client': 'mobile',
        'device_id': deviceId,
      },
    );

    final String? callbackUrl;
    try {
      callbackUrl = await _launchGoogleOAuth(startUri.toString());
    } on MissingPluginException {
      throw const ApiException(
        message: 'Google sign-in is not supported on this platform.',
      );
    } on PlatformException catch (e) {
      throw ApiException(
        message: e.message ?? 'Unable to launch Google sign-in.',
      );
    }

    if (callbackUrl == null || callbackUrl.trim().isEmpty) {
      throw const ApiException(message: 'Google sign-in cancelled');
    }

    final uri = Uri.tryParse(callbackUrl.trim());
    if (uri == null) {
      throw const ApiException(message: 'Invalid Google sign-in response');
    }

    final errorParam = uri.queryParameters['error'];
    if (errorParam != null && errorParam.trim().isNotEmpty) {
      final errorDetail = uri.queryParameters['error_description'] ??
          uri.queryParameters['detail'] ??
          errorParam;
      throw ApiException(message: errorDetail);
    }

    final mode = uri.queryParameters['mode'] ?? '';
    final accessToken = uri.queryParameters['access_token'] ?? '';
    if (mode == 'login' && accessToken.isNotEmpty) {
      final user = await _withAutoServerRetry(
        () => _apiClient.getMe(accessToken),
      );
      await _authStore.saveSessionBundle(
        email: user.email,
        token: accessToken,
        user: user,
      );
      return GoogleOAuthResult(isOnboarding: false, session: user);
    }

    if (mode == 'onboarding') {
      final pendingToken = uri.queryParameters['pending_token'] ?? '';
      if (pendingToken.isEmpty) {
        throw const ApiException(message: 'Missing Google onboarding token');
      }
      return GoogleOAuthResult(
        isOnboarding: true,
        pendingToken: pendingToken,
        email: uri.queryParameters['email'] ?? '',
        defaultName: uri.queryParameters['name'] ?? '',
        avatarUrl: uri.queryParameters['picture'] ?? '',
      );
    }

    throw const ApiException(message: 'Unexpected Google sign-in response');
  }

  Future<UserSession> completeGoogleLogin({
    required String pendingToken,
    required String fullName,
  }) async {
    final deviceId = await _authStore.getOrCreateDeviceId();
    final res = await _withAutoServerRetry(
      () => _apiClient.completeGoogleLogin(
        pendingToken: pendingToken,
        fullName: fullName.trim(),
        deviceId: deviceId,
      ),
    );
    await _authStore.saveSessionBundle(
      email: res.user.email,
      token: res.accessToken,
      user: res.user,
    );
    return res.user;
  }

  Future<UserSession> loginWithPasskey({String? identifier}) async {
    final opts = await _withAutoServerRetry(
      () => _apiClient.getPasskeyLoginOptions(identifier: identifier),
    );
    final responseJson = await _invokePasskeyChannel(
      method: 'getPasskey',
      requestJson: jsonEncode(opts.options),
      override: _passkeyGetter,
    );
    final credential = _decodeCredentialJson(responseJson);
    final deviceId = await _authStore.getOrCreateDeviceId();
    final res = await _withAutoServerRetry(
      () => _apiClient.verifyPasskeyLogin(
        challengeId: opts.challengeId,
        credential: credential,
        deviceId: deviceId,
      ),
    );
    await _authStore.saveSessionBundle(
      email: res.user.email,
      password: null,
      token: res.accessToken,
      user: res.user,
    );
    return res.user;
  }

  Future<PasskeyInfo> registerPasskey({String? deviceName}) async {
    final token = await _requireToken();
    final opts = await _withAutoServerRetry(
      () => _apiClient.getPasskeyRegisterOptions(token),
    );
    final responseJson = await _invokePasskeyChannel(
      method: 'createPasskey',
      requestJson: jsonEncode(opts.options),
      override: _passkeyCreator,
    );
    final credential = _decodeCredentialJson(responseJson);
    return _withAutoServerRetry(
      () => _apiClient.verifyPasskeyRegister(
        token,
        challengeId: opts.challengeId,
        credential: credential,
        deviceName: deviceName,
      ),
    );
  }

  Future<List<PasskeyInfo>> listPasskeys() async {
    final token = await _requireToken();
    return _withAutoServerRetry(() => _apiClient.listPasskeys(token));
  }

  Future<void> deletePasskey(String passkeyId) async {
    final token = await _requireToken();
    return _withAutoServerRetry(
      () => _apiClient.deletePasskey(token, passkeyId),
    );
  }

  Future<String> _requireToken() async {
    final token = await _authStore.getToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(statusCode: 401, message: 'Not authenticated');
    }
    return token;
  }

  Map<String, dynamic> _decodeCredentialJson(String raw) {
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      throw const ApiException(message: 'Invalid passkey response');
    }
  }

  Future<String> _invokePasskeyChannel({
    required String method,
    required String requestJson,
    Future<String> Function(String requestJson)? override,
  }) async {
    try {
      final raw = override != null
          ? await override(requestJson)
          : await const MethodChannel(_passkeyChannelName).invokeMethod<String>(
              method,
              <String, dynamic>{'requestJson': requestJson},
            );
      if (raw == null || raw.trim().isEmpty) {
        throw const ApiException(message: 'Passkey error');
      }
      return raw;
    } on MissingPluginException {
      throw const ApiException(
        message: 'Passkeys are not supported on this platform.',
      );
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') {
        throw const ApiException(message: 'PASSKEY_CANCELLED');
      }
      if (e.code == 'NO_CREDENTIAL') {
        throw const ApiException(message: 'PASSKEY_NO_CREDENTIAL');
      }
      throw ApiException(message: e.message ?? 'Passkey error');
    }
  }

  Future<UserSession> updateProfile({
    String? fullName,
    String? avatarUrl,
  }) async {
    final token = await _authStore.getToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(statusCode: 401, message: 'Not authenticated');
    }
    final user = await _withAutoServerRetry(
      () => _apiClient.updateProfile(
        token,
        fullName: fullName,
        avatarUrl: avatarUrl,
      ),
    );
    await _authStore.saveCachedUser(user);
    return user;
  }

  Future<({String code, int expiresInSeconds})> generateWebLoginCode() async {
    final token = await _authStore.getToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(statusCode: 401, message: 'Not authenticated');
    }
    return _withAutoServerRetry(() => _apiClient.generateWebLoginCode(token));
  }

  Future<String?> pickAvatarImage() async {
    if (_avatarImagePicker != null) {
      return _avatarImagePicker();
    }
    const channel = MethodChannel(_profileMediaChannelName);
    try {
      return await channel.invokeMethod<String>('pickAvatarImage');
    } on MissingPluginException {
      return null;
    }
  }

  Future<({String fullName, String casUsername})> _authenticateMyBkProfile({
    required String casUsername,
    required String password,
  }) async {
    if (_mybkProfileAuthenticator != null) {
      return _mybkProfileAuthenticator(
        casUsername: casUsername,
        password: password,
      );
    }

    final client = _mybkApiClient ?? MyBkApiClient();
    final ownsClient = _mybkApiClient == null;
    try {
      return await client.fetchProfile(
        username: casUsername,
        password: password,
      );
    } on MyBkAuthException catch (e) {
      throw PlatformException(code: 'AUTH_FAILED', message: e.message);
    } on MyBkFallbackNeededException {
      // Fall back to Android WebView MethodChannel below
    } finally {
      if (ownsClient) {
        client.close();
      }
    }

    const channel = MethodChannel(_mybkScraperChannelName);
    final channelMap = await channel.invokeMapMethod<String, dynamic>(
      'authenticateMyBkProfile',
      <String, dynamic>{'username': casUsername, 'password': password},
    );
    if (channelMap == null) {
      throw PlatformException(
        code: 'PROFILE_ERROR',
        message: 'Empty MyBK profile response.',
      );
    }
    final fullName = (channelMap['fullName'] ?? '')
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final resolvedUser =
        (channelMap['casUsername'] ?? casUsername).toString().trim();
    if (fullName.isEmpty) {
      throw PlatformException(
        code: 'PROFILE_ERROR',
        message: 'Could not read student full name from MyBK.',
      );
    }
    return (
      fullName: fullName,
      casUsername: resolvedUser.isNotEmpty ? resolvedUser : casUsername,
    );
  }

  Future<String?> _launchGoogleOAuth(String url) async {
    if (_googleOAuthLauncher != null) {
      return _googleOAuthLauncher(url);
    }
    const channel = MethodChannel(_oauthChannelName);
    return channel.invokeMethod<String>('launchGoogleOAuth', <String, dynamic>{
      'url': url,
    });
  }

  Future<UserSession> register({
    required String email,
    required String username,
    required String password,
    String? serverUrl,
  }) async {
    final deviceId = await _authStore.getOrCreateDeviceId();
    late final AuthApiResult res;
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      await setServerUrl(serverUrl);
      res = await _apiClient.register(
        email: email,
        username: username,
        password: password,
        deviceId: deviceId,
      );
    } else {
      res = await _withAutoServerRetry(
        () => _apiClient.register(
          email: email,
          username: username,
          password: password,
          deviceId: deviceId,
        ),
      );
    }
    await _authStore.saveAuthBundle(
      email: res.user.email,
      password: password,
      token: res.accessToken,
      user: res.user,
    );
    return res.user;
  }

  Future<HcmutLinkApiResult> linkHcmut({
    required String hcmutUsername,
    required String hcmutPassword,
    String? hcmutSemester,
    bool syncNow = true,
  }) async {
    final token = await _authStore.getToken();
    if (token == null) {
      throw const ApiException(statusCode: 401, message: 'Not authenticated');
    }
    final res = await _withAutoServerRetry(
      () => _apiClient.linkHcmutCredentials(
        token,
        hcmutUsername: hcmutUsername,
        hcmutPassword: hcmutPassword,
        hcmutSemester: hcmutSemester,
        syncNow: syncNow,
      ),
    );
    await _authStore.saveCachedUser(res.user);
    return res;
  }

  Future<UserSession> unlinkHcmut() async {
    final token = await _authStore.getToken();
    if (token == null) {
      throw const ApiException(statusCode: 401, message: 'Not authenticated');
    }
    final user = await _withAutoServerRetry(
      () => _apiClient.unlinkHcmutCredentials(token),
    );
    await _authStore.saveCachedUser(user);
    return user;
  }

  /// On-demand check of server reachability (`GET /health`), refreshing
  /// auto-discovered server URL once on network error. Never polls in background.
  Future<bool> checkServerOnline() async {
    try {
      return await _withAutoServerRetry(() => _apiClient.checkHealth());
    } catch (_) {
      return false;
    }
  }

  Future<UserSession> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final token = await _authStore.getToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(statusCode: 401, message: 'Not authenticated');
    }
    final res = await _withAutoServerRetry(
      () => _apiClient.changePassword(
        token,
        currentPassword: currentPassword,
        newPassword: newPassword,
      ),
    );
    await _authStore.saveAuthBundle(
      email: res.user.email,
      password: newPassword,
      token: res.accessToken,
      user: res.user,
    );
    return res.user;
  }

  Future<void> logout() async {
    await _authStore.clearCredentialsAndSession();
  }

  Future<bool> hasPromptedPermissions() => _authStore.hasPromptedPermissions();

  Future<void> markPermissionsPrompted() =>
      _authStore.markPermissionsPrompted();
}

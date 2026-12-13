import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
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

class AuthService {
  final SecureAuthStore _authStore;
  final ApiClient _apiClient;
  final ServerConfigService? _serverConfigService;

  AuthService({
    required SecureAuthStore authStore,
    required ApiClient apiClient,
    ServerConfigService? serverConfigService,
  }) : _authStore = authStore,
       _apiClient = apiClient,
       _serverConfigService = serverConfigService;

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

  Future<String> resolveServerUrl({bool forceRefresh = false}) async {
    if (await _authStore.hasCustomServerOverride()) {
      final manual = await _authStore.getServerUrl();
      _apiClient.setBaseUrl(manual);
      return manual;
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

    final cached = await _authStore.getServerUrl();
    _apiClient.setBaseUrl(cached);
    return cached;
  }

  Future<T> _withAutoServerRetry<T>(Future<T> Function() action) async {
    final beforeUrl = await resolveServerUrl();
    try {
      return await action();
    } on ApiException catch (e) {
      if (e.isNetworkError &&
          _serverConfigService != null &&
          !(await _authStore.hasCustomServerOverride())) {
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
      final creds = await _authStore.getCredentials();
      if (creds == null) return null;
      final cached = await _authStore.getCachedUser();
      if (cached == null) return null;
      return cached.copyWith(isOffline: true);
    } catch (_) {
      return null;
    }
  }

  /// Attempts automatic login on startup:
  /// - No stored credentials -> [AutoLoginStatus.noCredentials]
  /// - 401 from server -> clears stored credentials -> [AutoLoginStatus.credentialsInvalid]
  /// - Network/timeout error -> falls back to cached [UserSession] (`isOffline: true`) -> [AutoLoginStatus.authenticatedOffline]
  /// - Success -> saves fresh token & user -> [AutoLoginStatus.authenticatedOnline]
  Future<AutoLoginResult> tryAutoLogin() async {
    final creds = await _authStore.getCredentials();
    if (creds == null) {
      return const AutoLoginResult(status: AutoLoginStatus.noCredentials);
    }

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
      if (e.isUnauthorized) {
        await _authStore.clearCredentialsAndSession();
        return AutoLoginResult(
          status: AutoLoginStatus.credentialsInvalid,
          error: e.message,
        );
      }

      // Network error or server unavailable -> offline-first fallback
      final cached = await _authStore.getCachedUser();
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
      final cached = await _authStore.getCachedUser();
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

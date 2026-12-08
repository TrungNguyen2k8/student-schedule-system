import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';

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

  const AutoLoginResult({
    required this.status,
    this.session,
    this.error,
  });
}

class AuthService {
  final SecureAuthStore _authStore;
  final ApiClient _apiClient;

  AuthService({
    required SecureAuthStore authStore,
    required ApiClient apiClient,
  })  : _authStore = authStore,
        _apiClient = apiClient;

  Future<String> getServerUrl() => _authStore.getServerUrl();

  Future<void> setServerUrl(String url) async {
    await _authStore.setServerUrl(url);
    final normalized = await _authStore.getServerUrl();
    _apiClient.setBaseUrl(normalized);
  }

  /// Attempts automatic login on startup:
  /// - No stored credentials -> [AutoLoginStatus.noCredentials]
  /// - 401 from server -> clears stored credentials -> [AutoLoginStatus.credentialsInvalid]
  /// - Network/timeout error -> falls back to cached [UserSession] (`isOffline: true`) -> [AutoLoginStatus.authenticatedOffline]
  /// - Success -> saves fresh token & user -> [AutoLoginStatus.authenticatedOnline]
  Future<AutoLoginResult> tryAutoLogin() async {
    final serverUrl = await _authStore.getServerUrl();
    _apiClient.setBaseUrl(serverUrl);

    final creds = await _authStore.getCredentials();
    if (creds == null) {
      return const AutoLoginResult(status: AutoLoginStatus.noCredentials);
    }

    final deviceId = await _authStore.getOrCreateDeviceId();

    try {
      final result = await _apiClient.login(
        identifier: creds.email,
        password: creds.password,
        deviceId: deviceId,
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
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      await setServerUrl(serverUrl);
    } else {
      _apiClient.setBaseUrl(await _authStore.getServerUrl());
    }
    final deviceId = await _authStore.getOrCreateDeviceId();
    final res = await _apiClient.login(
      identifier: identifier,
      password: password,
      deviceId: deviceId,
    );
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
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      await setServerUrl(serverUrl);
    } else {
      _apiClient.setBaseUrl(await _authStore.getServerUrl());
    }
    final deviceId = await _authStore.getOrCreateDeviceId();
    final res = await _apiClient.register(
      email: email,
      username: username,
      password: password,
      deviceId: deviceId,
    );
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
    _apiClient.setBaseUrl(await _authStore.getServerUrl());
    final token = await _authStore.getToken();
    if (token == null) {
      throw const ApiException(statusCode: 401, message: 'Not authenticated');
    }
    final res = await _apiClient.linkHcmutCredentials(
      token,
      hcmutUsername: hcmutUsername,
      hcmutPassword: hcmutPassword,
      hcmutSemester: hcmutSemester,
      syncNow: syncNow,
    );
    await _authStore.saveCachedUser(res.user);
    return res;
  }

  Future<UserSession> unlinkHcmut() async {
    _apiClient.setBaseUrl(await _authStore.getServerUrl());
    final token = await _authStore.getToken();
    if (token == null) {
      throw const ApiException(statusCode: 401, message: 'Not authenticated');
    }
    final user = await _apiClient.unlinkHcmutCredentials(token);
    await _authStore.saveCachedUser(user);
    return user;
  }

  Future<void> logout() async {
    await _authStore.clearCredentialsAndSession();
  }
}

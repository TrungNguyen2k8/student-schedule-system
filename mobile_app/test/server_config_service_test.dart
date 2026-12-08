import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/server_config_service.dart';

class _InMemoryAuthStore extends SecureAuthStore {
  String _serverUrl = 'https://stale.trycloudflare.com';
  bool _customOverride = false;
  String? _email;
  String? _password;
  String? _token;
  UserSession? _user;

  _InMemoryAuthStore({String? initialUrl, bool customOverride = false})
    : _serverUrl = initialUrl ?? 'https://stale.trycloudflare.com',
      _customOverride = customOverride;

  @override
  Future<String> getServerUrl() async => _serverUrl;

  @override
  Future<void> setServerUrl(String url) async {
    _serverUrl = url.trim();
    _customOverride = true;
  }

  @override
  Future<bool> hasCustomServerOverride() async => _customOverride;

  @override
  Future<void> saveAutoServerUrl(String url) async {
    _serverUrl = url.trim();
    _customOverride = false;
  }

  @override
  Future<void> clearCustomServerOverride() async {
    _customOverride = false;
    _serverUrl = SecureAuthStore.defaultServerUrl;
  }

  @override
  Future<String> getOrCreateDeviceId() async => 'test-device-1';

  @override
  Future<void> saveAuthBundle({
    required String email,
    required String password,
    required String token,
    required UserSession user,
  }) async {
    _email = email;
    _password = password;
    _token = token;
    _user = user;
  }

  @override
  Future<void> saveCachedUser(UserSession user) async {
    _user = user;
  }

  @override
  Future<StoredCredentials?> getCredentials() async {
    if (_email == null || _password == null) return null;
    return StoredCredentials(email: _email!, password: _password!);
  }

  @override
  Future<String?> getToken() async => _token;

  @override
  Future<UserSession?> getCachedUser() async => _user;

  @override
  Future<void> clearCredentialsAndSession() async {
    _email = null;
    _password = null;
    _token = null;
    _user = null;
  }
}

void main() {
  group('ServerConfigProtocol', () {
    test('parses valid URL and strips trailing slashes', () {
      const jsonStr =
          '{"server_url": "  https://abc-123.trycloudflare.com///  ", "mode": "cloudflared"}';
      expect(
        ServerConfigProtocol.parseServerUrl(jsonStr),
        'https://abc-123.trycloudflare.com',
      );
    });

    test('rejects empty, malformed, and non-http URLs', () {
      expect(ServerConfigProtocol.parseServerUrl('{"server_url": ""}'), isNull);
      expect(
        ServerConfigProtocol.parseServerUrl(
          '{"server_url": "ftp://example.com"}',
        ),
        isNull,
      );
      expect(
        ServerConfigProtocol.parseServerUrl('{"server_url": "not a url"}'),
        isNull,
      );
      expect(ServerConfigProtocol.parseServerUrl('not json'), isNull);
    });
  });

  group('ServerConfigService', () {
    test('uses primary API and caches within TTL', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls += 1;
        expect(request.url.host, 'api.github.com');
        return http.Response(
          jsonEncode({'server_url': 'https://live-one.trycloudflare.com/'}),
          200,
        );
      });

      final service = ServerConfigService(client: client);
      final first = await service.fetchRemoteServerUrl();
      final second = await service.fetchRemoteServerUrl();

      expect(first, 'https://live-one.trycloudflare.com');
      expect(second, 'https://live-one.trycloudflare.com');
      expect(calls, 1);
    });

    test('falls back to raw URL when primary fails', () async {
      final visitedHosts = <String>[];
      final client = MockClient((request) async {
        visitedHosts.add(request.url.host);
        if (request.url.host == 'api.github.com') {
          return http.Response('rate limited', 403);
        }
        return http.Response(
          jsonEncode({'server_url': 'https://fallback.trycloudflare.com'}),
          200,
        );
      });

      final service = ServerConfigService(client: client);
      final url = await service.fetchRemoteServerUrl();

      expect(url, 'https://fallback.trycloudflare.com');
      expect(visitedHosts, ['api.github.com', 'raw.githubusercontent.com']);
    });

    test(
      'returns null when both fail and bypasses cache on forceRefresh',
      () async {
        var attempt = 0;
        final client = MockClient((request) async {
          attempt += 1;
          if (attempt <= 2) {
            return http.Response('down', 500);
          }
          return http.Response(
            jsonEncode({'server_url': 'https://recovered.trycloudflare.com'}),
            200,
          );
        });

        final service = ServerConfigService(client: client);
        expect(await service.fetchRemoteServerUrl(), isNull);
        expect(
          await service.fetchRemoteServerUrl(forceRefresh: true),
          'https://recovered.trycloudflare.com',
        );
      },
    );
  });

  group('AuthService self-healing retry', () {
    test(
      'refreshes endpoint and retries login once on stale tunnel network error',
      () async {
        var configCalls = 0;
        final configClient = MockClient((request) async {
          configCalls += 1;
          final url = configCalls == 1
              ? 'https://stale-tunnel.trycloudflare.com'
              : 'https://fresh-tunnel.trycloudflare.com';
          return http.Response(jsonEncode({'server_url': url}), 200);
        });

        final apiHttpClient = MockClient((request) async {
          if (request.url.host == 'stale-tunnel.trycloudflare.com') {
            throw const SocketException('Old tunnel closed');
          }
          expect(request.url.host, 'fresh-tunnel.trycloudflare.com');
          return http.Response(
            jsonEncode({
              'access_token': 'tok-123',
              'user': {
                'id': 1,
                'email': 'student@hcmut.edu.vn',
                'username': 'student',
                'role': 'student',
                'has_hcmut_linked': false,
                'schedule_version': 2,
              },
            }),
            200,
          );
        });

        final authStore = _InMemoryAuthStore();
        final apiClient = ApiClient(client: apiHttpClient);
        final serverConfigService = ServerConfigService(client: configClient);
        final authService = AuthService(
          authStore: authStore,
          apiClient: apiClient,
          serverConfigService: serverConfigService,
        );

        final session = await authService.login(
          identifier: 'student@hcmut.edu.vn',
          password: 'secret',
        );

        expect(session.email, 'student@hcmut.edu.vn');
        expect(apiClient.baseUrl, 'https://fresh-tunnel.trycloudflare.com');
        expect(
          await authStore.getServerUrl(),
          'https://fresh-tunnel.trycloudflare.com',
        );
      },
    );
  });
}

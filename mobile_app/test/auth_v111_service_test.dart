import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/mybk_local_sync_service.dart';
import 'package:student_schedule_app/services/server_config_service.dart';

class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> data = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return data[key];
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.remove(key);
  }
}

class _FakeLocalDb extends Fake implements LocalDb {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UserSession v1.11.0 fields & getters', () {
    test('displayName prefers trimmed fullName and falls back to username', () {
      const withName = UserSession(
        id: 1,
        email: 'a@hcmut.edu.vn',
        username: 'a',
        fullName: '  Nguyen Van A  ',
      );
      const blankName = UserSession(
        id: 2,
        email: 'b@hcmut.edu.vn',
        username: 'student_b',
        fullName: '   ',
      );

      expect(withName.displayName, 'Nguyen Van A');
      expect(blankName.displayName, 'student_b');
    });

    test('canChangePassword is true only for sso authProvider', () {
      const sso = UserSession(
        id: 1,
        email: 'admin@schedule.local',
        username: 'admin',
        authProvider: 'sso',
      );
      const hcmut = UserSession(
        id: 2,
        email: 'sv@hcmut.edu.vn',
        username: 'sv',
        authProvider: 'hcmut',
      );
      const google = UserSession(
        id: 3,
        email: 'g@gmail.com',
        username: 'g',
        authProvider: 'google',
      );

      expect(sso.canChangePassword, isTrue);
      expect(hcmut.canChangePassword, isFalse);
      expect(google.canChangePassword, isFalse);
    });

    test('fromJson, toJson, and copyWith wire full_name, avatar_url, auth_provider', () {
      final parsed = UserSession.fromJson({
        'id': 11,
        'email': 'sv@hcmut.edu.vn',
        'username': 'sv',
        'full_name': 'Le Thi B',
        'avatar_url': 'data:image/jpeg;base64,abc',
        'auth_provider': 'hcmut',
        'role': 'student',
        'has_hcmut_linked': true,
        'hcmut_username': 'sv',
      }, token: 'tok-1');

      expect(parsed.fullName, 'Le Thi B');
      expect(parsed.avatarUrl, 'data:image/jpeg;base64,abc');
      expect(parsed.authProvider, 'hcmut');
      expect(parsed.toJson()['full_name'], 'Le Thi B');
      expect(parsed.toJson()['avatar_url'], 'data:image/jpeg;base64,abc');
      expect(parsed.toJson()['auth_provider'], 'hcmut');

      final updated = parsed.copyWith(fullName: 'Le Thi C', avatarUrl: '');
      expect(updated.fullName, 'Le Thi C');
      expect(updated.avatarUrl, '');
      expect(updated.authProvider, 'hcmut');
    });
  });

  group('SecureAuthStore.saveSessionBundle & defaults', () {
    test('defaultServerUrl falls back to Cloudflare Workers URL', () {
      expect(
        SecureAuthStore.defaultServerUrl,
        'https://bkcal-api.bkcal.workers.dev',
      );
    });

    test('saveSessionBundle stores token & user and deletes password when null/empty', () async {
      final fakeStorage = _FakeSecureStorage();
      final store = SecureAuthStore(storage: fakeStorage);

      const ssoUser = UserSession(
        id: 1,
        email: 'admin@schedule.local',
        username: 'admin',
        fullName: 'Admin',
        authProvider: 'sso',
      );
      await store.saveAuthBundle(
        email: 'admin@schedule.local',
        password: 'pw',
        token: 'tok-sso',
        user: ssoUser,
      );
      expect((await store.getCredentials())?.password, 'pw');

      const googleUser = UserSession(
        id: 2,
        email: 'user@gmail.com',
        username: 'user',
        fullName: 'User G',
        authProvider: 'google',
      );
      await store.saveSessionBundle(
        email: 'USER@GMAIL.COM',
        password: null,
        token: 'tok-google',
        user: googleUser,
      );

      expect(await store.getCredentials(), isNull);
      expect(await store.getToken(), 'tok-google');
      final cached = await store.getCachedUser();
      expect(cached?.email, 'user@gmail.com');
      expect(cached?.authProvider, 'google');
      expect(cached?.fullName, 'User G');
    });
  });

  group('AuthService token-only auto-login & instant session', () {
    test('getInstantCachedSession and tryAutoLogin work for token-only google/hcmut sessions', () async {
      final fakeStorage = _FakeSecureStorage();
      final store = SecureAuthStore(storage: fakeStorage);
      const cachedUser = UserSession(
        id: 5,
        email: 'sv@hcmut.edu.vn',
        username: 'sv',
        fullName: 'Nguyen Van SV',
        authProvider: 'hcmut',
        hasHcmutLinked: true,
        hcmutUsername: 'sv',
      );
      await store.saveSessionBundle(
        email: cachedUser.email,
        token: 'tok-initial',
        user: cachedUser,
      );

      final apiClient = ApiClient(
        client: MockClient((request) async {
          if (request.url.path == '/api/auth/me') {
            expect(request.headers['Authorization'], 'Bearer tok-initial');
            return http.Response(
              jsonEncode({
                'id': 5,
                'email': 'sv@hcmut.edu.vn',
                'username': 'sv',
                'full_name': 'Nguyen Van SV',
                'avatar_url': '',
                'auth_provider': 'hcmut',
                'role': 'student',
                'has_hcmut_linked': true,
                'hcmut_username': 'sv',
              }),
              200,
            );
          }
          if (request.url.path == '/api/auth/refresh') {
            return http.Response(
              jsonEncode({
                'access_token': 'tok-refreshed',
                'user': {
                  'id': 5,
                  'email': 'sv@hcmut.edu.vn',
                  'username': 'sv',
                  'full_name': 'Nguyen Van SV Updated',
                  'avatar_url': '',
                  'auth_provider': 'hcmut',
                  'role': 'student',
                  'has_hcmut_linked': true,
                  'hcmut_username': 'sv',
                },
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final authService = AuthService(authStore: store, apiClient: apiClient);

      final instant = await authService.getInstantCachedSession();
      expect(instant, isNotNull);
      expect(instant!.isOffline, isTrue);
      expect(instant.token, 'tok-initial');
      expect(instant.displayName, 'Nguyen Van SV');

      final autoRes = await authService.tryAutoLogin();
      expect(autoRes.status, AutoLoginStatus.authenticatedOnline);
      expect(autoRes.session?.token, 'tok-refreshed');
      expect(autoRes.session?.fullName, 'Nguyen Van SV Updated');
      expect(autoRes.session?.isOffline, isFalse);
      expect(await store.getToken(), 'tok-refreshed');
    });

    test(
      'tryAutoLogin clears session on 401 for non-SSO token-only session',
      () async {
        final fakeStorage = _FakeSecureStorage();
        final store = SecureAuthStore(storage: fakeStorage);
        await store.saveSessionBundle(
          email: 'user@gmail.com',
          token: 'tok-expired',
          user: const UserSession(
            id: 9,
            email: 'user@gmail.com',
            username: 'user',
            fullName: 'Google User',
            authProvider: 'google',
          ),
        );

        final apiClient = ApiClient(
          client: MockClient(
            (_) async => http.Response('{"detail":"Invalid token"}', 401),
          ),
        );
        final authService = AuthService(authStore: store, apiClient: apiClient);

        final res = await authService.tryAutoLogin();
        expect(res.status, AutoLoginStatus.credentialsInvalid);
        expect(await store.getToken(), isNull);
        expect(await store.getCachedUser(), isNull);
      },
    );

    test(
      'tryAutoLogin falls back to offline cached session when network fails',
      () async {
        final fakeStorage = _FakeSecureStorage();
        final store = SecureAuthStore(storage: fakeStorage);
        await store.saveSessionBundle(
          email: 'user@gmail.com',
          token: 'tok-offline',
          user: const UserSession(
            id: 9,
            email: 'user@gmail.com',
            username: 'user',
            fullName: 'Google User',
            authProvider: 'google',
          ),
        );

        final apiClient = ApiClient(
          client: MockClient(
            (_) async => throw const SocketException('Offline'),
          ),
        );
        final authService = AuthService(authStore: store, apiClient: apiClient);

        final res = await authService.tryAutoLogin();
        expect(res.status, AutoLoginStatus.authenticatedOffline);
        expect(res.session?.isOffline, isTrue);
        expect(res.session?.token, 'tok-offline');
      },
    );
  });

  group('AuthService HCMUT & Google OAuth & Profile & Web Code', () {
    test('loginWithHcmut validates domain, scrapes MyBK name, calls /hcmut-login, and saves local HCMUT creds', () async {
      final fakeStorage = _FakeSecureStorage();
      final store = SecureAuthStore(storage: fakeStorage);

      late Map<String, dynamic> sentBody;
      final apiClient = ApiClient(
        client: MockClient((request) async {
          expect(request.url.path, '/api/auth/hcmut-login');
          sentBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'access_token': 'tok-hcmut',
              'user': {
                'id': 20,
                'email': 'nam.nguyen@hcmut.edu.vn',
                'username': 'nam.nguyen',
                'full_name': 'Nguyen Van Nam',
                'avatar_url': '',
                'auth_provider': 'hcmut',
                'role': 'student',
                'has_hcmut_linked': true,
                'hcmut_username': 'nam.nguyen',
              },
            }),
            200,
          );
        }),
      );

      final authService = AuthService(
        authStore: store,
        apiClient: apiClient,
        mybkProfileAuthenticator:
            ({required String casUsername, required String password}) async {
              expect(casUsername, 'nam.nguyen');
              expect(password, 'mybk-pass');
              return (fullName: 'Nguyen Van Nam', casUsername: 'nam.nguyen');
            },
      );

      await expectLater(
        authService.loginWithHcmut(email: 'not-bk@gmail.com', password: 'pw'),
        throwsA(isA<ApiException>()),
      );

      final user = await authService.loginWithHcmut(
        email: '  Nam.Nguyen@hcmut.edu.vn ',
        password: 'mybk-pass',
      );

      expect(sentBody['email'], 'nam.nguyen@hcmut.edu.vn');
      expect(sentBody['full_name'], 'Nguyen Van Nam');
      expect(sentBody['hcmut_username'], 'nam.nguyen');
      expect(user.fullName, 'Nguyen Van Nam');
      expect(user.authProvider, 'hcmut');
      expect(await store.getToken(), 'tok-hcmut');
      expect(await store.getCredentials(), isNull);
      final hcmutCreds = await store.getHcmutCredentials(
        'nam.nguyen@hcmut.edu.vn',
      );
      expect(hcmutCreds?.username, 'nam.nguyen');
      expect(hcmutCreds?.password, 'mybk-pass');
    });

    test('startGoogleLogin handles onboarding and completeGoogleLogin', () async {
      final fakeStorage = _FakeSecureStorage();
      final store = SecureAuthStore(storage: fakeStorage);

      final apiClient = ApiClient(
        client: MockClient((request) async {
          expect(request.url.path, '/api/auth/google/complete');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['pending_token'], 'pend-123');
          expect(body['full_name'], 'Tran Minh C');
          return http.Response(
            jsonEncode({
              'access_token': 'tok-google-final',
              'user': {
                'id': 31,
                'email': 'minhc@gmail.com',
                'username': 'minhc',
                'full_name': 'Tran Minh C',
                'avatar_url': 'https://lh3.googleusercontent.com/a/photo',
                'auth_provider': 'google',
                'role': 'student',
              },
            }),
            200,
          );
        }),
      );

      String? launchedUrl;
      final authService = AuthService(
        authStore: store,
        apiClient: apiClient,
        googleOAuthLauncher: (url) async {
          launchedUrl = url;
          return 'bkcal://auth/google?mode=onboarding&pending_token=pend-123&email=minhc%40gmail.com&name=Minh%20C&picture=https%3A%2F%2Flh3.googleusercontent.com%2Fa%2Fphoto';
        },
      );

      final result = await authService.startGoogleLogin();
      expect(launchedUrl, contains('/api/auth/google/start?client=mobile'));
      expect(result.isOnboarding, isTrue);
      expect(result.pendingToken, 'pend-123');
      expect(result.email, 'minhc@gmail.com');
      expect(result.defaultName, 'Minh C');
      expect(result.avatarUrl, 'https://lh3.googleusercontent.com/a/photo');

      final completed = await authService.completeGoogleLogin(
        pendingToken: result.pendingToken!,
        fullName: 'Tran Minh C',
      );
      expect(completed.fullName, 'Tran Minh C');
      expect(completed.authProvider, 'google');
      expect(await store.getToken(), 'tok-google-final');
    });

    test(
      'startGoogleLogin handles returning login mode and cancellation',
      () async {
        final fakeStorage = _FakeSecureStorage();
        final store = SecureAuthStore(storage: fakeStorage);

        final apiClient = ApiClient(
          client: MockClient((request) async {
            expect(request.url.path, '/api/auth/me');
            expect(request.headers['Authorization'], 'Bearer tok-returning');
            return http.Response(
              jsonEncode({
                'id': 42,
                'email': 'ret@gmail.com',
                'username': 'ret',
                'full_name': 'Returning User',
                'avatar_url': '',
                'auth_provider': 'google',
                'role': 'student',
              }),
              200,
            );
          }),
        );

        final authLogin = AuthService(
          authStore: store,
          apiClient: apiClient,
          googleOAuthLauncher: (_) async =>
              'bkcal://auth/google?mode=login&access_token=tok-returning',
        );

        final res = await authLogin.startGoogleLogin();
        expect(res.isOnboarding, isFalse);
        expect(res.session?.email, 'ret@gmail.com');
        expect(await store.getToken(), 'tok-returning');

        final authCancelled = AuthService(
          authStore: store,
          apiClient: apiClient,
          googleOAuthLauncher: (_) async => null,
        );
        await expectLater(
          authCancelled.startGoogleLogin(),
          throwsA(
            isA<ApiException>().having(
              (e) => e.message,
              'message',
              'Google sign-in cancelled',
            ),
          ),
        );
      },
    );

    test('updateProfile, generateWebLoginCode, and pickAvatarImage work end-to-end', () async {
      final fakeStorage = _FakeSecureStorage();
      final store = SecureAuthStore(storage: fakeStorage);
      await store.saveSessionBundle(
        email: 'u@hcmut.edu.vn',
        token: 'tok-active',
        user: const UserSession(
          id: 7,
          email: 'u@hcmut.edu.vn',
          username: 'u',
          fullName: 'Old Name',
          authProvider: 'hcmut',
        ),
      );

      final apiClient = ApiClient(
        client: MockClient((request) async {
          if (request.url.path == '/api/auth/profile' &&
              request.method == 'PATCH') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['full_name'], 'New Name');
            expect(body['avatar_url'], 'data:image/jpeg;base64,xyz');
            return http.Response(
              jsonEncode({
                'id': 7,
                'email': 'u@hcmut.edu.vn',
                'username': 'u',
                'full_name': 'New Name',
                'avatar_url': 'data:image/jpeg;base64,xyz',
                'auth_provider': 'hcmut',
                'role': 'student',
              }),
              200,
            );
          }
          if (request.url.path == '/api/auth/web-code' &&
              request.method == 'POST') {
            return http.Response(
              jsonEncode({'code': '654321', 'expires_in_seconds': 180}),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final authService = AuthService(
        authStore: store,
        apiClient: apiClient,
        avatarImagePicker: () async => 'data:image/jpeg;base64,xyz',
      );

      final picked = await authService.pickAvatarImage();
      expect(picked, 'data:image/jpeg;base64,xyz');

      final updated = await authService.updateProfile(
        fullName: 'New Name',
        avatarUrl: picked,
      );
      expect(updated.fullName, 'New Name');
      expect((await store.getCachedUser())?.fullName, 'New Name');

      final codeRes = await authService.generateWebLoginCode();
      expect(codeRes.code, '654321');
      expect(codeRes.expiresInSeconds, 180);
    });
  });

  group('AuthService stale LAN override recovery', () {
    test('clears private LAN custom override when remote server is healthy and retries action', () async {
      final fakeStorage = _FakeSecureStorage();
      final store = SecureAuthStore(storage: fakeStorage);
      await store.setServerUrl('http://192.168.1.42:8000');
      expect(await store.hasCustomServerOverride(), isTrue);

      final configClient = MockClient((_) async {
        return http.Response(
          jsonEncode({'server_url': 'https://bkcal-api.bkcal.workers.dev'}),
          200,
        );
      });

      final visitedHosts = <String>[];
      final apiClient = ApiClient(
        client: MockClient((request) async {
          visitedHosts.add('${request.url.host}${request.url.path}');
          if (request.url.host == '192.168.1.42') {
            throw const SocketException('LAN server unreachable');
          }
          if (request.url.host == 'bkcal-api.bkcal.workers.dev' &&
              request.url.path == '/health') {
            return http.Response('{"status":"ok"}', 200);
          }
          if (request.url.host == 'bkcal-api.bkcal.workers.dev' &&
              request.url.path == '/api/auth/login') {
            return http.Response(
              jsonEncode({
                'access_token': 'tok-recovered',
                'user': {
                  'id': 1,
                  'email': 'admin@schedule.local',
                  'username': 'admin',
                  'full_name': 'Admin',
                  'auth_provider': 'sso',
                  'role': 'admin',
                },
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final authService = AuthService(
        authStore: store,
        apiClient: apiClient,
        serverConfigService: ServerConfigService(client: configClient),
      );

      final session = await authService.login(
        identifier: 'admin@schedule.local',
        password: 'secret',
      );

      expect(session.token, 'tok-recovered');
      expect(await store.hasCustomServerOverride(), isFalse);
      expect(await store.getServerUrl(), 'https://bkcal-api.bkcal.workers.dev');
      expect(visitedHosts, [
        '192.168.1.42/api/auth/login',
        'bkcal-api.bkcal.workers.dev/health',
        'bkcal-api.bkcal.workers.dev/api/auth/login',
      ]);
    });
  });

  group('MyBkLocalSyncService.authenticateProfile', () {
    test('invokes authenticateMyBkProfile channel method and returns normalized name', () async {
      final fakeStorage = _FakeSecureStorage();
      final store = SecureAuthStore(storage: fakeStorage);
      const channel = MethodChannel(MyBkLocalSyncService.channelName);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'authenticateMyBkProfile');
            expect(call.arguments, {
              'username': '2410001',
              'password': 'secret',
            });
            return {'fullName': '  Tran   Van   An ', 'casUsername': '2410001'};
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = MyBkLocalSyncService(
        localDb: _FakeLocalDb(),
        authStore: store,
      );
      final profile = await service.authenticateProfile(
        casUsername: '2410001',
        password: 'secret',
      );

      expect(profile.fullName, 'Tran Van An');
      expect(profile.casUsername, '2410001');
    });
  });
}

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/passkey_info.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/services/auth_service.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const passkeyChannel = MethodChannel('com.student.schedule/passkey');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(passkeyChannel, null);
  });

  group('PasskeyInfo.fromJson', () {
    test('parses snake_case fields including SQLite integer backed_up', () {
      final info = PasskeyInfo.fromJson({
        'id': 'pk-1',
        'credential_id': 'cred-abc',
        'device_name': 'Pixel 8',
        'device_type': 'multiDevice',
        'backed_up': 1,
        'created_at': '2026-12-15T04:00:00Z',
        'last_used_at': '2026-12-15 05:30:00',
      });

      expect(info.id, 'pk-1');
      expect(info.credentialId, 'cred-abc');
      expect(info.deviceName, 'Pixel 8');
      expect(info.deviceType, 'multiDevice');
      expect(info.backedUp, isTrue);
      expect(info.createdAt, DateTime.utc(2026, 12, 15, 4));
      expect(info.lastUsedAt, DateTime(2026, 12, 15, 5, 30));
    });

    test('applies defaults when optional fields are blank or missing', () {
      final info = PasskeyInfo.fromJson({
        'id': 'pk-2',
        'credential_id': 'cred-xyz',
        'device_name': '   ',
        'device_type': '',
        'backed_up': 0,
        'created_at': null,
        'last_used_at': '',
      });

      expect(info.id, 'pk-2');
      expect(info.credentialId, 'cred-xyz');
      expect(info.deviceName, 'Passkey');
      expect(info.deviceType, 'multiDevice');
      expect(info.backedUp, isFalse);
      expect(info.createdAt, isNull);
      expect(info.lastUsedAt, isNull);
    });
  });

  group('AuthService passkey login', () {
    test('loginWithPasskey saves token/session, clears password, and preserves local HCMUT creds', () async {
      final storage = _FakeSecureStorage();
      final store = SecureAuthStore(storage: storage);

      const previousUser = UserSession(
        id: 7,
        email: 'sv@hcmut.edu.vn',
        username: 'sv',
        fullName: 'Nguyen Van SV',
        authProvider: 'sso',
      );
      await store.saveAuthBundle(
        email: 'sv@hcmut.edu.vn',
        password: 'old-sso-password',
        token: 'old-token',
        user: previousUser,
      );
      await store.saveHcmutCredentials(
        'sv@hcmut.edu.vn',
        username: 'sv',
        password: 'mybk-secret-password',
        semester: '20262',
      );

      String? capturedRequestJson;
      Map<String, dynamic>? capturedVerifyBody;

      final apiClient = ApiClient(
        client: MockClient((request) async {
          if (request.url.path == '/api/auth/passkey/login/options') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['identifier'], 'sv@hcmut.edu.vn');
            return http.Response(
              jsonEncode({
                'challenge_id': 'ch-login-1',
                'options': {
                  'challenge': 'abc123',
                  'rpId': 'bkcal-api.bkcal.workers.dev',
                  'timeout': 60000,
                },
              }),
              200,
            );
          }
          if (request.url.path == '/api/auth/passkey/login/verify') {
            capturedVerifyBody =
                jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'access_token': 'jwt-passkey-1',
                'token_type': 'bearer',
                'user': {
                  'id': 7,
                  'email': 'sv@hcmut.edu.vn',
                  'username': 'sv',
                  'full_name': 'Nguyen Van SV',
                  'avatar_url': '',
                  'auth_provider': 'google',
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

      final authService = AuthService(
        authStore: store,
        apiClient: apiClient,
        passkeyGetter: (requestJson) async {
          capturedRequestJson = requestJson;
          return jsonEncode({
            'id': 'cred-1',
            'rawId': 'cred-1',
            'type': 'public-key',
            'response': {'signature': 'sig-1'},
          });
        },
      );

      final session = await authService.loginWithPasskey(
        identifier: 'sv@hcmut.edu.vn',
      );

      expect(session.email, 'sv@hcmut.edu.vn');
      expect(session.token, 'jwt-passkey-1');
      expect(session.isOffline, isFalse);

      final decodedPrompt =
          jsonDecode(capturedRequestJson!) as Map<String, dynamic>;
      expect(decodedPrompt['challenge'], 'abc123');
      expect(decodedPrompt['rpId'], 'bkcal-api.bkcal.workers.dev');

      expect(capturedVerifyBody!['challenge_id'], 'ch-login-1');
      expect(
        (capturedVerifyBody!['credential'] as Map<String, dynamic>)['id'],
        'cred-1',
      );
      expect(capturedVerifyBody!['device_id'], isNotEmpty);

      // Password cleared so non-SSO auto-login relies on JWT, not stale SSO password.
      expect(await store.getCredentials(), isNull);
      expect(await store.getToken(), 'jwt-passkey-1');
      expect((await store.getCachedUser())?.email, 'sv@hcmut.edu.vn');

      // Local HCMUT credentials remain intact.
      final hcmutCreds = await store.getHcmutCredentials('sv@hcmut.edu.vn');
      expect(hcmutCreds, isNotNull);
      expect(hcmutCreds!.username, 'sv');
      expect(hcmutCreds.password, 'mybk-secret-password');
      expect(hcmutCreds.semester, '20262');
    });

    test('loginWithPasskey uses MethodChannel com.student.schedule/passkey by default', () async {
      final store = SecureAuthStore(storage: _FakeSecureStorage());
      String? invokedMethod;
      dynamic invokedArgs;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(passkeyChannel, (call) async {
            invokedMethod = call.method;
            invokedArgs = call.arguments;
            return jsonEncode({'id': 'cred-channel', 'type': 'public-key'});
          });

      final apiClient = ApiClient(
        client: MockClient((request) async {
          if (request.url.path == '/api/auth/passkey/login/options') {
            return http.Response(
              jsonEncode({
                'challenge_id': 'ch-chan',
                'options': {'challenge': 'xyz'},
              }),
              200,
            );
          }
          if (request.url.path == '/api/auth/passkey/login/verify') {
            return http.Response(
              jsonEncode({
                'access_token': 'jwt-chan',
                'user': {
                  'id': 1,
                  'email': 'u@example.com',
                  'username': 'u',
                  'auth_provider': 'sso',
                },
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final authService = AuthService(authStore: store, apiClient: apiClient);
      final session = await authService.loginWithPasskey();

      expect(invokedMethod, 'getPasskey');
      expect(
        (invokedArgs as Map)['requestJson'],
        jsonEncode({'challenge': 'xyz'}),
      );
      expect(session.token, 'jwt-chan');
    });

    test('maps CANCELLED and NO_CREDENTIAL PlatformExceptions to ApiException codes', () async {
      final store = SecureAuthStore(storage: _FakeSecureStorage());
      final apiClient = ApiClient(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'challenge_id': 'ch-err',
              'options': {'challenge': 'c'},
            }),
            200,
          ),
        ),
      );

      final cancelledService = AuthService(
        authStore: store,
        apiClient: apiClient,
        passkeyGetter: (_) async =>
            throw PlatformException(code: 'CANCELLED', message: 'User backed'),
      );
      await expectLater(
        cancelledService.loginWithPasskey(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'PASSKEY_CANCELLED',
          ),
        ),
      );

      final noCredService = AuthService(
        authStore: store,
        apiClient: apiClient,
        passkeyGetter: (_) async => throw PlatformException(
          code: 'NO_CREDENTIAL',
          message: 'None found',
        ),
      );
      await expectLater(
        noCredService.loginWithPasskey(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'PASSKEY_NO_CREDENTIAL',
          ),
        ),
      );

      final genericErrService = AuthService(
        authStore: store,
        apiClient: apiClient,
        passkeyGetter: (_) async => throw PlatformException(
          code: 'PASSKEY_ERROR',
          message: 'Hardware unavailable',
        ),
      );
      await expectLater(
        genericErrService.loginWithPasskey(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'Hardware unavailable',
          ),
        ),
      );
    });
  });

  group('AuthService passkey management (register, list, delete)', () {
    test('registerPasskey creates passkey and returns PasskeyInfo', () async {
      final store = SecureAuthStore(storage: _FakeSecureStorage());
      await store.saveSessionBundle(
        email: 'u@example.com',
        token: 'jwt-1',
        user: const UserSession(id: 1, email: 'u@example.com', username: 'u'),
      );

      Map<String, dynamic>? capturedVerifyBody;
      final apiClient = ApiClient(
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer jwt-1');
          if (request.url.path == '/api/auth/passkey/register/options') {
            return http.Response(
              jsonEncode({
                'challenge_id': 'ch-reg-1',
                'options': {
                  'challenge': 'reg-challenge',
                  'rp': {'name': 'BK Cal', 'id': 'bkcal-api.bkcal.workers.dev'},
                },
              }),
              200,
            );
          }
          if (request.url.path == '/api/auth/passkey/register/verify') {
            capturedVerifyBody =
                jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'passkey': {
                  'id': 'pk-new',
                  'credential_id': 'cred-new',
                  'device_name': 'My Android',
                  'device_type': 'multiDevice',
                  'backed_up': 1,
                  'created_at': '2026-12-15T10:00:00Z',
                  'last_used_at': null,
                },
              }),
              201,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final authService = AuthService(
        authStore: store,
        apiClient: apiClient,
        passkeyCreator: (requestJson) async {
          final parsed = jsonDecode(requestJson) as Map<String, dynamic>;
          expect(parsed['challenge'], 'reg-challenge');
          return jsonEncode({
            'id': 'cred-new',
            'rawId': 'cred-new',
            'type': 'public-key',
          });
        },
      );

      final info = await authService.registerPasskey(deviceName: 'My Android');
      expect(info.id, 'pk-new');
      expect(info.credentialId, 'cred-new');
      expect(info.deviceName, 'My Android');
      expect(info.backedUp, isTrue);

      expect(capturedVerifyBody!['challenge_id'], 'ch-reg-1');
      expect(capturedVerifyBody!['device_name'], 'My Android');
      expect(
        (capturedVerifyBody!['credential'] as Map<String, dynamic>)['id'],
        'cred-new',
      );
    });

    test('registerPasskey maps CANCELLED PlatformException', () async {
      final store = SecureAuthStore(storage: _FakeSecureStorage());
      await store.saveSessionBundle(
        email: 'u@example.com',
        token: 'jwt-1',
        user: const UserSession(id: 1, email: 'u@example.com', username: 'u'),
      );

      final apiClient = ApiClient(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'challenge_id': 'ch-reg-cancel',
              'options': {'challenge': 'c'},
            }),
            200,
          ),
        ),
      );
      final authService = AuthService(
        authStore: store,
        apiClient: apiClient,
        passkeyCreator: (_) async => throw PlatformException(
          code: 'CANCELLED',
          message: 'User canceled',
        ),
      );

      await expectLater(
        authService.registerPasskey(deviceName: 'Android'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'PASSKEY_CANCELLED',
          ),
        ),
      );
    });

    test(
      'registerPasskey, listPasskeys, deletePasskey require stored token',
      () async {
        final store = SecureAuthStore(storage: _FakeSecureStorage());
        final apiClient = ApiClient(
          client: MockClient((_) async => http.Response('Unexpected', 500)),
        );
        final authService = AuthService(authStore: store, apiClient: apiClient);

        await expectLater(
          authService.registerPasskey(),
          throwsA(
            isA<ApiException>().having((e) => e.isUnauthorized, '401', isTrue),
          ),
        );
        await expectLater(
          authService.listPasskeys(),
          throwsA(
            isA<ApiException>().having((e) => e.isUnauthorized, '401', isTrue),
          ),
        );
        await expectLater(
          authService.deletePasskey('pk-1'),
          throwsA(
            isA<ApiException>().having((e) => e.isUnauthorized, '401', isTrue),
          ),
        );
      },
    );

    test('listPasskeys and deletePasskey call expected endpoints', () async {
      final store = SecureAuthStore(storage: _FakeSecureStorage());
      await store.saveSessionBundle(
        email: 'u@example.com',
        token: 'jwt-list',
        user: const UserSession(id: 1, email: 'u@example.com', username: 'u'),
      );

      var deletedCalled = false;
      final apiClient = ApiClient(
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer jwt-list');
          if (request.method == 'GET' &&
              request.url.path == '/api/auth/passkeys') {
            return http.Response(
              jsonEncode({
                'passkeys': [
                  {
                    'id': 'pk-1',
                    'credential_id': 'c-1',
                    'device_name': 'Pixel',
                    'device_type': 'multiDevice',
                    'backed_up': true,
                    'created_at': '2026-12-15T01:00:00Z',
                  },
                ],
              }),
              200,
            );
          }
          if (request.method == 'DELETE' &&
              request.url.path == '/api/auth/passkeys/pk-1') {
            deletedCalled = true;
            return http.Response(
              jsonEncode({'deleted': true, 'id': 'pk-1'}),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final authService = AuthService(authStore: store, apiClient: apiClient);
      final list = await authService.listPasskeys();
      expect(list, hasLength(1));
      expect(list.first.id, 'pk-1');
      expect(list.first.deviceName, 'Pixel');

      await authService.deletePasskey('pk-1');
      expect(deletedCalled, isTrue);
    });
  });
}

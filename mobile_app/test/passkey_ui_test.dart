import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/passkey_info.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/account_profile_screen.dart';
import 'package:student_schedule_app/presentation/screens/login_screen.dart';
import 'package:student_schedule_app/services/auth_service.dart';

class _MemoryAuthStore extends SecureAuthStore {
  @override
  Future<String> getServerUrl() async => 'https://bkcal-api.bkcal.workers.dev';

  @override
  Future<bool> hasCustomServerOverride() async => false;

  @override
  Future<String?> getToken() async => 'test-token';

  @override
  Future<StoredCredentials?> getCredentials() async => null;

  @override
  Future<UserSession?> getCachedUser() async => null;

  @override
  Future<void> saveCachedUser(UserSession user) async {}
}

class _FakePasskeyAuthService extends AuthService {
  UserSession passkeySession = const UserSession(
    id: 42,
    email: 'passkey@hcmut.edu.vn',
    username: 'passkey_user',
    fullName: 'Passkey Student',
    authProvider: 'hcmut',
    token: 'tok-passkey',
  );

  ApiException? loginError;
  ApiException? registerError;
  int loginPasskeyCalls = 0;
  String? lastRegisteredDeviceName;
  final List<PasskeyInfo> passkeys;
  PasskeyInfo nextRegisteredPasskey = PasskeyInfo(
    id: 'pk-2',
    credentialId: 'cred-2',
    deviceName: 'Android',
    deviceType: 'multiDevice',
    backedUp: true,
    createdAt: DateTime(2026, 12, 15),
  );
  final List<String> deletedIds = [];

  _FakePasskeyAuthService({List<PasskeyInfo>? initialPasskeys})
    : passkeys = List<PasskeyInfo>.from(initialPasskeys ?? const []),
      super(authStore: _MemoryAuthStore(), apiClient: ApiClient());

  @override
  Future<UserSession> loginWithPasskey({String? identifier}) async {
    loginPasskeyCalls += 1;
    if (loginError != null) {
      throw loginError!;
    }
    return passkeySession;
  }

  @override
  Future<List<PasskeyInfo>> listPasskeys() async {
    return List<PasskeyInfo>.from(passkeys);
  }

  @override
  Future<PasskeyInfo> registerPasskey({String? deviceName}) async {
    lastRegisteredDeviceName = deviceName;
    if (registerError != null) {
      throw registerError!;
    }
    passkeys.add(nextRegisteredPasskey);
    return nextRegisteredPasskey;
  }

  @override
  Future<void> deletePasskey(String passkeyId) async {
    deletedIds.add(passkeyId);
    passkeys.removeWhere((p) => p.id == passkeyId);
  }
}

Widget _wrapApp(Widget home, {ScheduleProvider? provider}) {
  final app = MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
  if (provider == null) return app;
  return ChangeNotifierProvider<ScheduleProvider>.value(
    value: provider,
    child: app,
  );
}

void main() {
  group('LoginScreen Passkey UI', () {
    testWidgets(
      'renders passkey button below Google button and calls onAuthenticated on success',
      (tester) async {
        final fakeAuth = _FakePasskeyAuthService();
        UserSession? authed;

        await tester.pumpWidget(
          _wrapApp(
            LoginScreen(
              authService: fakeAuth,
              onAuthenticated: (s) => authed = s,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final googleBtn = find.byKey(const Key('login_google_button'));
        final passkeyBtn = find.byKey(const Key('login_passkey_button'));
        expect(googleBtn, findsOneWidget);
        expect(passkeyBtn, findsOneWidget);
        expect(
          tester.getTopLeft(passkeyBtn).dy > tester.getTopLeft(googleBtn).dy,
          isTrue,
        );
        expect(find.text('Sign in with Passkey'), findsOneWidget);
        expect(find.byIcon(Icons.fingerprint), findsOneWidget);

        await tester.ensureVisible(passkeyBtn);
        await tester.tap(passkeyBtn);
        await tester.pumpAndSettle();

        expect(fakeAuth.loginPasskeyCalls, 1);
        expect(authed?.id, 42);
        expect(authed?.displayName, 'Passkey Student');
      },
    );

    testWidgets(
      'PASSKEY_CANCELLED resets loading silently without showing error banner',
      (tester) async {
        final fakeAuth = _FakePasskeyAuthService()
          ..loginError = const ApiException(message: 'PASSKEY_CANCELLED');
        UserSession? authed;

        await tester.pumpWidget(
          _wrapApp(
            LoginScreen(
              authService: fakeAuth,
              onAuthenticated: (s) => authed = s,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final passkeyBtn = find.byKey(const Key('login_passkey_button'));
        await tester.ensureVisible(passkeyBtn);
        await tester.tap(passkeyBtn);
        await tester.pumpAndSettle();

        expect(fakeAuth.loginPasskeyCalls, 1);
        expect(authed, isNull);
        expect(find.textContaining('PASSKEY_CANCELLED'), findsNothing);
        expect(find.textContaining('Passkey sign-in failed'), findsNothing);
        expect(
          find.textContaining('No passkey found on this device'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'PASSKEY_NO_CREDENTIAL displays localized no-credential error',
      (tester) async {
        final fakeAuth = _FakePasskeyAuthService()
          ..loginError = const ApiException(message: 'PASSKEY_NO_CREDENTIAL');
        UserSession? authed;

        await tester.pumpWidget(
          _wrapApp(
            LoginScreen(
              authService: fakeAuth,
              onAuthenticated: (s) => authed = s,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final passkeyBtn = find.byKey(const Key('login_passkey_button'));
        await tester.ensureVisible(passkeyBtn);
        await tester.tap(passkeyBtn);
        await tester.pumpAndSettle();

        expect(authed, isNull);
        expect(
          find.text(
            'No passkey found on this device. Sign in first and add a passkey in Account Profile.',
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('AccountProfileScreen Passkey UI', () {
    ScheduleProvider makeProvider() {
      return ScheduleProvider(
        session: const UserSession(
          id: 21,
          email: 'sv@hcmut.edu.vn',
          username: 'sv',
          fullName: 'Nguyen Van A',
          authProvider: 'hcmut',
          role: 'student',
          token: 'tok-hcmut',
        ),
        initialSchedules: const [],
        now: DateTime(2027, 1, 4, 8, 30),
        focusedDate: DateTime(2027, 1, 4),
        enableClockTimer: false,
      );
    }

    testWidgets(
      'renders initial passkey list, adds new passkey with SnackBar, and deletes after confirmation',
      (tester) async {
        final fakeAuth = _FakePasskeyAuthService(
          initialPasskeys: [
            PasskeyInfo(
              id: 'pk-1',
              credentialId: 'cred-1',
              deviceName: 'Pixel 8',
              deviceType: 'multiDevice',
              backedUp: true,
              createdAt: DateTime(2026, 12, 10),
              lastUsedAt: DateTime(2026, 12, 14),
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapApp(
            AccountProfileScreen(authService: fakeAuth),
            provider: makeProvider(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('profile_passkey_card')), findsOneWidget);
        expect(find.text('Pixel 8'), findsOneWidget);
        expect(find.byKey(const ValueKey('passkey_row_pk-1')), findsOneWidget);

        // Register a new passkey
        final addBtn = find.byKey(const Key('register_passkey_button'));
        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        expect(fakeAuth.lastRegisteredDeviceName, 'Android');
        expect(find.byKey(const ValueKey('passkey_row_pk-2')), findsOneWidget);
        expect(find.text('Android'), findsOneWidget);
        expect(find.text('Passkey added to this device.'), findsOneWidget);

        // Delete the first passkey -> confirmation dialog -> confirms delete
        final deleteBtn = find.byKey(const ValueKey('delete_passkey_pk-1'));
        await tester.ensureVisible(deleteBtn);
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('passkey_delete_confirm_dialog')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('passkey_delete_confirm')));
        await tester.pumpAndSettle();

        expect(fakeAuth.deletedIds, ['pk-1']);
        expect(find.byKey(const ValueKey('passkey_row_pk-1')), findsNothing);
        expect(find.byKey(const ValueKey('passkey_row_pk-2')), findsOneWidget);
        expect(find.text('Passkey deleted.'), findsOneWidget);
      },
    );

    testWidgets(
      'shows empty hint when no passkeys and ignores PASSKEY_CANCELLED on register',
      (tester) async {
        final fakeAuth = _FakePasskeyAuthService()
          ..registerError = const ApiException(message: 'PASSKEY_CANCELLED');

        await tester.pumpWidget(
          _wrapApp(
            AccountProfileScreen(authService: fakeAuth),
            provider: makeProvider(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('No passkeys registered yet.'), findsOneWidget);

        final addBtn = find.byKey(const Key('register_passkey_button'));
        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        expect(find.text('No passkeys registered yet.'), findsOneWidget);
        expect(find.textContaining('PASSKEY_CANCELLED'), findsNothing);
      },
    );
  });
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/account_profile_screen.dart';
import 'package:student_schedule_app/presentation/screens/home_screen.dart';
import 'package:student_schedule_app/presentation/screens/login_screen.dart';
import 'package:student_schedule_app/presentation/widgets/user_avatar.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';

class _MemoryAuthStore extends SecureAuthStore {
  String _serverUrl = 'https://bkcal-api.bkcal.workers.dev';
  bool _custom = false;

  @override
  Future<String> getServerUrl() async => _serverUrl;

  @override
  Future<bool> hasCustomServerOverride() async => _custom;

  @override
  Future<void> setServerUrl(String url) async {
    _serverUrl = url.trim();
    _custom = true;
  }

  @override
  Future<String?> getToken() async => 'test-token';

  @override
  Future<StoredCredentials?> getCredentials() async => null;

  @override
  Future<UserSession?> getCachedUser() async => null;

  @override
  Future<void> saveCachedUser(UserSession user) async {}
}

class _FakeV111AuthService extends AuthService {
  GoogleOAuthResult nextGoogleResult = const GoogleOAuthResult(
    isOnboarding: false,
    session: UserSession(
      id: 10,
      email: 'student@gmail.com',
      username: 'student',
      fullName: 'Returning Student',
      authProvider: 'google',
      token: 'tok-g',
    ),
  );

  bool failSsoWith403 = false;
  String? pickedAvatarDataUri;
  String? lastHcmutEmail;
  String? lastHcmutPassword;
  String? lastSsoIdentifier;
  String? lastSsoPassword;
  String? lastCompletedPendingToken;
  String? lastCompletedFullName;
  String? lastUpdatedFullName;
  String? lastUpdatedAvatarUrl;
  String nextWebCode = '482910';
  int nextWebCodeExpires = 180;

  _FakeV111AuthService()
    : super(authStore: _MemoryAuthStore(), apiClient: ApiClient());

  @override
  Future<UserSession> loginWithHcmut({
    required String email,
    required String password,
  }) async {
    lastHcmutEmail = email;
    lastHcmutPassword = password;
    return UserSession(
      id: 21,
      email: email,
      username: email.split('@').first,
      fullName: 'Nguyen Van A',
      authProvider: 'hcmut',
      hasHcmutLinked: true,
      hcmutUsername: email.split('@').first,
      token: 'tok-hcmut',
    );
  }

  @override
  Future<GoogleOAuthResult> startGoogleLogin() async => nextGoogleResult;

  @override
  Future<UserSession> completeGoogleLogin({
    required String pendingToken,
    required String fullName,
  }) async {
    lastCompletedPendingToken = pendingToken;
    lastCompletedFullName = fullName;
    return UserSession(
      id: 22,
      email: nextGoogleResult.email ?? 'new.google@gmail.com',
      username: 'new.google',
      fullName: fullName,
      avatarUrl: nextGoogleResult.avatarUrl ?? '',
      authProvider: 'google',
      token: 'tok-google-new',
    );
  }

  @override
  Future<UserSession> login({
    required String identifier,
    required String password,
    String? serverUrl,
  }) async {
    if (failSsoWith403) {
      throw const ApiException(
        statusCode: 403,
        message: 'SSO sign-in is restricted to Admin and Contributor accounts.',
      );
    }
    lastSsoIdentifier = identifier;
    lastSsoPassword = password;
    return const UserSession(
      id: 1,
      email: 'admin@bkcal.local',
      username: 'admin',
      fullName: 'Portal Admin',
      authProvider: 'sso',
      role: 'admin',
      token: 'tok-sso',
    );
  }

  @override
  Future<String?> pickAvatarImage() async => pickedAvatarDataUri;

  @override
  Future<UserSession> updateProfile({
    String? fullName,
    String? avatarUrl,
  }) async {
    lastUpdatedFullName = fullName;
    lastUpdatedAvatarUrl = avatarUrl;
    return UserSession(
      id: 21,
      email: 'sv@hcmut.edu.vn',
      username: 'sv',
      fullName: fullName ?? '',
      avatarUrl: avatarUrl ?? '',
      authProvider: 'hcmut',
      role: 'student',
      token: 'tok-hcmut',
    );
  }

  @override
  Future<({String code, int expiresInSeconds})> generateWebLoginCode() async {
    return (code: nextWebCode, expiresInSeconds: nextWebCodeExpires);
  }

  @override
  Future<bool> checkServerOnline() async => true;

  @override
  Future<bool> hasPromptedPermissions() async => true;
}

class _FakeAlarmService extends AlarmService {
  @override
  Future<Map<String, bool>> checkPermissions() async => const {
    'notifications': true,
    'exactAlarm': true,
    'fullScreenIntent': true,
    'allGranted': true,
  };
}

// 1x1 transparent PNG base64 for MemoryImage tests.
final String _sampleBase64Png =
    'data:image/png;base64,${base64Encode(const <int>[137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84, 120, 156, 99, 96, 0, 0, 0, 2, 0, 1, 226, 33, 188, 51, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])}';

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
  group('UserAvatar widget', () {
    testWidgets('renders 1-2 uppercase initials when avatarUrl is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapApp(
          const Scaffold(
            body: Column(
              children: [
                UserAvatar(displayName: 'Nguyen Van A'),
                UserAvatar(displayName: 'student'),
              ],
            ),
          ),
        ),
      );
      expect(find.text('NA'), findsOneWidget);
      expect(find.text('S'), findsOneWidget);
    });

    testWidgets(
      'supports data URI MemoryImage and HTTP(S) NetworkImage with error handler',
      (tester) async {
        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: Column(
                children: [
                  UserAvatar(
                    avatarUrl: _sampleBase64Png,
                    displayName: 'Base64 User',
                  ),
                  const UserAvatar(
                    avatarUrl: 'https://example.com/avatar.png',
                    displayName: 'Remote User',
                  ),
                ],
              ),
            ),
          ),
        );

        final avatars = tester
            .widgetList<CircleAvatar>(find.byType(CircleAvatar))
            .toList();
        expect(avatars.length, 2);
        expect(avatars[0].backgroundImage, isA<MemoryImage>());
        expect(avatars[1].backgroundImage, isA<NetworkImage>());
        expect(avatars[1].onBackgroundImageError, isNotNull);
      },
    );
  });

  group('LoginScreen v1.11.0 3-provider flows', () {
    testWidgets(
      'removes Register link, validates @hcmut.edu.vn in default HCMUT mode, and signs in without Full Name field',
      (tester) async {
        final fakeAuth = _FakeV111AuthService();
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

        expect(find.byKey(const Key('goto_register_button')), findsNothing);
        expect(find.byKey(const Key('login_mode_hcmut')), findsOneWidget);
        expect(find.byKey(const Key('login_mode_sso')), findsOneWidget);
        expect(find.byKey(const Key('login_google_button')), findsOneWidget);

        // Rejects non-HCMUT email domain
        await tester.enterText(
          find.byKey(const Key('login_identifier_field')),
          'user@gmail.com',
        );
        await tester.enterText(
          find.byKey(const Key('login_password_field')),
          'secret123',
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Please enter a valid @hcmut.edu.vn email address.'),
          findsOneWidget,
        );
        expect(fakeAuth.lastHcmutEmail, isNull);

        // Accepts @hcmut.edu.vn email
        await tester.enterText(
          find.byKey(const Key('login_identifier_field')),
          'An.Nguyen@hcmut.edu.vn',
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pumpAndSettle();

        expect(fakeAuth.lastHcmutEmail, 'an.nguyen@hcmut.edu.vn');
        expect(fakeAuth.lastHcmutPassword, 'secret123');
        expect(authed?.authProvider, 'hcmut');
        expect(authed?.displayName, 'Nguyen Van A');
      },
    );

    testWidgets(
      'SSO mode displays Admin & Contributor caption and maps 403 to localized restricted error',
      (tester) async {
        final fakeAuth = _FakeV111AuthService()..failSsoWith403 = true;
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

        await tester.tap(find.byKey(const Key('login_mode_sso')));
        await tester.pumpAndSettle();

        expect(find.text('Dedicated to Admin & Contributors'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('login_identifier_field')),
          'student',
        );
        await tester.enterText(
          find.byKey(const Key('login_password_field')),
          'pass1234',
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'SSO sign-in is restricted to Admin and Contributor accounts.',
          ),
          findsOneWidget,
        );
        expect(authed, isNull);

        // Succeeds for valid admin account
        fakeAuth.failSsoWith403 = false;
        await tester.enterText(
          find.byKey(const Key('login_identifier_field')),
          'admin',
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pumpAndSettle();
        expect(fakeAuth.lastSsoIdentifier, 'admin');
        expect(authed?.role, 'admin');
      },
    );

    testWidgets(
      'Google login handles returning direct login vs first-time Full Name onboarding',
      (tester) async {
        // 1. Returning user -> immediate onAuthenticated
        final returningAuth = _FakeV111AuthService();
        UserSession? returningAuthed;

        await tester.pumpWidget(
          _wrapApp(
            LoginScreen(
              authService: returningAuth,
              onAuthenticated: (s) => returningAuthed = s,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('login_google_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('google_full_name_field')), findsNothing);
        expect(returningAuthed?.email, 'student@gmail.com');
        expect(returningAuthed?.displayName, 'Returning Student');

        // 2. First-time user -> shows Full Name onboarding pre-filled, then completes
        final onboardingAuth = _FakeV111AuthService()
          ..nextGoogleResult = const GoogleOAuthResult(
            isOnboarding: true,
            pendingToken: 'pending-tok-123',
            email: 'fresh.student@gmail.com',
            defaultName: 'Fresh Google Name',
            avatarUrl: '',
          );
        UserSession? onboardingAuthed;

        await tester.pumpWidget(
          _wrapApp(
            LoginScreen(
              authService: onboardingAuth,
              onAuthenticated: (s) => onboardingAuthed = s,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('login_google_button')));
        await tester.pumpAndSettle();

        final nameFieldFinder = find.byKey(const Key('google_full_name_field'));
        expect(nameFieldFinder, findsOneWidget);
        expect(find.text('fresh.student@gmail.com'), findsOneWidget);
        final fieldWidget = tester.widget<TextFormField>(nameFieldFinder);
        expect(fieldWidget.controller?.text, 'Fresh Google Name');

        await tester.enterText(nameFieldFinder, 'Le Minh Tuan');
        await tester.tap(
          find.byKey(const Key('google_onboarding_submit_button')),
        );
        await tester.pumpAndSettle();

        expect(onboardingAuth.lastCompletedPendingToken, 'pending-tok-123');
        expect(onboardingAuth.lastCompletedFullName, 'Le Minh Tuan');
        expect(onboardingAuthed?.displayName, 'Le Minh Tuan');
        expect(onboardingAuthed?.authProvider, 'google');
      },
    );
  });

  group('AccountDrawer & AccountProfileScreen v1.11.0', () {
    testWidgets(
      'AccountDrawer shows displayName, hides Change Password for hcmut/google, and opens AccountProfileScreen on header tap',
      (tester) async {
        const hcmutSession = UserSession(
          id: 21,
          email: 'sv@hcmut.edu.vn',
          username: 'sv',
          fullName: 'Nguyen Van A',
          authProvider: 'hcmut',
          role: 'student',
          token: 'tok-hcmut',
        );
        final provider = ScheduleProvider(
          session: hcmutSession,
          initialSchedules: const [],
          now: DateTime(2027, 1, 4, 8, 30),
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );
        final fakeAuth = _FakeV111AuthService();

        await tester.pumpWidget(
          _wrapApp(
            HomeScreen(
              authService: fakeAuth,
              alarmService: _FakeAlarmService(),
            ),
            provider: provider,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('account_button')));
        await tester.pumpAndSettle();

        expect(find.text('Nguyen Van A'), findsOneWidget);
        expect(find.text('sv@hcmut.edu.vn'), findsOneWidget);
        expect(find.byKey(const Key('drawer_change_password')), findsNothing);

        await tester.tap(find.byKey(const Key('drawer_account_header')));
        await tester.pumpAndSettle();

        expect(find.byType(AccountProfileScreen), findsOneWidget);
        expect(find.text('@sv'), findsOneWidget);
        expect(find.text('HCMUT'), findsWidgets);
      },
    );

    testWidgets(
      'AccountProfileScreen edits fullName & avatar, saves to provider + pops with SnackBar, and generates/copies Web Login Code',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                return null;
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        const initialSession = UserSession(
          id: 21,
          email: 'sv@hcmut.edu.vn',
          username: 'sv',
          fullName: 'Nguyen Van A',
          authProvider: 'hcmut',
          role: 'student',
          token: 'tok-hcmut',
        );
        final provider = ScheduleProvider(
          session: initialSession,
          initialSchedules: const [],
          now: DateTime(2027, 1, 4, 8, 30),
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );
        final fakeAuth = _FakeV111AuthService()
          ..pickedAvatarDataUri = _sampleBase64Png;

        await tester.pumpWidget(
          _wrapApp(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              AccountProfileScreen(authService: fakeAuth),
                        ),
                      );
                    },
                    child: const Text('Open Profile'),
                  ),
                ),
              ),
            ),
            provider: provider,
          ),
        );

        await tester.tap(find.text('Open Profile'));
        await tester.pumpAndSettle();

        expect(find.byType(AccountProfileScreen), findsOneWidget);

        // Pick avatar -> MemoryImage appears
        final changeAvatarBtn = find.byKey(
          const Key('profile_change_avatar_button'),
        );
        await tester.ensureVisible(changeAvatarBtn);
        await tester.tap(changeAvatarBtn);
        await tester.pumpAndSettle();

        final avatarWidget = tester.widget<CircleAvatar>(
          find.descendant(
            of: find.byType(UserAvatar),
            matching: find.byType(CircleAvatar),
          ),
        );
        expect(avatarWidget.backgroundImage, isA<MemoryImage>());

        // Generate Web Login Code, verify countdown tick, & tap to copy
        final genBtn = find.byKey(const Key('generate_web_code_button'));
        await tester.ensureVisible(genBtn);
        await tester.tap(genBtn);
        await tester.pump();
        expect(find.text('482910'), findsOneWidget);
        expect(find.textContaining('03:00'), findsOneWidget);

        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('02:59'), findsOneWidget);

        await tester.tap(find.byKey(const Key('web_login_code_copy_area')));
        await tester.pump();
        expect(find.text('Copied to clipboard'), findsOneWidget);

        // Edit full name & Save -> calls updateProfile, updates provider, pops with SnackBar (and disposes timer)
        final nameField = find.byKey(const Key('profile_full_name_field'));
        await tester.ensureVisible(nameField);
        await tester.enterText(nameField, 'Tran Thi B');

        final saveBtn = find.byKey(const Key('profile_save_button'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(fakeAuth.lastUpdatedFullName, 'Tran Thi B');
        expect(fakeAuth.lastUpdatedAvatarUrl, _sampleBase64Png);
        expect(provider.session?.fullName, 'Tran Thi B');
        expect(provider.session?.avatarUrl, _sampleBase64Png);
        expect(find.byType(AccountProfileScreen), findsNothing);
        expect(find.text('Profile updated successfully.'), findsOneWidget);
      },
    );
  });
}

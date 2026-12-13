import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:student_schedule_app/app.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/screens/home_screen.dart';
import 'package:student_schedule_app/presentation/screens/login_screen.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/mybk_local_sync_service.dart';
import 'package:student_schedule_app/services/server_config_service.dart';
import 'package:student_schedule_app/services/sync_service.dart';
import 'package:student_schedule_app/services/update_service.dart';

class _InMemoryLocalDb extends LocalDb {
  final List<ScheduleItem> _items = [];
  final Map<String, SubjectReminderPref> _prefs = {};

  @override
  Future<List<ScheduleItem>> getSchedules(
    String userEmail, {
    bool includeDeleted = false,
  }) async {
    return List<ScheduleItem>.from(_items);
  }

  @override
  Future<Map<String, SubjectReminderPref>> getReminderPrefs(
    String userEmail,
  ) async {
    return Map<String, SubjectReminderPref>.from(_prefs);
  }

  @override
  Future<int> getScheduleVersion(String userEmail) async => 1;

  @override
  Future<int> getServerScheduleVersion(String userEmail) async => 1;

  @override
  Future<void> setScheduleVersion(
    String userEmail,
    int version, {
    DateTime? lastSyncAt,
  }) async {}

  @override
  Future<void> setServerScheduleVersion(
    String userEmail,
    int version, {
    DateTime? lastSyncAt,
  }) async {}

  @override
  Future<List<ScheduleItem>> getDirtySchedules(String userEmail) async =>
      const [];

  @override
  Future<void> replaceServerSchedulesPreservingPrefs(
    String userEmail,
    List<ScheduleItem> serverSchedules, {
    bool preserveLocalMyBk = false,
  }) async {}

  @override
  Future<void> close() async {}
}

class _InMemoryAuthStore extends SecureAuthStore {
  StoredCredentials? _creds;
  UserSession? _cachedUser;
  String? _token;
  bool _promptedPermissions = true;

  @override
  Future<String> getServerUrl() async => 'https://schedule.example.com';

  @override
  Future<bool> hasCustomServerOverride() async => true;

  @override
  Future<String> getOrCreateDeviceId() async => 'test-device-1';

  @override
  Future<StoredCredentials?> getCredentials() async => _creds;

  @override
  Future<UserSession?> getCachedUser() async => _cachedUser;

  @override
  Future<String?> getToken() async => _token;

  @override
  Future<void> saveAuthBundle({
    required String email,
    required String password,
    required String token,
    required UserSession user,
  }) async {
    _creds = StoredCredentials(email: email, password: password);
    _token = token;
    _cachedUser = user;
  }

  @override
  Future<void> saveCachedUser(UserSession user) async {
    _cachedUser = user;
  }

  @override
  Future<void> clearCredentialsAndSession() async {
    _creds = null;
    _token = null;
    _cachedUser = null;
  }

  @override
  Future<StoredHcmutCredentials?> getHcmutCredentials(String userEmail) async =>
      null;

  @override
  Future<void> saveHcmutCredentials(
    String userEmail, {
    required String username,
    required String password,
    String? semester,
  }) async {}

  @override
  Future<void> clearHcmutCredentials(String userEmail) async {}

  @override
  Future<String?> getMyBkSnapshotHash(String userEmail) async => null;

  @override
  Future<void> saveMyBkSnapshotHash(String userEmail, String hash) async {}

  @override
  Future<void> clearMyBkSnapshotHash(String userEmail) async {}

  @override
  Future<bool> hasPromptedPermissions() async => _promptedPermissions;

  @override
  Future<void> markPermissionsPrompted() async {
    _promptedPermissions = true;
  }
}

class _DelayedAutoLoginAuthService extends AuthService {
  final UserSession? cachedSession;
  final Completer<AutoLoginResult> autoLoginCompleter =
      Completer<AutoLoginResult>();

  _DelayedAutoLoginAuthService({
    required super.authStore,
    required super.apiClient,
    this.cachedSession,
  });

  @override
  Future<UserSession?> getInstantCachedSession() async => cachedSession;

  @override
  Future<AutoLoginResult> tryAutoLogin() => autoLoginCompleter.future;

  @override
  Future<bool> hasPromptedPermissions() async => true;
}

class _TestAlarmService extends AlarmService {
  @override
  Future<Map<String, bool>> checkPermissions() async => const {
    'notifications': true,
    'exactAlarm': true,
    'fullScreenIntent': true,
    'allGranted': true,
  };

  @override
  Future<void> cancelAllAlarms() async {}

  @override
  Future<void> rescheduleUpcomingAlarms(
    List<ScheduleItem> schedules,
    dynamic prefs, {
    DateTime? now,
    int horizonDays = 14,
  }) async {}
}

class _ControlledMyBkSyncService extends MyBkLocalSyncService {
  final StoredHcmutCredentials? creds;
  Completer<MyBkLocalSyncOutcome>? activeCompleter;
  int syncCalls = 0;

  _ControlledMyBkSyncService({
    required super.localDb,
    required super.authStore,
    this.creds,
  });

  @override
  Future<StoredHcmutCredentials?> getStoredCredentials(
    String userEmail,
  ) async => creds;

  @override
  Future<MyBkLocalSyncOutcome> syncForUser(String userEmail) {
    syncCalls += 1;
    final completer = activeCompleter;
    if (completer != null && !completer.isCompleted) {
      return completer.future;
    }
    return Future.value(
      const MyBkLocalSyncOutcome(
        synced: true,
        changed: false,
        coursesCount: 0,
        examsCount: 0,
      ),
    );
  }
}

void main() {
  group('Fast offline startup & AuthService', () {
    test('tryAutoLogin returns noCredentials immediately without calling server config or API', () async {
      var configCalled = 0;
      var apiCalled = 0;
      final configClient = MockClient((_) async {
        configCalled += 1;
        return http.Response(
          '{"server_url":"https://x.trycloudflare.com"}',
          200,
        );
      });
      final apiHttp = MockClient((_) async {
        apiCalled += 1;
        return http.Response('{}', 200);
      });

      final store = _InMemoryAuthStore();
      final auth = AuthService(
        authStore: store,
        apiClient: ApiClient(client: apiHttp),
        serverConfigService: ServerConfigService(client: configClient),
      );

      final res = await auth.tryAutoLogin();
      expect(res.status, AutoLoginStatus.noCredentials);
      expect(configCalled, 0);
      expect(apiCalled, 0);
    });

    testWidgets(
      'AuthGate renders HomeScreen immediately from cached session without waiting for network auto-login',
      (tester) async {
        final store = _InMemoryAuthStore();
        const cachedUser = UserSession(
          id: 7,
          email: 'cached@hcmut.edu.vn',
          username: 'cached_user',
          role: 'student',
          token: 'tok-cached',
          hasHcmutLinked: false,
          scheduleVersion: 2,
          isOffline: true,
        );
        await store.saveAuthBundle(
          email: cachedUser.email,
          password: 'secret',
          token: 'tok-cached',
          user: cachedUser,
        );

        final localDb = _InMemoryLocalDb();
        final authService = _DelayedAutoLoginAuthService(
          authStore: store,
          apiClient: ApiClient(
            client: MockClient((_) async => http.Response('{}', 500)),
          ),
          cachedSession: cachedUser,
        );
        final provider = ScheduleProvider(
          localDb: localDb,
          authService: authService,
          alarmService: _TestAlarmService(),
          now: DateTime(2027, 1, 4, 8, 0),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          StudentScheduleApp(
            authService: authService,
            syncService: SyncService(
              localDb: localDb,
              apiClient: ApiClient(),
              authStore: store,
            ),
            alarmService: _TestAlarmService(),
            localDb: localDb,
            authStore: store,
            scheduleProviderOverride: provider,
            updateServiceOverride: AppUpdateService(
              httpClient: MockClient((_) async => http.Response('[]', 200)),
            ),
            localeOverride: const Locale('en'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // HomeScreen appears immediately while tryAutoLogin Completer has NOT completed.
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(provider.isOffline, isTrue);

        // Once background login succeeds, session upgrades online seamlessly.
        authService.autoLoginCompleter.complete(
          const AutoLoginResult(
            status: AutoLoginStatus.authenticatedOnline,
            session: UserSession(
              id: 7,
              email: 'cached@hcmut.edu.vn',
              username: 'cached_user',
              role: 'student',
              token: 'tok-fresh',
              hasHcmutLinked: false,
              scheduleVersion: 2,
              isOffline: false,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(provider.isOffline, isFalse);
      },
    );

    testWidgets(
      'AuthGate redirects to LoginScreen with invalid banner when background tryAutoLogin returns 401',
      (tester) async {
        final store = _InMemoryAuthStore();
        const cachedUser = UserSession(
          id: 8,
          email: 'revoked@hcmut.edu.vn',
          username: 'revoked_user',
          role: 'student',
          token: 'tok-old',
          hasHcmutLinked: false,
          scheduleVersion: 1,
          isOffline: true,
        );
        final localDb = _InMemoryLocalDb();
        final authService = _DelayedAutoLoginAuthService(
          authStore: store,
          apiClient: ApiClient(),
          cachedSession: cachedUser,
        );
        final provider = ScheduleProvider(
          localDb: localDb,
          authService: authService,
          alarmService: _TestAlarmService(),
          now: DateTime(2027, 1, 4, 8, 0),
          enableClockTimer: false,
        );

        await tester.pumpWidget(
          StudentScheduleApp(
            authService: authService,
            syncService: SyncService(
              localDb: localDb,
              apiClient: ApiClient(),
              authStore: store,
            ),
            alarmService: _TestAlarmService(),
            localDb: localDb,
            authStore: store,
            scheduleProviderOverride: provider,
            updateServiceOverride: AppUpdateService(
              httpClient: MockClient((_) async => http.Response('[]', 200)),
            ),
            localeOverride: const Locale('en'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(HomeScreen), findsOneWidget);

        authService.autoLoginCompleter.complete(
          const AutoLoginResult(
            status: AutoLoginStatus.credentialsInvalid,
            error: 'Unauthorized',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(
          find.text(
            'Saved credentials failed or your password changed. Please sign in again.',
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('HomeScreen single linear loader & no spinner', () {
    testWidgets(
      'HomeScreen has no RefreshIndicator or CircularProgressIndicator, ignores horizontal swipe, and uses LinearProgressIndicator on vertical pull',
      (tester) async {
        final store = _InMemoryAuthStore();
        final localDb = _InMemoryLocalDb();
        final mybkSync = _ControlledMyBkSyncService(
          localDb: localDb,
          authStore: store,
          creds: const StoredHcmutCredentials(
            username: '2410001',
            password: 'secret',
            semester: '20261',
          ),
        );
        final provider = ScheduleProvider(
          localDb: localDb,
          mybkLocalSyncService: mybkSync,
          authStore: store,
          now: DateTime(2027, 1, 4, 8, 0),
          focusedDate: DateTime(2027, 1, 4),
          enableClockTimer: false,
        );

        await provider.initializeForSession(
          const UserSession(
            id: 1,
            email: 'student@hcmut.edu.vn',
            username: 'student',
            role: 'student',
            token: 'tok',
            hasHcmutLinked: true,
            scheduleVersion: 1,
            isOffline: false,
          ),
          syncOnline: false,
        );

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final initialCalls = mybkSync.syncCalls;
        expect(find.byType(RefreshIndicator), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Horizontal swipe switches weeks without triggering pull-to-refresh.
        await tester.fling(
          find.byKey(const Key('day_week_page_view')),
          const Offset(-300, 0),
          800,
        );
        await tester.pumpAndSettle();
        expect(mybkSync.syncCalls, initialCalls);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Vertical downward fling triggers pull-to-refresh and shows LinearProgressIndicator only.
        final pullCompleter = Completer<MyBkLocalSyncOutcome>();
        mybkSync.activeCompleter = pullCompleter;

        await tester.fling(
          find.byKey(const Key('day_week_page_view')),
          const Offset(0, 400),
          1000,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byKey(const Key('home_loading_bar')), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(RefreshIndicator), findsNothing);

        pullCompleter.complete(
          const MyBkLocalSyncOutcome(
            synced: true,
            changed: false,
            coursesCount: 0,
            examsCount: 0,
          ),
        );
        await tester.pumpAndSettle();

        expect(mybkSync.syncCalls, greaterThan(initialCalls));
        expect(find.text('Schedule synchronized'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      },
    );
  });

  group('Android lock-screen privacy manifest & activity checks', () {
    test('MainActivity does not set showWhenLocked/turnScreenOn while FullScreenAlarmActivity keeps them without keyguard dismissal', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      final alarmActivityFile = File(
        'android/app/src/main/kotlin/com/student/schedule/FullScreenAlarmActivity.kt',
      );
      expect(manifestFile.existsSync(), isTrue);
      expect(alarmActivityFile.existsSync(), isTrue);

      final manifest = manifestFile.readAsStringSync();
      final mainActivityBlock = RegExp(
        r'<activity\s+android:name="\.MainActivity"[\s\S]*?</activity>',
      ).stringMatch(manifest);
      final alarmActivityBlock = RegExp(
        r'<activity\s+android:name="\.FullScreenAlarmActivity"[\s\S]*?/>',
      ).stringMatch(manifest);

      expect(mainActivityBlock, isNotNull);
      expect(mainActivityBlock, isNot(contains('showWhenLocked')));
      expect(mainActivityBlock, isNot(contains('turnScreenOn')));

      expect(alarmActivityBlock, isNotNull);
      expect(alarmActivityBlock, contains('android:showWhenLocked="true"'));
      expect(alarmActivityBlock, contains('android:turnScreenOn="true"'));

      final alarmKt = alarmActivityFile.readAsStringSync();
      expect(alarmKt, contains('setShowWhenLocked(true)'));
      expect(alarmKt, contains('setTurnScreenOn(true)'));
      expect(alarmKt, isNot(contains('requestDismissKeyguard')));
      expect(alarmKt, isNot(contains('FLAG_DISMISS_KEYGUARD')));
    });
  });
}

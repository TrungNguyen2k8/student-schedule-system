import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/providers/schedule_provider.dart';
import 'package:student_schedule_app/presentation/widgets/top_clock_header.dart';
import 'package:student_schedule_app/presentation/widgets/user_avatar.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/mybk_api_client.dart';
import 'package:student_schedule_app/services/server_config_service.dart';

class _CountingSecureStorage extends FlutterSecureStorage {
  final Map<String, String> backing = {};
  int readCalls = 0;
  int writeCalls = 0;
  int deleteCalls = 0;

  _CountingSecureStorage() : super();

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
    readCalls += 1;
    return backing[key];
  }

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
    writeCalls += 1;
    if (value == null) {
      backing.remove(key);
    } else {
      backing[key] = value;
    }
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
    deleteCalls += 1;
    backing.remove(key);
  }
}

String _makeJwtWithExp(int expEpochSec) {
  final hdr =
      base64Url.encode(utf8.encode('{"alg":"HS512"}')).replaceAll('=', '');
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'sub': '2650132', 'exp': expEpochSec})))
      .replaceAll('=', '');
  return '$hdr.$payload.sig_value_here_12345';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Performance & Optimization Checks', () {
    testWidgets(
      '1Hz clockNotifier updates TopClockHeader without notifying provider listeners until minute changes',
      (tester) async {
        final start = DateTime(2027, 1, 4, 8, 30, 58);
        final provider = ScheduleProvider(
          now: start,
          enableClockTimer: false,
        );
        addTearDown(provider.dispose);

        var gridBuildCount = 0;
        var providerNotifications = 0;
        provider.addListener(() {
          providerNotifications += 1;
        });

        await tester.pumpWidget(
          ChangeNotifierProvider<ScheduleProvider>.value(
            value: provider,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Column(
                  children: [
                    const TopClockHeader(),
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          context.select<ScheduleProvider, DateTime>(
                            (p) => p.focusedDate,
                          );
                          gridBuildCount += 1;
                          return const SizedBox.expand();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('08:30:58'), findsOneWidget);
        expect(gridBuildCount, 1);

        // Simulate 1-second clock tick within same minute -> only TopClockHeader rebuilds
        provider.clockNotifier.value = DateTime(2027, 1, 4, 8, 30, 59);
        await tester.pump();
        expect(find.text('08:30:59'), findsOneWidget);
        expect(gridBuildCount, 1);
        expect(providerNotifications, 0);

        // updateNow across minute boundary notifies listeners cleanly
        provider.updateNow(DateTime(2027, 1, 4, 8, 31, 0));
        await tester.pump();
        expect(find.text('08:31:00'), findsOneWidget);
        expect(providerNotifications, 1);
        expect(gridBuildCount,
            1); // Selector still skips unnecessary grid rebuild!
      },
    );

    test(
      'O(1) date session index handles 300+ sessions, ISO week slicing, and 23:30->00:15 midnight upcoming banner',
      () {
        final now = DateTime(2027, 1, 4, 23, 30); // Monday ISO Week 1, 2027
        final schedules = List<ScheduleItem>.generate(25, (i) {
          final weekday = (i % 6) + 1;
          final hour = 7 + (i % 10);
          return ScheduleItem(
            id: 'course-$i',
            semester: '20261',
            courseCode: 'CS${100 + i}',
            subjectName: 'Course $i',
            room: 'H1-$i',
            isoWeekday: weekday,
            startTime: '${hour.toString().padLeft(2, '0')}:00',
            endTime: '${(hour + 1).toString().padLeft(2, '0')}:50',
            specificWeeks: const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
            updatedAt: now,
          );
        });

        schedules.add(
          ScheduleItem(
            id: 'midnight-next',
            semester: '20261',
            courseCode: 'EE999',
            subjectName: 'Early Session',
            room: 'C5-101',
            isoWeekday: 2, // Tuesday 2027-01-05
            startTime: '00:15',
            endTime: '01:00',
            specificWeeks: const [1],
            updatedAt: now,
          ),
        );

        final provider = ScheduleProvider(
          initialSchedules: schedules,
          now: now,
          enableClockTimer: false,
        );
        addTearDown(provider.dispose);

        expect(provider.allSessions.length, greaterThanOrEqualTo(301));

        final monSessions = provider.sessionsForDate(DateTime(2027, 1, 4));
        expect(monSessions, isNotEmpty);
        for (var i = 1; i < monSessions.length; i++) {
          expect(
            monSessions[i - 1].startMinutes <= monSessions[i].startMinutes,
            isTrue,
          );
        }

        final week1 = provider.sessionsForIsoWeek(DateTime(2027, 1, 6));
        expect(week1.length, 26);

        // Next session is 45 minutes later on tomorrow's date (2027-01-05 00:15)
        final upcoming = provider.nextUpcomingSessionWithinHour;
        expect(upcoming, isNotNull);
        expect(upcoming!.schedule.id, 'midnight-next');
      },
    );

    test(
      'SecureAuthStore caches key reads in memory and updates/invalidates cache on write and delete',
      () async {
        final fakeStorage = _CountingSecureStorage();
        final store = SecureAuthStore(storage: fakeStorage);

        await store.saveSessionBundle(
          email: 'Student@HCMUT.edu.vn',
          password: 'pw1',
          token: 'tok-1',
          user: const UserSession(
            id: 1,
            email: 'student@hcmut.edu.vn',
            username: 'student',
            role: 'student',
            token: 'tok-1',
            hasHcmutLinked: false,
            scheduleVersion: 1,
            isOffline: false,
          ),
        );

        // Reads after save hit memory cache (0 storage reads)
        expect(await store.getToken(), 'tok-1');
        expect((await store.getCredentials())?.password, 'pw1');
        expect((await store.getCachedUser())?.email, 'student@hcmut.edu.vn');
        expect(fakeStorage.readCalls, 0);

        // Fresh store reads once per key, then caches
        final coldStore = SecureAuthStore(storage: fakeStorage);
        expect(await coldStore.getToken(), 'tok-1');
        expect(await coldStore.getToken(), 'tok-1');
        expect(fakeStorage.readCalls, 1);

        // Deleting clears cache cleanly
        await coldStore.clearCredentialsAndSession();
        expect(await coldStore.getToken(), isNull);
        expect(await coldStore.getCredentials(), isNull);
        expect(fakeStorage.readCalls, 1);
      },
    );

    test(
      'MyBkApiClient reuses cached JWT across syncs, runs Rounds 1 & 2, and re-auths automatically on 401',
      () async {
        var casGetCount = 0;
        var studentInfoCount = 0;
        var rejectFirstScheduleWith401 = false;
        var fakeClock = DateTime(2027, 1, 4, 8, 0);
        final validJwt = _makeJwtWithExp(
          fakeClock.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000,
        );

        final client = MyBkApiClient(
          nowProvider: () => fakeClock,
          client: MockClient((request) async {
            final url = request.url.toString();
            if (url.contains('sso.hcmut.edu.vn/cas/login') &&
                request.method == 'GET') {
              casGetCount += 1;
              return http.Response(
                '<form><input type="hidden" name="lt" value="LT-1"/><input type="hidden" name="execution" value="e1s1"/></form>',
                200,
              );
            }
            if (url.contains('sso.hcmut.edu.vn/cas/login') &&
                request.method == 'POST') {
              return http.Response(
                '',
                302,
                headers: {
                  'location':
                      'https://mybk.hcmut.edu.vn/app/login/cas?ticket=ST-1',
                },
              );
            }
            if (url.contains('/app/login/cas')) {
              return http.Response(
                '',
                302,
                headers: {
                  'location': 'https://mybk.hcmut.edu.vn/app/',
                  'set-cookie': 'MYBK_TOKEN=$validJwt; Path=/',
                },
              );
            }
            if (url.contains('/api/v1/student/get-student-info')) {
              studentInfoCount += 1;
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode({
                    'data': {
                      'id': 264818,
                      'code': '2410001',
                      'lastName': 'NGUYỄN',
                      'firstName': 'A',
                    },
                  }),
                ),
                200,
              );
            }
            if (url.contains('/api/v1/semester-year/short')) {
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode([
                    {'id': 1, 'isCurrent': true, 'code': 20261},
                  ]),
                ),
                200,
              );
            }
            if (url.contains('/api/v1/student/schedule')) {
              if (rejectFirstScheduleWith401) {
                rejectFirstScheduleWith401 = false;
                return http.Response('Unauthorized', 401);
              }
              return http.Response.bytes(utf8.encode('[]'), 200);
            }
            if (url.contains('lich-thi-sinh-vien/v1')) {
              return http.Response.bytes(utf8.encode('[]'), 200);
            }
            return http.Response('Not found', 404);
          }),
        );
        addTearDown(client.close);

        // Call 1: authenticates CAS + fetches info & semester (Round 1) + schedule & exams (Round 2)
        final res1 = await client.fetchScheduleAndExams(
          username: '2410001',
          password: 'secret',
        );
        expect(res1['semester'], '20261');
        expect(res1['examsLoaded'], isTrue);
        expect(casGetCount, 1);
        expect(studentInfoCount, 1);

        // Call 2 within TTL: reuses JWT + studentId (0 CAS logins, 0 student-info calls!)
        final res2 = await client.fetchScheduleAndExams(
          username: '2410001',
          password: 'secret',
        );
        expect(res2['semester'], '20261');
        expect(casGetCount, 1);
        expect(studentInfoCount, 1);

        // Call 3: server rejects cached JWT with 401 -> auto-clears cache and re-authenticates once
        rejectFirstScheduleWith401 = true;
        final res3 = await client.fetchScheduleAndExams(
          username: '2410001',
          password: 'secret',
        );
        expect(res3['semester'], '20261');
        expect(casGetCount, 2);
        expect(studentInfoCount, 2);
      },
    );

    test(
      'AlarmService.rescheduleUpcomingAlarms sends single batched IPC call and deduplicates unchanged schedules',
      () async {
        final calls = <MethodCall>[];
        const channel = MethodChannel('com.student.schedule/alarms_test_batch');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final service = AlarmService(channel: channel);
        final now = DateTime(2027, 1, 4, 8, 0);
        final schedules = [
          ScheduleItem(
            id: 'cls-1',
            semester: '20261',
            courseCode: 'CO2003',
            subjectName: 'Data Structures',
            room: 'H6-301',
            isoWeekday: 1,
            startTime: '10:00',
            endTime: '11:50',
            specificWeeks: const [1],
            updatedAt: now,
          ),
          ScheduleItem(
            id: 'exam-1',
            eventType: 'exam',
            examType: 'GK',
            exactDate: '2027-01-05',
            semester: '20261',
            courseCode: 'EE2407',
            subjectName: 'Control',
            room: 'C5-401',
            isoWeekday: 2,
            startTime: '09:00',
            endTime: '10:05',
            specificWeeks: const [1],
            colorHex: '#D32F2F',
            updatedAt: now,
          ),
        ];

        await service.rescheduleUpcomingAlarms(schedules, const {}, now: now);
        expect(calls.length, 1);
        expect(calls.single.method, 'replaceAllAlarmsAndGuards');
        final payload = calls.single.arguments as Map<dynamic, dynamic>;
        expect((payload['alarms'] as List).length, 2);
        expect((payload['examGuards'] as List).length, 1);

        // Identical reschedule is skipped cleanly
        await service.rescheduleUpcomingAlarms(schedules, const {}, now: now);
        expect(calls.length, 1);

        // cancelAllAlarms invalidates signature cache
        await service.cancelAllAlarms();
        await service.rescheduleUpcomingAlarms(schedules, const {}, now: now);
        expect(calls.last.method, 'replaceAllAlarmsAndGuards');
      },
    );

    test(
      'ServerConfigService coalesces concurrent fetches and AuthService skips GitHub await for static workers.dev URL',
      () async {
        var configHttpCalls = 0;
        final configClient = MockClient((request) async {
          configHttpCalls += 1;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(
            jsonEncode({'server_url': 'https://bkcal-api.bkcal.workers.dev'}),
            200,
          );
        });

        final configService = ServerConfigService(client: configClient);
        final results = await Future.wait([
          configService.fetchRemoteServerUrl(),
          configService.fetchRemoteServerUrl(),
        ]);
        expect(results, [
          'https://bkcal-api.bkcal.workers.dev',
          'https://bkcal-api.bkcal.workers.dev',
        ]);
        expect(configHttpCalls, 1);

        // Static defaultServerUrl resolves immediately without waiting for ServerConfigService HTTP
        var slowConfigCalls = 0;
        final neverBlockingClient = MockClient((_) async {
          slowConfigCalls += 1;
          await Future<void>.delayed(const Duration(seconds: 2));
          return http.Response(
            jsonEncode({'server_url': 'https://bkcal-api.bkcal.workers.dev'}),
            200,
          );
        });
        final authService = AuthService(
          authStore: SecureAuthStore(storage: _CountingSecureStorage()),
          apiClient: ApiClient(
              client: MockClient((_) async => http.Response('{}', 200))),
          serverConfigService: ServerConfigService(client: neverBlockingClient),
        );

        final resolved = await authService
            .resolveServerUrl()
            .timeout(const Duration(milliseconds: 200));
        expect(resolved, SecureAuthStore.defaultServerUrl);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(slowConfigCalls, 1);
      },
    );

    test(
      'UserAvatar.resolveImageProvider reuses cached MemoryImage for identical base64 data URLs',
      () {
        const tinyPngDataUrl =
            'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=';
        final first = UserAvatar.resolveImageProvider(tinyPngDataUrl);
        final second = UserAvatar.resolveImageProvider(tinyPngDataUrl);
        expect(first, isA<MemoryImage>());
        expect(identical(first, second), isTrue);
      },
    );
  });
}

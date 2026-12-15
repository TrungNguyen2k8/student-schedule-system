import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/reminder_pref.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/models/user_session.dart';
import 'package:student_schedule_app/services/mybk_api_client.dart';
import 'package:student_schedule_app/services/mybk_local_sync_service.dart';
import 'package:student_schedule_app/services/mybk_parser.dart';

const String _fakeJwt = 'eyJhbGciOiJIUzUxMiJ9.'
    'eyJzdWIiOiIyNDEwMDAxIiwiaWF0IjoxNzAwMDAwMDAwfQ.'
    'synthetic_signature_token_for_unit_tests_only';

class _InMemoryAuthStore extends SecureAuthStore {
  final Map<String, StoredHcmutCredentials> _hcmutCreds = {};
  final Map<String, String> _snapshotHashes = {};
  UserSession? _cachedUser;

  String _norm(String email) => email.trim().toLowerCase();

  @override
  Future<void> saveCachedUser(UserSession user) async => _cachedUser = user;

  @override
  Future<UserSession?> getCachedUser() async => _cachedUser;

  @override
  Future<void> saveHcmutCredentials(
    String userEmail, {
    required String username,
    required String password,
    String? semester,
  }) async {
    final trimmedSem = semester?.trim();
    _hcmutCreds[_norm(userEmail)] = StoredHcmutCredentials(
      username: username.trim(),
      password: password,
      semester: (trimmedSem == null || trimmedSem.isEmpty) ? null : trimmedSem,
    );
  }

  @override
  Future<StoredHcmutCredentials?> getHcmutCredentials(String userEmail) async =>
      _hcmutCreds[_norm(userEmail)];

  @override
  Future<void> clearHcmutCredentials(String userEmail) async =>
      _hcmutCreds.remove(_norm(userEmail));

  @override
  Future<String?> getMyBkSnapshotHash(String userEmail) async =>
      _snapshotHashes[_norm(userEmail)];

  @override
  Future<void> saveMyBkSnapshotHash(String userEmail, String hash) async =>
      _snapshotHashes[_norm(userEmail)] = hash.trim();

  @override
  Future<void> clearMyBkSnapshotHash(String userEmail) async =>
      _snapshotHashes.remove(_norm(userEmail));
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('MyBkParser JSON API parsing', () {
    test('formatInstructorName normalizes ALL CAPS and preserves mixed case',
        () {
      expect(
        MyBkParser.formatInstructorName('NGUYỄN QUANG', 'NAM'),
        'Nguyễn Quang Nam',
      );
      expect(
        MyBkParser.formatInstructorName('Văn Phụng Trường', 'Sơn'),
        'Văn Phụng Trường Sơn',
      );
      expect(MyBkParser.formatInstructorName(null, null), '');
      expect(MyBkParser.formatInstructorName('', '  '), '');
    });

    test('resolveSemesterFromShortList picks isCurrent across unordered ids',
        () {
      final list = [
        {'id': 710, 'isCurrent': false, 'code': 20262, 'nameVi': 'HK 2'},
        {'id': 711, 'isCurrent': true, 'code': 20261, 'nameVi': 'HK 1'},
        {'id': 712, 'isCurrent': false, 'code': 20253, 'nameVi': 'HK 3'},
      ];
      expect(MyBkParser.resolveSemesterFromShortList(list), '20261');
      expect(
        MyBkParser.resolveSemesterFromShortList({'data': list}),
        '20261',
      );
      expect(
        MyBkParser.resolveSemesterFromShortList(list, requested: '20262'),
        '20262',
      );
    });

    test(
        'parseClassJson extracts employee instructor/email, room campus, and skips dayOfWeek=null',
        () {
      final items = [
        {
          'semesterYearCode': '20261',
          'dayOfWeek': 5,
          'startLesson': 8,
          'numOfLesson': 2,
          'startTime': '13:00',
          'endTime': '14:50',
          'weekSeriesDisplay': '35|36|1|--|',
          'subject': {
            'code': 'EE2407',
            'nameVi': 'Nguyên lý Tự luận',
            'nameEn': 'Principle of Composition',
            'numOfCredits': 3,
          },
          'subjectClassGroup': {'classGroup': 'CC01'},
          'room': {
            'code': 'B4-406',
            'building': {
              'code': 'B4',
              'campus': {'code': 'BK-CS1'},
            },
          },
          'employee': {
            'firstName': 'NAM',
            'lastName': 'NGUYỄN QUANG',
            'email': 'nqnam@hcmut.edu.vn',
          },
        },
        {
          'semesterYearCode': '20261',
          'dayOfWeek': 2,
          'startLesson': 10,
          'numOfLesson': 3,
          'startTime': '15:00',
          'endTime': '17:50',
          'weekSeriesDisplay': '35|37|',
          'subject': {
            'code': 'MT1019',
            'nameVi': 'Giải tích 1',
            'numOfCredits': 4
          },
          'subjectClassGroup': {'classGroup': 'CC02'},
          'room': {'code': 'B4-305'},
          'employee': null,
        },
        {
          'semesterYearCode': '20261',
          'dayOfWeek': null,
          'startTime': '--',
          'endTime': '--',
          'weekSeriesDisplay': '35|36|',
          'subject': {'code': 'SA0001', 'nameVi': 'Sinh hoạt Sinh viên'},
        },
      ];

      final courses = MyBkParser.parseClassJson(items);
      expect(courses.length, 2);

      final c0 = courses[0];
      expect(c0.courseCode, 'EE2407');
      expect(c0.credits, 3.0);
      expect(c0.isoWeekday, 4);
      expect(c0.periodRange, '8 - 9');
      expect(c0.room, 'B4-406');
      expect(c0.campus, 'BK-CS1');
      expect(c0.specificWeeks, [35, 36, 1]);
      expect(c0.instructor, 'Nguyễn Quang Nam');
      expect(c0.instructorEmail, 'nqnam@hcmut.edu.vn');

      final c1 = courses[1];
      expect(c1.periodRange, '10 - 12');
      expect(c1.instructor, '');
      expect(c1.instructorEmail, '');
    });

    test(
        'parseExamJson extracts SOTC credits, applies +15m prep buffer, and skips HIDDEN_FLAG',
        () {
      final items = [
        {
          'MANAMHOCHOCKY': '20261',
          'MAMONHOC': 'EE2407',
          'TENMONHOC': 'Nguyên lý Tự luận',
          'SOTC': 3,
          'NHOMLOP': 'CC01_A_Ktr',
          'MACOSO': 'BK-CS1',
          'MAPHONG': 'C5-401',
          'GIOBD': '09g00',
          'GIO_SOPHUT': '50',
          'NGAYTHI': '2026-10-17',
          'LOAITHI': 'GK',
          'LASTUPDATED_TIME': '2026-09-21T07:33:05.000+00:00',
          'HIDDEN_FLAG': null,
        },
        {
          'MANAMHOCHOCKY': '20261',
          'MAMONHOC': 'CS9999',
          'TENMONHOC': 'Late Exam',
          'SOTC': 2,
          'NHOMLOP': 'L01',
          'MACOSO': 'BK-CS2',
          'MAPHONG': 'H1-101',
          'GIOBD': '23g00',
          'GIO_SOPHUT': '60',
          'NGAYTHI': '2026-12-20',
          'LOAITHI': 'CK',
          'HIDDEN_FLAG': false,
        },
        {
          'MANAMHOCHOCKY': '20261',
          'MAMONHOC': 'HID01',
          'TENMONHOC': 'Hidden Exam',
          'GIOBD': '08g00',
          'GIO_SOPHUT': '60',
          'NGAYTHI': '2026-10-18',
          'LOAITHI': 'CK',
          'HIDDEN_FLAG': true,
        },
      ];

      final exams = MyBkParser.parseExamJson({'data': items});
      expect(exams.length, 2);
      expect(exams[0].credits, 3.0);
      expect(exams[0].startTime, '09:00');
      expect(exams[0].endTime, '10:05');
      expect(exams[0].durationMinutes, 50);
      expect(exams[1].endTime, '23:59');
    });
  });

  group('MyBkApiClient & MyBkLocalSyncService JSON flow', () {
    late LocalDb localDb;
    late _InMemoryAuthStore authStore;
    const userEmail = 'student@hcmut.edu.vn';

    setUp(() {
      localDb = LocalDb(
        databaseFactoryOverride: databaseFactoryFfi,
        dbPathOverride: inMemoryDatabasePath,
      );
      authStore = _InMemoryAuthStore();
    });

    tearDown(() async {
      await localDb.close();
    });

    MyBkApiClient buildMockClient(
        {bool examFails = false, bool omitJwt = false}) {
      return MyBkApiClient(
        client: MockClient((request) async {
          final url = request.url.toString();
          if (url.contains('sso.hcmut.edu.vn/cas/login') &&
              request.method == 'GET') {
            return http.Response(
              '<form><input type="hidden" name="lt" value="LT-1"/><input type="hidden" name="execution" value="e1s1"/></form>',
              200,
            );
          }
          if (url.contains('sso.hcmut.edu.vn/cas/login') &&
              request.method == 'POST') {
            if (request.body.contains('badpass')) {
              return http.Response(
                '<div class="errors">Invalid credentials</div><input id="password" type="password"/>',
                200,
              );
            }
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
                if (!omitJwt) 'set-cookie': 'MYBK_TOKEN=$_fakeJwt; Path=/',
              },
            );
          }
          if (url.contains('/api/v1/student/get-student-info')) {
            expect(request.headers['Authorization'], _fakeJwt);
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'code': '200',
                  'data': {
                    'id': 264818,
                    'code': '2410001',
                    'lastName': 'NGUYỄN VĂN',
                    'firstName': 'A',
                  },
                }),
              ),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }
          if (url.contains('/api/v1/semester-year/short')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode([
                  {'id': 710, 'isCurrent': false, 'code': 20262},
                  {'id': 711, 'isCurrent': true, 'code': 20261},
                ]),
              ),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }
          if (url.contains('/api/v1/student/schedule')) {
            expect(request.url.queryParameters['studentId'], '264818');
            expect(request.url.queryParameters['semesterYear'], '20261');
            return http.Response.bytes(
              utf8.encode(
                jsonEncode([
                  {
                    'semesterYearCode': '20261',
                    'dayOfWeek': 5,
                    'startLesson': 8,
                    'numOfLesson': 2,
                    'startTime': '13:00',
                    'endTime': '14:50',
                    'weekSeriesDisplay': '35|36|',
                    'subject': {
                      'code': 'EE2407',
                      'nameVi': 'Nguyên lý Tự luận',
                      'numOfCredits': 3,
                    },
                    'subjectClassGroup': {'classGroup': 'CC01'},
                    'room': {
                      'code': 'B4-406',
                      'building': {
                        'campus': {'code': 'BK-CS1'},
                      },
                    },
                    'employee': {
                      'firstName': 'NAM',
                      'lastName': 'NGUYỄN QUANG',
                      'email': 'nqnam@hcmut.edu.vn',
                    },
                  },
                ]),
              ),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }
          if (url.contains('/api/thoi-khoa-bieu/lich-thi-sinh-vien/v1')) {
            expect(request.url.queryParameters['masv'], '2410001');
            expect(request.url.queryParameters['namhoc'], '2026');
            expect(request.url.queryParameters['hocky'], '1');
            if (examFails) {
              return http.Response('Internal Error', 500);
            }
            return http.Response.bytes(
              utf8.encode(
                jsonEncode([
                  {
                    'MANAMHOCHOCKY': '20261',
                    'MAMONHOC': 'EE9999',
                    'TENMONHOC': 'Môn thi độc lập',
                    'SOTC': 2,
                    'NHOMLOP': 'L01',
                    'MACOSO': 'BK-CS1',
                    'MAPHONG': 'C5-401',
                    'GIOBD': '09g00',
                    'GIO_SOPHUT': '50',
                    'NGAYTHI': '2026-10-17',
                    'LOAITHI': 'GK',
                  },
                ]),
              ),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }
          if (url.contains('mybk.hcmut.edu.vn/app')) {
            return http.Response('<html><body>App</body></html>', 200);
          }
          return http.Response('Not found', 404);
        }),
      );
    }

    test(
        'fetchProfile and fetchScheduleAndExams handle success, auth failure, fallback, and exam 500',
        () async {
      final okClient = buildMockClient();
      final profile = await okClient.fetchProfile(
        username: '2410001',
        password: 'good',
      );
      expect(profile.fullName, 'NGUYỄN VĂN A');

      await expectLater(
        okClient.fetchScheduleAndExams(
            username: '2410001', password: 'badpass'),
        throwsA(isA<MyBkAuthException>()),
      );

      final fallbackClient = buildMockClient(omitJwt: true);
      await expectLater(
        fallbackClient.fetchScheduleAndExams(
            username: '2410001', password: 'good'),
        throwsA(isA<MyBkFallbackNeededException>()),
      );

      final examFailClient = buildMockClient(examFails: true);
      final degraded = await examFailClient.fetchScheduleAndExams(
        username: '2410001',
        password: 'good',
      );
      expect(degraded['semester'], '20261');
      expect(degraded['examsLoaded'], isFalse);
      expect((degraded['classJson'] as List).length, 1);
    });

    test(
        'JSON sync populates instructor, email, and exam SOTC while respecting non-empty user edits',
        () async {
      // Simulate a pre-existing pref row where user saved color but left instructor/email empty
      final subjectKey =
          ScheduleItem.buildSubjectKey('EE2407', 'Nguyên lý Tự luận');
      await localDb.upsertReminderPref(
        userEmail,
        SubjectReminderPref(
          subjectKey: subjectKey,
          enabled: true,
          leadMinutes: 45,
          instructor: '',
          instructorEmail: '',
          colorHex: '#10B981',
          updatedAt: DateTime(2026, 9, 1),
        ),
      );

      final service = MyBkLocalSyncService(
        localDb: localDb,
        authStore: authStore,
        apiClient: buildMockClient(),
      );

      final outcome = await service.linkAndSync(
        userEmail,
        username: '2410001',
        password: 'good',
      );
      expect(outcome.synced, isTrue);
      expect(outcome.changed, isTrue);
      expect(outcome.coursesCount, 1);
      expect(outcome.examsCount, 1);

      var items = await localDb.getSchedules(userEmail);
      final cls = items.firstWhere((s) => s.eventType == 'class');
      final exm = items.firstWhere((s) => s.eventType == 'exam');
      expect(cls.instructor, 'Nguyễn Quang Nam');
      expect(cls.instructorEmail, 'nqnam@hcmut.edu.vn');
      expect(cls.colorHex, '#10B981');
      expect(cls.reminderLeadMinutes, 45);
      expect(exm.credits, 2.0);
      expect(exm.endTime, '10:05');

      // Now user sets a custom non-empty instructor name -> preserved on re-sync
      await localDb.updateSubjectSettings(
        userEmail,
        SubjectReminderPref(
          subjectKey: subjectKey,
          enabled: true,
          leadMinutes: 45,
          instructor: 'TS. Trần Văn B',
          instructorEmail: 'tvb@hcmut.edu.vn',
          colorHex: '#10B981',
          updatedAt: DateTime(2026, 9, 2),
        ),
        isExam: false,
      );
      await authStore.clearMyBkSnapshotHash(userEmail);

      await service.syncForUser(userEmail);
      items = await localDb.getSchedules(userEmail);
      final clsAfter = items.firstWhere((s) => s.eventType == 'class');
      expect(clsAfter.instructor, 'TS. Trần Văn B');
      expect(clsAfter.instructorEmail, 'tvb@hcmut.edu.vn');
    });
  });
}

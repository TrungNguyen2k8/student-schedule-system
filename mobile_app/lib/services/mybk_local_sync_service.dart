import 'package:flutter/services.dart';

import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/services/mybk_api_client.dart';
import 'package:student_schedule_app/services/mybk_parser.dart';

typedef MyBkScraperFn = Future<Map<String, dynamic>> Function({
  required String username,
  required String password,
  String? semester,
});

class MyBkLocalSyncOutcome {
  final bool synced;
  final bool changed;
  final String? semester;
  final int coursesCount;
  final int examsCount;
  final bool examsPreserved;
  final String? error;

  const MyBkLocalSyncOutcome({
    required this.synced,
    required this.changed,
    this.semester,
    this.coursesCount = 0,
    this.examsCount = 0,
    this.examsPreserved = false,
    this.error,
  });
}

class MyBkLocalSyncService {
  static const String channelName = 'com.student.schedule/mybk_scraper';

  final LocalDb _localDb;
  final SecureAuthStore _authStore;
  final MethodChannel _channel;
  final MyBkApiClient? _apiClient;
  MyBkApiClient? _ownedApiClient;
  final MyBkScraperFn? _scraperOverride;

  MyBkLocalSyncService({
    required LocalDb localDb,
    required SecureAuthStore authStore,
    MethodChannel? channel,
    MyBkApiClient? apiClient,
    MyBkScraperFn? scraperOverride,
  })  : _localDb = localDb,
        _authStore = authStore,
        _channel = channel ?? const MethodChannel(channelName),
        _apiClient = apiClient,
        _scraperOverride = scraperOverride;

  MyBkApiClient get _effectiveApiClient =>
      _apiClient ?? (_ownedApiClient ??= MyBkApiClient());

  void clearSessionCache() {
    _apiClient?.clearSessionCache();
    _ownedApiClient?.clearSessionCache();
  }

  Future<bool> hasLinkedCredentials(String userEmail) async {
    final creds = await _authStore.getHcmutCredentials(userEmail);
    return creds != null;
  }

  Future<StoredHcmutCredentials?> getStoredCredentials(String userEmail) {
    return _authStore.getHcmutCredentials(userEmail);
  }

  Future<void> unlink(String userEmail) async {
    clearSessionCache();
    await _authStore.clearHcmutCredentials(userEmail);
    await _authStore.clearMyBkSnapshotHash(userEmail);
  }

  Future<void> cancelSync() async {
    try {
      await _channel.invokeMethod<bool>('cancelScrape');
    } on MissingPluginException {
      // Ignore outside Android runtime
    } on PlatformException {
      // Ignore cancel errors
    }
  }

  Future<({String fullName, String casUsername})> authenticateProfile({
    required String casUsername,
    required String password,
  }) async {
    final trimmed = casUsername.trim();
    if (trimmed.isEmpty || password.isEmpty) {
      throw PlatformException(
        code: 'INVALID_ARGS',
        message: 'HCMUT username and password are required.',
      );
    }

    final client = _effectiveApiClient;
    try {
      return await client.fetchProfile(
        username: trimmed,
        password: password,
      );
    } on MyBkAuthException catch (e) {
      throw PlatformException(code: 'AUTH_FAILED', message: e.message);
    } on MyBkFallbackNeededException {
      // Fall back to Android WebView scraper below
    }

    final channelMap = await _channel.invokeMapMethod<String, dynamic>(
      'authenticateMyBkProfile',
      <String, dynamic>{'username': trimmed, 'password': password},
    );
    if (channelMap == null) {
      throw PlatformException(
        code: 'PROFILE_ERROR',
        message: 'Empty MyBK profile response.',
      );
    }

    final fullName = (channelMap['fullName'] ?? '')
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final resolvedUser =
        (channelMap['casUsername'] ?? trimmed).toString().trim();
    if (fullName.isEmpty) {
      throw PlatformException(
        code: 'PROFILE_ERROR',
        message: 'Could not read student full name from MyBK.',
      );
    }
    return (
      fullName: fullName,
      casUsername: resolvedUser.isNotEmpty ? resolvedUser : trimmed,
    );
  }

  Future<MyBkLocalSyncOutcome> linkAndSync(
    String userEmail, {
    required String username,
    required String password,
    String? semester,
  }) async {
    final trimmedUser = username.trim();
    final trimmedSem = semester?.trim();
    final effectiveSem =
        (trimmedSem == null || trimmedSem.isEmpty) ? null : trimmedSem;

    final outcome = await _scrapeAndApply(
      userEmail,
      username: trimmedUser,
      password: password,
      semester: effectiveSem,
    );

    if (outcome.synced) {
      await _authStore.saveHcmutCredentials(
        userEmail,
        username: trimmedUser,
        password: password,
        semester: effectiveSem,
      );
    }

    return outcome;
  }

  Future<MyBkLocalSyncOutcome> syncForUser(String userEmail) async {
    final creds = await _authStore.getHcmutCredentials(userEmail);
    if (creds == null) {
      return const MyBkLocalSyncOutcome(
        synced: false,
        changed: false,
        error: 'HCMUT credentials are not linked',
      );
    }

    return _scrapeAndApply(
      userEmail,
      username: creds.username,
      password: creds.password,
      semester: creds.semester,
    );
  }

  Future<MyBkLocalSyncOutcome> _scrapeAndApply(
    String userEmail, {
    required String username,
    required String password,
    String? semester,
  }) async {
    try {
      final Map<String, dynamic> rawResult;
      if (_scraperOverride != null) {
        rawResult = await _scraperOverride(
          username: username,
          password: password,
          semester: semester,
        );
      } else {
        Map<String, dynamic>? apiResult;
        final client = _effectiveApiClient;
        try {
          apiResult = await client.fetchScheduleAndExams(
            username: username,
            password: password,
            semester: semester,
          );
        } on MyBkAuthException catch (e) {
          return MyBkLocalSyncOutcome(
            synced: false,
            changed: false,
            error: e.message,
          );
        } on MyBkFallbackNeededException {
          apiResult = null;
        }

        if (apiResult != null) {
          rawResult = apiResult;
        } else {
          final channelMap = await _channel.invokeMapMethod<String, dynamic>(
            'scrapeMyBk',
            <String, dynamic>{
              'username': username,
              'password': password,
              'semester': semester,
            },
          );
          if (channelMap == null) {
            return const MyBkLocalSyncOutcome(
              synced: false,
              changed: false,
              error: 'Empty scraper response',
            );
          }
          rawResult = channelMap;
        }
      }

      final resolvedSemester =
          (rawResult['semester'] ?? semester ?? '').toString().trim();
      final hasClassJson = rawResult['classJson'] is List;
      final hasExamJson = rawResult['examJson'] is List;
      final rawExamsLoaded = rawResult['examsLoaded'];
      final examsLoaded = rawExamsLoaded is bool ? rawExamsLoaded : true;

      final courses = hasClassJson
          ? MyBkParser.parseClassJson(
              rawResult['classJson'],
              fallbackSemester: resolvedSemester,
            )
          : MyBkParser.parseClassRows(_coerceRows(rawResult['classRows']));
      final exams = hasExamJson
          ? MyBkParser.parseExamJson(
              rawResult['examJson'],
              fallbackSemester: resolvedSemester,
            )
          : MyBkParser.parseExamRows(_coerceRows(rawResult['examRows']));

      final existingSchedules = await _localDb.getSchedules(
        userEmail,
        includeDeleted: false,
      );
      final existingMyBkClasses = existingSchedules
          .where((s) => s.source == 'mybk' && s.eventType != 'exam')
          .toList();
      final existingMyBkExams = existingSchedules
          .where((s) => s.source == 'mybk' && s.eventType == 'exam')
          .toList();

      // Guard 1: Prevent wiping valid saved MyBK classes when MyBK renders empty/placeholder rows.
      if (courses.isEmpty &&
          (existingMyBkClasses.isNotEmpty || exams.isEmpty)) {
        return const MyBkLocalSyncOutcome(
          synced: false,
          changed: false,
          error:
              'MyBK returned no valid class schedule; existing schedule was preserved.',
        );
      }

      final currentVersion = await _localDb.getScheduleVersion(userEmail);

      // Guard 2: Preserve cached MyBK exams when /lich-thi failed or timed out.
      if (!examsLoaded) {
        final classItems = MyBkParser.buildScheduleItems(
          courses: courses,
          exams: const [],
        );
        final classesChanged = _classItemsSignature(classItems) !=
            _classItemsSignature(existingMyBkClasses);

        if (classesChanged) {
          await _localDb.replaceMyBkSchedulesPreservingManualAndPrefs(
            userEmail,
            classItems,
            preserveMyBkExams: true,
          );
          await _localDb.setScheduleVersion(
            userEmail,
            currentVersion + 1,
            lastSyncAt: DateTime.now(),
          );
        } else {
          await _localDb.setScheduleVersion(
            userEmail,
            currentVersion,
            lastSyncAt: DateTime.now(),
          );
        }

        return MyBkLocalSyncOutcome(
          synced: true,
          changed: classesChanged,
          semester: resolvedSemester.isEmpty ? null : resolvedSemester,
          coursesCount: courses.length,
          examsCount: existingMyBkExams.length,
          examsPreserved: true,
        );
      }

      final canonicalJson = MyBkParser.buildCanonicalSnapshotJson(
        semester: resolvedSemester,
        courses: courses,
        exams: exams,
      );
      final newHash = MyBkParser.computeSnapshotHash(canonicalJson);
      final prevHash = await _authStore.getMyBkSnapshotHash(userEmail);

      final hasMyBkItems = existingSchedules.any((s) => s.source == 'mybk');
      final items = MyBkParser.buildScheduleItems(
        courses: courses,
        exams: exams,
      );

      final shouldReplace =
          (prevHash != newHash) || (!hasMyBkItems && items.isNotEmpty);

      if (shouldReplace) {
        await _localDb.replaceMyBkSchedulesPreservingManualAndPrefs(
          userEmail,
          items,
        );
        await _authStore.saveMyBkSnapshotHash(userEmail, newHash);
        await _localDb.setScheduleVersion(
          userEmail,
          currentVersion + 1,
          lastSyncAt: DateTime.now(),
        );
      } else {
        await _localDb.setScheduleVersion(
          userEmail,
          currentVersion,
          lastSyncAt: DateTime.now(),
        );
      }

      return MyBkLocalSyncOutcome(
        synced: true,
        changed: shouldReplace,
        semester: resolvedSemester.isEmpty ? null : resolvedSemester,
        coursesCount: courses.length,
        examsCount: exams.length,
      );
    } on MissingPluginException {
      return const MyBkLocalSyncOutcome(
        synced: false,
        changed: false,
        error: 'On-device MyBK scraper is only available on Android',
      );
    } on PlatformException catch (e) {
      return MyBkLocalSyncOutcome(
        synced: false,
        changed: false,
        error: e.message ?? e.code,
      );
    } catch (e) {
      return MyBkLocalSyncOutcome(
        synced: false,
        changed: false,
        error: e.toString(),
      );
    }
  }

  String _classItemsSignature(List<ScheduleItem> items) {
    final parts = items
        .map(
          (i) =>
              '${i.id}|${i.campus}|${i.credits}|${i.colorHex}|${i.instructor}|${i.instructorEmail}',
        )
        .toList()
      ..sort();
    return parts.join('\n');
  }

  List<List<dynamic>> _coerceRows(Object? raw) {
    if (raw is! List) return const [];
    final rows = <List<dynamic>>[];
    for (final row in raw) {
      if (row is List) {
        rows.add(row.cast<dynamic>());
      }
    }
    return rows;
  }
}

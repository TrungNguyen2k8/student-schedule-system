import 'package:flutter/services.dart';

import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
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
  final String? error;

  const MyBkLocalSyncOutcome({
    required this.synced,
    required this.changed,
    this.semester,
    this.coursesCount = 0,
    this.examsCount = 0,
    this.error,
  });
}

class MyBkLocalSyncService {
  static const String channelName = 'com.student.schedule/mybk_scraper';

  final LocalDb _localDb;
  final SecureAuthStore _authStore;
  final MethodChannel _channel;
  final MyBkScraperFn? _scraperOverride;

  MyBkLocalSyncService({
    required LocalDb localDb,
    required SecureAuthStore authStore,
    MethodChannel? channel,
    MyBkScraperFn? scraperOverride,
  }) : _localDb = localDb,
       _authStore = authStore,
       _channel = channel ?? const MethodChannel(channelName),
       _scraperOverride = scraperOverride;

  Future<bool> hasLinkedCredentials(String userEmail) async {
    final creds = await _authStore.getHcmutCredentials(userEmail);
    return creds != null;
  }

  Future<StoredHcmutCredentials?> getStoredCredentials(String userEmail) {
    return _authStore.getHcmutCredentials(userEmail);
  }

  Future<void> unlink(String userEmail) async {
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

  Future<MyBkLocalSyncOutcome> linkAndSync(
    String userEmail, {
    required String username,
    required String password,
    String? semester,
  }) async {
    final trimmedUser = username.trim();
    final trimmedSem = semester?.trim();
    final effectiveSem = (trimmedSem == null || trimmedSem.isEmpty)
        ? null
        : trimmedSem;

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

      final resolvedSemester = (rawResult['semester'] ?? semester ?? '')
          .toString()
          .trim();
      final rawClassRows = _coerceRows(rawResult['classRows']);
      final rawExamRows = _coerceRows(rawResult['examRows']);

      final courses = MyBkParser.parseClassRows(rawClassRows);
      final exams = MyBkParser.parseExamRows(rawExamRows);

      final canonicalJson = MyBkParser.buildCanonicalSnapshotJson(
        semester: resolvedSemester,
        courses: courses,
        exams: exams,
      );
      final newHash = MyBkParser.computeSnapshotHash(canonicalJson);
      final prevHash = await _authStore.getMyBkSnapshotHash(userEmail);

      final existingSchedules = await _localDb.getSchedules(
        userEmail,
        includeDeleted: false,
      );
      final hasMyBkItems = existingSchedules.any((s) => s.source == 'mybk');
      final items = MyBkParser.buildScheduleItems(
        courses: courses,
        exams: exams,
      );

      final shouldReplace =
          (prevHash != newHash) || (!hasMyBkItems && items.isNotEmpty);

      final currentVersion = await _localDb.getScheduleVersion(userEmail);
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

import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';

class SyncOutcome {
  final bool syncedOnline;
  final bool changed;
  final int scheduleVersion;
  final List<ScheduleItem> schedules;
  final String? mybkError;
  final String? error;

  const SyncOutcome({
    required this.syncedOnline,
    required this.changed,
    required this.scheduleVersion,
    required this.schedules,
    this.mybkError,
    this.error,
  });
}

class SyncService {
  final LocalDb _localDb;
  final ApiClient _apiClient;
  final SecureAuthStore _authStore;

  SyncService({
    required LocalDb localDb,
    required ApiClient apiClient,
    required SecureAuthStore authStore,
  })  : _localDb = localDb,
        _apiClient = apiClient,
        _authStore = authStore;

  Future<SyncOutcome> syncWithServer(
    String userEmail, {
    bool runMybkScrape = true,
  }) async {
    final localVersion = await _localDb.getScheduleVersion(userEmail);
    final serverUrl = await _authStore.getServerUrl();
    _apiClient.setBaseUrl(serverUrl);
    final token = await _authStore.getToken();

    if (token == null || token.isEmpty) {
      final localSchedules = await _localDb.getSchedules(userEmail);
      return SyncOutcome(
        syncedOnline: false,
        changed: false,
        scheduleVersion: localVersion,
        schedules: localSchedules,
        error: 'Missing auth token',
      );
    }

    try {
      final dirtyItems = await _localDb.getDirtySchedules(userEmail);
      final dirtyChanges = dirtyItems.map((item) {
        if (item.isDeleted) {
          return <String, dynamic>{
            'id': item.id,
            'action': 'delete',
          };
        }
        return <String, dynamic>{
          'id': item.id,
          'action': 'upsert',
          'data': item.toApiJson(),
        };
      }).toList();

      final response = await _apiClient.syncSchedules(
        token,
        clientScheduleVersion: localVersion,
        runMybkScrape: runMybkScrape,
        dirtyChanges: dirtyChanges,
      );

      if (response.changed && response.schedules != null) {
        await _localDb.replaceServerSchedulesPreservingPrefs(
          userEmail,
          response.schedules!,
        );
      } else if (dirtyItems.isNotEmpty) {
        for (final item in dirtyItems) {
          if (item.isDeleted) {
            await _localDb.hardDeleteSchedule(userEmail, item.id);
          } else {
            await _localDb.upsertSchedule(userEmail, item, dirty: false);
          }
        }
      }

      await _localDb.setScheduleVersion(
        userEmail,
        response.scheduleVersion,
        lastSyncAt: response.lastSyncAt ?? DateTime.now(),
      );

      final updatedSchedules = await _localDb.getSchedules(userEmail);
      return SyncOutcome(
        syncedOnline: true,
        changed: response.changed,
        scheduleVersion: response.scheduleVersion,
        schedules: updatedSchedules,
        mybkError: response.mybkError,
      );
    } catch (e) {
      final localSchedules = await _localDb.getSchedules(userEmail);
      return SyncOutcome(
        syncedOnline: false,
        changed: false,
        scheduleVersion: localVersion,
        schedules: localSchedules,
        error: e.toString(),
      );
    }
  }
}

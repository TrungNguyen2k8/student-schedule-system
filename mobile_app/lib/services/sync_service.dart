import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/services/server_config_service.dart';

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
  final ServerConfigService? _serverConfigService;

  SyncService({
    required LocalDb localDb,
    required ApiClient apiClient,
    required SecureAuthStore authStore,
    ServerConfigService? serverConfigService,
  }) : _localDb = localDb,
       _apiClient = apiClient,
       _authStore = authStore,
       _serverConfigService = serverConfigService;

  Future<String> _resolveServerUrl({bool forceRefresh = false}) async {
    if (await _authStore.hasCustomServerOverride()) {
      final manual = await _authStore.getServerUrl();
      _apiClient.setBaseUrl(manual);
      return manual;
    }

    if (_serverConfigService != null) {
      final remote = await _serverConfigService.fetchRemoteServerUrl(
        forceRefresh: forceRefresh,
      );
      if (remote != null && remote.isNotEmpty) {
        await _authStore.saveAutoServerUrl(remote);
        _apiClient.setBaseUrl(remote);
        return remote;
      }
    }

    final cached = await _authStore.getServerUrl();
    _apiClient.setBaseUrl(cached);
    return cached;
  }

  Future<SyncOutcome> syncWithServer(
    String userEmail, {
    bool runMybkScrape = true,
    bool preserveLocalMyBk = false,
  }) async {
    final localVersion = await _localDb.getServerScheduleVersion(userEmail);
    final beforeUrl = await _resolveServerUrl();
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
      final allDirtyItems = await _localDb.getDirtySchedules(userEmail);
      final dirtyItems = allDirtyItems.where((item) {
        if (item.isDemo) return false;
        if (preserveLocalMyBk && item.source == 'mybk') return false;
        return true;
      }).toList();
      final dirtyChanges = dirtyItems.map((item) {
        if (item.isDeleted) {
          return <String, dynamic>{'id': item.id, 'action': 'delete'};
        }
        return <String, dynamic>{
          'id': item.id,
          'action': 'upsert',
          'data': item.toApiJson(),
        };
      }).toList();

      Future<ServerSyncResponse> sendSync() => _apiClient.syncSchedules(
        token,
        clientScheduleVersion: localVersion,
        runMybkScrape: runMybkScrape,
        dirtyChanges: dirtyChanges,
      );

      late final ServerSyncResponse response;
      try {
        response = await sendSync();
      } on ApiException catch (e) {
        if (e.isNetworkError &&
            _serverConfigService != null &&
            !(await _authStore.hasCustomServerOverride())) {
          final refreshedUrl = await _resolveServerUrl(forceRefresh: true);
          if (refreshedUrl != beforeUrl) {
            response = await sendSync();
          } else {
            rethrow;
          }
        } else {
          rethrow;
        }
      }

      if (response.changed && response.schedules != null) {
        await _localDb.replaceServerSchedulesPreservingPrefs(
          userEmail,
          response.schedules!,
          preserveLocalMyBk: preserveLocalMyBk,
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

      await _localDb.setServerScheduleVersion(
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

import 'dart:async';

import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/models/schedule_item.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/services/auth_service.dart';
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

  bool _backgroundConfigRefreshScheduled = false;

  SyncService({
    required LocalDb localDb,
    required ApiClient apiClient,
    required SecureAuthStore authStore,
    ServerConfigService? serverConfigService,
  })  : _localDb = localDb,
        _apiClient = apiClient,
        _authStore = authStore,
        _serverConfigService = serverConfigService;

  Future<void> _refreshServerUrlInBackground(String currentUrl) async {
    final service = _serverConfigService;
    if (service == null) return;
    try {
      final remote = await service.fetchRemoteServerUrl();
      if (remote != null &&
          remote.isNotEmpty &&
          remote != currentUrl &&
          !(await _authStore.hasCustomServerOverride())) {
        await _authStore.saveAutoServerUrl(remote);
        _apiClient.setBaseUrl(remote);
      }
    } catch (_) {
      // Best-effort background refresh
    }
  }

  Future<String> _resolveServerUrl({bool forceRefresh = false}) async {
    final meta = await Future.wait<dynamic>([
      _authStore.hasCustomServerOverride(),
      _authStore.getServerUrl(),
    ]);
    final hasCustom = meta[0] as bool;
    final cached = meta[1] as String;

    if (hasCustom) {
      _apiClient.setBaseUrl(cached);
      return cached;
    }

    if (!forceRefresh && AuthService.isStaticProductionUrl(cached)) {
      _apiClient.setBaseUrl(cached);
      if (_serverConfigService != null && !_backgroundConfigRefreshScheduled) {
        _backgroundConfigRefreshScheduled = true;
        unawaited(_refreshServerUrlInBackground(cached));
      }
      return cached;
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

    _apiClient.setBaseUrl(cached);
    return cached;
  }

  Future<SyncOutcome> syncWithServer(
    String userEmail, {
    bool runMybkScrape = true,
    bool preserveLocalMyBk = false,
  }) async {
    final prep = await Future.wait<dynamic>([
      _localDb.getServerScheduleVersion(userEmail),
      _resolveServerUrl(),
      _authStore.getToken(),
    ]);
    final localVersion = prep[0] as int;
    final beforeUrl = prep[1] as String;
    final token = prep[2] as String?;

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

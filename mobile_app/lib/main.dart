import 'package:flutter/material.dart';

import 'package:student_schedule_app/app.dart';
import 'package:student_schedule_app/data/local/local_db.dart';
import 'package:student_schedule_app/data/local/secure_auth_store.dart';
import 'package:student_schedule_app/data/remote/api_client.dart';
import 'package:student_schedule_app/services/alarm_service.dart';
import 'package:student_schedule_app/services/auth_service.dart';
import 'package:student_schedule_app/services/mybk_api_client.dart';
import 'package:student_schedule_app/services/mybk_local_sync_service.dart';
import 'package:student_schedule_app/services/server_config_service.dart';
import 'package:student_schedule_app/services/sync_service.dart';
import 'package:student_schedule_app/services/update_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final authStore = SecureAuthStore();
  final localDb = LocalDb();
  final apiClient = ApiClient();
  final serverConfigService = ServerConfigService();
  final mybkApiClient = MyBkApiClient();
  final authService = AuthService(
    authStore: authStore,
    apiClient: apiClient,
    serverConfigService: serverConfigService,
    mybkApiClient: mybkApiClient,
  );
  final syncService = SyncService(
    localDb: localDb,
    apiClient: apiClient,
    authStore: authStore,
    serverConfigService: serverConfigService,
  );
  final mybkLocalSyncService = MyBkLocalSyncService(
    localDb: localDb,
    authStore: authStore,
    apiClient: mybkApiClient,
  );
  final alarmService = AlarmService();
  final updateService = AppUpdateService();

  runApp(
    StudentScheduleApp(
      authService: authService,
      syncService: syncService,
      alarmService: alarmService,
      localDb: localDb,
      authStore: authStore,
      mybkLocalSyncService: mybkLocalSyncService,
      updateServiceOverride: updateService,
    ),
  );
}

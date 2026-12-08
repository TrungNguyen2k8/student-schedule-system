import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_schedule_app/l10n/app_localizations.dart';
import 'package:student_schedule_app/presentation/widgets/update_dialog.dart';
import 'package:student_schedule_app/services/update_service.dart';

String _sampleReleaseJson({
  String tagName = 'v1.4.0',
  bool draft = false,
  bool prerelease = false,
  List<Map<String, dynamic>>? assets,
}) {
  return jsonEncode({
    'tag_name': tagName,
    'name': 'Student Schedule $tagName',
    'body': 'Added new timetable features and bug fixes.',
    'html_url':
        'https://github.com/TrungNguyen2k8/student-schedule-system/releases/tag/$tagName',
    'published_at': '2026-12-08T16:00:00Z',
    'draft': draft,
    'prerelease': prerelease,
    'assets':
        assets ??
        [
          {
            'name': 'app-debug.apk',
            'browser_download_url':
                'https://github.com/TrungNguyen2k8/student-schedule-system/releases/download/$tagName/app-debug.apk',
            'size': 20000000,
          },
          {
            'name': 'app-release.apk',
            'browser_download_url':
                'https://github.com/TrungNguyen2k8/student-schedule-system/releases/download/$tagName/app-release.apk',
            'size': 58105176,
          },
        ],
  });
}

void main() {
  group('AppUpdateProtocol', () {
    test('compares semantic versions accurately', () {
      expect(AppUpdateProtocol.isNewerVersion('1.0.10', '1.0.2'), isTrue);
      expect(AppUpdateProtocol.isNewerVersion('v1.3.0', '1.2.1'), isTrue);
      expect(AppUpdateProtocol.isNewerVersion('1.3.0', '1.3.0'), isFalse);
      expect(AppUpdateProtocol.isNewerVersion('1.2.9', '1.3.0'), isFalse);
      expect(AppUpdateProtocol.isNewerVersion('1.3.0', '1.3.0-beta'), isTrue);
      expect(AppUpdateProtocol.isNewerVersion('1.3.1-beta', '1.3.0'), isTrue);
      expect(AppUpdateProtocol.isNewerVersion('1.3.0+130', '1.2.1+1'), isTrue);
    });

    test('parses latest release JSON and prefers HTTPS release APK', () {
      final parsed = AppUpdateProtocol.parseLatestReleaseJson(
        _sampleReleaseJson(),
      );
      expect(parsed, isNotNull);
      expect(parsed!.versionName, '1.4.0');
      expect(parsed.apkAssetName, 'app-release.apk');
      expect(parsed.apkSizeBytes, 58105176);

      // Ignores drafts, prereleases, and non-HTTPS URLs
      expect(
        AppUpdateProtocol.parseLatestReleaseJson(
          _sampleReleaseJson(draft: true),
        ),
        isNull,
      );
      expect(
        AppUpdateProtocol.parseLatestReleaseJson(
          _sampleReleaseJson(prerelease: true),
        ),
        isNull,
      );
      expect(
        AppUpdateProtocol.parseLatestReleaseJson(
          _sampleReleaseJson(
            assets: [
              {
                'name': 'app-release.apk',
                'browser_download_url': 'http://insecure.example.com/app.apk',
                'size': 1234,
              },
            ],
          ),
        ),
        isNull,
      );
    });

    test('formats byte sizes cleanly', () {
      expect(AppUpdateProtocol.formatBytes(0), '0 MB');
      expect(AppUpdateProtocol.formatBytes(512 * 1024), '512 KB');
      expect(AppUpdateProtocol.formatBytes(58105176), '55.4 MB');
    });
  });

  group('AppUpdateService', () {
    test('detects newer version and sets dialogVisible', () async {
      final client = MockClient((req) async {
        expect(
          req.url.path,
          '/repos/TrungNguyen2k8/student-schedule-system/releases/latest',
        );
        return http.Response(_sampleReleaseJson(tagName: 'v1.4.0'), 200);
      });

      final service = AppUpdateService(
        httpClient: client,
        currentVersionOverride: '1.3.0',
      );
      await service.checkForUpdate(silent: true);

      expect(service.state.status, UpdateStatus.available);
      expect(service.state.dialogVisible, isTrue);
      expect(service.state.availableRelease?.versionName, '1.4.0');
    });

    test(
      'handles up-to-date, 404, 403, and offline silent vs manual',
      () async {
        final upToDateClient = MockClient(
          (_) async =>
              http.Response(_sampleReleaseJson(tagName: 'v1.3.0'), 200),
        );
        final s1 = AppUpdateService(
          httpClient: upToDateClient,
          currentVersionOverride: '1.3.0',
        );
        await s1.checkForUpdate(silent: false);
        expect(s1.state.status, UpdateStatus.upToDate);
        expect(s1.state.dialogVisible, isFalse);

        final notFoundClient = MockClient(
          (_) async => http.Response('Not Found', 404),
        );
        final s2 = AppUpdateService(
          httpClient: notFoundClient,
          currentVersionOverride: '1.3.0',
        );
        await s2.checkForUpdate(silent: false);
        expect(s2.state.status, UpdateStatus.upToDate);
        expect(s2.state.noReleasePublished, isTrue);

        final rateLimitClient = MockClient(
          (_) async => http.Response('Forbidden', 403),
        );
        final s3 = AppUpdateService(
          httpClient: rateLimitClient,
          currentVersionOverride: '1.3.0',
        );
        await s3.checkForUpdate(silent: false);
        expect(s3.state.status, UpdateStatus.error);

        final offlineClient = MockClient(
          (_) async => throw Exception('No network'),
        );
        final s4 = AppUpdateService(
          httpClient: offlineClient,
          currentVersionOverride: '1.3.0',
        );
        await s4.checkForUpdate(silent: true);
        expect(s4.state.status, UpdateStatus.idle);
        await s4.checkForUpdate(silent: false);
        expect(s4.state.status, UpdateStatus.error);
      },
    );
  });

  group('UpdateDialog widget', () {
    final release = AppUpdateProtocol.parseLatestReleaseJson(
      _sampleReleaseJson(tagName: 'v1.4.0'),
    )!;

    Widget wrapDialog(
      UpdateDialog dialog, {
      Locale locale = const Locale('en'),
    }) {
      return MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Center(child: dialog)),
      );
    }

    testWidgets(
      'renders available, downloading, readyToInstall, and error states',
      (tester) async {
        var downloadTapped = false;
        await tester.pumpWidget(
          wrapDialog(
            UpdateDialog(
              state: AppUpdateState(
                currentVersion: '1.3.0',
                status: UpdateStatus.available,
                availableRelease: release,
                dialogVisible: true,
              ),
              onDownloadAndInstall: () => downloadTapped = true,
              onInstallReadyApk: () {},
              onCancelDownload: () {},
              onDismiss: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('New Update Available'), findsOneWidget);
        expect(find.text('v1.3.0 → v1.4.0'), findsOneWidget);
        expect(find.text('55.4 MB'), findsOneWidget);
        await tester.tap(find.byKey(const Key('update_now_btn')));
        expect(downloadTapped, isTrue);

        await tester.pumpWidget(
          wrapDialog(
            UpdateDialog(
              state: AppUpdateState(
                currentVersion: '1.3.0',
                status: UpdateStatus.downloading,
                availableRelease: release,
                downloadProgressPercent: 45,
                downloadedBytes: 26000000,
                totalBytes: 58105176,
                dialogVisible: true,
              ),
              onDownloadAndInstall: () {},
              onInstallReadyApk: () {},
              onCancelDownload: () {},
              onDismiss: () {},
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Downloading Update...'), findsOneWidget);
        expect(find.text('45%'), findsOneWidget);
        expect(
          find.byKey(const Key('update_cancel_download_btn')),
          findsOneWidget,
        );

        await tester.pumpWidget(
          wrapDialog(
            UpdateDialog(
              state: AppUpdateState(
                currentVersion: '1.3.0',
                status: UpdateStatus.readyToInstall,
                availableRelease: release,
                needsInstallPermission: true,
                dialogVisible: true,
              ),
              onDownloadAndInstall: () {},
              onInstallReadyApk: () {},
              onCancelDownload: () {},
              onDismiss: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Permission Required'), findsOneWidget);
        expect(find.text('Allow & Install'), findsOneWidget);
      },
    );

    testWidgets('renders Vietnamese localization cleanly', (tester) async {
      await tester.pumpWidget(
        wrapDialog(
          UpdateDialog(
            state: AppUpdateState(
              currentVersion: '1.3.0',
              status: UpdateStatus.available,
              availableRelease: release,
              dialogVisible: true,
            ),
            onDownloadAndInstall: () {},
            onInstallReadyApk: () {},
            onCancelDownload: () {},
            onDismiss: () {},
          ),
          locale: const Locale('vi'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Có Bản Cập Nhật Mới'), findsOneWidget);
      expect(find.text('Cập Nhật Ngay'), findsOneWidget);
    });
  });
}

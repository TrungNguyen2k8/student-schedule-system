import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class AppReleaseInfo {
  final String tagName;
  final String versionName;
  final String releaseName;
  final String releaseNotes;
  final String apkAssetName;
  final String apkDownloadUrl;
  final int apkSizeBytes;
  final String htmlUrl;
  final String publishedAt;

  const AppReleaseInfo({
    required this.tagName,
    required this.versionName,
    required this.releaseName,
    required this.releaseNotes,
    required this.apkAssetName,
    required this.apkDownloadUrl,
    required this.apkSizeBytes,
    required this.htmlUrl,
    required this.publishedAt,
  });
}

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  error,
}

class AppUpdateState {
  final String currentVersion;
  final UpdateStatus status;
  final AppReleaseInfo? availableRelease;
  final int downloadProgressPercent;
  final int downloadedBytes;
  final int totalBytes;
  final String? downloadedApkPath;
  final String? errorMessage;
  final bool dialogVisible;
  final bool needsInstallPermission;
  final bool noReleasePublished;

  const AppUpdateState({
    this.currentVersion = '1.10.1',
    this.status = UpdateStatus.idle,
    this.availableRelease,
    this.downloadProgressPercent = 0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.downloadedApkPath,
    this.errorMessage,
    this.dialogVisible = false,
    this.needsInstallPermission = false,
    this.noReleasePublished = false,
  });

  AppUpdateState copyWith({
    String? currentVersion,
    UpdateStatus? status,
    AppReleaseInfo? availableRelease,
    bool clearAvailableRelease = false,
    int? downloadProgressPercent,
    int? downloadedBytes,
    int? totalBytes,
    String? downloadedApkPath,
    bool clearDownloadedApkPath = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    bool? dialogVisible,
    bool? needsInstallPermission,
    bool? noReleasePublished,
  }) {
    return AppUpdateState(
      currentVersion: currentVersion ?? this.currentVersion,
      status: status ?? this.status,
      availableRelease: clearAvailableRelease
          ? null
          : (availableRelease ?? this.availableRelease),
      downloadProgressPercent:
          downloadProgressPercent ?? this.downloadProgressPercent,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedApkPath: clearDownloadedApkPath
          ? null
          : (downloadedApkPath ?? this.downloadedApkPath),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      dialogVisible: dialogVisible ?? this.dialogVisible,
      needsInstallPermission:
          needsInstallPermission ?? this.needsInstallPermission,
      noReleasePublished: noReleasePublished ?? this.noReleasePublished,
    );
  }
}

class _ParsedVersion {
  final List<int> numericParts;
  final String? preRelease;

  const _ParsedVersion({required this.numericParts, this.preRelease});
}

class _ApkAsset {
  final String name;
  final String url;
  final int sizeBytes;

  const _ApkAsset({
    required this.name,
    required this.url,
    required this.sizeBytes,
  });
}

/// Pure protocol & semantic version comparison helpers for GitHub Releases OTA updates.
class AppUpdateProtocol {
  AppUpdateProtocol._();

  static const String defaultRepoOwner = 'TrungNguyen2k8';
  static const String defaultRepoName = 'student-schedule-system';
  static final RegExp _nonAlnumRegex = RegExp(r'[^A-Za-z0-9._-]');

  static String buildLatestReleaseApiUrl(String owner, String repo) =>
      'https://api.github.com/repos/${owner.trim()}/${repo.trim()}/releases/latest';

  static String normalizeVersion(String rawVersion) {
    var trimmed = rawVersion.trim();
    if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
      trimmed = trimmed.substring(1);
    }
    return trimmed.trim();
  }

  static _ParsedVersion? _parseVersion(String raw) {
    var cleaned = normalizeVersion(raw);
    final plusIdx = cleaned.indexOf('+');
    if (plusIdx >= 0) {
      cleaned = cleaned.substring(0, plusIdx);
    }
    if (cleaned.isEmpty) return null;

    final dashIdx = cleaned.indexOf('-');
    final core = dashIdx >= 0 ? cleaned.substring(0, dashIdx) : cleaned;
    final preRelease = dashIdx >= 0
        ? cleaned.substring(dashIdx + 1).trim()
        : null;
    final effectivePre = (preRelease != null && preRelease.isNotEmpty)
        ? preRelease
        : null;

    final parts = core.split('.');
    if (parts.isEmpty) return null;

    final numericParts = <int>[];
    for (final part in parts) {
      final parsed = int.tryParse(part);
      if (parsed == null) return null;
      numericParts.add(parsed);
    }

    return _ParsedVersion(numericParts: numericParts, preRelease: effectivePre);
  }

  /// Semantic version comparison supporting arbitrary numeric segments (e.g. 1.0.10 > 1.0.2)
  /// and optional pre-release suffixes (e.g. 1.0.1 > 1.0.1-beta, 1.0.2-beta > 1.0.1).
  static bool isNewerVersion(String latestVersion, String currentVersion) {
    final latest = _parseVersion(latestVersion);
    final current = _parseVersion(currentVersion);
    if (latest == null || current == null) return false;

    final maxParts = latest.numericParts.length > current.numericParts.length
        ? latest.numericParts.length
        : current.numericParts.length;
    for (var i = 0; i < maxParts; i++) {
      final l = i < latest.numericParts.length ? latest.numericParts[i] : 0;
      final c = i < current.numericParts.length ? current.numericParts[i] : 0;
      if (l != c) return l > c;
    }

    if (latest.preRelease == null && current.preRelease != null) return true;
    if (latest.preRelease != null && current.preRelease == null) return false;
    if (latest.preRelease != null && current.preRelease != null) {
      return latest.preRelease!.toLowerCase().compareTo(
            current.preRelease!.toLowerCase(),
          ) >
          0;
    }
    return false;
  }

  /// Parses a GitHub `/releases/latest` JSON payload and picks the best HTTPS `.apk` asset.
  /// Returns null if draft/prerelease, malformed, or no HTTPS `.apk` asset exists.
  static AppReleaseInfo? parseLatestReleaseJson(String jsonText) {
    if (jsonText.trim().isEmpty) return null;

    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (_) {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;

    if (decoded['draft'] == true || decoded['prerelease'] == true) {
      return null;
    }

    final tagName = (decoded['tag_name'] ?? '').toString().trim();
    if (tagName.isEmpty) return null;
    final versionName = normalizeVersion(tagName);
    if (_parseVersion(versionName) == null) return null;

    final rawAssets = decoded['assets'];
    if (rawAssets is! List) return null;

    _ApkAsset? bestAsset;
    var bestScore = -1000000;

    for (final entry in rawAssets) {
      if (entry is! Map) continue;
      final name = (entry['name'] ?? '').toString().trim();
      final url = (entry['browser_download_url'] ?? '').toString().trim();
      final rawSize = entry['size'];
      final size = rawSize is num ? rawSize.toInt().clamp(0, 1 << 60) : 0;

      if (!name.toLowerCase().endsWith('.apk')) continue;
      if (!url.toLowerCase().startsWith('https://')) continue;

      final lower = name.toLowerCase();
      var score = 0;
      if (lower.contains('release')) score += 10;
      if (lower.contains('universal')) score += 5;
      if (lower.contains('student')) score += 3;
      if (lower.contains('debug')) score -= 2;

      if (score > bestScore) {
        bestScore = score;
        bestAsset = _ApkAsset(name: name, url: url, sizeBytes: size);
      }
    }

    if (bestAsset == null) return null;
    final rawName = (decoded['name'] ?? '').toString().trim();
    final releaseName = rawName.isEmpty ? 'Version $versionName' : rawName;
    final releaseNotes = (decoded['body'] ?? '').toString().trim();
    final htmlUrl = (decoded['html_url'] ?? '').toString().trim();
    final publishedAt = (decoded['published_at'] ?? '').toString().trim();

    return AppReleaseInfo(
      tagName: tagName,
      versionName: versionName,
      releaseName: releaseName,
      releaseNotes: releaseNotes,
      apkAssetName: bestAsset.name,
      apkDownloadUrl: bestAsset.url,
      apkSizeBytes: bestAsset.sizeBytes,
      htmlUrl: htmlUrl,
      publishedAt: publishedAt,
    );
  }

  static String sanitizeFilenameVersion(String version) {
    final sanitized = normalizeVersion(version).replaceAll(_nonAlnumRegex, '_');
    return sanitized.trim().isEmpty ? 'latest' : sanitized;
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final kb = bytes / 1024.0;
    final mb = kb / 1024.0;
    if (mb >= 1.0) {
      return '${mb.toStringAsFixed(1)} MB';
    }
    final safeKb = kb < 1.0 ? 1.0 : kb;
    return '${safeKb.toStringAsFixed(0)} KB';
  }
}

class AppUpdateService extends ChangeNotifier {
  static const String updaterChannelName = 'com.student.schedule/updater';
  static const String progressChannelName =
      'com.student.schedule/updater_progress';

  final http.Client _httpClient;
  final MethodChannel _channel;
  final EventChannel _progressChannel;
  final String repoOwner;
  final String repoName;

  AppUpdateState _state;
  StreamSubscription<dynamic>? _progressSub;
  bool _initialized = false;
  bool _disposed = false;

  AppUpdateService({
    http.Client? httpClient,
    MethodChannel? channel,
    EventChannel? progressChannel,
    this.repoOwner = AppUpdateProtocol.defaultRepoOwner,
    this.repoName = AppUpdateProtocol.defaultRepoName,
    String currentVersionOverride = '1.10.1',
  }) : _httpClient = httpClient ?? http.Client(),
       _channel = channel ?? const MethodChannel(updaterChannelName),
       _progressChannel =
           progressChannel ?? const EventChannel(progressChannelName),
       _state = AppUpdateState(currentVersion: currentVersionOverride);

  AppUpdateState get state => _state;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final version = await _channel.invokeMethod<String>('getAppVersion');
      if (version != null && version.trim().isNotEmpty) {
        _updateState(
          _state.copyWith(
            currentVersion: AppUpdateProtocol.normalizeVersion(version),
          ),
        );
      }
    } on MissingPluginException {
      // Keep fallback version in unit/widget tests
    } on PlatformException {
      // Ignore platform lookup failure
    }
  }

  Future<void> checkForUpdate({bool silent = false}) async {
    if (!_initialized) {
      await init();
    }
    if (_state.status == UpdateStatus.checking ||
        _state.status == UpdateStatus.downloading) {
      return;
    }

    if (!silent) {
      _updateState(
        _state.copyWith(
          status: UpdateStatus.checking,
          clearErrorMessage: true,
          noReleasePublished: false,
        ),
      );
    }

    final apiUrl = Uri.parse(
      AppUpdateProtocol.buildLatestReleaseApiUrl(repoOwner, repoName),
    );

    try {
      final response = await _httpClient
          .get(
            apiUrl,
            headers: {
              'Accept': 'application/vnd.github+json',
              'X-GitHub-Api-Version': '2022-11-28',
              'User-Agent': 'StudentSchedule/${_state.currentVersion}',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final release = AppUpdateProtocol.parseLatestReleaseJson(response.body);
        if (release == null) {
          _updateState(
            _state.copyWith(
              status: silent ? UpdateStatus.idle : UpdateStatus.upToDate,
              clearAvailableRelease: true,
              dialogVisible: false,
              noReleasePublished: !silent,
            ),
          );
          return;
        }

        if (AppUpdateProtocol.isNewerVersion(
          release.versionName,
          _state.currentVersion,
        )) {
          _updateState(
            _state.copyWith(
              status: UpdateStatus.available,
              availableRelease: release,
              dialogVisible: true,
              clearErrorMessage: true,
              noReleasePublished: false,
            ),
          );
        } else {
          _updateState(
            _state.copyWith(
              status: silent ? UpdateStatus.idle : UpdateStatus.upToDate,
              clearAvailableRelease: true,
              dialogVisible: false,
              noReleasePublished: false,
            ),
          );
        }
      } else if (response.statusCode == 404) {
        _updateState(
          _state.copyWith(
            status: silent ? UpdateStatus.idle : UpdateStatus.upToDate,
            clearAvailableRelease: true,
            dialogVisible: false,
            noReleasePublished: !silent,
          ),
        );
      } else if (response.statusCode == 403) {
        if (silent) {
          _updateState(_state.copyWith(status: UpdateStatus.idle));
        } else {
          _updateState(
            _state.copyWith(
              status: UpdateStatus.error,
              errorMessage: 'Update check temporarily rate-limited. Please try again later.',
            ),
          );
        }
      } else {
        if (silent) {
          _updateState(_state.copyWith(status: UpdateStatus.idle));
        } else {
          _updateState(
            _state.copyWith(
              status: UpdateStatus.error,
              errorMessage:
                  'Unable to check updates (HTTP ${response.statusCode})',
            ),
          );
        }
      }
    } catch (e) {
      if (silent) {
        _updateState(_state.copyWith(status: UpdateStatus.idle));
      } else {
        _updateState(
          _state.copyWith(
            status: UpdateStatus.error,
            errorMessage: 'No internet connection — unable to check updates',
          ),
        );
      }
    }
  }

  Future<void> downloadAndInstall() async {
    final release = _state.availableRelease;
    if (release == null || _state.status == UpdateStatus.downloading) return;

    await _progressSub?.cancel();
    _progressSub = _progressChannel.receiveBroadcastStream().listen((event) {
      if (event is Map && _state.status == UpdateStatus.downloading) {
        final downloaded = (event['downloadedBytes'] as num?)?.toInt() ?? 0;
        final total = (event['totalBytes'] as num?)?.toInt() ?? 0;
        final percent = (event['percent'] as num?)?.toInt() ?? 0;
        _updateState(
          _state.copyWith(
            downloadedBytes: downloaded,
            totalBytes: total,
            downloadProgressPercent: percent,
          ),
        );
      }
    }, onError: (_) {});

    _updateState(
      _state.copyWith(
        status: UpdateStatus.downloading,
        downloadProgressPercent: 0,
        downloadedBytes: 0,
        totalBytes: release.apkSizeBytes,
        clearDownloadedApkPath: true,
        clearErrorMessage: true,
        needsInstallPermission: false,
      ),
    );

    try {
      final path = await _channel.invokeMethod<String>('downloadApk', {
        'url': release.apkDownloadUrl,
        'versionName': release.versionName,
        'expectedBytes': release.apkSizeBytes,
        'currentVersion': _state.currentVersion,
      });

      await _progressSub?.cancel();
      _progressSub = null;

      if (path == null || path.isEmpty) {
        _updateState(
          _state.copyWith(
            status: UpdateStatus.error,
            errorMessage: 'Downloaded update file path is missing',
          ),
        );
        return;
      }

      _updateState(
        _state.copyWith(
          status: UpdateStatus.readyToInstall,
          downloadedApkPath: path,
          downloadProgressPercent: 100,
        ),
      );
      await installReadyApk();
    } on PlatformException catch (e) {
      await _progressSub?.cancel();
      _progressSub = null;
      if (e.code == 'CANCELLED') {
        _updateState(
          _state.copyWith(
            status: UpdateStatus.available,
            downloadProgressPercent: 0,
            downloadedBytes: 0,
            clearErrorMessage: true,
          ),
        );
      } else {
        _updateState(
          _state.copyWith(
            status: UpdateStatus.error,
            errorMessage: e.message ?? 'Download failed',
          ),
        );
      }
    } on MissingPluginException {
      await _progressSub?.cancel();
      _progressSub = null;
      _updateState(
        _state.copyWith(
          status: UpdateStatus.error,
          errorMessage: 'OTA installer is only available on Android devices',
        ),
      );
    } catch (e) {
      await _progressSub?.cancel();
      _progressSub = null;
      _updateState(
        _state.copyWith(status: UpdateStatus.error, errorMessage: e.toString()),
      );
    }
  }

  Future<void> installReadyApk() async {
    final path = _state.downloadedApkPath;
    if (path == null || path.isEmpty) return;

    try {
      final canInstall =
          await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
          true;
      if (!canInstall) {
        _updateState(
          _state.copyWith(
            status: UpdateStatus.readyToInstall,
            needsInstallPermission: true,
          ),
        );
        await _channel.invokeMethod<bool>('openUnknownSourcesSettings');
        return;
      }

      final res = await _channel.invokeMapMethod<String, dynamic>(
        'installApk',
        {'filePath': path},
      );
      final needsPerm = res?['needsPermission'] == true;
      _updateState(
        _state.copyWith(
          status: UpdateStatus.readyToInstall,
          needsInstallPermission: needsPerm,
        ),
      );
      if (needsPerm) {
        await _channel.invokeMethod<bool>('openUnknownSourcesSettings');
      }
    } on PlatformException catch (e) {
      _updateState(
        _state.copyWith(
          status: UpdateStatus.error,
          errorMessage: e.message ?? 'Unable to launch APK installer',
        ),
      );
    } on MissingPluginException {
      _updateState(
        _state.copyWith(
          status: UpdateStatus.error,
          errorMessage: 'OTA installer is only available on Android devices',
        ),
      );
    }
  }

  Future<void> refreshInstallPermissionOnResume() async {
    if (_state.status != UpdateStatus.readyToInstall ||
        !_state.needsInstallPermission ||
        _state.downloadedApkPath == null) {
      return;
    }
    try {
      final canInstall =
          await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
          false;
      if (canInstall) {
        _updateState(_state.copyWith(needsInstallPermission: false));
        await installReadyApk();
      }
    } catch (_) {
      // Ignore check errors
    }
  }

  Future<void> cancelDownload() async {
    try {
      await _channel.invokeMethod<bool>('cancelDownload');
    } catch (_) {}
    await _progressSub?.cancel();
    _progressSub = null;
    _updateState(
      _state.copyWith(
        status: _state.availableRelease != null
            ? UpdateStatus.available
            : UpdateStatus.idle,
        downloadProgressPercent: 0,
        downloadedBytes: 0,
        clearErrorMessage: true,
      ),
    );
  }

  void showAvailableDialog() {
    if (_state.availableRelease != null) {
      _updateState(_state.copyWith(dialogVisible: true));
    }
  }

  void dismissDialog() {
    if (_state.status == UpdateStatus.downloading) return;
    _updateState(_state.copyWith(dialogVisible: false));
  }

  void _updateState(AppUpdateState next) {
    _state = next;
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _progressSub?.cancel();
    super.dispose();
  }
}

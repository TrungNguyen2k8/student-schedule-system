import 'dart:convert';

import 'package:http/http.dart' as http;

/// Protocol helpers for discovering the backend server URL from GitHub.
class ServerConfigProtocol {
  static const String defaultRepoOwner = 'TrungNguyen2k8';
  static const String defaultRepoName = 'student-schedule-system';
  static const String defaultBranch = 'server-config';
  static const String defaultConfigPath = 'server_config.json';

  static const String compileTimeDefaultUrl = String.fromEnvironment(
    'DEFAULT_SERVER_URL',
    defaultValue: '',
  );

  static Uri contentsApiUri({
    String repoOwner = defaultRepoOwner,
    String repoName = defaultRepoName,
    String branch = defaultBranch,
    String configPath = defaultConfigPath,
  }) {
    return Uri.https(
      'api.github.com',
      '/repos/$repoOwner/$repoName/contents/$configPath',
      {'ref': branch},
    );
  }

  static Uri rawFallbackUri({
    String repoOwner = defaultRepoOwner,
    String repoName = defaultRepoName,
    String branch = defaultBranch,
    String configPath = defaultConfigPath,
  }) {
    return Uri.https(
      'raw.githubusercontent.com',
      '/$repoOwner/$repoName/$branch/$configPath',
    );
  }

  /// Parses `server_config.json` and returns a normalized `http`/`https` URL,
  /// or `null` when missing, malformed, or unsupported.
  static String? parseServerUrl(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final rawUrl = decoded['server_url'];
      if (rawUrl is! String) return null;

      var normalized = rawUrl.trim();
      while (normalized.endsWith('/')) {
        normalized = normalized.substring(0, normalized.length - 1);
      }
      if (normalized.isEmpty) return null;

      final uri = Uri.tryParse(normalized);
      if (uri == null) return null;
      final scheme = uri.scheme.toLowerCase();
      if ((scheme != 'http' && scheme != 'https') || uri.host.isEmpty) {
        return null;
      }
      return normalized;
    } catch (_) {
      return null;
    }
  }
}

/// Fetches the current public server endpoint from the repository's
/// `server-config` branch with in-memory TTL caching.
class ServerConfigService {
  final http.Client _client;
  final String repoOwner;
  final String repoName;
  final String branch;
  final String configPath;
  final Duration timeout;
  final Duration cacheTtl;

  String? _cachedUrl;
  DateTime? _cachedAt;
  Future<String?>? _inFlightFetch;

  ServerConfigService({
    http.Client? client,
    this.repoOwner = ServerConfigProtocol.defaultRepoOwner,
    this.repoName = ServerConfigProtocol.defaultRepoName,
    this.branch = ServerConfigProtocol.defaultBranch,
    this.configPath = ServerConfigProtocol.defaultConfigPath,
    this.timeout = const Duration(seconds: 3),
    this.cacheTtl = const Duration(minutes: 15),
  }) : _client = client ?? http.Client();

  Future<String?> fetchRemoteServerUrl({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cachedUrl != null &&
        _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < cacheTtl) {
      return _cachedUrl;
    }

    if (!forceRefresh && _inFlightFetch != null) {
      return _inFlightFetch!;
    }

    final future = _fetchRemoteServerUrlInternal();
    _inFlightFetch = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightFetch, future)) {
        _inFlightFetch = null;
      }
    }
  }

  Future<String?> _fetchRemoteServerUrlInternal() async {
    final primaryUri = ServerConfigProtocol.contentsApiUri(
      repoOwner: repoOwner,
      repoName: repoName,
      branch: branch,
      configPath: configPath,
    );
    final primaryUrl = await _tryFetch(
      primaryUri,
      headers: const {
        'Accept': 'application/vnd.github.raw+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'StudentScheduleApp',
      },
    );
    if (primaryUrl != null) {
      _cachedUrl = primaryUrl;
      _cachedAt = DateTime.now();
      return primaryUrl;
    }

    final fallbackUri = ServerConfigProtocol.rawFallbackUri(
      repoOwner: repoOwner,
      repoName: repoName,
      branch: branch,
      configPath: configPath,
    );
    final fallbackUrl = await _tryFetch(
      fallbackUri,
      headers: const {'User-Agent': 'StudentScheduleApp'},
    );
    if (fallbackUrl != null) {
      _cachedUrl = fallbackUrl;
      _cachedAt = DateTime.now();
      return fallbackUrl;
    }

    return null;
  }

  Future<String?> _tryFetch(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    try {
      final response =
          await _client.get(uri, headers: headers).timeout(timeout);
      if (response.statusCode != 200) {
        return null;
      }
      return ServerConfigProtocol.parseServerUrl(response.body);
    } catch (_) {
      return null;
    }
  }

  void clearCache() {
    _cachedUrl = null;
    _cachedAt = null;
  }
}

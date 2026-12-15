import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:student_schedule_app/services/mybk_parser.dart';

class MyBkAuthException implements Exception {
  final String message;
  const MyBkAuthException(this.message);

  @override
  String toString() => message;
}

class MyBkFallbackNeededException implements Exception {
  final String message;
  const MyBkFallbackNeededException(this.message);

  @override
  String toString() => message;
}

class _SimpleCookieJar {
  final Map<String, Map<String, String>> _cookiesByHost = {};

  void absorbFromHeaders(Uri requestUri, Map<String, String> headers) {
    final setCookieValues = <String>[];
    headers.forEach((k, v) {
      if (k.toLowerCase() == 'set-cookie' && v.trim().isNotEmpty) {
        setCookieValues.add(v);
      }
    });
    if (setCookieValues.isEmpty) return;

    // package:http folds multiple Set-Cookie headers with ', '; split carefully
    // on cookie boundaries (', <name>=' not preceded by Expires weekday like 'Mon, ').
    final splitCookies = <String>[];
    for (final rawHeader in setCookieValues) {
      final parts = rawHeader.split(
        RegExp(r',(?=\s*[A-Za-z0-9_.-]+\s*=)'),
      );
      splitCookies.addAll(parts);
    }

    final host = requestUri.host.toLowerCase();
    final jar = _cookiesByHost.putIfAbsent(host, () => <String, String>{});
    for (final cookieLine in splitCookies) {
      final semiIdx = cookieLine.indexOf(';');
      final pair =
          (semiIdx >= 0 ? cookieLine.substring(0, semiIdx) : cookieLine).trim();
      final eqIdx = pair.indexOf('=');
      if (eqIdx <= 0) continue;
      final name = pair.substring(0, eqIdx).trim();
      final val = pair.substring(eqIdx + 1).trim();
      if (val.isEmpty || val == '""') {
        jar.remove(name);
      } else {
        jar[name] = val;
      }
    }
  }

  String cookieHeaderFor(Uri uri) {
    final jar = _cookiesByHost[uri.host.toLowerCase()];
    if (jar == null || jar.isEmpty) return '';
    return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Iterable<String> allValues() sync* {
    for (final jar in _cookiesByHost.values) {
      yield* jar.values;
    }
  }
}

class MyBkApiClient {
  static const String casLoginUrl =
      'https://sso.hcmut.edu.vn/cas/login?service=https%3A%2F%2Fmybk.hcmut.edu.vn%2Fapp%2Flogin%2Fcas';
  static const String appHomeUrl = 'https://mybk.hcmut.edu.vn/app/';
  static const String tkbPageUrl =
      'https://mybk.hcmut.edu.vn/app/he-thong-quan-ly/sinh-vien/tkb';
  static const String examPageUrl =
      'https://mybk.hcmut.edu.vn/app/he-thong-quan-ly/sinh-vien/lich-thi';
  static const String studentInfoUrl =
      'https://mybk.hcmut.edu.vn/api/v1/student/get-student-info?null';
  static const String semesterShortUrl =
      'https://mybk.hcmut.edu.vn/api/v1/semester-year/short?null';
  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static final RegExp _ltRegex = RegExp(
    r'''name=["']lt["'][^>]*value=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _execRegex = RegExp(
    r'''name=["']execution["'][^>]*value=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _jwtRegex = RegExp(
    r'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}',
  );

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  MyBkApiClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null;

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  static String? extractJwt({
    String body = '',
    Map<String, String>? headers,
    String url = '',
    Iterable<String> extraValues = const [],
  }) {
    if (url.isNotEmpty) {
      final m = _jwtRegex.firstMatch(url);
      if (m != null) return m.group(0);
    }
    if (headers != null) {
      for (final value in headers.values) {
        final m = _jwtRegex.firstMatch(value);
        if (m != null) return m.group(0);
      }
    }
    for (final value in extraValues) {
      final m = _jwtRegex.firstMatch(value);
      if (m != null) return m.group(0);
    }
    if (body.isNotEmpty) {
      final m = _jwtRegex.firstMatch(body);
      if (m != null) return m.group(0);
    }
    return null;
  }

  Future<http.Response> _sendManual(
    String method,
    Uri uri,
    _SimpleCookieJar jar, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    final req = http.Request(method, uri)..followRedirects = false;
    req.headers['User-Agent'] = _userAgent;
    if (headers != null) {
      req.headers.addAll(headers);
    }
    final cookieHdr = jar.cookieHeaderFor(uri);
    if (cookieHdr.isNotEmpty) {
      req.headers['Cookie'] = cookieHdr;
    }
    if (body is String) {
      req.body = body;
    }
    final streamed = await _client.send(req).timeout(timeout);
    final res = await http.Response.fromStream(streamed);
    jar.absorbFromHeaders(uri, res.headers);
    return res;
  }

  Future<String> _authenticateCasAndGetJwt({
    required String username,
    required String password,
    required _SimpleCookieJar jar,
  }) async {
    final loginUri = Uri.parse(casLoginUrl);
    final http.Response loginRes;
    try {
      loginRes = await _sendManual('GET', loginUri, jar);
    } catch (e) {
      throw MyBkFallbackNeededException('Unable to reach HCMUT CAS: $e');
    }

    final earlyJwt = extractJwt(
      headers: loginRes.headers,
      url: loginRes.headers['location'] ?? '',
      extraValues: jar.allValues(),
    );
    if (earlyJwt != null) return earlyJwt;

    if (loginRes.statusCode != 200) {
      throw MyBkFallbackNeededException(
        'Unexpected CAS GET status ${loginRes.statusCode}',
      );
    }

    final ltMatch = _ltRegex.firstMatch(loginRes.body);
    final execMatch = _execRegex.firstMatch(loginRes.body);
    if (ltMatch == null || execMatch == null) {
      throw const MyBkFallbackNeededException(
        'Could not parse CAS hidden form fields.',
      );
    }

    final encodedForm = Uri(
      queryParameters: <String, String>{
        'username': username.trim(),
        'password': password,
        'lt': ltMatch.group(1)!,
        'execution': execMatch.group(1)!,
        '_eventId': 'submit',
        'submit': 'Login',
      },
    ).query;

    final http.Response postRes;
    try {
      postRes = await _sendManual(
        'POST',
        loginUri,
        jar,
        headers: const <String, String>{
          'Content-Type': 'application/x-www-form-urlencoded',
          'Referer': casLoginUrl,
        },
        body: encodedForm,
      );
    } catch (e) {
      throw MyBkFallbackNeededException('Unable to submit HCMUT CAS login: $e');
    }

    if (postRes.statusCode == 200 &&
        (postRes.body.contains('id="password"') ||
            postRes.body.toLowerCase().contains('errors'))) {
      throw const MyBkAuthException(
        'HCMUT CAS login failed. Check username or password.',
      );
    }

    var token = extractJwt(
      body: postRes.body,
      headers: postRes.headers,
      extraValues: jar.allValues(),
    );
    if (token != null) return token;

    var currentRes = postRes;
    var currentUri = loginUri;
    for (var hop = 0; hop < 10; hop++) {
      if (currentRes.statusCode < 300 || currentRes.statusCode >= 400) {
        break;
      }
      final loc = currentRes.headers['location'];
      if (loc == null || loc.trim().isEmpty) break;
      final nextUri = currentUri.resolve(loc.trim());
      if (nextUri.toString().contains('sso.hcmut.edu.vn/cas/login') &&
          !nextUri.toString().contains('ticket=')) {
        throw const MyBkAuthException(
          'HCMUT CAS login failed. Check username or password.',
        );
      }

      token = extractJwt(
        headers: currentRes.headers,
        url: nextUri.toString(),
        extraValues: jar.allValues(),
      );
      if (token != null) return token;

      try {
        currentRes = await _sendManual('GET', nextUri, jar);
        currentUri = nextUri;
      } catch (e) {
        throw MyBkFallbackNeededException('Redirect failed: $e');
      }

      token = extractJwt(
        body: currentRes.body,
        headers: currentRes.headers,
        url: currentUri.toString(),
        extraValues: jar.allValues(),
      );
      if (token != null) return token;
    }

    if (currentUri.toString().contains('sso.hcmut.edu.vn/cas/login')) {
      throw const MyBkAuthException(
        'HCMUT CAS login failed. Check username or password.',
      );
    }

    for (final probeUrl in const [appHomeUrl, tkbPageUrl]) {
      try {
        final probeUri = Uri.parse(probeUrl);
        final probeRes = await _sendManual('GET', probeUri, jar);
        token = extractJwt(
          body: probeRes.body,
          headers: probeRes.headers,
          extraValues: jar.allValues(),
        );
        if (token != null) return token;
      } catch (_) {
        // Continue probing
      }
    }

    throw const MyBkFallbackNeededException(
      'CAS authenticated but MyBK JWT was not found over HTTP.',
    );
  }

  Map<String, String> _apiHeaders(String jwt, String referer) {
    return <String, String>{
      'Accept': 'application/json',
      'Accept-Language': 'vi',
      'Authorization': jwt,
      'Content-Type': 'application/json',
      'Referer': referer,
    };
  }

  static dynamic _decodeUtf8Json(http.Response response) {
    return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
  }

  Future<({String fullName, String casUsername})> fetchProfile({
    required String username,
    required String password,
  }) async {
    final trimmed = username.trim();
    final jar = _SimpleCookieJar();
    final jwt = await _authenticateCasAndGetJwt(
      username: trimmed,
      password: password,
      jar: jar,
    );

    final http.Response infoRes;
    try {
      infoRes = await _sendManual(
        'GET',
        Uri.parse(studentInfoUrl),
        jar,
        headers: _apiHeaders(jwt, appHomeUrl),
      );
    } catch (e) {
      throw MyBkFallbackNeededException('Student info request failed: $e');
    }
    if (infoRes.statusCode != 200) {
      throw MyBkFallbackNeededException(
        'get-student-info returned ${infoRes.statusCode}',
      );
    }

    final decoded = _decodeUtf8Json(infoRes);
    final info = MyBkParser.unwrapJsonData(decoded);
    if (info is! Map) {
      throw const MyBkFallbackNeededException(
        'Unexpected get-student-info payload.',
      );
    }

    final lastName = MyBkParser.cleanCellText(info['lastName']);
    final firstName = MyBkParser.cleanCellText(info['firstName']);
    final fullName = [
      lastName,
      firstName,
    ]
        .where((p) => p.isNotEmpty)
        .join(' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (fullName.isEmpty) {
      throw const MyBkFallbackNeededException(
        'Student full name missing in get-student-info.',
      );
    }

    return (fullName: fullName, casUsername: trimmed);
  }

  Future<Map<String, dynamic>> fetchScheduleAndExams({
    required String username,
    required String password,
    String? semester,
  }) async {
    final jar = _SimpleCookieJar();
    final jwt = await _authenticateCasAndGetJwt(
      username: username.trim(),
      password: password,
      jar: jar,
    );

    // 1. Student info -> id + masv
    final http.Response infoRes;
    try {
      infoRes = await _sendManual(
        'GET',
        Uri.parse(studentInfoUrl),
        jar,
        headers: _apiHeaders(jwt, appHomeUrl),
      );
    } catch (e) {
      throw MyBkFallbackNeededException('Student info request failed: $e');
    }
    if (infoRes.statusCode != 200) {
      throw MyBkFallbackNeededException(
        'get-student-info returned ${infoRes.statusCode}',
      );
    }
    final info = MyBkParser.unwrapJsonData(_decodeUtf8Json(infoRes));
    if (info is! Map || info['id'] == null) {
      throw const MyBkFallbackNeededException(
        'Missing studentId in get-student-info.',
      );
    }
    final studentId = info['id'].toString().trim();
    final masv = (info['code'] ?? '').toString().trim();

    // 2. Semester list -> resolve requested or isCurrent
    final http.Response semRes;
    try {
      semRes = await _sendManual(
        'GET',
        Uri.parse(semesterShortUrl),
        jar,
        headers: _apiHeaders(jwt, tkbPageUrl),
      );
    } catch (e) {
      throw MyBkFallbackNeededException('Semester request failed: $e');
    }
    if (semRes.statusCode != 200) {
      throw MyBkFallbackNeededException(
        'semester-year/short returned ${semRes.statusCode}',
      );
    }
    final resolvedSemester = MyBkParser.resolveSemesterFromShortList(
      _decodeUtf8Json(semRes),
      requested: semester,
    );
    if (resolvedSemester == null || resolvedSemester.isEmpty) {
      throw const HttpException(
          'Requested semester not found in MyBK options.');
    }

    // 3. Timetable JSON
    final schedUri = Uri.parse(
      'https://mybk.hcmut.edu.vn/api/v1/student/schedule'
      '?studentId=${Uri.encodeQueryComponent(studentId)}'
      '&semesterYear=${Uri.encodeQueryComponent(resolvedSemester)}&null',
    );
    final http.Response schedRes;
    try {
      schedRes = await _sendManual(
        'GET',
        schedUri,
        jar,
        headers: _apiHeaders(jwt, tkbPageUrl),
      );
    } catch (e) {
      throw MyBkFallbackNeededException('Schedule API request failed: $e');
    }
    if (schedRes.statusCode != 200) {
      throw MyBkFallbackNeededException(
        'student/schedule returned ${schedRes.statusCode}',
      );
    }
    final schedData = MyBkParser.unwrapJsonData(_decodeUtf8Json(schedRes));
    if (schedData is! List) {
      throw const MyBkFallbackNeededException(
        'Unexpected student/schedule payload.',
      );
    }

    // 4. Exam JSON (best effort: keep examsLoaded=false on error)
    var examsLoaded = false;
    var examJson = <dynamic>[];
    if (masv.isNotEmpty &&
        resolvedSemester.length >= 5 &&
        RegExp(r'^\d{4}').hasMatch(resolvedSemester)) {
      final namhoc = resolvedSemester.substring(0, 4);
      final hocky = resolvedSemester.substring(4);
      final examUri = Uri.parse(
        'https://mybk.hcmut.edu.vn/api/thoi-khoa-bieu/lich-thi-sinh-vien/v1'
        '?masv=${Uri.encodeQueryComponent(masv)}'
        '&namhoc=${Uri.encodeQueryComponent(namhoc)}'
        '&hocky=${Uri.encodeQueryComponent(hocky)}&null',
      );
      try {
        final examRes = await _sendManual(
          'GET',
          examUri,
          jar,
          headers: _apiHeaders(jwt, examPageUrl),
        );
        if (examRes.statusCode == 200) {
          final parsedExams = MyBkParser.unwrapJsonData(
            _decodeUtf8Json(examRes),
          );
          if (parsedExams is List) {
            examJson = parsedExams;
            examsLoaded = true;
          }
        }
      } catch (_) {
        examsLoaded = false;
      }
    }

    return <String, dynamic>{
      'semester': resolvedSemester,
      'classJson': schedData,
      'examJson': examJson,
      'examsLoaded': examsLoaded,
    };
  }
}

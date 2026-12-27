import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

const passwordHint = 'Use 6–128 characters with uppercase and lowercase letters, a number and a special character such as ! or #.';

bool validNewPassword(String value) {
  final length = value.runes.length;
  return length >= 6 && length <= 128 &&
      RegExp('[a-z]').hasMatch(value) && RegExp('[A-Z]').hasMatch(value) &&
      RegExp('[0-9]').hasMatch(value) &&
      RegExp(r'[\x21-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]').hasMatch(value);
}

/// Fixed, trusted production API; never include server keys in client builds.
const devguardOrigin = 'https://devguard-ai-backend-ylat.onrender.com';

/// Staging is a separate build, never a runtime server picker. Normal builds
/// keep their exact existing origin. Test clients may inject an ApiTarget.
class ApiTarget {
  const ApiTarget._(this.origin, this.isStaging);
  static const production = ApiTarget._(devguardOrigin, false);
  final String origin;
  final bool isStaging;

  factory ApiTarget.build({bool staging = const bool.fromEnvironment('DEVGUARD_STAGING'),
    String stagingOrigin = const String.fromEnvironment('DEVGUARD_STAGING_ORIGIN')}) {
    if (!staging) {
      if (stagingOrigin.isNotEmpty) {
        throw ArgumentError('A staging origin requires an explicit staging build.');
      }
      return production;
    }
    final uri = Uri.tryParse(stagingOrigin);
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority ||
        !RegExp(r'^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$').hasMatch(uri.host) ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') || uri.port != 443 ||
        uri.host == Uri.parse(devguardOrigin).host ||
        uri.host == 'devguard-ai-frontend-seven.vercel.app') {
      throw ArgumentError('A staging build requires a separate HTTPS origin.');
    }
    return ApiTarget._(uri.origin, true);
  }
}

typedef Json = Map<String, dynamic>;

class ApiFailure implements Exception {
  final int status;
  final String message;
  const ApiFailure(this.status, this.message);

  @override
  String toString() => message;
}

Json object(dynamic value) {
  if (value is! Map<String, dynamic>) {
    throw const ApiFailure(502, 'DevGuard returned an unexpected response.');
  }
  return value;
}

String string(Json value, String key, [String fallback = '']) =>
    value[key] is String ? value[key] as String : fallback;

int integer(Json value, String key) =>
    value[key] is int ? value[key] as int : 0;

List<Json> objects(dynamic value) =>
    value is List ? value.whereType<Json>().toList(growable: false) : [];

class DevGuardApi {
  DevGuardApi({http.Client? client, ApiTarget? target})
    : _target = target ?? ApiTarget.build(), _client = client ?? http.Client();
  final http.Client _client;
  final ApiTarget _target;
  bool get isStaging => _target.isStaging;
  String? _token;
  int _sessionGeneration = 0;
  bool get signedIn => _token != null;
  static const maxResponse = 4 * 1024 * 1024;
  static const maxArchive = 15 * 1024 * 1024;
  static const maxPdf = 16 * 1024 * 1024;

  void clearSession() {
    _token = null;
    _sessionGeneration++;
  }

  void _requireCurrentSession(int generation) {
    if (generation != _sessionGeneration) {
      throw const ApiFailure(409, 'This request belongs to a previous session.');
    }
  }
  void dispose() {
    clearSession();
    _client.close();
  }

  Future<Json> _request(
    String method,
    String path, {
    Json? data,
    Map<String, String>? query,
    bool authenticated = false,
    Uint8List? archive,
  }) async {
    final bytes = await _requestBytes(method, path, data: data, query: query,
      authenticated: authenticated, archive: archive);
    if (bytes.isEmpty) return {};
    try {
      return object(jsonDecode(utf8.decode(bytes)));
    } on FormatException {
      throw const ApiFailure(502, 'DevGuard returned an unexpected response.');
    }
  }

  Future<Uint8List> _requestBytes(
    String method,
    String path, {
    Json? data,
    Map<String, String>? query,
    bool authenticated = false,
    Uint8List? archive,
    bool pdf = false,
    bool checkStaging = true,
    int? expectedStatus,
  }) async {
    final token = _token;
    final generation = _sessionGeneration;
    if (authenticated && token == null) {
      throw const ApiFailure(401, 'Sign in to continue.');
    }
    if (isStaging && checkStaging) {
      // Before sending any credentials, bearer or payload, require a proof
      // from the same immutable HTTPS origin. The proof itself is anonymous;
      // missing, redirected or non-staging responses fail closed.
      try {
        final raw = await _requestBytes('GET', '/environment', checkStaging: false);
        final proof = object(jsonDecode(utf8.decode(raw)));
        if (proof['environment'] != 'staging' || proof['payments_disabled'] != true) {
          throw const ApiFailure(503, 'Staging identity could not be verified.');
        }
      } catch (_) {
        throw const ApiFailure(503, 'Staging identity could not be verified. No account data was sent.');
      }
      _requireCurrentSession(generation);
    }
    final uri = Uri.parse(_target.origin).replace(
      path: '/api/v1$path',
      queryParameters: query,
    );
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['Accept'] = pdf ? 'application/pdf' : 'application/json'
      ..headers['Cache-Control'] = 'no-store';
    if (authenticated) request.headers['Authorization'] = 'Bearer $token';
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(data);
    }
    if (archive != null) {
      request.headers['Content-Type'] = 'application/zip';
      request.bodyBytes = archive;
    }
    try {
      final response = await _client.send(request).timeout(
        const Duration(seconds: 90),
      );
      if (response.statusCode == 401 && authenticated && generation == _sessionGeneration) {
        clearSession();
      }
      // Never display arbitrary provider error bodies or follow redirects.
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.stream.listen((_) {}).cancel();
        throw ApiFailure(response.statusCode, _message(response.statusCode));
      }
      if (expectedStatus != null && response.statusCode != expectedStatus) {
        await response.stream.listen((_) {}).cancel();
        throw const ApiFailure(502, 'DevGuard returned an unexpected confirmation.');
      }
      if (response.statusCode == 204) {
        if (pdf) {
          throw const ApiFailure(502, 'DevGuard returned an empty PDF.');
        }
        if (authenticated) _requireCurrentSession(generation);
        return Uint8List(0);
      }
      final limit = pdf ? maxPdf : maxResponse;
      if (response.contentLength != null && response.contentLength! > limit) {
        await response.stream.listen((_) {}).cancel();
        throw const ApiFailure(502, 'The report response exceeded app limits.');
      }
      if (pdf && response.headers['content-type']?.split(';').first.trim() != 'application/pdf') {
        await response.stream.listen((_) {}).cancel();
        throw const ApiFailure(502, 'DevGuard returned an unexpected PDF format.');
      }
      final bytes = BytesBuilder(copy: false);
      final deadline = Stopwatch()..start();
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > limit ||
            deadline.elapsed > const Duration(seconds: 30)) {
          throw const ApiFailure(502, 'The report response exceeded app limits.');
        }
        bytes.add(chunk);
      }
      final body = bytes.takeBytes();
      if (pdf && (body.length < 5 || ascii.decode(body.take(5).toList(), allowInvalid: true) != '%PDF-')) {
        throw const ApiFailure(502, 'DevGuard returned an invalid PDF.');
      }
      if (authenticated) _requireCurrentSession(generation);
      return body;
    } on ApiFailure {
      rethrow;
    } on TimeoutException {
      throw const ApiFailure(
        0,
        'DevGuard took too long to respond. It may be waking up. Please retry.',
      );
    } on FormatException {
      throw const ApiFailure(502, 'DevGuard returned an unexpected response.');
    } on Exception {
      throw const ApiFailure(0, 'Could not connect to DevGuard. Please retry.');
    }
  }

  String _message(int status) => switch (status) {
    401 => 'Sign-in failed or your session expired.',
    403 => 'This action is not permitted for your account.',
    404 => 'The requested assessment was not found.',
    409 => 'This account already exists or the request conflicts.',
    413 => 'The submitted item is too large.',
    422 => 'Check that the submitted information is valid.',
    428 => 'Enter your authenticator or unused backup code.',
    429 => 'A scan allowance, active-job limit, or rate limit was reached.',
    >= 500 => 'DevGuard is temporarily unavailable. Please retry.',
    _ => 'Request unsuccessful (HTTP $status).',
  };

  Future<Json> login(String email, String password, {String? mfaCode}) async {
    clearSession();
    final generation = _sessionGeneration;
    final payload = {'email': email.trim(), 'password': password};
    if (mfaCode != null) {
      payload['mfa_code'] = mfaCode;
    }
    final result = await _request('POST', '/auth/login', data: payload);
    final token = string(result, 'access_token');
    if (token.isEmpty || string(result, 'token_type').toLowerCase() != 'bearer') {
      throw const ApiFailure(502, 'Invalid sign-in response.');
    }
    _requireCurrentSession(generation);
    _token = token;
    try {
      final current = await profile();
      _requireCurrentSession(generation);
      return current;
    } catch (_) {
      if (generation == _sessionGeneration) clearSession();
      rethrow;
    }
  }

  Future<void> register(String name, String email, String password) async {
    if (!validNewPassword(password)) throw const ApiFailure(422, passwordHint);
    await _request('POST', '/auth/register', data: {
      'name': name.trim(), 'email': email.trim(), 'password': password,
    });
  }

  Future<void> revokeAllSessions() async {
    final generation = _sessionGeneration;
    try {
      await _request('POST', '/auth/native/logout-all', authenticated: true);
    } on ApiFailure catch (error) {
      if (error.status == 401 && !signedIn) return;
      if (error.status == 404 || error.status == 405) {
        throw const ApiFailure(503, 'All-device sign-out is not enabled on this server yet. You may still sign out locally.');
      }
      rethrow;
    }
    _requireCurrentSession(generation);
    clearSession();
  }

  Future<void> changePassword(String current, String replacement) async {
    final generation = _sessionGeneration;
    if (current.isEmpty || current.length > 128 ||
        !validNewPassword(replacement) ||
        current == replacement) {
      throw const ApiFailure(422, 'Choose a different password. $passwordHint');
    }
    try {
      await _request('POST', '/auth/password', authenticated: true, data: {
        'current_password': current,
        'new_password': replacement,
      });
    } on ApiFailure catch (error) {
      if (error.status == 404 || error.status == 405) {
        throw const ApiFailure(503, 'Password changes are not enabled on this server yet.');
      }
      if (error.status == 403) {
        throw const ApiFailure(403, 'Current password incorrect or password change not permitted.');
      }
      rethrow;
    }
    _requireCurrentSession(generation);
    clearSession();
  }

  Future<void> deleteAccount(String current, String confirmation) async {
    if (current.isEmpty || current.length > 128 || confirmation != 'DELETE') {
      throw const ApiFailure(422, 'Enter your current password and type DELETE.');
    }
    final generation = _sessionGeneration;
    try {
      await _requestBytes('POST', '/auth/delete-account', authenticated: true, expectedStatus: 204,
        data: {'current_password': current, 'confirmation': confirmation});
    } on ApiFailure catch (error) {
      if (error.status == 404 || error.status == 405 || error.status == 503) {
        throw const ApiFailure(503, 'Account deletion is not enabled. Contact the service operator.');
      }
      if (error.status == 409) {
        throw const ApiFailure(409, 'Wait for active scans to finish. Accounts with billing history or administrative access require operator-reviewed closure.');
      }
      if (error.status == 403) {
        throw const ApiFailure(403, 'Current password incorrect or account deletion not permitted.');
      }
      rethrow;
    }
    _requireCurrentSession(generation);
    clearSession();
  }

  Future<void> requestPasswordRecovery(String email) async {
    if (!email.contains('@') || email.length > 254) {
      throw const ApiFailure(422, 'Enter a valid email address.');
    }
    try {
      await _requestBytes('POST', '/auth/password/recovery/start', expectedStatus: 202,
        data: {'email': email.trim()});
    } on ApiFailure catch (error) {
      if (error.status == 404 || error.status == 405 || error.status == 503) {
        throw const ApiFailure(503, 'Password recovery is unavailable. Contact the service operator.');
      }
      rethrow;
    }
  }

  Future<void> finishPasswordRecovery(String email, String code, String replacement) async {
    if (!email.contains('@') || email.length > 254 ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(code) ||
        !validNewPassword(replacement)) {
      throw const ApiFailure(422, 'Enter the recovery code. $passwordHint');
    }
    final generation = _sessionGeneration;
    try {
      await _requestBytes('POST', '/auth/password/recovery/finish', expectedStatus: 204,
        data: {'email': email.trim(), 'code': code, 'new_password': replacement});
    } on ApiFailure catch (error) {
      if (error.status == 400) {
        throw const ApiFailure(400, 'The recovery code is invalid or expired.');
      }
      if (error.status == 404 || error.status == 405 || error.status == 503) {
        throw const ApiFailure(503, 'Password recovery is unavailable. Contact the service operator.');
      }
      rethrow;
    }
    _requireCurrentSession(generation);
    clearSession();
  }

  Future<Json> closureStatus() async {
    try {
      return await _request('GET', '/auth/closure-request', authenticated: true);
    } on ApiFailure catch (error) {
      if (error.status == 404 || error.status == 405 || error.status == 503) {
        throw const ApiFailure(503, 'Account closure requests are not enabled.');
      }
      rethrow;
    }
  }

  Future<Json> changeClosureRequest(String password, String confirmation) async {
    if (password.isEmpty || password.length > 128 ||
        !['REQUEST', 'WITHDRAW'].contains(confirmation)) {
      throw const ApiFailure(422, 'Confirm the closure request with your current password.');
    }
    try {
      return await _request('POST', '/auth/closure-request', authenticated: true,
        data: {'current_password': password, 'confirmation': confirmation});
    } on ApiFailure catch (error) {
      if (error.status == 404 || error.status == 405 || error.status == 503) {
        throw const ApiFailure(503, 'Account closure requests are not enabled.');
      }
      if (error.status == 403) {
        throw const ApiFailure(403, 'Current password incorrect or request not permitted.');
      }
      if (error.status == 409) {
        throw const ApiFailure(409, 'The request status changed. Refresh and retry.');
      }
      rethrow;
    }
  }

  Future<Json> identityStatus() => _request('GET', '/auth/identity', authenticated: true);

  Future<void> startEmailVerification() async {
    await _requestBytes('POST', '/auth/email/start', authenticated: true, expectedStatus: 202, data: {});
  }

  Future<void> finishEmailVerification(String code) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(code)) {
      throw const ApiFailure(422, 'Enter the complete verification code.');
    }
    await _requestBytes('POST', '/auth/email/finish', authenticated: true, expectedStatus: 204, data: {'code': code});
  }

  Future<Json> startMfa(String password) => _request('POST', '/auth/mfa/start',
    authenticated: true, data: {'current_password': password});

  Future<List<String>> confirmMfa(String password, String code) async {
    final generation = _sessionGeneration;
    final result = await _request('POST', '/auth/mfa/confirm', authenticated: true,
      data: {'current_password': password, 'code': code});
    _requireCurrentSession(generation);
    clearSession();
    final codes = result['backup_codes'];
    if (codes is! List || codes.length != 8 || codes.any((item) => item is! String)) {
      throw const ApiFailure(502, 'Authenticator enabled; backup codes could not be displayed. Sign in again.');
    }
    return codes.cast<String>();
  }

  Future<void> disableMfa(String password, String code) async {
    final generation = _sessionGeneration;
    await _requestBytes('POST', '/auth/mfa/disable', authenticated: true, expectedStatus: 204,
      data: {'current_password': password, 'code': code});
    _requireCurrentSession(generation);
    clearSession();
  }

  Future<Json> billingConfiguration() => _request('GET', '/billing/configuration', authenticated: true);
  Future<Json> billingHistory() => _request('GET', '/billing/history', authenticated: true);

  Future<Json> profile() => _request('GET', '/auth/me', authenticated: true);
  Future<Json> overview() => _request('GET', '/assessments/overview', authenticated: true);
  Future<Json> history({int offset = 0, String? kind, String? status}) {
    final query = {'offset': '$offset', 'limit': '25'};
    if (kind != null) {
      query['kind'] = kind;
    }
    if (status != null) {
      query['status'] = status;
    }
    return _request('GET', '/assessments', authenticated: true, query: query);
  }

  static void validateId(String id) {
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(id)) {
      throw const ApiFailure(422, 'Invalid assessment reference.');
    }
  }

  Future<Json> assessment(String id) {
    validateId(id);
    return _request('GET', '/assessments/$id', authenticated: true);
  }

  Future<Uint8List> reportPdf(String id) {
    validateId(id);
    return _requestBytes('GET', '/assessments/$id/pdf', authenticated: true, pdf: true);
  }

  static void validateArchive(String filename, Uint8List bytes) {
    if (bytes.length > maxArchive) {
      throw const ApiFailure(413, 'ZIP archives must be 15 MiB or smaller.');
    }
    if (!filename.toLowerCase().endsWith('.zip') ||
        filename.length > 160 ||
        filename.contains(RegExp(r'[/\\\x00-\x1f]')) ||
        bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4b ||
        bytes[2] != 0x03 || bytes[3] != 0x04) {
      throw const ApiFailure(422, 'Choose a valid, nonempty ZIP archive.');
    }
  }

  Future<Json> submitArchive(String filename, Uint8List bytes) {
    validateArchive(filename, bytes);
    return _request('POST', '/assessments/zip', authenticated: true,
      query: {'filename': filename}, archive: bytes);
  }

  Future<Json> submit({
    required String kind,
    required String url,
    bool authorized = false,
    bool reputation = false,
  }) {
    if (!['github', 'website', 'phishing'].contains(kind)) {
      throw const ApiFailure(422, 'Unsupported assessment type.');
    }
    final target = url.trim();
    if (target.isEmpty || target.length > 2048) {
      throw const ApiFailure(422, 'Enter a valid URL of up to 2,048 characters.');
    }
    if (kind == 'website' && !authorized) {
      throw const ApiFailure(422, 'Confirm that you have permission to test this website.');
    }
    return _request('POST', '/assessments/$kind', authenticated: true, data: {
      'url': target,
      if (kind == 'website') ...{
        'authorized': true,
        'checks': ['transport', 'redirects', 'headers'],
      },
      if (kind == 'phishing') 'reputation': reputation,
    });
  }
}

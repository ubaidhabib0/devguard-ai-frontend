import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Fixed, trusted production API; never include server keys in client builds.
const devguardOrigin = 'https://devguard-ai-backend-ylat.onrender.com';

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
  DevGuardApi({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  String? _token;
  bool get signedIn => _token != null;
  static const maxResponse = 4 * 1024 * 1024;

  void clearSession() => _token = null;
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
  }) async {
    final token = _token;
    if (authenticated && token == null) {
      throw const ApiFailure(401, 'Sign in to continue.');
    }
    final uri = Uri.parse(devguardOrigin).replace(
      path: '/api/v1$path',
      queryParameters: query,
    );
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['Accept'] = 'application/json'
      ..headers['Cache-Control'] = 'no-store';
    if (authenticated) request.headers['Authorization'] = 'Bearer $token';
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(data);
    }
    try {
      final response = await _client.send(request).timeout(
        const Duration(seconds: 90),
      );
      if (response.statusCode == 401 && authenticated && _token == token) {
        clearSession();
      }
      // Never display arbitrary provider error bodies or follow redirects.
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.stream.listen((_) {}).cancel();
        throw ApiFailure(response.statusCode, _message(response.statusCode));
      }
      if (response.statusCode == 204) return {};
      final bytes = <int>[];
      final deadline = Stopwatch()..start();
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > maxResponse ||
            deadline.elapsed > const Duration(seconds: 30)) {
          throw const ApiFailure(502, 'The report response exceeded app limits.');
        }
        bytes.addAll(chunk);
      }
      return object(jsonDecode(utf8.decode(bytes)));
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
    429 => 'A scan allowance, active-job limit, or rate limit was reached.',
    >= 500 => 'DevGuard is temporarily unavailable. Please retry.',
    _ => 'Request unsuccessful (HTTP $status).',
  };

  Future<Json> login(String email, String password) async {
    clearSession();
    final result = await _request('POST', '/auth/login',
      data: {'email': email.trim(), 'password': password},
    );
    final token = string(result, 'access_token');
    if (token.isEmpty || string(result, 'token_type').toLowerCase() != 'bearer') {
      throw const ApiFailure(502, 'Invalid sign-in response.');
    }
    _token = token;
    try {
      return await profile();
    } catch (_) {
      clearSession();
      rethrow;
    }
  }

  Future<void> register(String name, String email, String password) async {
    await _request('POST', '/auth/register', data: {
      'name': name.trim(), 'email': email.trim(), 'password': password,
    });
  }

  Future<Json> profile() => _request('GET', '/auth/me', authenticated: true);
  Future<Json> overview() => _request('GET', '/assessments/overview', authenticated: true);
  Future<Json> history({int offset = 0, String? kind}) {
    final query = {'offset': '$offset', 'limit': '25'};
    if (kind != null) {
      query['kind'] = kind;
    }
    return _request('GET', '/assessments', authenticated: true, query: query);
  }

  Future<Json> assessment(String id) {
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
      throw const ApiFailure(422, 'Invalid assessment reference.');
    }
    return _request('GET', '/assessments/$id', authenticated: true);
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

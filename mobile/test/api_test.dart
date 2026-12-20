import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ubix_devguard_ai/api.dart';

Json profile() => {'id': 'user', 'name': 'Engineer', 'email': 'test@example.org',
  'subscription_tier': 'free', 'scans_used': 2, 'scan_limit': 10};
http.Response jsonResponse(Json data, [int status = 200]) =>
    http.Response(jsonEncode(data), status, headers: {'content-type': 'application/json'});

void main() {
  test('native login uses bearer only; login and profile use the official origin', () async {
    final api = DevGuardApi(client: MockClient((request) async {
      expect(request.url.origin, devguardOrigin);
      expect(request.followRedirects, false);
      if (request.url.path == '/api/v1/auth/login') {
        expect(request.headers.containsKey('Authorization'), false);
        expect(jsonDecode(request.body), {'email': 'test@example.org', 'password': 'fixture-password'});
        return jsonResponse({'access_token': 'synthetic-token', 'token_type': 'bearer'});
      }
      expect(request.url.path, '/api/v1/auth/me');
      expect(request.headers['Authorization'], 'Bearer synthetic-token');
      return jsonResponse(profile());
    }));
    addTearDown(api.dispose);
    final user = await api.login('test@example.org', 'fixture-password');
    expect(user['name'], 'Engineer');
    expect(api.signedIn, true);
    api.clearSession();
    expect(api.signedIn, false);
  });

  test('website consent is mandatory; phishing reputation defaults off', () async {
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      }
      if (request.url.path.endsWith('/me')) return jsonResponse(profile());
      expect(request.url.path, '/api/v1/assessments/phishing');
      expect(jsonDecode(request.body), {'url': 'https://example.org', 'reputation': false});
      return jsonResponse({'id': '00000000-0000-0000-0000-000000000000', 'status': 'pending'}, 202);
    }));
    addTearDown(api.dispose);
    await api.login('test@example.org', 'fixture');
    expect(() => api.submit(kind: 'website', url: 'https://example.org'),
        throwsA(isA<ApiFailure>()));
    final job = await api.submit(kind: 'phishing', url: 'https://example.org');
    expect(job['status'], 'pending');
  });

  test('expired bearer is cleared; server errors are not reflected', () async {
    bool expired = false;
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      }
      return expired ? jsonResponse({'detail': 'private synthetic marker'}, 401) : jsonResponse(profile());
    }));
    addTearDown(api.dispose);
    await api.login('test@example.org', 'fixture');
    expired = true;
    await expectLater(api.profile(), throwsA(isA<ApiFailure>().having((e) => e.message, 'safe detail', isNot(contains('synthetic')))));
    expect(api.signedIn, false);
  });
}

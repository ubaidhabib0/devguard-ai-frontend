import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ubix_devguard_ai/api.dart';

Json profile() => {'id': 'user', 'name': 'Engineer', 'email': 'test@example.org',
  'subscription_tier': 'free', 'scans_used': 2, 'scan_limit': 10};
http.Response jsonResponse(Json data, [int status = 200]) =>
    http.Response(jsonEncode(data), status, headers: {'content-type': 'application/json'});

void main() {
  test('new credentials require all four classes and 6 to 128 characters', () {
    expect(validNewPassword('Ab1!xy'), isTrue);
    expect(validNewPassword('Ab1_${'x' * 124}'), isTrue);
    for (final invalid in ['Ab1!x', 'abcdef1!', 'ABCDEF1!', 'Abcdef!', 'Abcde1 ', 'Ab1_${'x' * 125}']) {
      expect(validNewPassword(invalid), isFalse);
    }
  });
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
  test('ZIP submits only validated raw bytes and correct filename using bearer', () async {
    final data = Uint8List.fromList([0x50, 0x4b, 0x03, 0x04, 0x01]);
    int uploads = 0;
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      }
      if (request.url.path.endsWith('/me')) return jsonResponse(profile());
      uploads++;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/assessments/zip');
      expect(request.url.queryParameters, {'filename': 'source code.zip'});
      expect(request.headers['Authorization'], 'Bearer fixture');
      expect(request.headers['Content-Type'], 'application/zip');
      expect(request.bodyBytes, data);
      return jsonResponse({'status': 'pending'}, 202);
    }));
    addTearDown(api.dispose);
    await api.login('test@example.org', 'fixture');
    expect(() => api.submitArchive('../source.zip', data), throwsA(isA<ApiFailure>()));
    expect(() => api.submitArchive('source.zip', Uint8List(2)), throwsA(isA<ApiFailure>()));
    expect(() => api.submitArchive('source.zip', Uint8List(DevGuardApi.maxArchive + 1)), throwsA(isA<ApiFailure>()));
    expect(uploads, 0);
    expect((await api.submitArchive('source code.zip', data))['status'], 'pending');
    expect(uploads, 1);
  });

  test('report download verifies content type and signature; status filter is sent', () async {
    const id = '12345678-1234-1234-1234-123456789abc';
    var mode = 0;
    final pdf = Uint8List.fromList(ascii.encode('%PDF-1.4\nsynthetic fixture'));
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      }
      if (request.url.path.endsWith('/me')) return jsonResponse(profile());
      expect(request.headers['Authorization'], 'Bearer fixture');
      if (request.url.path.endsWith('/assessments')) {
        expect(request.url.queryParameters, {'offset': '25', 'limit': '25', 'kind': 'zip', 'status': 'completed'});
        return jsonResponse({'items': [], 'has_more': false});
      }
      expect(request.url.path, '/api/v1/assessments/$id/pdf');
      expect(request.headers['Accept'], 'application/pdf');
      expect(request.followRedirects, false);
      return switch (mode) {
        0 => http.Response.bytes(pdf, 200, headers: {'content-type': 'application/pdf'}),
        1 => http.Response('not a pdf', 200, headers: {'content-type': 'application/pdf'}),
        _ => http.Response.bytes(pdf, 200, headers: {'content-type': 'text/html'}),
      };
    }));
    addTearDown(api.dispose);
    await api.login('test@example.org', 'fixture');
    await api.history(offset: 25, kind: 'zip', status: 'completed');
    expect(await api.reportPdf(id), pdf);
    mode = 1;
    await expectLater(api.reportPdf(id), throwsA(isA<ApiFailure>()));
    mode = 2;
    await expectLater(api.reportPdf(id), throwsA(isA<ApiFailure>()));
    expect(() => api.reportPdf('invalid'), throwsA(isA<ApiFailure>()));
  });

  test('billing reads use bearer; native revocation clears only on success', () async {
    int logoutStatus = 404;
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      }
      expect(request.url.origin, devguardOrigin);
      expect(request.headers['Authorization'], 'Bearer fixture');
      expect(request.headers.containsKey('Origin'), false);
      if (request.url.path.endsWith('/me')) return jsonResponse(profile());
      if (request.url.path.endsWith('/billing/configuration')) {
        expect(request.method, 'GET');
        return jsonResponse({'provider': 'safepay', 'mode': 'test'});
      }
      if (request.url.path.endsWith('/billing/history')) {
        expect(request.method, 'GET');
        return jsonResponse({'payments': []});
      }
      expect(request.url.path, '/api/v1/auth/native/logout-all');
      expect(request.method, 'POST');
      return http.Response('', logoutStatus);
    }));
    addTearDown(api.dispose);
    await api.login('test@example.org', 'fixture');
    expect((await api.billingConfiguration())['mode'], 'test');
    expect((await api.billingHistory())['payments'], []);
    await expectLater(api.revokeAllSessions(), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 503)));
    expect(api.signedIn, true);
    logoutStatus = 204;
    await api.revokeAllSessions();
    expect(api.signedIn, false);
  });


  test('password change requires bearer, validates locally and clears session only on success', () async {
    var status = 403;
    var changes = 0;
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      }
      if (request.url.path.endsWith('/me')) return jsonResponse(profile());
      expect(request.url.path, '/api/v1/auth/password');
      expect(request.method, 'POST');
      expect(request.headers['Authorization'], 'Bearer fixture');
      expect(jsonDecode(request.body), {'current_password': 'fixture', 'new_password': 'New-fixture-7!'});
      changes++;
      return http.Response('', status);
    }));
    addTearDown(api.dispose);
    await api.login('test@example.org', 'fixture');
    await expectLater(api.changePassword('fixture', 'short'), throwsA(isA<ApiFailure>()));
    expect(changes, 0);
    await expectLater(api.changePassword('fixture', 'New-fixture-7!'), throwsA(isA<ApiFailure>()));
    expect(api.signedIn, true);
    status = 204;
    await api.changePassword('fixture', 'New-fixture-7!');
    expect(api.signedIn, false);
    expect(changes, 2);
  });

  test('a delayed login or response cannot restore a cleared session', () async {
    final delayedLogin = Completer<http.Response>();
    final delayedProfile = Completer<http.Response>();
    var delayed = true;
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        if (delayed) return delayedLogin.future;
        return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      }
      if (request.url.path.endsWith('/overview')) return delayedProfile.future;
      return jsonResponse(profile());
    }));
    addTearDown(api.dispose);
    final login = api.login('test@example.org', 'fixture');
    api.clearSession();
    delayedLogin.complete(jsonResponse({'access_token': 'old', 'token_type': 'bearer'}));
    await expectLater(login, throwsA(isA<ApiFailure>()));
    expect(api.signedIn, false);
    delayed = false;
    await api.login('test@example.org', 'fixture');
    final overview = api.overview();
    api.clearSession();
    await api.login('test@example.org', 'fixture');
    delayedProfile.complete(jsonResponse({'total': 5}));
    await expectLater(overview, throwsA(isA<ApiFailure>()));
    expect(api.signedIn, true);
  });

  test('staging origin is explicit, HTTPS-only and cannot select production', () {
    expect(ApiTarget.build().origin, devguardOrigin);
    for (final origin in ['', 'http://staging.example.org', devguardOrigin,
      'https://devguard-ai-frontend-seven.vercel.app', 'https://user@staging.example.org',
      'https://staging.example.org/api', 'https://staging.example.org:444',
      'https://staging.example.org?secret=fixture', 'https://staging.example.org#fragment']) {
      expect(() => ApiTarget.build(staging: true, stagingOrigin: origin), throwsArgumentError);
    }
    expect(() => ApiTarget.build(staging: false, stagingOrigin: 'https://staging.example.org'), throwsArgumentError);
    expect(ApiTarget.build(staging: true, stagingOrigin: 'https://staging.example.org/').origin,
      'https://staging.example.org');
  });

  test('staging proof prevents account data from reaching a wrong backend', () async {
    var mode = 'production';
    var credentialRequests = 0;
    final api = DevGuardApi(target: ApiTarget.build(staging: true, stagingOrigin: 'https://staging.example.org'),
      client: MockClient((request) async {
        expect(request.url.origin, 'https://staging.example.org');
        expect(request.followRedirects, false);
        if (request.url.path.endsWith('/environment')) {
          expect(request.headers.containsKey('Authorization'), false);
          expect(request.body, isEmpty);
          if (mode == 'redirect') return http.Response('', 302, headers: {'location': devguardOrigin});
          return jsonResponse({'environment': mode, 'payments_disabled': mode == 'staging'});
        }
        credentialRequests++;
        if (request.url.path.endsWith('/login')) {
          expect(request.body, contains('fixture-password'));
          return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
        }
        return jsonResponse(profile());
      }));
    addTearDown(api.dispose);
    await expectLater(api.login('test@example.org', 'fixture-password'), throwsA(isA<ApiFailure>()));
    expect(credentialRequests, 0);
    mode = 'redirect';
    await expectLater(api.register('Fixture', 'test@example.org', 'Fixture-password-7!'), throwsA(isA<ApiFailure>()));
    expect(credentialRequests, 0);
    mode = 'staging';
    await api.login('test@example.org', 'fixture-password');
    expect(credentialRequests, 2);
    mode = 'production';
    await expectLater(api.overview(), throwsA(isA<ApiFailure>()));
    expect(credentialRequests, 2);
  });

  test('account deletion requires explicit confirmation and only clears session on 204', () async {
    var status = 409;
    var attempts = 0;
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      }
      if (request.url.path.endsWith('/me')) return jsonResponse(profile());
      expect(request.url.path, '/api/v1/auth/delete-account');
      expect(request.method, 'POST');
      expect(request.headers['Authorization'], 'Bearer fixture');
      expect(jsonDecode(request.body), {'current_password': 'fixture', 'confirmation': 'DELETE'});
      attempts++;
      return http.Response('', status);
    }));
    addTearDown(api.dispose);
    await api.login('test@example.org', 'fixture');
    await expectLater(api.deleteAccount('fixture', 'cancel'), throwsA(isA<ApiFailure>()));
    expect(attempts, 0);
    for (final code in [409, 503, 200]) {
      status = code;
      await expectLater(api.deleteAccount('fixture', 'DELETE'), throwsA(isA<ApiFailure>()));
      expect(api.signedIn, true);
    }
    status = 204;
    await api.deleteAccount('fixture', 'DELETE');
    expect(api.signedIn, false);
    expect(attempts, 4);
  });


  test('recovery uses anonymous exact-status requests and sanitizes invalid codes', () async {
    final code = List.filled(43, 'a').join();
    var finishStatus = 400;
    var calls = 0;
    final api = DevGuardApi(client: MockClient((request) async {
      calls++;
      expect(request.method, 'POST');
      expect(request.headers.containsKey('Authorization'), false);
      expect(request.followRedirects, false);
      if (request.url.path.endsWith('/start')) {
        expect(jsonDecode(request.body), {'email': 'fixture@example.org'});
        return jsonResponse({'message': 'If eligible, check email.'}, 202);
      }
      expect(request.url.path, '/api/v1/auth/password/recovery/finish');
      expect(jsonDecode(request.body), {'email': 'fixture@example.org', 'code': code, 'new_password': 'Ab1!xy'});
      return http.Response('sensitive fixture', finishStatus);
    }));
    addTearDown(api.dispose);
    await api.requestPasswordRecovery('fixture@example.org');
    await expectLater(api.finishPasswordRecovery('fixture@example.org', 'bad', 'Ab1!xy'),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 422)));
    expect(calls, 1);
    await expectLater(api.finishPasswordRecovery('fixture@example.org', code, 'Ab1!xy'),
      throwsA(isA<ApiFailure>().having((e) => e.message, 'safe detail', isNot(contains('sensitive')))));
    finishStatus = 204;
    await api.finishPasswordRecovery('fixture@example.org', code, 'Ab1!xy');
    expect(calls, 3);
  });

  test('reviewed closure is authenticated and supports explicit withdrawal', () async {
    final actions = <String>[];
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/login')) return jsonResponse({'access_token': 'fixture', 'token_type': 'bearer'});
      if (request.url.path.endsWith('/me')) return jsonResponse(profile());
      expect(request.url.path, '/api/v1/auth/closure-request');
      expect(request.headers['Authorization'], 'Bearer fixture');
      if (request.method == 'GET') return jsonResponse({'status': 'none'});
      final data = jsonDecode(request.body) as Map<String, dynamic>;
      expect(data['current_password'], 'fixture');
      actions.add(data['confirmation'] as String);
      return jsonResponse({'status': data['confirmation'] == 'REQUEST' ? 'pending' : 'withdrawn'});
    }));
    addTearDown(api.dispose);
    await api.login('fixture@example.org', 'fixture');
    expect((await api.closureStatus())['status'], 'none');
    await expectLater(api.changeClosureRequest('fixture', 'DELETE'), throwsA(isA<ApiFailure>()));
    expect(actions, isEmpty);
    expect((await api.changeClosureRequest('fixture', 'REQUEST'))['status'], 'pending');
    expect((await api.changeClosureRequest('fixture', 'WITHDRAW'))['status'], 'withdrawn');
    expect(actions, ['REQUEST', 'WITHDRAW']);
    expect(api.signedIn, true);
  });
  test('MFA challenge is not a session; enrollment and disabling clear the bearer', () async {
    var first = true;
    final codes = List.generate(8,(i) => 'fixture-code-$i');
    final api = DevGuardApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/auth/login')) {
        expect(request.headers.containsKey('Authorization'),false);
        if (first) {
          first = false;
          expect(jsonDecode(request.body),{'email':'fixture@example.org','password':'fixture'});
          return jsonResponse({'detail':'fixture challenge'},428);
        }
        expect(jsonDecode(request.body),{'email':'fixture@example.org','password':'fixture','mfa_code':'123456'});
        return jsonResponse({'access_token':'fixture','token_type':'bearer'});
      }
      expect(request.headers['Authorization'],'Bearer fixture');
      if (request.url.path.endsWith('/me')) return jsonResponse(profile());
      if (request.url.path.endsWith('/identity')) return jsonResponse({'mfa_enabled':false});
      if (request.url.path.endsWith('/email/start')) return jsonResponse({'status':'accepted'},202);
      if (request.url.path.endsWith('/email/finish')) return http.Response('',204);
      if (request.url.path.endsWith('/mfa/start')) return jsonResponse({'secret':'fixture-secret'});
      if (request.url.path.endsWith('/mfa/confirm')) {
        expect(jsonDecode(request.body),{'current_password':'fixture','code':'123456'});
        return jsonResponse({'backup_codes':codes});
      }
      expect(request.url.path.endsWith('/mfa/disable'),true);
      return http.Response('',204);
    }));
    addTearDown(api.dispose);
    await expectLater(api.login('fixture@example.org','fixture'),throwsA(isA<ApiFailure>().having((e)=>e.status,'status',428)));
    expect(api.signedIn,false);
    await api.login('fixture@example.org','fixture',mfaCode:'123456');
    expect((await api.identityStatus())['mfa_enabled'],false);
    await api.startEmailVerification();
    await api.finishEmailVerification(List.filled(43,'a').join());
    expect((await api.startMfa('fixture'))['secret'],'fixture-secret');
    expect(await api.confirmMfa('fixture','123456'),codes);
    expect(api.signedIn,false);
    await api.login('fixture@example.org','fixture',mfaCode:'123456');
    await api.disableMfa('fixture','123456');
    expect(api.signedIn,false);
  });

}

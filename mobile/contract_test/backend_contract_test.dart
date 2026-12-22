// Run explicitly via scripts/local_api_smoke.py --flutter. This is not a
// mock response test: the shared app transport talks to a real disposable API.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ubix_devguard_ai/api.dart';

class LoopbackClient extends http.BaseClient {
  LoopbackClient(this.port);
  final int port;
  final http.Client inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.origin != devguardOrigin) {
      throw StateError('Unexpected API origin');
    }
    // Only this test adapter rewrites the trusted client origin. Normal
    // DevGuardApi builds retain their HTTPS origin; staging is build-time only.
    final outgoing = http.Request(request.method, Uri(
      scheme: 'http', host: '127.0.0.1', port: port,
      path: request.url.path, queryParameters: request.url.hasQuery ? request.url.queryParameters : null,
    ))
      ..bodyBytes = await request.finalize().toBytes()
      ..headers.addAll(request.headers)
      ..followRedirects = false;
    return inner.send(outgoing);
  }

  @override
  void close() => inner.close();
}

Future<Json> completed(DevGuardApi api, String id) async {
  for (var attempt = 0; attempt < 45; attempt++) {
    final item = await api.assessment(id);
    final status = string(item, 'status');
    if (status == 'completed') return item;
    if (status == 'failed') fail('The synthetic assessment failed.');
    await Future<void>.delayed(const Duration(milliseconds: 600));
  }
  throw StateError('The synthetic assessment did not complete.');
}

void main() {
  test('real backend contract: native accounts, ZIP/PDF, reports, privacy, billing and revocation', () async {
    final port = int.parse(Platform.environment['DEVGUARD_CONTRACT_PORT']!);
    final archive = File(Platform.environment['DEVGUARD_CONTRACT_ARCHIVE']!);
    final owner = DevGuardApi(client: LoopbackClient(port));
    final other = DevGuardApi(client: LoopbackClient(port));
    addTearDown(owner.dispose);
    addTearDown(other.dispose);
    final suffix = DateTime.now().microsecondsSinceEpoch;
    final email = 'dart-owner-$suffix@example.org';
    const password = 'synthetic-contract-password-only';
    const replacement = 'synthetic-replacement-password-only';
    await owner.register('Contract owner', email, password);
    await other.register('Contract other', 'dart-other-$suffix@example.org', password);
    expect((await owner.login(email, password))['email'], email);
    await other.login('dart-other-$suffix@example.org', password);
    final config = await owner.billingConfiguration();
    expect(config['provider'], 'unconfigured');
    expect(config['checkout_enabled'], false);
    expect((await owner.billingHistory())['payments'], isEmpty);
    final zip = await owner.submitArchive('fixture.zip', await archive.readAsBytes());
    final id = string(zip, 'id');
    final item = await completed(owner, id);
    expect(object(item['results'])['languages'], {'Python': 1});
    final pdf = await owner.reportPdf(id);
    expect(pdf.take(5), [37, 80, 68, 70, 45]);
    expect((await owner.history(kind: 'zip', status: 'completed'))['items'], hasLength(1));
    await expectLater(other.assessment(id), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 404)));
    await expectLater(other.reportPdf(id), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 404)));
    expect((await other.overview())['total'], 0);
    final phishing = await owner.submit(kind: 'phishing', url: 'https://example.org/private?synthetic=fixture');
    final threat = await completed(owner, string(phishing, 'id'));
    expect(threat['source_reference'], 'https://example.org');
    expect(object(object(threat['results'])['reputation'])['status'], 'skipped');
    await owner.changePassword(password, replacement);
    expect(owner.signedIn, false);
    await expectLater(owner.login(email, password), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)));
    await owner.login(email, replacement);
    await owner.revokeAllSessions();
    expect(owner.signedIn, false);
    expect(await other.profile(), isNotEmpty);
    await owner.login(email, replacement);
    expect((await owner.closureStatus())['status'], 'none');
    expect((await owner.changeClosureRequest(replacement, 'REQUEST'))['status'], 'pending');
    expect((await owner.changeClosureRequest(replacement, 'WITHDRAW'))['status'], 'withdrawn');
    expect((await other.closureStatus())['status'], 'none');
    await expectLater(owner.requestPasswordRecovery(email), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 503)));
    await owner.deleteAccount(replacement, 'DELETE');
    expect(owner.signedIn, false);
    await expectLater(owner.login(email, replacement), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)));
    expect(await other.profile(), isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 2)));
  test('real MFA login challenge, backup code and disable revocation', () async {
    final port = int.parse(Platform.environment['DEVGUARD_CONTRACT_PORT']!);
    final api = DevGuardApi(client: LoopbackClient(port));
    addTearDown(api.dispose);
    final email = Platform.environment['DEVGUARD_CONTRACT_MFA_EMAIL']!;
    final password = Platform.environment['DEVGUARD_CONTRACT_MFA_PASSWORD']!;
    final backup = Platform.environment['DEVGUARD_CONTRACT_MFA_CODE']!;
    final disable = Platform.environment['DEVGUARD_CONTRACT_MFA_DISABLE']!;
    await expectLater(api.login(email, password), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 428)));
    expect(api.signedIn, false);
    await api.login(email, password, mfaCode: backup);
    expect((await api.identityStatus())['mfa_enabled'], true);
    expect((await api.identityStatus())['backup_codes_remaining'], 6);
    await api.disableMfa(password, disable);
    expect(api.signedIn, false);
    await api.login(email, password);
    expect((await api.identityStatus())['mfa_enabled'], false);
    await expectLater(api.startEmailVerification(), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 503)));
  }, timeout: const Timeout(Duration(minutes: 2)));

}

// Live HTTPS acceptance: only the explicitly provisioned Render staging service.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ubix_devguard_ai/api.dart';

String randomHex() => List.generate(24, (_) => Random.secure().nextInt(256)
    .toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('real Render staging Flutter client: accounts, ZIP, Shield, PDF, history and revocation', () async {
    final target = ApiTarget.build(staging: true,
      stagingOrigin: 'https://devguard-ai-staging.onrender.com');
    final api = DevGuardApi(target: target);
    final second = DevGuardApi(target: target);
    addTearDown(api.dispose);
    addTearDown(second.dispose);
    final email = 'flutter-stage-${randomHex()}@example.org';
    final otherEmail = 'flutter-stage-${randomHex()}@example.org';
    final password = 'Az7!${randomHex()}';
    var registered = false;
    var otherRegistered = false;
    try {
      await api.register('Synthetic Flutter acceptance', email, password);
      registered = true;
      await second.register('Synthetic Flutter isolation', otherEmail, password);
      otherRegistered = true;
      expect((await api.login(email, password))['email'], email);
      await second.login(otherEmail, password);
      final config = await api.billingConfiguration();
      expect(config['provider'], 'unconfigured');
      expect(config['checkout_enabled'], false);
      expect((await api.billingHistory())['payments'], isEmpty);
      final zip = await api.submitArchive('fixture.zip', base64Decode('UEsDBBQAAAAAAEEAmF2pVj1ELAAAACwAAAAHAAAAbWFpbi5weWRlZiBncmVldCgpOgogICAgcmV0dXJuICJzeW50aGV0aWMgZml4dHVyZSIKUEsBAhQDFAAAAAAAQQCYXalWPUQsAAAALAAAAAcAAAAAAAAAAAAAAIABAAAAAG1haW4ucHlQSwUGAAAAAAEAAQA1AAAAUQAAAAAA'));
      final id = string(zip, 'id');
      var done = false;
      for (var attempt = 0; attempt < 60; attempt++) {
        final item = await api.assessment(id);
        if (item['status'] == 'failed') fail('Synthetic ZIP assessment failed.');
        if (item['status'] == 'completed') {
          expect(item['results'], isNotEmpty);
          done = true;
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      expect(done, true);
      expect((await api.reportPdf(id)).take(5), [37, 80, 68, 70, 45]);
      expect((await api.history(kind: 'zip', status: 'completed'))['items'], hasLength(1));
      await expectLater(second.reportPdf(id), throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 404)));
      final scan = await api.submit(
        kind: 'phishing',
        url: 'https://example.invalid/flutter-private-path?ref=flutter-private-query',
        reputation: false,
      );
      final scanId = string(scan, 'id');
      var shieldVerified = false;
      for (var attempt = 0; attempt < 60; attempt++) {
        final item = await api.assessment(scanId);
        if (item['status'] == 'failed') fail('Shield staging assessment failed.');
        if (item['status'] == 'completed') {
          final report = object(item['results']);
          expect(report['engine'], 'Shield phishing rules v1');
          expect(report['contract_version'], 1);
          expect(report['origin'], 'https://example.invalid');
          expect(object(report['reputation'])['status'], 'skipped');
          expect(jsonEncode(item).contains('flutter-private-'), isFalse);
          shieldVerified = true;
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      expect(shieldVerified, isTrue);
      expect((await api.reportPdf(scanId)).take(5), [37, 80, 68, 70, 45]);
      await expectLater(second.reportPdf(scanId),
          throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 404)));
      expect((await second.overview())['total'], 0);
      expect((await api.identityStatus())['mfa_enrollment_available'], true);
      expect((await api.changeClosureRequest(password, 'REQUEST'))['status'], 'pending');
      expect((await api.changeClosureRequest(password, 'WITHDRAW'))['status'], 'withdrawn');
      await api.revokeAllSessions();
      expect(api.signedIn, false);
      expect((await second.profile())['email'], otherEmail);
      await api.login(email, password);
    } finally {
      // Only delete accounts created by this test. Wait for any accepted job.
      if (registered) {
        if (!api.signedIn) await api.login(email, password);
        for (var attempt = 0; attempt < 60; attempt++) {
          final overview = await api.overview();
          if (overview['pending'] == 0 && overview['processing'] == 0) break;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        await api.deleteAccount(password, 'DELETE');
        expect(api.signedIn, false);
      }
      if (otherRegistered) {
        if (!second.signedIn) await second.login(otherEmail, password);
        await second.deleteAccount(password, 'DELETE');
        expect(second.signedIn, false);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}

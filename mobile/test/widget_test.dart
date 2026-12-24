import 'dart:typed_data';

// The pinned Flutter SDK still supports the Material compatibility entrypoint.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ubix_devguard_ai/api.dart';
import 'package:ubix_devguard_ai/main.dart';
import 'package:ubix_devguard_ai/files.dart';

/// Use deterministic UI state; the real mock HTTP transport is tested separately
/// in api_test.dart, outside Flutter's simulated widget clock.
class FixtureApi extends DevGuardApi {
  bool active = false;
  bool requireFactor = false;
  bool verifiedEmail = false;
  String? receivedFactor;
  int verificationRequests = 0;
  final List<List<String>> mfaConfirms = [];

  @override
  Future<Json> identityStatus() async => {'email_verified': verifiedEmail,
    'email_verification_available': true, 'mfa_enabled': false,
    'mfa_enrollment_available': true, 'backup_codes_remaining': 0};

  @override
  Future<void> startEmailVerification() async { verificationRequests++; }

  @override
  Future<void> finishEmailVerification(String code) async { verifiedEmail = code.length == 43; }

  @override
  Future<Json> startMfa(String password) async => {'secret':'FIXTURESETUPKEY'};

  @override
  Future<List<String>> confirmMfa(String password, String code) async {
    mfaConfirms.add([password,code]);
    clearSession();
    return List.generate(8,(i) => 'fixture-backup-$i');
  }

  String? requestedStatus;
  int uploads = 0;
  String closure = 'none';
  final List<List<String>> closureChanges = [];
  final List<String> recoveryRequests = [];
  final List<List<String>> recoveryFinishes = [];

  @override
  Future<Json> closureStatus() async => {'status': closure};

  @override
  Future<Json> changeClosureRequest(String password, String confirmation) async {
    closureChanges.add([password, confirmation]);
    closure = confirmation == 'REQUEST' ? 'pending' : 'withdrawn';
    return {'status': closure};
  }

  @override
  Future<void> requestPasswordRecovery(String email) async {
    recoveryRequests.add(email);
  }

  @override
  Future<void> finishPasswordRecovery(String email, String code, String replacement) async {
    recoveryFinishes.add([email, code, replacement]);
    clearSession();
  }

  int revocations = 0;
  final List<List<String>> deletions = [];
  final List<List<String>> passwordChanges = [];
  final List<String> pdfRequests = [];
  String? loginEmail;
  String? loginPassword;
  String? uploadedFilename;
  Uint8List? uploadedBytes;
  static const reportId = '12345678-1234-1234-1234-123456789abc';

  @override
  bool get signedIn => active;

  @override
  void clearSession() => active = false;

  @override
  Future<Json> login(String email, String password, {String? mfaCode}) async {
    loginEmail = email;
    loginPassword = password;
    receivedFactor = mfaCode;
    if (requireFactor && mfaCode == null) throw const ApiFailure(428, 'Enter your authenticator or unused backup code.');
    active = true;
    return profile();
  }

  @override
  Future<Json> profile() async => {
    'name': 'Engineer', 'email': 'fixture@example.org',
    'subscription_tier': 'free', 'scans_used': 1, 'scan_limit': 10,
  };

  @override
  Future<Json> overview() async => {
    'total': 1, 'completed': 1, 'pending': 0, 'processing': 0,
    'failed': 0, 'recent': [],
  };

  @override
  Future<Json> billingConfiguration() async => {'provider': 'safepay', 'provider_name': 'Safepay',
    'mode': 'test', 'billing_enabled': true};

  @override
  Future<Json> billingHistory() async => {'payments': [
    {'paid_at': '2026-12-01T00:00:00Z', 'currency': 'usd', 'unit_amount': 499},
  ]};

  @override
  Future<void> revokeAllSessions() async {
    revocations++;
    clearSession();
  }

  @override
  Future<void> changePassword(String current, String replacement) async {
    passwordChanges.add([current, replacement]);
    clearSession();
  }

  @override
  Future<void> deleteAccount(String current, String confirmation) async {
    deletions.add([current, confirmation]);
    clearSession();
  }

  @override
  Future<Json> history({int offset = 0, String? kind, String? status}) async {
    requestedStatus = status;
    return {'items': [{
      'id': reportId, 'status': 'completed', 'source_type': 'zip',
      'project_name': 'Fixture project', 'progress': 100,
    }], 'has_more': false};
  }

  @override
  Future<Json> assessment(String id) async => {
    'id': reportId, 'status': 'completed', 'source_type': 'zip',
    'project_name': 'Fixture project', 'progress': 100,
    'results': {'score': 80, 'findings': []},
  };

  @override
  Future<Uint8List> reportPdf(String id) async {
    // Record inputs here, assert them in the test body. App error handlers
    // intentionally catch callback exceptions, including matcher failures.
    pdfRequests.add(id);
    return Uint8List.fromList([37, 80, 68, 70, 45]);
  }

  @override
  Future<Json> submitArchive(String filename, Uint8List bytes) async {
    uploadedFilename = filename;
    uploadedBytes = Uint8List.fromList(bytes);
    uploads++;
    return assessment(reportId);
  }
}

class FixtureFiles extends NativeFiles {
  final List<String> savedIds = [];
  final List<Uint8List> savedBytes = [];
  int get saves => savedIds.length;
  @override
  Future<PickedArchive?> pickArchive() async =>
    PickedArchive('fixture.zip', Uint8List.fromList([0x50, 0x4b, 0x03, 0x04, 0x01]));

  @override
  Future<bool> saveReport(String id, Uint8List bytes) async {
    savedIds.add(id);
    savedBytes.add(Uint8List.fromList(bytes));
    return true;
  }
}

Future<void> finishFrames(WidgetTester tester) async {
  // Bounded layout/animation frames rather than waiting forever for a spinner
  // or the editable text cursor. Assertions still require the actual UI state.
  for (int i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  for (final size in [const Size(320, 640), const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('responsive authentication and dashboard at ${size.width}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = FixtureApi();
      final files = FixtureFiles();
      await tester.pumpWidget(DevGuardApp(api: api, files: files));
      expect(find.text('Welcome back'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(const Key('email')), 'fixture@example.org');
      await tester.enterText(find.byKey(const Key('password')), 'synthetic-password');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await finishFrames(tester);
      expect(find.text('Security workspace'), findsOneWidget);
      expect(api.signedIn, true);
      expect(api.loginEmail, 'fixture@example.org');
      expect(api.loginPassword, 'synthetic-password');
      expect(find.byType(LinearProgressIndicator), findsOneWidget); // quota only, request finished
      expect(tester.takeException(), isNull);
      final breakdown = find.byKey(const Key('breakdown-completed'));
      await tester.ensureVisible(breakdown);
      await tester.tap(breakdown);
      await finishFrames(tester);
      expect(api.requestedStatus, 'completed');
      final fixture = find.text('Fixture project');
      await tester.ensureVisible(fixture);
      await tester.tap(fixture);
      await finishFrames(tester);
      final export = find.byKey(const Key('export-pdf'));
      await tester.ensureVisible(export);
      await tester.tap(export);
      await finishFrames(tester);
      expect(api.pdfRequests, [FixtureApi.reportId]);
      expect(files.savedIds, [FixtureApi.reportId]);
      expect(files.savedBytes.single, [37, 80, 68, 70, 45]);
      expect(find.text('PDF report saved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Return to the overview and exercise the website and ZIP consent gates.
      await tester.tap(size.width >= 900 ? find.widgetWithText(ListTile, 'Overview') : find.widgetWithText(NavigationDestination, 'Overview'));
      await finishFrames(tester);
      final button = find.byKey(const Key('new-assessment'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await finishFrames(tester);
      expect(find.byKey(const Key('target')), findsOneWidget);
      await tester.ensureVisible(find.text('Website'));
      await tester.tap(find.text('Website'));
      await finishFrames(tester);
      final start = tester.widget<FilledButton>(find.byKey(const Key('start-assessment')));
      expect(start.onPressed, isNull);
      await tester.ensureVisible(find.text('Project ZIP'));
      await tester.tap(find.text('Project ZIP'));
      await finishFrames(tester);
      final chooser = find.byKey(const Key('choose-archive'));
      await tester.ensureVisible(chooser);
      await tester.tap(chooser);
      await finishFrames(tester);
      expect(find.text('fixture.zip'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('start-assessment'))).onPressed, isNull);
      final consent = find.byKey(const Key('archive-consent'));
      await tester.ensureVisible(consent);
      await tester.tap(consent);
      await finishFrames(tester);
      final zipStart = find.byKey(const Key('start-assessment'));
      await tester.ensureVisible(zipStart);
      await tester.tap(zipStart);
      await finishFrames(tester);
      expect(api.uploads, 1);
      expect(api.uploadedFilename, 'fixture.zip');
      expect(api.uploadedBytes, [0x50, 0x4b, 0x03, 0x04, 0x01]);
      // Regression: export immediately from the completed ZIP submission,
      // not only from a historical report opened via the overview.
      final newExport = find.byKey(const Key('export-pdf'));
      expect(newExport, findsOneWidget);
      await tester.ensureVisible(newExport);
      await tester.pump();
      await tester.tap(newExport);
      await finishFrames(tester);
      expect(api.pdfRequests, [FixtureApi.reportId, FixtureApi.reportId]);
      expect(files.savedIds, [FixtureApi.reportId, FixtureApi.reportId]);
      expect(files.savedBytes.last, [37, 80, 68, 70, 45]);
      expect(find.text('PDF report saved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(size.width >= 900 ? find.widgetWithText(ListTile, 'Account') : find.widgetWithText(NavigationDestination, 'Account'));
      await finishFrames(tester);
      expect(find.text('Sandbox payments only — no live charges.'), findsOneWidget);
      expect(find.text('USD 4.99'), findsOneWidget);
      expect(find.text('Open billing workspace'), findsNothing);
      final revoke = find.byKey(const Key('revoke-all'));
      await tester.ensureVisible(revoke);
      await tester.tap(revoke);
      await finishFrames(tester);
      await tester.tap(find.text('Cancel'));
      await finishFrames(tester);
      expect(api.revocations, 0);
      await tester.ensureVisible(revoke);
      await tester.tap(revoke);
      await finishFrames(tester);
      await tester.tap(find.byKey(const Key('confirm-revoke')));
      await finishFrames(tester);
      expect(api.revocations, 1);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('password change confirms and validates before revoking the session', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FixtureApi();
    await tester.pumpWidget(DevGuardApp(api: api, files: FixtureFiles()));
    await tester.enterText(find.byKey(const Key('email')), 'fixture@example.org');
    await tester.enterText(find.byKey(const Key('password')), 'synthetic-password');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await finishFrames(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Account'));
    await finishFrames(tester);
    final change = find.byKey(const Key('change-password'));
    await tester.ensureVisible(change);
    await tester.tap(change);
    await finishFrames(tester);
    await tester.tap(find.text('Cancel'));
    await finishFrames(tester);
    expect(api.passwordChanges, isEmpty);
    await tester.ensureVisible(change);
    await tester.tap(change);
    await finishFrames(tester);
    final submit = find.byKey(const Key('submit-password-change'));
    await tester.tap(submit);
    await finishFrames(tester);
    expect(api.passwordChanges, isEmpty);
    for (final item in [
      ('current-password', 'synthetic-password'),
      ('new-password', 'replacement-password'),
      ('confirm-password', 'replacement-password'),
    ]) {
      final field = find.byKey(Key(item.$1));
      await tester.ensureVisible(field);
      await tester.enterText(field, item.$2);
    }
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await finishFrames(tester);
    expect(api.passwordChanges, [['synthetic-password', 'replacement-password']]);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('account deletion requires password and typed confirmation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FixtureApi();
    await tester.pumpWidget(DevGuardApp(api: api, files: FixtureFiles()));
    await tester.enterText(find.byKey(const Key('email')), 'fixture@example.org');
    await tester.enterText(find.byKey(const Key('password')), 'synthetic-password');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await finishFrames(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Account'));
    await finishFrames(tester);
    final delete = find.byKey(const Key('delete-account'));
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await finishFrames(tester);
    final submit = find.byKey(const Key('submit-account-deletion'));
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.tap(find.text('Cancel'));
    await finishFrames(tester);
    expect(api.deletions, isEmpty);
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await finishFrames(tester);
    await tester.ensureVisible(find.byKey(const Key('delete-password')));
    await tester.enterText(find.byKey(const Key('delete-password')), 'synthetic-password');
    await tester.ensureVisible(find.byKey(const Key('delete-confirmation')));
    await tester.enterText(find.byKey(const Key('delete-confirmation')), 'DELETE');
    await finishFrames(tester);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await finishFrames(tester);
    expect(api.deletions, [['synthetic-password', 'DELETE']]);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('password recovery requests a code and validates matching replacement', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FixtureApi();
    await tester.pumpWidget(DevGuardApp(api: api, files: FixtureFiles()));
    await tester.enterText(find.byKey(const Key('email')), 'fixture@example.org');
    final forgot = find.byKey(const Key('forgot-password'));
    await tester.ensureVisible(forgot);
    await tester.tap(forgot);
    await finishFrames(tester);
    final submit = find.byKey(const Key('submit-recovery'));
    await tester.tap(submit);
    await finishFrames(tester);
    expect(api.recoveryRequests, ['fixture@example.org']);
    await tester.tap(submit);
    await finishFrames(tester);
    expect(api.recoveryFinishes, isEmpty);
    final code = List.filled(43, 'a').join();
    for (final field in [
      ('recovery-code', code),
      ('recovery-password', 'replacement-password'),
      ('recovery-confirmation', 'replacement-password'),
    ]) {
      final finder = find.byKey(Key(field.$1));
      await tester.ensureVisible(finder);
      await tester.enterText(finder, field.$2);
    }
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await finishFrames(tester);
    expect(api.recoveryFinishes, [['fixture@example.org', code, 'replacement-password']]);
    expect(find.text('Password reset. Sign in with your new password.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reviewed closure requires confirmation and supports withdrawal', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FixtureApi();
    await tester.pumpWidget(DevGuardApp(api: api, files: FixtureFiles()));
    await tester.enterText(find.byKey(const Key('email')), 'fixture@example.org');
    await tester.enterText(find.byKey(const Key('password')), 'synthetic-password');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await finishFrames(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Account'));
    await finishFrames(tester);
    for (final step in [('request-closure', 'REQUEST'), ('withdraw-closure', 'WITHDRAW')]) {
      final action = find.byKey(Key(step.$1));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await finishFrames(tester);
      final submit = find.byKey(const Key('submit-closure'));
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      for (final field in [('closure-password', 'synthetic-password'), ('closure-confirmation', step.$2)]) {
        final finder = find.byKey(Key(field.$1));
        await tester.ensureVisible(finder);
        await tester.enterText(finder, field.$2);
      }
      await finishFrames(tester);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await finishFrames(tester);
    }
    expect(api.closureChanges, [['synthetic-password', 'REQUEST'], ['synthetic-password', 'WITHDRAW']]);
    expect(api.signedIn, true);
    expect(find.text('Request withdrawn.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('staging mode is clearly labelled on the login page', (tester) async {
    final api = DevGuardApi(target: ApiTarget.build(staging: true, stagingOrigin: 'https://staging.example.org'));
    await tester.pumpWidget(DevGuardApp(api: api, files: FixtureFiles()));
    expect(find.byKey(const Key('staging-banner')), findsOneWidget);
    expect(find.text('STAGING — synthetic data only • Payments disabled'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('MFA challenge and identity enrollment show backup codes after revocation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FixtureApi()..requireFactor = true;
    await tester.pumpWidget(DevGuardApp(api: api, files: FixtureFiles()));
    await tester.enterText(find.byKey(const Key('email')), 'fixture@example.org');
    await tester.enterText(find.byKey(const Key('password')), 'synthetic-password');
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await finishFrames(tester);
    expect(api.signedIn,false);
    final factor = find.byKey(const Key('login-mfa-code'));
    await tester.ensureVisible(factor);
    await tester.enterText(factor,'123456');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await finishFrames(tester);
    expect(api.receivedFactor,'123456');
    expect(api.signedIn,true);
    await tester.tap(find.widgetWithText(NavigationDestination,'Account'));
    await finishFrames(tester);
    final identity = find.byKey(const Key('identity-security'));
    await tester.ensureVisible(identity);
    await tester.tap(identity);
    await finishFrames(tester);
    final send = find.byKey(const Key('send-verification'));
    await tester.ensureVisible(send);
    await tester.tap(send);
    await finishFrames(tester);
    expect(api.verificationRequests,1);
    final emailCode = find.byKey(const Key('email-verification-code'));
    await tester.ensureVisible(emailCode);
    await tester.enterText(emailCode,List.filled(43,'a').join());
    final verify = find.byKey(const Key('verify-email'));
    await tester.ensureVisible(verify);
    await tester.tap(verify);
    await finishFrames(tester);
    expect(api.verifiedEmail,true);
    final password = find.byKey(const Key('mfa-password'));
    await tester.ensureVisible(password);
    await tester.enterText(password,'synthetic-password');
    final start = find.byKey(const Key('start-mfa'));
    await tester.ensureVisible(start);
    await tester.tap(start);
    await finishFrames(tester);
    expect(find.byKey(const Key('mfa-secret')),findsOneWidget);
    final otp = find.byKey(const Key('mfa-factor'));
    await tester.ensureVisible(otp);
    await tester.enterText(otp,'123456');
    final confirm = find.byKey(const Key('confirm-mfa'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await finishFrames(tester);
    expect(api.mfaConfirms,[['synthetic-password','123456']]);
    expect(find.byKey(const Key('mfa-backup-codes')),findsOneWidget);
    await tester.tap(find.byKey(const Key('close-identity')));
    await finishFrames(tester);
    expect(find.text('Welcome back'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

}

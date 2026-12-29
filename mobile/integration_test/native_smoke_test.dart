// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ubix_devguard_ai/main.dart';

import '../test/widget_test.dart' show FixtureApi, FixtureFiles;

// Live integration pumps wait on the host display. Start the transition,
// allow Material route animations to finish, then render disposal callbacks.
// A fixed frame budget also works with a blinking cursor or progress indicator.
Future<void> finishFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 550));
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  testWidgets('Native executable renders and executes fixture-backed workflows', (tester) async {
    final api = FixtureApi();
    final files = FixtureFiles();
    debugPrint('Native smoke: Mount app');
    await tester.pumpWidget(DevGuardApp(api: api, files: files));
    await finishFrames(tester);
    expect(find.text('Welcome back'), findsOneWidget);

    // Native runners have shown inconsistent synthesized input delivery.
    // Confirm actual rendered widget callbacks work in the native executable.
    // The separate widget suite exercises taps, typing and consent; physical
    // keyboard/touch/file-dialog tests remain release gates.
    Future<void>? pendingDialogAction;
    Future<void> button(Finder finder, {bool waitForAction = true}) async {
      await tester.ensureVisible(finder);
      await finishFrames(tester);
      final widget = tester.widget<ButtonStyleButton>(finder);
      final action = widget.onPressed;
      expect(action, isNotNull);
      // Await the actual async tear-off when possible, instead of assuming
      // that animation pumps will drain all the native runner's microtasks.
      if (action is Future<void> Function()) {
        final completion = action();
        if (waitForAction) {
          await completion.timeout(const Duration(seconds: 10));
        } else {
          pendingDialogAction = completion;
        }
      } else {
        action!();
      }
      await finishFrames(tester);
    }

    debugPrint('Native smoke: Sign in');
    final email = tester.widget<TextField>(find.byKey(const Key('email'))).controller!;
    final password = tester.widget<TextField>(find.byKey(const Key('password'))).controller!;
    email.text = 'fixture@example.org';
    password.text = 'synthetic-password';
    await finishFrames(tester);
    expect(email.text, 'fixture@example.org');
    expect(password.text, 'synthetic-password');
    await button(find.widgetWithText(FilledButton, 'Sign in'));
    expect(api.signedIn, true);
    expect(api.loginEmail, 'fixture@example.org');
    expect(api.loginPassword, 'synthetic-password');
    expect(find.text('Security workspace'), findsOneWidget);

    debugPrint('Native smoke: ZIP assessment and consent');
    await button(find.byKey(const Key('new-assessment')));
    final zipTitle = find.text('Project ZIP');
    await tester.ensureVisible(zipTitle);
    await finishFrames(tester);
    final zipCard = tester.widget<InkWell>(find.ancestor(of: zipTitle, matching: find.byType(InkWell)).first);
    expect(zipCard.onTap, isNotNull);
    zipCard.onTap!();
    await finishFrames(tester);
    await button(find.byKey(const Key('choose-archive')));
    expect(find.text('fixture.zip'), findsOneWidget);
    final start = find.byKey(const Key('start-assessment'));
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    final consent = tester.widget<CheckboxListTile>(find.byKey(const Key('archive-consent')));
    expect(consent.onChanged, isNotNull);
    consent.onChanged!(true);
    await finishFrames(tester);
    await button(start);
    expect(api.uploads, 1);
    expect(api.uploadedFilename, 'fixture.zip');
    expect(api.uploadedBytes, [0x50, 0x4b, 0x03, 0x04, 0x01]);
    debugPrint('Native smoke: PDF export');
    await button(find.byKey(const Key('export-pdf')));
    expect(api.pdfRequests, [FixtureApi.reportId], reason: 'PDF endpoint receives the submitted report ID.');
    expect(files.savedIds, [FixtureApi.reportId], reason: 'Native file adapter receives the completed report ID.');
    expect(files.savedBytes.single, [37, 80, 68, 70, 45], reason: 'PDF bytes reach the file adapter unchanged.');
    expect(find.text('PDF report saved.'), findsOneWidget);

    debugPrint('Native smoke: Account and verification');
    if (find.byType(NavigationBar).evaluate().isNotEmpty) {
      final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(nav.onDestinationSelected, isNotNull);
      nav.onDestinationSelected!(3);
    } else {
      final nav = tester.widget<ListTile>(find.widgetWithText(ListTile, 'Account'));
      expect(nav.onTap, isNotNull);
      nav.onTap!();
    }
    await finishFrames(tester);
    expect(find.text('Sandbox payments only — no live charges.'), findsOneWidget);
    await button(find.byKey(const Key('identity-security')), waitForAction: false);
    await button(find.byKey(const Key('send-verification')));
    expect(api.verificationRequests, 1);
    tester.widget<TextField>(find.byKey(const Key('email-verification-code'))).controller!.text = List.filled(43,'a').join();
    await finishFrames(tester);
    await button(find.byKey(const Key('verify-email')));
    expect(api.verifiedEmail, true);
    await button(find.byKey(const Key('close-identity')));
    final identityCompletion = pendingDialogAction;
    if (identityCompletion != null) await identityCompletion.timeout(const Duration(seconds: 10));
    await finishFrames(tester);

    debugPrint('Native smoke: Closure and withdrawal');
    for (final step in [('request-closure', 'REQUEST'), ('withdraw-closure', 'WITHDRAW')]) {
      await button(find.byKey(Key(step.$1)), waitForAction: false);
      final submit = find.byKey(const Key('submit-closure'));
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      final current = tester.widget<TextField>(find.byKey(const Key('closure-password')));
      current.controller!.text = 'synthetic-password';
      current.onChanged!('synthetic-password');
      final confirmation = tester.widget<TextField>(find.byKey(const Key('closure-confirmation')));
      confirmation.controller!.text = step.$2;
      confirmation.onChanged!(step.$2);
      await finishFrames(tester);
      await button(submit);
      final closureCompletion = pendingDialogAction;
      if (closureCompletion != null) await closureCompletion.timeout(const Duration(seconds: 10));
      await finishFrames(tester);
    }
    expect(api.closureChanges, [['synthetic-password', 'REQUEST'], ['synthetic-password', 'WITHDRAW']]);
    expect(api.signedIn, true);
    debugPrint('Native smoke: Revoke sessions');
    await button(find.byKey(const Key('revoke-all')), waitForAction: false);
    await button(find.byKey(const Key('confirm-revoke')));
    final completion = pendingDialogAction;
    if (completion != null) await completion.timeout(const Duration(seconds: 10));
    await finishFrames(tester);
    expect(api.revocations, 1);
    expect(find.text('Welcome back'), findsOneWidget);
    debugPrint('Native smoke: Recovery');
    await button(find.byKey(const Key('forgot-password')), waitForAction: false);
    tester.widget<TextField>(find.byKey(const Key('recovery-email'))).controller!.text = 'fixture@example.org';
    await finishFrames(tester);
    await button(find.byKey(const Key('submit-recovery')));
    expect(api.recoveryRequests, ['fixture@example.org']);
    final code = List.filled(43, 'a').join();
    for (final field in [('recovery-code', code), ('recovery-password', 'Ab1!xy'),
      ('recovery-confirmation', 'Ab1!xy')]) {
      tester.widget<TextField>(find.byKey(Key(field.$1))).controller!.text = field.$2;
    }
    await finishFrames(tester);
    await button(find.byKey(const Key('submit-recovery')));
    final recoveryCompletion = pendingDialogAction;
    if (recoveryCompletion != null) await recoveryCompletion.timeout(const Duration(seconds: 10));
    await finishFrames(tester);
    expect(api.recoveryFinishes, [['fixture@example.org', code, 'Ab1!xy']]);
    expect(find.text('Password reset. Sign in with your new password.'), findsOneWidget);
    debugPrint('Native smoke: MFA');
    api.requireFactor = true;
    tester.widget<TextField>(find.byKey(const Key('email'))).controller!.text = 'fixture@example.org';
    tester.widget<TextField>(find.byKey(const Key('password'))).controller!.text = 'synthetic-password';
    await finishFrames(tester);
    await button(find.widgetWithText(FilledButton,'Sign in'));
    expect(api.signedIn,false);
    expect(find.byKey(const Key('login-mfa-code')), findsOneWidget);
    tester.widget<TextField>(find.byKey(const Key('login-mfa-code'))).controller!.text = '123456';
    await finishFrames(tester);
    await button(find.widgetWithText(FilledButton,'Sign in'));
    expect(api.receivedFactor,'123456');
    expect(api.signedIn,true);

    debugPrint('Native smoke: Final exception check');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

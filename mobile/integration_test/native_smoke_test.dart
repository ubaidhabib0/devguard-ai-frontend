// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ubix_devguard_ai/main.dart';

import '../test/widget_test.dart' show FixtureApi, FixtureFiles, finishFrames;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Native executable sign-in, scan consent, report save and revocation with isolated fixtures', (tester) async {
    final api = FixtureApi();
    final files = FixtureFiles();
    await tester.pumpWidget(DevGuardApp(api: api, files: files));
    await finishFrames(tester);
    expect(find.text('Welcome back'), findsOneWidget);
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await finishFrames(tester);
      expect(target.hitTestable(), findsOneWidget);
      await tester.tap(target.hitTestable());
      await finishFrames(tester);
    }
    // Native runners differ in their test text-input channel behavior. Drive
    // synthetic values through the actual controllers; widget tests separately
    // exercise keyboard input, and real-device keyboard testing is a release gate.
    final email = tester.widget<TextField>(find.byKey(const Key('email'))).controller!;
    final password = tester.widget<TextField>(find.byKey(const Key('password'))).controller!;
    email.text = 'fixture@example.org';
    password.text = 'synthetic-password';
    await finishFrames(tester);
    await tap(find.widgetWithText(FilledButton, 'Sign in'));
    expect(api.signedIn, true, reason: 'Native sign-in button must call the fixture API.');
    expect(find.text('Security workspace'), findsOneWidget);
    await tap(find.byKey(const Key('new-assessment')));
    await tap(find.text('Project ZIP'));
    await tap(find.byKey(const Key('choose-archive')));
    final start = find.byKey(const Key('start-assessment'));
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    await tap(find.byKey(const Key('archive-consent')));
    await tap(start);
    expect(api.uploads, 1);
    await tap(find.byKey(const Key('export-pdf')));
    expect(files.saves, 1);
    final desktop = find.byType(NavigationBar).evaluate().isEmpty;
    await tap(desktop ? find.widgetWithText(ListTile, 'Account') : find.widgetWithText(NavigationDestination, 'Account'));
    expect(find.text('Sandbox payments only — no live charges.'), findsOneWidget);
    await tap(find.byKey(const Key('revoke-all')));
    await tap(find.byKey(const Key('confirm-revoke')));
    expect(api.revocations, 1);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

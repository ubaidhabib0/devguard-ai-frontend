import 'dart:convert';

// The pinned Flutter SDK still supports the Material compatibility entrypoint.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ubix_devguard_ai/api.dart';
import 'package:ubix_devguard_ai/main.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('responsive authentication and dashboard at ${size.width}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = DevGuardApi(client: MockClient((request) async {
        final path = request.url.path;
        final data = switch (path) {
          '/api/v1/auth/login' => {'access_token': 'fixture', 'token_type': 'bearer'},
          '/api/v1/auth/me' => {'name':'Engineer', 'email':'fixture@example.org','subscription_tier':'free','scans_used':1,'scan_limit':10},
          '/api/v1/assessments/overview' => {'total':1,'completed':1,'pending':0,'processing':0,'failed':0,'recent':[]},
          '/api/v1/assessments' => {'items':[], 'has_more':false},
          _ => throw StateError('Unexpected request'),
        };
        return http.Response(jsonEncode(data), 200, headers: {'content-type':'application/json'});
      }));
      await tester.pumpWidget(DevGuardApp(api: api));
      expect(find.text('Welcome back'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(const Key('email')), 'fixture@example.org');
      await tester.enterText(find.byKey(const Key('password')), 'synthetic-password');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Security workspace'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final button = find.byKey(const Key('new-assessment'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('target')), findsOneWidget);
      await tester.ensureVisible(find.text('Website'));
      await tester.tap(find.text('Website'));
      await tester.pumpAndSettle();
      final start = tester.widget<FilledButton>(find.byKey(const Key('start-assessment')));
      expect(start.onPressed, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

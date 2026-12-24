import 'dart:async';

import 'package:agrhi/models/auth_result.dart';
import 'package:agrhi/views/shared/splash_screen.dart';
import 'package:agrhi/views/shared/startup_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'startup keeps the brand visible during configuration and session checks',
    (tester) async {
      final config = Completer<Map<String, dynamic>?>();
      final session = Completer<AuthStatus>();
      await tester.pumpWidget(
        MaterialApp(
          home: SplashScreen(
            checkConfig: () => config.future,
            restoreSession: () => session.future,
          ),
        ),
      );
      expect(find.text('Checking for updates…'), findsOneWidget);
      final logo = tester.getCenter(find.byType(Image));
      expect(logo.dx, tester.getCenter(find.byType(Scaffold)).dx);
      config.complete(null);
      await tester.pump();
      await tester.pump();
      expect(find.text('Restoring your session…'), findsOneWidget);
      expect(tester.getCenter(find.byType(Image)), logo);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      session.complete(AuthStatus.unauthenticated);
    },
  );

  testWidgets('compact splash supports large text and reduced motion', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(480, 280));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            textScaler: TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: StartupView(message: 'Starting AGRHI…'),
        ),
      ),
    );
    expect(find.text('AGRHI'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.ensureVisible(find.text('Starting AGRHI…'));
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:agrhi/services/notification_service.dart';
import 'package:agrhi/services/visitor_analytics.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/core/errors/error_reporter.dart';
import 'app.dart';
import 'app_recovery.dart';
import 'startup_gate.dart';

Future<void> bootstrap() async {
  // Keep binding initialization and runApp in the same zone.
  WidgetsFlutterBinding.ensureInitialized();
  final recovery = AppRecoveryController();
  installErrorHandlers(recovery);
  if (kReleaseMode) {
    // Existing diagnostic prints can include API payloads and file paths.
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  runApp(
    AppRecovery(
      controller: recovery,
      builder: (_) => StartupGate(
        initialize: _initialize,
        afterFirstAppFrame: () {
          VisitorAnalytics.instance.start();
          unawaited(
            ErrorReporter.background(
              'notifications',
              NotificationService.initialize,
            ),
          );
        },
        builder: (payload) => MyApp(initialNotificationPayload: payload),
      ),
    ),
  );
}

Future<String?>? _launchPayload;
Future<void>? _systemUi;

Future<String?> _initialize() async {
  // Database recovery remains a gate, while independently reading the launch
  // intent and preparing system insets can run without waiting for SQLite.
  final payload = _launchPayload ??= _readLaunchPayload();
  await Future.wait([
    DatabaseHelper.instance.database.timeout(const Duration(seconds: 20)),
    _systemUi ??= _prepareSystemUi(),
    payload,
  ]);
  return payload;
}

Future<void> _prepareSystemUi() => ErrorReporter.background(
  'system_ui',
  () => (() async {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(AppSystemUi.overlayStyle);
  })().timeout(const Duration(seconds: 10)),
);

Future<String?> _readLaunchPayload() async {
  String? payload;
  await ErrorReporter.background('notification_launch', () async {
    final launch = await NotificationService.plugin
        .getNotificationAppLaunchDetails()
        .timeout(const Duration(seconds: 10));
    if (launch?.didNotificationLaunchApp ?? false) {
      payload = launch?.notificationResponse?.payload;
    }
  });
  return payload;
}

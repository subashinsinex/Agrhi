import 'package:agrhi/models/auth_result.dart';
import 'package:flutter/foundation.dart';
import 'package:agrhi/services/auth_service.dart';
import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/services/reminders_manager.dart';
import 'package:agrhi/services/notification_service.dart';
import 'package:agrhi/app/navigation/navigation_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/core/utils/routes.dart';

class BootSyncService {
  static Future<void>? _running;
  static int? _runningGeneration;

  static Future<void> run({bool profileAlreadyFetched = false}) {
    final session = SessionCoordinator.instance;
    if (session.isClosing) return Future.value();
    if (_runningGeneration == session.generation && _running != null) {
      return _running!;
    }
    final generation = session.generation;
    _runningGeneration = generation;
    return _running = _run(profileAlreadyFetched).whenComplete(() {
      if (_runningGeneration == generation) {
        _running = null;
        _runningGeneration = null;
      }
    });
  }

  static Future<void> _run(bool profileAlreadyFetched) async {
    if (SessionCoordinator.instance.isClosing) return;
    try {
      await SessionCoordinator.instance.run(() async {
        final status = await AuthService().checkAuthStatus();
        if (SessionCoordinator.instance.isClosing) return;
        if (status == AuthStatus.unauthenticated) {
          NavigationService.navigatorKey.currentState?.pushNamedAndRemoveUntil(
            Routes.login,
            (_) => false,
          );
          return;
        }
        if (status == AuthStatus.authenticated) {
          await ConnectivityController.instance.performManualSync(
            isBootSync: true,
            refreshProfile: !profileAlreadyFetched,
          );
        }
        await RemindersManager.instance.rescheduleAllCropReminders();
        await NotificationService.ensureGeneralEngagementNotificationsScheduled();
      });
    } catch (error) {
      debugPrint('Background startup sync: $error');
    }
  }
}

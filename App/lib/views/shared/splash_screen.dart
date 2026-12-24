import 'dart:async';

import 'package:agrhi/app/navigation/navigation_service.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/errors/error_reporter.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/core/utils/routes.dart';
import 'package:agrhi/models/auth_result.dart';
import 'package:agrhi/services/app_config_service.dart';
import 'package:agrhi/services/auth_service.dart';
import 'package:agrhi/services/boot_sync_service.dart';
import 'package:agrhi/services/pending_work_service.dart';
import 'package:agrhi/services/reminders_manager.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/shared/app_error_screen.dart';
import 'package:agrhi/views/shared/startup_view.dart';
import 'package:agrhi/views/shared/update_screen.dart';
import 'package:flutter/material.dart';

class SplashScreen extends StatefulWidget {
  final String? initialNotificationPayload;

  const SplashScreen({
    super.key,
    this.initialNotificationPayload,
    this.checkConfig = AppConfigService.checkAppConfig,
    this.restoreSession,
    this.checkPendingWork = PendingWorkService.hasPendingWork,
  });

  final Future<Map<String, dynamic>?> Function() checkConfig;
  final Future<AuthStatus> Function()? restoreSession;
  final Future<bool> Function() checkPendingWork;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  static const _initialStatus = 'Checking for updates…';
  String _statusMessage = _initialStatus;
  bool _configChecked = false;
  bool _hasNavigated = false;
  AppFailure? _startupFailure;
  bool _checking = false;

  @override
  void initState() {
    super.initState();

    _checkAuthAndNavigate();
  }

  void _showStatus(String message) {
    if (mounted && !_hasNavigated) {
      setState(() => _statusMessage = message);
    }
  }

  Future<bool> _hasUnsyncedData() async {
    try {
      return await widget.checkPendingWork();
    } catch (e) {
      debugPrint('Error checking unsynced data: $e');
      // Unknown storage state must not be treated as safe to discard.
      return true;
    }
  }

  Future<void> _checkAuthAndNavigate() async {
    if (_checking || !mounted) return;
    _checking = true;
    try {
      await _checkSessionAndNavigate();
    } catch (error, stack) {
      ErrorReporter.report(error, stack, operation: 'session_startup');
      if (mounted) {
        setState(() {
          _startupFailure = AppFailure.from(error);
          _hasNavigated = false;
          _configChecked = false;
        });
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _checkSessionAndNavigate() async {
    if (!mounted || _hasNavigated) {
      return;
    }

    if (_configChecked) {
      debugPrint('Config already checked, skipping...');
      return;
    }

    _configChecked = true;

    final config = Future.sync(widget.checkConfig);
    final session = Future.sync(
      widget.restoreSession ?? AuthService().cachedStatus,
    );
    // Observe a storage failure immediately, but let the update decision take
    // precedence. Awaiting the original future still propagates its error.
    unawaited(session.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    final serverConfig = await config;

    if (!mounted || _hasNavigated) {
      return;
    }

    if (serverConfig != null && serverConfig['needs_update'] == true) {
      await _handleUpdateFlow(serverConfig);
      return;
    }

    if (!mounted || _hasNavigated) {
      return;
    }

    await _proceedWithAuth(session);
  }

  Future<void> _handleUpdateFlow(Map<String, dynamic> config) async {
    try {
      _showStatus('Checking offline data…');

      final hasUnsynced = await _hasUnsyncedData();

      if (!mounted || _hasNavigated) {
        return;
      }

      _showStatus('Opening update…');

      if (!mounted || _hasNavigated) {
        return;
      }

      _hasNavigated = true;

      await Navigator.of(context).pushReplacement(
        smoothPageRoute(
          UpdateScreen(config: config, hasUnsyncedData: hasUnsynced),
          settings: const RouteSettings(name: Routes.requiredUpdate),
        ),
      );
    } catch (e) {
      debugPrint('Error in update flow: $e');

      if (mounted && !_hasNavigated) {
        _hasNavigated = true;

        await Navigator.of(context).pushReplacement(
          smoothPageRoute(
            UpdateScreen(config: config, hasUnsyncedData: false),
            settings: const RouteSettings(name: Routes.requiredUpdate),
          ),
        );
      }
    }
  }

  Future<void> _proceedWithAuth(Future<AuthStatus> session) async {
    if (!mounted || _hasNavigated) {
      return;
    }

    _showStatus('Restoring your session…');

    final hasTokens = await session != AuthStatus.unauthenticated;

    if (!mounted || _hasNavigated) {
      return;
    }

    final payload = widget.initialNotificationPayload;

    if (payload != null && payload.isNotEmpty) {
      await _handleNotificationNavigation(payload, hasTokens);

      return;
    }

    if (hasTokens) {
      await _handleAuthenticatedBoot();
    } else {
      await _handleUnauthenticatedBoot();
    }
  }

  Future<void> _handleNotificationNavigation(
    String payload,
    bool hasTokens,
  ) async {
    debugPrint('Splash notification payload found: $payload');

    _showStatus('Opening notification…');

    if (!mounted || _hasNavigated) {
      return;
    }

    _hasNavigated = true;

    if (hasTokens) unawaited(BootSyncService.run());
    NavigationService.openNotification(
      Navigator.of(context),
      payload,
      hasTokens: hasTokens,
    );
  }

  Future<void> _handleAuthenticatedBoot() async {
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;
    NavigationService.navigateToDashboard(context);
    unawaited(BootSyncService.run());
  }

  Future<void> _handleUnauthenticatedBoot() async {
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;
    NavigationService.navigateToLogin(context);
    unawaited(
      ErrorReporter.background(
        'offline_reminders',
        () => SessionCoordinator.instance.run(
          RemindersManager.instance.rescheduleAllCropReminders,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_startupFailure != null) {
      return AppErrorScreen(
        failure: _startupFailure!,
        onRetry: () {
          setState(() {
            _startupFailure = null;
            _statusMessage = _initialStatus;
          });
          _checkAuthAndNavigate();
        },
      );
    }
    return StartupView(message: _statusMessage);
  }
}

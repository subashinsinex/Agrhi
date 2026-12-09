import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'package:agrhi/core/utils/routes.dart';
import 'package:agrhi/app/navigation/navigation_service.dart';
import 'package:agrhi/models/auth_result.dart';
import 'package:agrhi/services/auth_service.dart';
import 'package:agrhi/services/app_tip_schedule.dart';
import 'package:agrhi/services/session_coordinator.dart';

class NotificationService {
  static const String agrhiChannelId = 'agrhi_alerts';
  static const String agrhiChannelName = 'AGRHI Alerts';
  static const String agrhiChannelDescription =
      'Notifications for AGRHI reminders and alerts';

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static FlutterLocalNotificationsPlugin get plugin => _plugin;

  static bool _isInitialized = false;
  static final Random _random = Random();

  static const _appTipsPreference = 'agrhi_app_tips_enabled';
  static const _tipsChannelId = 'agrhi_app_tips';
  static const _tipsChannelName = 'AGRHI App Tips';
  static const _tipsChannelDescription = 'Occasional tips about using AGRHI';
  // Crop reminders and other notifications use positive IDs.
  static const _firstTipId = -9007;
  static const _testTipId = -9008;
  static Future<void> _tipOperations = Future.value();

  static const _legacyTipTitles = {
    'Hey, come take a look 👀',
    'Got a minute? 🌱',
    "Don't miss out 👋",
    'A quick visit? ⚡',
    'AGRHI misses you 😄',
    'Take a quick break ☕',
    'Something for you ✨',
    'Been a while? 👀',
    "What's new today? 🚀",
    'One tap away 📱',
  };

  static const _tips = [
    (
      'Check your farm forecast',
      'See the local forecast in AGRHI before planning spraying or watering.',
    ),
    (
      'Look up a farmer scheme',
      'Search Subsidies by scheme or state and check the official application notice.',
    ),
    (
      'Explore the Marketplace',
      'Search for nearby farm products and agricultural supplies in AGRHI.',
    ),
    (
      'Found a spot on a leaf?',
      'Use Disease Detection to check a clear photo of the affected leaf.',
    ),
    (
      'Keep track of your crops',
      'Use Crop Care to record planting dates and see upcoming harvest reminders.',
    ),
    (
      'Revisit a crop diagnosis',
      'Open Detection History to review a previous result and its recommendations.',
    ),
    (
      'Ask the AGRHI assistant',
      'Describe your crop and what you are seeing for guidance on the next step.',
    ),
    (
      'Connect with other growers',
      'Visit Community to share a question or learn what other growers are trying.',
    ),
  ];

  static Future<void>? _initialization;

  static Future<void> initialize() {
    if (_isInitialized) return Future.value();
    return _initialization ??= _initialize().whenComplete(() {
      _initialization = null;
    });
  }

  static Future<void> _initialize() async {
    try {
      tz.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    } catch (e) {
      debugPrint('AGRHI_TIMEZONE_INIT_FALLBACK error=$e');
      tz.initializeTimeZones();
    }

    const androidSettings = AndroidInitializationSettings(
      'ic_agrhi_notification',
    );

    const initializationSettings = InitializationSettings(
      android: androidSettings,
      iOS: DarwinInitializationSettings(),
    );

    await plugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final payload = response.payload;

        debugPrint('AGRHI_NOTIFICATION_TAPPED payload=$payload');

        if (payload != null && payload.isNotEmpty) {
          unawaited(handleNotificationTap(payload));
        }
      },
    );

    final androidPlugin = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    final bool? notificationsGranted = await androidPlugin
        ?.requestNotificationsPermission();

    debugPrint('AGRHI_NOTIFICATION_PERMISSION granted=$notificationsGranted');

    const channel = AndroidNotificationChannel(
      agrhiChannelId,
      agrhiChannelName,
      description: agrhiChannelDescription,
      importance: Importance.max,
    );

    await androidPlugin?.createNotificationChannel(channel);

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _tipsChannelId,
        _tipsChannelName,
        description: _tipsChannelDescription,
        importance: Importance.high,
      ),
    );

    _isInitialized = true;

    debugPrint('AGRHI_NOTIFICATION_INIT_DONE initialized=$_isInitialized');
  }

  static Future<void> _ensureInitialized() async {
    if (!_isInitialized) {
      await initialize();
    }
  }

  static NotificationDetails _notificationDetails() {
    const androidDetails = AndroidNotificationDetails(
      agrhiChannelId,
      agrhiChannelName,
      channelDescription: agrhiChannelDescription,
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      visibility: NotificationVisibility.public,
    );

    return const NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );
  }

  static Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    await _ensureInitialized();

    await _plugin.show(
      id,
      title,
      body,
      _notificationDetails(),
      payload: payload,
    );

    debugPrint('AGRHI_NOTIFICATION_SHOWN id=$id title=$title payload=$payload');
  }

  static Future<void> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
    String? payload,
  }) async {
    await _ensureInitialized();

    final now = DateTime.now();

    if (!scheduledDate.isAfter(now)) {
      debugPrint(
        'AGRHI_REMINDER_SKIPPED '
        'date=$scheduledDate '
        'id=$id '
        'now=$now',
      );
      return;
    }

    final zonedDate = tz.TZDateTime.from(scheduledDate, tz.local);

    await _plugin.zonedSchedule(
      id,
      title,
      body,
      zonedDate,
      _notificationDetails(),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: payload,
    );

    debugPrint(
      'AGRHI_REMINDER_SCHEDULED '
      'id=$id '
      'title=$title '
      'at=$scheduledDate',
    );
  }

  static const _appTipDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _tipsChannelId,
      _tipsChannelName,
      channelDescription: _tipsChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentSound: true,
      presentBanner: true,
      presentList: true,
    ),
  );

  static bool _isAppTipId(int id) =>
      id >= _firstTipId && id < _firstTipId + AppTipSchedule.count;

  static bool _isLegacyTip(PendingNotificationRequest request) =>
      request.id >= 9000 &&
      request.id < 9008 &&
      request.payload == Routes.dashboard &&
      _legacyTipTitles.contains(request.title);

  static Future<T> _serializeTips<T>(Future<T> Function() work) {
    final next = _tipOperations.then((_) => work());
    _tipOperations = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  static Future<bool> getAppTipsEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_appTipsPreference) ??
      true;

  static Future<bool> appTipsCanAlert() => _appTipsAllowed(requireBanner: true);

  static Future<bool> _appTipsAllowed({required bool requireBanner}) async {
    await _ensureInitialized();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      if (await android.areNotificationsEnabled() != true) return false;
      final channels = await android.getNotificationChannels();
      return channels?.every(
            (channel) =>
                channel.id != _tipsChannelId ||
                channel.importance.value >=
                    (requireBanner
                        ? Importance.high.value
                        : Importance.min.value),
          ) ??
          true;
    }

    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    final settings = await ios?.checkPermissions();
    if (settings == null) return false;
    return requireBanner
        ? settings.isAlertEnabled
        : settings.isEnabled || settings.isProvisionalEnabled;
  }

  static Future<void> _requestAppTipPermission() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    await android?.requestNotificationsPermission();
    await ios?.requestPermissions(alert: true, sound: true);
  }

  static Future<void> setAppTipsEnabled(bool enabled) =>
      SessionCoordinator.instance.run(
        () => _serializeTips(() async {
          final preferences = await SharedPreferences.getInstance();
          if (!await preferences.setBool(_appTipsPreference, enabled)) {
            throw StateError('Could not save the app tips preference');
          }
          if (enabled) {
            await _ensureInitialized();
            await _requestAppTipPermission();
            await _ensureTipSchedule();
          } else {
            await _cancelTips();
          }
        }),
      );

  static Future<bool> sendTestAppTip() => SessionCoordinator.instance.run(
    () => _serializeTips(() async {
      await _ensureInitialized();
      if (!await appTipsCanAlert()) await _requestAppTipPermission();
      if (!await appTipsCanAlert()) return false;
      await _plugin.show(
        _testTipId,
        'AGRHI notification test',
        'Your device received an AGRHI app tip.',
        _appTipDetails,
        payload: Routes.dashboard,
      );
      return true;
    }),
  );

  static Future<void> ensureGeneralEngagementNotificationsScheduled() async {
    try {
      await SessionCoordinator.instance.run(
        () => _serializeTips(_ensureTipSchedule),
      );
    } catch (error) {
      debugPrint('App tips could not be scheduled (${error.runtimeType})');
    }
  }

  static Future<void> _ensureTipSchedule() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    if (!await getAppTipsEnabled()) return;
    await _ensureInitialized();
    final pending = await _plugin.pendingNotificationRequests();
    for (final request in pending.where(_isLegacyTip)) {
      await _plugin.cancel(request.id);
    }
    // Keep the original dates as long as there's a batch in progress.
    if (pending.any((request) => _isAppTipId(request.id))) return;
    if (!await _appTipsAllowed(requireBanner: false)) return;

    final dates = AppTipSchedule.build(tz.TZDateTime.now(tz.local), _random);
    final messages = _tips.toList()..shuffle(_random);
    try {
      for (var i = 0; i < dates.length; i++) {
        final (title, body) = messages[i];
        await _plugin.zonedSchedule(
          _firstTipId + i,
          title,
          body,
          dates[i],
          _appTipDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: Routes.dashboard,
        );
      }
    } catch (_) {
      await _cancelScheduledTips();
      rethrow;
    }
  }

  static Future<void> _cancelTips() async {
    await _ensureInitialized();
    final pending = await _plugin.pendingNotificationRequests();
    for (final request in pending.where(_isLegacyTip)) {
      await _plugin.cancel(request.id);
    }
    await _cancelScheduledTips();
    await _plugin.cancel(_testTipId);
  }

  static Future<void> _cancelScheduledTips() async {
    for (var i = 0; i < AppTipSchedule.count; i++) {
      await _plugin.cancel(_firstTipId + i);
    }
  }

  static Future<void> cancelGeneralEngagementNotifications() =>
      _serializeTips(_cancelTips);

  static Future<void> cancelNotification(int id) async {
    await _ensureInitialized();

    try {
      await _plugin.cancel(id);

      debugPrint('AGRHI_NOTIFICATION_CANCELLED id=$id');
    } catch (e, stackTrace) {
      debugPrint(
        'AGRHI_NOTIFICATION_CANCEL_FAILED '
        'id=$id '
        'error=$e',
      );

      debugPrintStack(stackTrace: stackTrace);
    }
  }

  static Future<void> cancelAllNotifications() async {
    await _ensureInitialized();

    try {
      await _plugin.cancelAll();

      debugPrint('AGRHI_ALL_NOTIFICATIONS_CANCELLED');
    } catch (e, stackTrace) {
      debugPrint('AGRHI_ALL_NOTIFICATIONS_CANCEL_FAILED error=$e');

      debugPrintStack(stackTrace: stackTrace);

      rethrow;
    }
  }

  static Future<void> debugPendingNotifications() async {
    await _ensureInitialized();

    try {
      final pending = await _plugin.pendingNotificationRequests();

      debugPrint('AGRHI_PENDING_NOTIFICATIONS count=${pending.length}');

      for (final notification in pending) {
        debugPrint(
          'AGRHI_PENDING '
          'id=${notification.id} '
          'title=${notification.title} '
          'payload=${notification.payload}',
        );
      }
    } catch (e) {
      debugPrint('AGRHI_PENDING_NOTIFICATIONS_ERROR error=$e');
    }
  }

  static Future<void> showSyncSuccessNotification({
    required int analysesUploaded,
    required int imagesUploaded,
  }) async {
    await showNotification(
      id: _generateUniqueId(),
      title: 'Sync Completed',
      body: '$analysesUploaded analyses and $imagesUploaded images uploaded.',
      payload: Routes.dashboard,
    );
  }

  static int _generateUniqueId() {
    return _random.nextInt(2147483646) + 1;
  }

  static Future<void> handleNotificationTap(
    String payload, {
    Future<AuthStatus> Function()? restoreSession,
  }) async {
    final navigator = NavigationService.navigator;
    final session = SessionCoordinator.instance;
    if (navigator == null || session.isClosing) return;

    final generation = session.generation;
    var hasTokens = false;
    if (payload != Routes.login && payload != Routes.signup) {
      try {
        hasTokens =
            await (restoreSession ?? AuthService().cachedStatus)() !=
            AuthStatus.unauthenticated;
      } catch (error) {
        debugPrint('Notification session check failed (${error.runtimeType})');
      }
    }

    if (!navigator.mounted ||
        session.isClosing ||
        session.generation != generation) {
      return;
    }

    // Inspect the current route without popping it. An active mandatory update
    // continues to own navigation even if a warm notification is tapped.
    var updateRequired = false;
    navigator.popUntil((route) {
      updateRequired = route.settings.name == Routes.requiredUpdate;
      return true;
    });
    if (updateRequired) return;

    NavigationService.openNotification(
      navigator,
      payload,
      hasTokens: hasTokens,
    );
  }
}

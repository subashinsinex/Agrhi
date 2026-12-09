import 'dart:math';

import 'package:agrhi/core/utils/routes.dart';
import 'package:agrhi/services/app_tip_schedule.dart';
import 'package:agrhi/services/notification_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('schedules the first tip soon and keeps later tips in daytime', () {
    tz.initializeTimeZones();
    final india = tz.getLocation('Asia/Kolkata');
    final morning = tz.TZDateTime(india, 2026, 12, 8, 10);
    final daytime = AppTipSchedule.build(morning, Random(19));
    expect(daytime, hasLength(AppTipSchedule.count));
    expect(
      daytime.first.difference(morning).inMinutes,
      inInclusiveRange(20, 60),
    );

    final night = tz.TZDateTime(india, 2026, 12, 31, 23, 55);
    final overnight = AppTipSchedule.build(night, Random(24));
    expect(overnight.first.year, 2027);
    expect(overnight.first.day, 1);
    for (final dates in [daytime, overnight]) {
      expect(dates.every((date) => date.hour >= 9 && date.hour < 19), isTrue);
      for (var i = 1; i < dates.length; i++) {
        DateTime calendarDay(DateTime date) =>
            DateTime.utc(date.year, date.month, date.day);
        final gap = calendarDay(dates[i]).difference(calendarDay(dates[i - 1]));
        expect(gap.inDays, inInclusiveRange(3, 5));
      }
    }
  });

  test(
    'queues tips once, preserves crop reminders, and sends a test',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      });
      final pending = <int, Map<dynamic, dynamic>>{
        9000: {
          'id': 9000,
          'title': 'Harvest Reminder',
          'payload': Routes.dashboard,
        },
        9001: {
          'id': 9001,
          'title': 'Got a minute? 🌱',
          'payload': Routes.dashboard,
        },
      };
      final shown = <Map<dynamic, dynamic>>[];
      var scheduled = 0;
      var permissionGranted = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'initialize':
            return true;
          case 'areNotificationsEnabled':
          case 'requestNotificationsPermission':
            return permissionGranted;
          case 'getNotificationChannels':
            return [];
          case 'pendingNotificationRequests':
            return pending.values.toList();
          case 'zonedSchedule':
            final arguments = call.arguments as Map<dynamic, dynamic>;
            pending[arguments['id'] as int] = arguments;
            scheduled++;
          case 'cancel':
            pending.remove((call.arguments as Map<dynamic, dynamic>)['id']);
          case 'show':
            shown.add(call.arguments as Map<dynamic, dynamic>);
        }
        return null;
      });

      await NotificationService.ensureGeneralEngagementNotificationsScheduled();
      expect(pending.containsKey(9000), isTrue);
      expect(pending.containsKey(9001), isFalse);
      expect(scheduled, AppTipSchedule.count);
      final tips = pending.values.where(
        (notification) => notification['id'] < 0,
      );
      expect(
        tips.map((tip) => tip['title']).toSet(),
        hasLength(AppTipSchedule.count),
      );
      expect(
        tips.every(
          (tip) =>
              tip['platformSpecifics']['channelId'] == 'agrhi_app_tips' &&
              tip['payload'] == Routes.dashboard,
        ),
        isTrue,
      );
      await NotificationService.ensureGeneralEngagementNotificationsScheduled();
      expect(scheduled, AppTipSchedule.count);

      expect(await NotificationService.sendTestAppTip(), isTrue);
      expect(shown.single['title'], 'AGRHI notification test');

      await NotificationService.setAppTipsEnabled(false);
      expect(pending.keys, [9000]);
      await NotificationService.ensureGeneralEngagementNotificationsScheduled();
      expect(scheduled, AppTipSchedule.count);

      permissionGranted = false;
      await NotificationService.setAppTipsEnabled(true);
      expect(await NotificationService.sendTestAppTip(), isFalse);
      expect(scheduled, AppTipSchedule.count);
      expect(shown, hasLength(1));
    },
  );
}

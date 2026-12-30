import 'dart:convert';

import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/utils/routes.dart';
import 'package:agrhi/services/account_cache.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/crop_care/add_edit_crop_screen.dart';
import 'package:agrhi/views/features/dashboard_screen.dart';
import 'package:agrhi/views/features/moderation/my_reported_content_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  testWidgets('a dashboard without a cached session redirects to sign in', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'user_profile': jsonEncode({'name': 'Previous account'}),
    });
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Sign-in route'), findsOneWidget);
    expect(find.text('Previous account'), findsNothing);
    expect(find.text('Quick actions'), findsNothing);
  });

  testWidgets(
    'compact dashboard supports large text and clears old account data',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 730));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      _cacheProfile(category: 'Consumer');
      _cacheWeather();

      await tester.pumpWidget(_app(textScaler: const TextScaler.linear(1.8)));
      await tester.pumpAndSettle();

      expect(find.text('Sahana Kumar'), findsOneWidget);
      expect(find.text('Plant Doctor'), findsOneWidget);
      expect(find.text('Crop Care'), findsNothing);
      expect(find.text('Harvest reminders'), findsNothing);
      expect(find.text('28\u00b0C'), findsOneWidget);
      expect(find.text('Wind: 12.0 km/h'), findsNothing);

      await tester.tap(find.text('Local weather'));
      await tester.pumpAndSettle();
      expect(find.text('Wind: 12.0 km/h'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final chatbot = find.text('AI Chatbot');
      await tester.dragUntilVisible(
        chatbot.hitTestable(),
        find.byType(ListView).first,
        const Offset(0, -300),
      );
      await tester.tap(chatbot);
      await tester.pumpAndSettle();
      expect(find.text('Ask AGRHI'), findsOneWidget);
      expect(find.textContaining('You’re offline.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      SessionCoordinator.instance.invalidateAccount();
      await tester.pump();
      expect(find.text('Sahana Kumar'), findsNothing);
      expect(find.text('Coimbatore'), findsNothing);
    },
  );

  testWidgets('settings opens reported content without safety entries', (
    tester,
  ) async {
    _cacheProfile(category: 'Consumer');
    _cacheWeather();
    const connectivity = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(connectivity, (_) async => ['none']);
    addTearDown(() => messenger.setMockMethodCallHandler(connectivity, null));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('My reported content'), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Blocked users'), findsNothing);
    expect(find.text('Account notices'), findsNothing);
    await tester.tap(find.text('My reported content'));
    await tester.pumpAndSettle();

    expect(find.byType(MyReportedContentScreen), findsOneWidget);
  });

  testWidgets('canceling the logout confirmation keeps the dashboard open', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    _cacheProfile(category: 'Consumer');
    _cacheWeather();

    await tester.pumpWidget(_app(textScaler: const TextScaler.linear(1.8)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('Log out').hitTestable(),
      find.byType(ListView).last,
      const Offset(0, -200),
    );
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();

    expect(find.text('Log out of AGRHI?'), findsOneWidget);
    expect(find.text('Log out').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Log out of AGRHI?'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Sahana Kumar'), findsOneWidget);
    expect(
      await const FlutterSecureStorage().read(key: 'access_token'),
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('weather only asks for location after an explicit tap', (
    tester,
  ) async {
    _cacheProfile(category: 'Consumer');
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('flutter.baseflow.com/geolocator');
    var permissionRequests = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'isLocationServiceEnabled':
          return true;
        case 'checkPermission':
          return 0;
        case 'requestPermission':
          permissionRequests++;
          return 0;
      }
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('Use location'), findsOneWidget);
    expect(permissionRequests, 0);

    await tester.tap(find.text('Use location'));
    await tester.pumpAndSettle();
    expect(permissionRequests, 1);
    expect(find.text('Use location'), findsOneWidget);
  });

  testWidgets('harvest reminders open a read-only schedule', (tester) async {
    _cacheProfile(category: 'Farmer');
    _cacheWeather();
    _mockHarvestDatabase(tester);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Farm Store'), findsOneWidget);
    expect(find.text('Tomato'), findsOneWidget);

    await tester.ensureVisible(find.text('Tomato'));
    await tester.tap(find.text('Tomato'));
    await tester.pumpAndSettle();
    expect(find.text('Harvest schedule'), findsOneWidget);
    expect(find.text('Maize'), findsOneWidget);

    await tester.tap(find.text('Maize'));
    await tester.pumpAndSettle();
    expect(find.byType(AddCropScreen), findsNothing);
    expect(find.text('Harvest schedule'), findsOneWidget);
    expect(find.text('Harvest tomorrow'), findsOneWidget);
  });
}

void _cacheWeather() {
  SharedPreferences.setMockInitialValues({
    AccountCache.weather: jsonEncode({
      'locationName': 'Coimbatore',
      'temperature': 27.5,
      'windSpeed': 12,
      'condition': 'Partly Cloudy',
      'updatedAt': DateTime.now().toIso8601String(),
    }),
  });
}

void _mockHarvestDatabase(WidgetTester tester) {
  databaseFactory = databaseFactorySqflitePlugin;
  addTearDown(() => databaseFactory = null);
  const channel = MethodChannel('com.tekartik.sqflite');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    switch (call.method) {
      case 'getDatabasesPath':
        return 'dashboard-test';
      case 'openDatabase':
        return {'id': 1};
      case 'execute':
      case 'closeDatabase':
        return null;
      case 'query':
        final sql = call.arguments['sql'] as String;
        if (sql.startsWith('PRAGMA foreign_keys')) {
          return [
            {'foreign_keys': 1},
          ];
        }
        if (sql.startsWith('PRAGMA user_version')) {
          return [
            {'user_version': 3},
          ];
        }
        if (sql.contains('AS daysuntilharvest')) {
          return [
            {
              'cropid': 'tomato',
              'plantname': 'Tomato',
              'daysuntilharvest': 0,
              'harvestdate': DateTime.now().toIso8601String(),
            },
            {
              'cropid': 'maize',
              'plantname': 'Maize',
              'daysuntilharvest': 1,
              'harvestdate': DateTime.now()
                  .add(const Duration(days: 1))
                  .toIso8601String(),
            },
          ];
        }
        return <Map<String, Object?>>[];
    }
    throw MissingPluginException();
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

void _cacheProfile({required String category}) {
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode({
            'user_id': 'dashboard-test',
            'exp':
                DateTime.now()
                    .add(const Duration(days: 1))
                    .millisecondsSinceEpoch ~/
                1000,
          }),
        ),
      )
      .replaceAll('=', '');
  FlutterSecureStorage.setMockInitialValues({
    'access_token': 'e30.$payload.test',
    'refresh_token': 'e30.$payload.test',
    'user_id': 'dashboard-test',
    'user_profile': jsonEncode({
      'user_id': 'dashboard-test',
      'name': 'Sahana Kumar',
      'user_category': category,
    }),
  });
}

Widget _app({TextScaler textScaler = TextScaler.noScaling}) => MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => LanguageController()),
    ChangeNotifierProvider<ConnectivityController>(
      create: (_) => _OfflineConnectivity(),
    ),
  ],
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: child!,
    ),
    home: const DashboardScreen(),
    routes: {Routes.login: (_) => const Scaffold(body: Text('Sign-in route'))},
  ),
);

class _OfflineConnectivity extends ChangeNotifier
    implements ConnectivityController {
  @override
  bool get isOnline => false;

  @override
  bool get isSyncing => false;

  @override
  String get syncStatusMessage => 'Offline';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

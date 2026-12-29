import 'dart:async';
import 'dart:convert';

import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/views/features/map.dart';
import 'package:agrhi/views/features/store_map_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' show ServiceStatus;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart'
    show ThemeLayerType;

void main() {
  test('street labels are the only map text and appear by zoom level', () {
    final theme = storeMapTheme();
    Iterable<String> labels(double zoom) => theme
        .atZoom(zoom)
        .layers
        .where((layer) => layer.type == ThemeLayerType.symbol)
        .map((layer) => layer.id);

    expect(
      theme.atZoom(17).layers.map((layer) => layer.id),
      containsAll(['park', 'water', 'main-road', 'local-road']),
    );
    expect(labels(11), isEmpty);
    expect(labels(13), ['main-road-names']);
    expect(labels(17), ['main-road-names', 'local-road-names']);
  });

  testWidgets(
    'location dot stays visible at a shop and recenters after panning',
    (tester) async {
      _mockLocation(tester);
      await tester.pumpWidget(
        _app(
          load: () async => [
            LocationData(
              id: 'here',
              name: 'Local Seeds',
              position: const LatLng(13.0827, 80.2707),
              description: 'Seeds',
              type: LocationType.retailer,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final dot = find.bySemanticsLabel('Your location');
      expect(dot, findsNothing);
      await tester.tap(find.byTooltip('Use my location'));
      await tester.pumpAndSettle();
      final map = find.byType(FlutterMap);
      await tester.drag(map, const Offset(110, 60));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Center on my location'));
      await tester.pumpAndSettle();
      expect(
        (tester.getCenter(dot) - tester.getCenter(map)).distance,
        lessThan(1),
      );
      final shop = find.bySemanticsLabel('Local Seeds').hitTestable();
      expect(tester.getCenter(shop).dy, lessThan(tester.getCenter(dot).dy));
      await tester.tap(shop);
      await tester.pumpAndSettle();
      expect(find.text('Get directions'), findsOneWidget);
    },
  );

  testWidgets('a store outside the default city is visible and tappable', (
    tester,
  ) async {
    final gps = _mockLocation(tester);
    await tester.pumpWidget(
      _app(
        load: () async => [
          LocationData(
            id: 'remote',
            name: 'Valley Seeds',
            position: const LatLng(30.7333, 76.7794),
            description: 'Seeds',
            type: LocationType.retailer,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final pin = find.bySemanticsLabel('Valley Seeds').hitTestable();
    expect(pin, findsOneWidget);
    await tester.tap(pin);
    await tester.pumpAndSettle();
    expect(find.text('Get directions'), findsOneWidget);
    Navigator.of(tester.element(find.text('Get directions'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Use my location'));
    await tester.pumpAndSettle();
    expect(find.text('0 within 10 km'), findsOneWidget);
    await tester.tap(find.text('Browse stores'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close store browser'));
    await tester.pumpAndSettle();
    expect(pin, findsOneWidget);
    await gps.emit(tester, _point(latitude: 13.09));
    expect(pin, findsOneWidget);
  });

  testWidgets('browse and find stores without granting location access', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final location = _mockLocation(tester);

    await tester.pumpWidget(_app(textScale: 1.8));
    await tester.pumpAndSettle();
    expect(location.permissionRequests, 0);
    expect(find.byTooltip('Zoom in').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Use my location').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Browse stores'));
    await tester.pumpAndSettle();

    expect(
      find.text('Turn on location to filter by distance.'),
      findsOneWidget,
    );
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('0.0 km'), findsNothing);
    await tester.enterText(find.byType(TextField), '  market ROAD  ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Meadow Seeds'), findsNothing);
    final result = find.text('Harvest Supply');
    await tester.dragUntilVisible(
      result.hitTestable(),
      find.byType(CustomScrollView),
      const Offset(0, -120),
    );
    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(find.text('Get directions').hitTestable(), findsOneWidget);
    expect(find.text('Center on map'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('location is opt-in and radius changes update the map and list', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final location = _mockLocation(tester);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(location.permissionRequests, 0);

    await tester.tap(find.byTooltip('Use my location'));
    await tester.pumpAndSettle();
    expect(location.permissionRequests, 1);
    expect(find.text('1 within 10 km'), findsOneWidget);
    expect(find.byTooltip('Center on my location'), findsOneWidget);

    await tester.tap(find.text('Browse stores'));
    await tester.pumpAndSettle();
    expect(find.text('Harvest Supply'), findsOneWidget);
    expect(find.text('Meadow Seeds'), findsNothing);

    final radius = find.widgetWithText(ChoiceChip, '20 km');
    expect(find.byType(ChoiceChip), findsNWidgets(8));
    expect(radius.hitTestable(), findsOneWidget);
    await tester.tap(radius);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(radius).selected, isTrue);
    expect(find.text('Meadow Seeds'), findsOneWidget);

    await tester.tap(find.byTooltip('Close store browser'));
    await tester.pumpAndSettle();
    expect(find.text('2 within 20 km'), findsOneWidget);
    expect(find.bySemanticsLabel('Meadow Seeds').hitTestable(), findsOneWidget);
    expect(
      find.bySemanticsLabel('Harvest Supply').hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'GPS off restores all stores and re-enabling restarts one stream',
    (tester) async {
      final gps = _mockLocation(tester)..permission = 2;
      var loads = 0;
      await tester.pumpWidget(
        _app(
          load: () async {
            loads++;
            return _stores;
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 within 10 km'), findsOneWidget);
      await gps.emit(tester, ServiceStatus.disabled);
      expect(find.text('Device location is turned off.'), findsOneWidget);
      expect(find.text('2 available'), findsOneWidget);
      expect(find.bySemanticsLabel('Your location'), findsNothing);
      expect(gps.cancels, 1);
      await gps.emit(tester, ServiceStatus.enabled);
      await gps.emit(tester, ServiceStatus.enabled);
      expect(find.text('1 within 10 km'), findsOneWidget);
      expect(gps.requests, 2);
      expect(gps.listens, 2);
      expect(loads, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(gps.cancels, gps.listens);
      expect(gps.serviceCancels, gps.serviceListens);
    },
  );

  testWidgets('permission denial, grant on resume, revocation and cleanup', (
    tester,
  ) async {
    final gps = _mockLocation(tester)..grant = 0;
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Use my location'));
    await tester.pumpAndSettle();
    expect(gps.requests, 0);
    expect(find.text('2 available'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gps.permission = 2;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(gps.permissionRequests, 1);
    expect(gps.listens, 1);
    expect(find.text('1 within 10 km'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(gps.cancels, 1);
    gps.permission = 1;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('App settings'), findsOneWidget);
    expect(find.text('2 available'), findsOneWidget);
    expect(gps.requests, 1);
  });

  testWidgets(
    'stale cache, GPS timeout and automatic retry without resubscribing',
    (tester) async {
      final timeout = Completer<Map<String, dynamic>>();
      final gps = _mockLocation(tester)
        ..permission = 2
        ..cached = _point(age: 600)
        ..current = () => timeout.future;
      await tester.pumpWidget(_app());
      await tester.pump();
      expect(find.bySemanticsLabel('Your location'), findsNothing);
      expect(find.text('2 available'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      expect(gps.listens, 1);
      gps.current = () async => _point(latitude: 13.20);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(gps.requests, 2);
      expect(gps.listens, 1);
      expect(find.bySemanticsLabel('Meadow Seeds'), findsOneWidget);
      timeout.complete(_point());
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Harvest Supply'), findsNothing);
    },
  );

  testWidgets('a recent cache is provisional and manual refresh replaces it', (
    tester,
  ) async {
    final request = Completer<Map<String, dynamic>>();
    final gps = _mockLocation(tester)
      ..permission = 2
      ..cached = _point(age: 60)
      ..current = () => request.future;
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('1 within 10 km'), findsOneWidget);
    request.complete(_point(age: 120));
    await tester.pumpAndSettle();
    expect(find.text('2 available'), findsOneWidget);
    gps.current = () async => _point(latitude: 13.20);
    await tester.tap(find.byTooltip('Use my location'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Meadow Seeds'), findsOneWidget);
    gps.current = () async => _point();
    await tester.tap(find.byTooltip('Center on my location'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Harvest Supply'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    expect(gps.requests, 3);
    expect(gps.listens, 1);
  });

  testWidgets(
    'inaccurate cache is ignored and background fixes cannot overwrite resume',
    (tester) async {
      final old = Completer<Map<String, dynamic>>();
      final gps = _mockLocation(tester)
        ..permission = 2
        ..cached = _point(accuracy: 900)
        ..current = () => old.future;
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      expect(find.text('2 available'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      gps.current = () async => _point(latitude: 13.20);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      old.complete(_point());
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Meadow Seeds'), findsOneWidget);
      expect(gps.listens, 1);
    },
  );

  testWidgets('movement updates an open list and a stream error recovers', (
    tester,
  ) async {
    final gps = _mockLocation(tester)..permission = 2;
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Browse stores'));
    await tester.pumpAndSettle();
    expect(find.text('Harvest Supply'), findsOneWidget);
    await gps.emit(tester, _point(latitude: 13.20));
    expect(find.text('Harvest Supply'), findsNothing);
    expect(find.text('Meadow Seeds'), findsOneWidget);
    expect(find.text('0.1 km'), findsOneWidget);
    await gps.emit(tester, _point(age: 10));
    expect(find.text('Meadow Seeds'), findsOneWidget);
    await gps.emit(tester, Exception());
    expect(
      find.text('Turn on location to filter by distance.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(gps.listens, 2);
    expect(gps.cancels, 1);
    expect(find.text('Harvest Supply'), findsOneWidget);
    await gps.emit(tester, _point(latitude: 13.20));
    expect(find.text('Meadow Seeds'), findsOneWidget);
  });

  testWidgets(
    'all radius boundaries use unrounded distances and All includes every store',
    (tester) async {
      final gps = _mockLocation(tester)..permission = 2;
      const radii = [1, 5, 10, 20, 30, 40, 50];
      final stores = [
        for (final km in radii)
          for (final metres in [km * 1000 - 20, km * 1000 + 20])
            LocationData(
              id: '$metres',
              name: 'Store $metres',
              position: const Distance(
                roundResult: false,
              ).offset(const LatLng(13.0827, 80.2707), metres.toDouble(), 0),
              description: 'Seeds',
              type: LocationType.retailer,
            ),
      ];
      var loads = 0;
      await tester.pumpWidget(
        _app(
          load: () async {
            loads++;
            return stores;
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse stores'));
      await tester.pumpAndSettle();
      for (final (index, km) in radii.indexed) {
        await tester.tap(find.widgetWithText(ChoiceChip, '$km km'));
        await tester.pumpAndSettle();
        expect(find.text('${index * 2 + 1} within $km km'), findsOneWidget);
      }
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('14 available'), findsOneWidget);
      await gps.emit(tester, _point(latitude: 13.20));
      expect(find.text('14 available'), findsOneWidget);
      expect(loads, 1);
      expect(gps.requests, 1);
    },
  );

  testWidgets(
    'repeated GPS failures stop polling and the live stream still recovers',
    (tester) async {
      final gps = _mockLocation(tester)
        ..permission = 2
        ..cached = _point(age: -60)
        ..current = () async => _point(accuracy: 500);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      expect(find.text('2 available'), findsOneWidget);
      for (final seconds in [5, 15, 60]) {
        await tester.pump(Duration(seconds: seconds));
        await tester.pumpAndSettle();
      }
      expect(gps.requests, 3);
      expect(gps.listens, 1);
      await gps.emit(tester, _point());
      expect(find.text('1 within 10 km'), findsOneWidget);
      expect(find.bySemanticsLabel('Your location'), findsOneWidget);
      await gps.emit(tester, Exception());
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 1));
      expect(gps.requests, 3);
      expect(gps.cancels, gps.listens);
    },
  );

  testWidgets(
    'open details update on movement and hide distance when GPS stops',
    (tester) async {
      final gps = _mockLocation(tester)..permission = 2;
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      expect(find.text('© OpenStreetMap'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Harvest Supply'));
      await tester.pumpAndSettle();
      expect(find.text('1.0 km from you'), findsOneWidget);
      await gps.emit(tester, _point(latitude: 13.091));
      expect(find.text('0.2 km from you'), findsOneWidget);
      await gps.emit(tester, ServiceStatus.disabled);
      expect(find.textContaining('km from you'), findsNothing);
      expect(find.text('Get directions'), findsOneWidget);
    },
  );

  testWidgets('failed store refresh can be retried inside the browser', (
    tester,
  ) async {
    _mockLocation(tester);
    var count = 0;
    await tester.pumpWidget(
      _app(
        load: () async {
          if (++count == 1) throw StateError('Offline');
          return _stores;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load stores'), findsOneWidget);

    await tester.tap(find.text('Browse stores'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load store locations.'), findsNothing);
    expect(find.text('Harvest Supply'), findsOneWidget);
  });
}

final _stores = [
  LocationData(
    id: 'harvest',
    name: 'Harvest Supply',
    position: const LatLng(13.091, 80.273),
    description: 'Equipment',
    type: LocationType.retailer,
    address: '4 Market Road',
  ),
  LocationData(
    id: 'meadow',
    name: 'Meadow Seeds',
    position: const LatLng(13.20, 80.27),
    description: 'Seeds',
    type: LocationType.retailer,
    address: '12 Farm Lane',
  ),
];

Widget _app({
  double textScale = 1,
  Future<List<LocationData>> Function()? load,
}) {
  SharedPreferences.setMockInitialValues({});
  return ChangeNotifierProvider(
    create: (_) => LanguageController(),
    child: MaterialApp(
      home: MapScreen(
        loadStores: load ?? () async => _stores,
        tileProvider: _FixtureTiles(),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
  );
}

Map<String, dynamic> _point({
  double latitude = 13.0827,
  int age = 0,
  double accuracy = 5,
}) => {
  'latitude': latitude,
  'longitude': 80.2707,
  'accuracy': accuracy,
  'timestamp': DateTime.now()
      .subtract(Duration(seconds: age))
      .millisecondsSinceEpoch,
};

const _updates = MethodChannel('flutter.baseflow.com/geolocator_updates');
const _services = MethodChannel(
  'flutter.baseflow.com/geolocator_service_updates',
);

class _MockLocation {
  int permissionRequests = 0;
  int permission = 0;
  int grant = 2;
  bool enabled = true;
  int requests = 0;
  int listens = 0;
  int cancels = 0;
  int serviceListens = 0;
  int serviceCancels = 0;
  Map<String, dynamic>? cached;
  Future<Map<String, dynamic>> Function() current = () async => _point();

  Future<void> emit(WidgetTester tester, Object event) async {
    const codec = StandardMethodCodec();
    if (event is ServiceStatus) enabled = event == ServiceStatus.enabled;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      event is ServiceStatus ? _services.name : _updates.name,
      event is Exception
          ? codec.encodeErrorEnvelope(code: 'INTERRUPTED')
          : codec.encodeSuccessEnvelope(
              event is ServiceStatus ? event.index : event,
            ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }
}

_MockLocation _mockLocation(WidgetTester tester) {
  final location = _MockLocation();
  const channel = MethodChannel('flutter.baseflow.com/geolocator');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    switch (call.method) {
      case 'isLocationServiceEnabled':
        return location.enabled;
      case 'checkPermission':
        return location.permission;
      case 'requestPermission':
        location.permissionRequests++;
        return location.permission = location.grant;
      case 'getLastKnownPosition':
        return location.cached;
      case 'getCurrentPosition':
        location.requests++;
        return location.current();
      default:
        throw MissingPluginException();
    }
  });
  messenger.setMockMethodCallHandler(_updates, (call) async {
    if (call.method == 'listen') location.listens++;
    if (call.method == 'cancel') location.cancels++;
    return null;
  });
  messenger.setMockMethodCallHandler(_services, (call) async {
    if (call.method == 'listen') location.serviceListens++;
    if (call.method == 'cancel') location.serviceCancels++;
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(_updates, null);
    messenger.setMockMethodCallHandler(_services, null);
  });
  return location;
}

class _FixtureTiles extends TileProvider {
  static final _fixture = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGN48vo+AAVlAq+E8ZlXAAAAAElFTkSuQmCC',
    ),
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _fixture;
}

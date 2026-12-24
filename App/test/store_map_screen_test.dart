import 'dart:convert';

import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/views/features/map.dart';
import 'package:agrhi/views/features/store_map_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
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
    _mockLocation(tester);
    await tester.pumpWidget(
      _app(
        load: () async => [
          LocationData(
            id: 'remote',
            name: 'Valley Seeds',
            position: const LatLng(11.0168, 76.9558),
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

class _MockLocation {
  int permissionRequests = 0;
}

_MockLocation _mockLocation(WidgetTester tester) {
  final location = _MockLocation();
  const channel = MethodChannel('flutter.baseflow.com/geolocator');
  const updates = MethodChannel('flutter.baseflow.com/geolocator_updates');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    switch (call.method) {
      case 'isLocationServiceEnabled':
        return true;
      case 'checkPermission':
        return 0;
      case 'requestPermission':
        location.permissionRequests++;
        return 2;
      case 'getLastKnownPosition':
      case 'getCurrentPosition':
        return {'latitude': 13.0827, 'longitude': 80.2707};
      default:
        throw MissingPluginException();
    }
  });
  messenger.setMockMethodCallHandler(updates, (_) async => null);
  addTearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(updates, null);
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

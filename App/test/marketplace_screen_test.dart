import 'dart:async';

import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/market_place/market_place_screen.dart';
import 'package:agrhi/views/features/market_place/product_details_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('applies Marketplace type, search, and radius filters', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final reads = <(String?, String?, double?)>[];
    await tester.pumpWidget(
      _app(
        MarketplaceScreen(
          locate: () async => _position,
          loadProducts:
              ({
                required latitude,
                required longitude,
                search,
                maxDistance,
                productType,
              }) async {
                reads.add((productType, search, maxDistance));
                return {
                  'success': true,
                  'products': [
                    if (productType != 'retail' &&
                        (search == null || search == 'Tom'))
                      _farm,
                    if (productType != 'farm' && search == null) _retail,
                  ],
                };
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads.last, ('all', null, 10));
    expect(find.text('Tomato'), findsOneWidget);
    expect(find.text('Garden hoe'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Farm'));
    await tester.pumpAndSettle();
    expect(reads.last, ('farm', null, 10));
    expect(find.text('Garden hoe'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Tom');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(reads.last, ('farm', 'Tom', 10));

    await tester.tap(find.byTooltip('Filter products'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '25 km'));
    await tester.tap(find.text('Apply distance'));
    await tester.pumpAndSettle();
    expect(reads.last, ('farm', 'Tom', 25));
    expect(find.text('Tomato'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('location retry restores Marketplace after an unavailable fix', (
    tester,
  ) async {
    var locations = 0;
    await tester.pumpWidget(
      _app(
        MarketplaceScreen(
          locate: () async => ++locations == 1 ? null : _position,
          loadProducts:
              ({
                required latitude,
                required longitude,
                search,
                maxDistance,
                productType,
              }) async => {
                'success': true,
                'products': [_farm],
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Find listings near you'), findsOneWidget);
    await tester.tap(find.text('Use location'));
    await tester.pumpAndSettle();
    expect(find.text('Tomato'), findsOneWidget);
  });

  testWidgets('explains a failed location and recovers on retry', (
    tester,
  ) async {
    var locations = 0;
    await tester.pumpWidget(
      _app(
        MarketplaceScreen(
          locate: () async => switch (++locations) {
            1 => throw TimeoutException('no fix'),
            2 => null,
            _ => _position,
          },
          loadProducts:
              ({
                required latitude,
                required longitude,
                search,
                maxDistance,
                productType,
              }) async => {
                'success': true,
                'products': [_farm],
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not find your location'), findsOneWidget);
    await tester.tap(find.text('Use location'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Turn on location and allow'), findsOneWidget);
    await tester.tap(find.text('Use location'));
    await tester.pumpAndSettle();
    expect(find.text('Tomato'), findsOneWidget);
  });

  testWidgets(
    'product details wrap at large text and hide after account changes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _app(
          ProductDetailsScreen(
            productId: 'retail-1',
            productType: 'retail',
            loadDetails: ({required productId, required productType}) async => {
              ..._retail,
              'description': 'A hand tool for preparing raised beds.',
              'seller_address': '12 Market Road',
              'shop_latitude': 11.1,
              'shop_longitude': 77.0,
            },
          ),
          scale: 1.8,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Garden hoe'), findsOneWidget);
      expect(find.byTooltip('Report product'), findsOneWidget);
      final maps = find.text('Open in Maps');
      await tester.dragUntilVisible(
        maps.hitTestable(),
        find.byType(ListView),
        const Offset(0, -135),
      );
      expect(find.text('12 Market Road'), findsOneWidget);
      expect(maps.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      SessionCoordinator.instance.invalidateAccount();
      await tester.pumpAndSettle();
      expect(
        find.text('Sign in again to see product details.'),
        findsOneWidget,
      );
      expect(find.text('Garden hoe'), findsNothing);
    },
  );
}

Widget _app(Widget child, {double scale = 1.0}) {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({'user_id': 'fixture-grower'});
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageController()),
      ChangeNotifierProvider<ConnectivityController>(
        create: (_) => _MarketplaceConnectivity(),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF246332)),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: child,
    ),
  );
}

class _MarketplaceConnectivity extends ChangeNotifier
    implements ConnectivityController {
  @override
  bool get isOnline => true;

  @override
  bool get isSyncing => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _position = Position(
  latitude: 11,
  longitude: 77,
  timestamp: DateTime(2026),
  accuracy: 0,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

const _farm = {
  'product_id': 'farm-1',
  'product_type': 'farm',
  'product_name': 'Tomato',
  'seller_user_id': 'fixture-farmer',
  'seller_name': 'Meera Farms',
  'variety': 'Country tomato',
  'is_available': true,
  'distance_km': 2.3,
  'price_per_unit': 35,
  'quantity_available': 15,
  'unit': 'kg',
};
const _retail = {
  'product_id': 'retail-1',
  'product_type': 'retail',
  'product_name': 'Garden hoe',
  'seller_user_id': 'fixture-retailer',
  'seller_name': 'Harvest Supply',
  'seller_phone': '1234567890',
  'category': 'Equipment',
  'is_available': true,
  'distance_km': '5.4',
  'price_per_unit': 450,
  'quantity_available': 3,
  'unit': 'piece',
};

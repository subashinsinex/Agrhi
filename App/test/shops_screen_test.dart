import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/retail_management/add_edit_shop_screen.dart';
import 'package:agrhi/views/features/retail_management/shops_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('verification filters and search keep shop actions scoped', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('Harvest Supply'), findsOneWidget);
    expect(find.text('Meadow Seeds'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Pending (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Harvest Supply'), findsNothing);
    expect(find.text('Products unlock after verification.'), findsOneWidget);
    expect(find.text('Manage products'), findsNothing);
    expect(find.text('Edit shop'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'not found');
    await tester.pumpAndSettle();
    expect(find.text('No matching shops'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.text('Manage products'), findsOneWidget);
  });

  testWidgets(
    'verified shop details and requests open without large text overflow',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_app(scale: 1.8));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Shop options').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shop details'));
      await tester.pumpAndSettle();
      expect(find.text('GST number'), findsOneWidget);
      expect(find.text('GST-123'), findsOneWidget);
      expect(find.text('License number'), findsOneWidget);
      await tester.tap(find.byTooltip('Close shop details'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Shop options').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request changes'));
      await tester.pumpAndSettle();
      expect(find.text('Request shop changes?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      SessionCoordinator.instance.invalidateAccount();
      await tester.pumpAndSettle();
      expect(find.text('Harvest Supply'), findsNothing);
      expect(find.text('Sign in again to see your shops.'), findsOneWidget);
    },
  );

  testWidgets('an empty shop list opens the existing add shop form', (
    tester,
  ) async {
    await tester.pumpWidget(_app(load: () async => []));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add shop'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ManageShopScreen>(find.byType(ManageShopScreen)).retailerId,
      isNull,
    );
  });
}

Widget _app({
  double scale = 1,
  Future<List<Map<String, dynamic>>> Function()? load,
}) {
  SharedPreferences.setMockInitialValues({});
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageController()),
      ChangeNotifierProvider<ConnectivityController>(
        create: (_) => _ShopConnectivity(),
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
      home: ShopsListScreen(loadShops: load ?? () async => _shops),
    ),
  );
}

const _shops = [
  {
    'retailer_id': 'harvest',
    'shop_name': 'Harvest Supply',
    'business_type': 'Equipment',
    'shop_address': '24 Market Road',
    'shop_number': '1234567890',
    'is_verified': true,
    'gst_number': 'GST-123',
    'license_number': 'SHOP-22',
  },
  {
    'retailer_id': 'meadow',
    'shop_name': 'Meadow Seeds',
    'business_type': 'Seeds',
    'shop_address': '8 Farm Lane',
    'is_verified': false,
  },
];

class _ShopConnectivity extends ChangeNotifier
    implements ConnectivityController {
  @override
  bool get isOnline => true;

  @override
  bool get isSyncing => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

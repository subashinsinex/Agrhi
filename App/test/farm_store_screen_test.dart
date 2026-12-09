import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/farm_store/add_edit_farm_product_screen.dart';
import 'package:agrhi/views/features/farm_store/farm_product_screen.dart';
import 'package:agrhi/views/features/farm_store/setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('filters and searches inventory and opens the matching product', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('12.5 kg in stock'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Hidden (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Tomatoes'), findsNothing);

    await tester.enterText(find.byType(TextField), 'green');
    await tester.pumpAndSettle();
    expect(find.text('Okra'), findsOneWidget);
    await tester.tap(find.text('Okra'));
    await tester.pumpAndSettle();
    final editor = tester.widget<AddEditFarmProductScreen>(
      find.byType(AddEditFarmProductScreen),
    );
    expect(editor.product?['product_id'], 'okra');
    expect(editor.farmerId, 'fixture-grower');
  });

  testWidgets(
    'updates visibility and clears products when the account changes',
    (tester) async {
      final requests = <String>[];
      await tester.pumpWidget(
        _app(
          toggle: (id) async {
            requests.add(id);
            return {'success': true, 'is_available': false};
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Listed (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(requests, ['tomatoes']);
      expect(find.text('Product hidden'), findsOneWidget);
      expect(find.text('No matching products'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Hidden (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Tomatoes'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);

      SessionCoordinator.instance.invalidateAccount();
      await tester.pumpAndSettle();
      expect(find.text('Tomatoes'), findsNothing);
      expect(
        find.text('Sign in again to see your Farm Store.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('location disclosure fits narrow phones with large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(scale: 1.8, home: const SetupScreen()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Use my location'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use my location'));
    await tester.pumpAndSettle();
    expect(find.text('Before you share your location'), findsOneWidget);
    expect(find.textContaining('This setting is permanent'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Use my location'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Widget _app({
  double scale = 1,
  Widget? home,
  Future<Map<String, dynamic>> Function(String)? toggle,
}) {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({'user_id': 'fixture-grower'});
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageController()),
      ChangeNotifierProvider<ConnectivityController>(
        create: (_) => _FarmStoreConnectivity(),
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
      home:
          home ??
          FarmProductsScreen(
            loadProducts: (_) async => _products,
            toggleStatus:
                toggle ?? (_) async => throw StateError('Unexpected toggle'),
          ),
    ),
  );
}

const _products = [
  {
    'product_id': 'tomatoes',
    'product_name': 'Tomatoes',
    'variety': 'Cherry',
    'price_per_unit': 35,
    'unit': 'kg',
    'quantity_available': 12.5,
    'is_available': true,
  },
  {
    'product_id': 'okra',
    'product_name': 'Okra',
    'variety': 'Green Star',
    'price_per_unit': 42,
    'unit': 'kg',
    'quantity_available': 4,
    'is_available': false,
  },
];

class _FarmStoreConnectivity extends ChangeNotifier
    implements ConnectivityController {
  @override
  bool get isOnline => true;

  @override
  bool get isSyncing => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

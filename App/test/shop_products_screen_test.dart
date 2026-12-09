import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/views/features/retail_management/add_edit_product_screen.dart';
import 'package:agrhi/views/features/retail_management/products_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('filters by listing status and brand and opens the shop editor', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <String>[];
    await tester.pumpWidget(
      _app(
        ManageProductsScreen(
          retailerId: 'harvest',
          shopName: 'Harvest Supply',
          loadProducts: (id) async {
            requests.add(id);
            return _products;
          },
        ),
        scale: 1.6,
      ),
    );
    await tester.pumpAndSettle();

    expect(requests, ['harvest']);
    expect(find.text('Harvest Supply'), findsOneWidget);
    expect(find.text('12.5 kg in stock'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Hidden (1)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'monsoon');
    await tester.pumpAndSettle();
    expect(find.text('Paddy seed'), findsNothing);
    final product = find.text('Garden sprayer');
    await tester.ensureVisible(product);
    await tester.tap(product);
    await tester.pumpAndSettle();

    final editor = tester.widget<AddEditProductScreen>(
      find.byType(AddEditProductScreen),
    );
    expect(editor.retailerId, 'harvest');
    expect(editor.product?['product_id'], 'sprayer');
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses the shop visibility response and updates the filters', (
    tester,
  ) async {
    final updates = <String>[];
    await tester.pumpWidget(
      _app(
        ManageProductsScreen(
          retailerId: 'harvest',
          loadProducts: (_) async => _products,
          toggleStatus: (id) async {
            updates.add(id);
            return {'is_active': false};
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Listed (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(updates, ['seed']);
    expect(find.text('Product hidden'), findsOneWidget);
    expect(find.text('No matching products'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Hidden (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Paddy seed'), findsOneWidget);
  });
}

Widget _app(Widget screen, {double scale = 1}) {
  SharedPreferences.setMockInitialValues({});
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageController()),
      ChangeNotifierProvider<ConnectivityController>(
        create: (_) => _ShopConnectivity(),
      ),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: screen,
    ),
  );
}

const _products = [
  {
    'product_id': 'seed',
    'product_name': 'Paddy seed',
    'brand': 'Harvest Seed',
    'category': 'seeds',
    'price': '88',
    'stock_qty': '12.5',
    'unit': 'kg',
    'product_image_url': 'no-image',
    'is_active': true,
  },
  {
    'product_id': 'sprayer',
    'product_name': 'Garden sprayer',
    'brand': 'Monsoon Tools',
    'category': 'tools',
    'price': '350',
    'stock_qty': 3,
    'unit': 'piece',
    'is_active': false,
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

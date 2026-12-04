import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/crop_care/crop_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('groups inactive crops and searches saved survey numbers', (
    tester,
  ) async {
    final db = _CropDb([
      _crop('rice', 'Rice', 'A-12', harvest: 2023),
      _crop('tomato', 'Tomato', 'B-45', harvest: 2025, pending: true),
      _crop('coffee', 'Coffee', 'C-20'),
      _crop('maize', 'Maize', 'D-04', active: true),
    ]);
    await tester.pumpWidget(_app(db));
    await tester.pumpAndSettle();

    expect(find.text('2025'), findsOneWidget);
    expect(find.text('2023'), findsOneWidget);
    expect(find.text('No harvest date'), findsOneWidget);
    expect(find.text('Pending sync'), findsOneWidget);
    expect(find.text('Maize'), findsNothing);

    final search = find.byType(TextField);
    await tester.enterText(search, ' b-45 ');
    await tester.pumpAndSettle();
    expect(find.text('Tomato'), findsOneWidget);
    expect(find.text('Rice'), findsNothing);

    await tester.enterText(search, 'unknown survey');
    await tester.pumpAndSettle();
    expect(find.text('No matching crops'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Rice'), findsOneWidget);
  });

  testWidgets('reactivates only after confirmation and refreshes history', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = _CropDb([
      _crop('rice', 'Rice', 'A-12', harvest: DateTime.now().year + 1),
    ]);
    await tester.pumpWidget(_app(db, scale: 1.8));
    await tester.pumpAndSettle();
    final crop = find.text('Rice');
    await tester.dragUntilVisible(
      crop.hitTestable(),
      find.byType(CustomScrollView),
      const Offset(0, -140),
    );
    await tester.tap(crop);
    await tester.pumpAndSettle();
    expect(find.text('Field details'), findsOneWidget);
    expect(find.text('Sandy loam'), findsOneWidget);
    expect(find.text('2.5 acres'), findsOneWidget);

    final action = find.text('Reactivate crop');
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(db.activated, isEmpty);
    expect(find.text('Crop details'), findsOneWidget);

    await tester.tap(action);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Reactivate'));
    await tester.pumpAndSettle();

    expect(db.activated, ['rice']);
    expect(find.text('No crop history yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closes access to open crop details after account changes', (
    tester,
  ) async {
    final db = _CropDb([_crop('rice', 'Rice', 'A-12', harvest: 2025)]);
    await tester.pumpWidget(_app(db));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rice'));
    await tester.pumpAndSettle();
    expect(find.text('A-12'), findsOneWidget);

    SessionCoordinator.instance.invalidateAccount();
    await tester.pumpAndSettle();
    expect(find.text('Sign in again to see crop history.'), findsOneWidget);
    expect(find.text('A-12'), findsNothing);
    expect(find.text('Reactivate crop'), findsNothing);
  });
}

Widget _app(_CropDb database, {double scale = 1}) {
  SharedPreferences.setMockInitialValues({});
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageController()),
      ChangeNotifierProvider<ConnectivityController>(
        create: (_) => _Connectivity(),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF246332)),
      home: CropHistoryScreen(database: database),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
    ),
  );
}

Map<String, dynamic> _crop(
  String id,
  String name,
  String survey, {
  int? harvest,
  bool active = false,
  bool pending = false,
}) => {
  'usercropid': id,
  'plant_name': name,
  'survey_number': survey,
  'crop_type': 'Field crop',
  'soil_type': 'Sandy loam',
  'plantingdate': '${(harvest ?? 2025) - 1}-12-05',
  'harvestdate': harvest == null ? null : '$harvest-04-14',
  'status': 'Harvested',
  'fieldsize': 2.5,
  'isactive': active ? 1 : 0,
  'isdirty': pending ? 1 : 0,
};

class _Connectivity extends ChangeNotifier implements ConnectivityController {
  @override
  bool get isOnline => true;

  @override
  bool get isSyncing => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CropDb implements DatabaseHelper {
  _CropDb(this.crops);

  final List<Map<String, dynamic>> crops;
  final activated = <String>[];

  @override
  Future<List<Map<String, dynamic>>> getAllCrops() async => crops;

  @override
  Future<bool> canActivateCrop(String cropId) async => true;

  @override
  Future<void> updateCropActiveStatus({
    required String cropId,
    required int isActive,
    String? status,
  }) async {
    activated.add(cropId);
    crops.singleWhere((crop) => crop['usercropid'] == cropId)['isactive'] =
        isActive;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/disease_detection/disease_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'history search resets pagination and finds a scan beyond the first page',
    (tester) async {
      final database = _HistoryDb([
        for (var index = 0; index < 12; index++)
          _scan('rice-$index', crop: 'Rice', disease: 'Healthy'),
        _scan('tomato-old', crop: 'Tomato', disease: 'Leaf_Mold'),
      ]);
      await tester.pumpWidget(_app(database));
      await tester.pumpAndSettle();
      expect(database.reads.last, (search: '', offset: 0));
      expect(find.text('Tomato'), findsNothing);

      final search = find.byType(TextField);
      await tester.enterText(search, '  LEAF MOLD ');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(database.reads.last, (search: 'leaf mold', offset: 0));
      expect(find.text('Tomato'), findsOneWidget);
      expect(find.text('Leaf Mold'), findsOneWidget);
      expect(find.text('Rice'), findsNothing);

      await tester.enterText(search, 'Does not exist');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('No matching scans'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(database.reads.last, (search: '', offset: 0));
      expect(find.text('Rice'), findsWidgets);
    },
  );

  testWidgets('scan details show guidance and clear after account changes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final database = _HistoryDb([
      _scan('rice', crop: 'Rice', disease: 'Healthy', severity: 'Low'),
      _scan('tomato', crop: 'Tomato', disease: 'Leaf_Mold', severity: 'Medium'),
    ]);
    await tester.pumpWidget(_app(database, scale: 1.8));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);

    final scan = find.text('Tomato');
    await tester.dragUntilVisible(
      scan.hitTestable(),
      find.byType(CustomScrollView),
      const Offset(0, -140),
    );
    await tester.tap(scan);
    await tester.pumpAndSettle();
    expect(find.text('Scan details'), findsOneWidget);
    expect(find.text('92.0%'), findsOneWidget);
    expect(find.text('Model confidence'), findsOneWidget);
    expect(find.text('Photo unavailable'), findsOneWidget);
    expect(find.text('Remedies'), findsOneWidget);
    expect(find.text('Prevention'), findsOneWidget);
    expect(find.text('Read the guidance for your crop.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    SessionCoordinator.instance.invalidateAccount();
    await tester.pumpAndSettle();
    expect(find.text('Leaf Mold'), findsNothing);
    expect(find.text('Sign in again to see detection history.'), findsWidgets);
  });
}

Map<String, dynamic> _scan(
  String id, {
  required String crop,
  required String disease,
  String severity = 'Unknown',
}) {
  final today = DateTime.now();
  return {
    'id': id,
    'plant_name': crop,
    'disease_name': disease,
    'severity': severity,
    'created_at': DateTime(
      today.year,
      today.month,
      today.day,
      10,
      30,
    ).toIso8601String(),
    'confidence': 0.92,
    'remedies': 'Read the guidance for your crop.',
    'preventions': 'Keep a record of what you observe.',
  };
}

Widget _app(_HistoryDb database, {double scale = 1}) {
  FlutterSecureStorage.setMockInitialValues({'user_id': 'fixture-grower'});
  SharedPreferences.setMockInitialValues({});
  return ChangeNotifierProvider(
    create: (_) => LanguageController(),
    child: MaterialApp(
      home: DiseaseHistoryScreen(database: database),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
    ),
  );
}

class _HistoryDb implements DatabaseHelper {
  _HistoryDb(this.items);

  final List<Map<String, dynamic>> items;
  final List<({String search, int offset})> reads = [];

  @override
  Future<List<Map<String, dynamic>>> getUserAnalysesPaginated(
    String userId, {
    int limit = 10,
    int offset = 0,
    String search = '',
  }) async {
    expect(userId, 'fixture-grower');
    reads.add((search: search, offset: offset));
    return items
        .where(
          (item) => ['plant_name', 'disease_name', 'severity'].any(
            (key) => item[key]
                .toString()
                .toLowerCase()
                .replaceAll('_', ' ')
                .contains(search),
          ),
        )
        .skip(offset)
        .take(limit)
        .toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

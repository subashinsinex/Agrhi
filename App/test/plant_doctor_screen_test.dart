import 'dart:async';

import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/utils/routes.dart';
import 'package:agrhi/services/model_download_service.dart';
import 'package:agrhi/views/features/disease_detection/disease_detection_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Plant Doctor stays open and refreshes after adding a crop model',
    (tester) async {
      final downloads = _Downloads();
      final loaded = <String>[];
      await tester.pumpWidget(
        _app(downloads, load: (crop) async => loaded.add(crop)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Download a crop model'), findsOneWidget);
      expect(find.text('Smart Camera'), findsNothing);
      await tester.tap(find.text('Download a crop model'));
      await tester.pumpAndSettle();
      expect(find.text('Install fixture model'), findsOneWidget);
      await tester.tap(find.text('Install fixture model'));
      await tester.pumpAndSettle();

      expect(find.text('Plant Doctor'), findsOneWidget);
      expect(find.text('Rice'), findsOneWidget);
      expect(find.text('Model ready for offline scanning'), findsOneWidget);
      expect(_cameraButton(tester).onPressed, isNotNull);
      expect(loaded, ['Rice']);
    },
  );

  testWidgets('a failed crop model disables capture until retry succeeds', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 730));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final downloads = _Downloads()..crops.add('Rice');
    final ready = Completer<void>();
    var attempts = 0;
    await tester.pumpWidget(
      _app(
        downloads,
        scale: 1.8,
        load: (_) async {
          if (++attempts == 1) throw StateError('fixture model failure');
          await ready.future;
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(_cameraButton(tester).onPressed, isNull);
    final retry = find.text('Retry model');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(find.text('Preparing the crop model...'), findsOneWidget);
    expect(_cameraButton(tester).onPressed, isNull);
    ready.complete();
    await tester.pumpAndSettle();
    expect(_cameraButton(tester).onPressed, isNotNull);
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });
}

FilledButton _cameraButton(WidgetTester tester) => tester.widget<FilledButton>(
  find.ancestor(
    of: find.text('Smart Camera'),
    matching: find.byWidgetPredicate((widget) => widget is FilledButton),
  ),
);

class _Downloads implements ModelDownloadService {
  final crops = <String>{};

  @override
  Future<bool> isModelDownloaded(String cropName) async =>
      crops.contains(cropName);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(
  _Downloads downloads, {
  required Future<void> Function(String crop) load,
  double scale = 1,
}) {
  SharedPreferences.setMockInitialValues({});
  return ChangeNotifierProvider(
    create: (_) => LanguageController(),
    child: MaterialApp(
      home: DetectDiseaseScreen(downloads: downloads, loadCropModel: load),
      routes: {
        Routes.modelManager: (context) => Scaffold(
          body: TextButton(
            onPressed: () {
              downloads.crops.add('Rice');
              Navigator.pop(context);
            },
            child: const Text('Install fixture model'),
          ),
        ),
      },
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
    ),
  );
}

import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/controllers/model_manager_controller.dart';
import 'package:agrhi/services/model_download_service.dart';
import 'package:agrhi/views/features/disease_detection/model_manager_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'downloaded filter shows installed models and removal needs confirmation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 770));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final downloads = _FixtureModels()..installed.add('Rice');
      await tester.pumpWidget(_app(downloads, scale: 1.8));
      await tester.pumpAndSettle();

      expect(find.text('1 / 10'), findsOneWidget);
      final downloaded = find.text('Downloaded');
      await tester.dragUntilVisible(
        downloaded.hitTestable(),
        find.byType(CustomScrollView),
        const Offset(0, -160),
      );
      await tester.tap(downloaded);
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsNothing);
      final remove = find.byTooltip('Remove Rice model');
      await tester.dragUntilVisible(
        remove.hitTestable(),
        find.byType(CustomScrollView),
        const Offset(0, -160),
      );
      expect(find.text('Rice'), findsOneWidget);
      expect(find.text('Ready offline'), findsOneWidget);

      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.text('Remove crop model?'), findsOneWidget);
      await tester.tap(find.text('Keep model'));
      await tester.pumpAndSettle();
      expect(downloads.installed, {'Rice'});

      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(downloads.installed, isEmpty);
      expect(find.text('0 / 10'), findsOneWidget);
      expect(find.text('No downloaded models'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      final browse = find.text('Browse all models');
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.tap(browse);
      await tester.pumpAndSettle();
      scroll.position.jumpTo(0);
      await tester.pump();
      await tester.dragUntilVisible(
        find.text('Banana').hitTestable(),
        find.byType(CustomScrollView),
        const Offset(0, -120),
      );
      expect(find.text('Banana'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'download progress, single cancellation, and confirmed exit are available',
    (tester) async {
      final downloads = _FixtureModels();
      await tester.pumpWidget(_app(downloads, viaLauncher: true));
      await tester.tap(find.text('Open library'));
      await tester.pumpAndSettle();

      final start = find.byTooltip('Download Banana model');
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Downloading'), findsOneWidget);

      await tester.tap(find.byTooltip('Cancel Banana model'));
      await tester.pumpAndSettle();
      expect(start, findsOneWidget);
      expect(downloads.cancelled, ['Banana']);

      await tester.tap(start);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Leave Model Library?'), findsOneWidget);
      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel downloads and leave'));
      await tester.pumpAndSettle();
      expect(find.text('Open library'), findsOneWidget);
      expect(downloads.cancelled, ['Banana', 'Banana']);
      expect(tester.takeException(), isNull);
    },
  );
}

Widget _app(
  _FixtureModels downloads, {
  double scale = 1,
  bool viaLauncher = false,
}) {
  SharedPreferences.setMockInitialValues({});
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageController()),
      ChangeNotifierProvider(
        create: (_) => ModelManagerController(downloadService: downloads),
      ),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: viaLauncher
          ? Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ModelManagerScreen(),
                    ),
                  ),
                  child: const Text('Open library'),
                ),
              ),
            )
          : const ModelManagerScreen(),
    ),
  );
}

class _FixtureModels implements ModelDownloadService {
  final installed = <String>{};
  final cancelled = <String>[];
  final _transfers = <String, Future<void>>{};

  @override
  Future<bool> isModelDownloaded(String cropName) async =>
      installed.contains(cropName);

  @override
  Future<double> getTotalSize() async => installed.fold<double>(
    0.0,
    (size, crop) => size + ModelDownloadService.modelInfo[crop]!.size,
  );

  @override
  Future<void> downloadModel(
    String cropName, {
    required CancelToken cancelToken,
    required void Function(int received, int total) onProgress,
  }) {
    onProgress(50, 100);
    return _transfers[cropName] = cancelToken.whenCancel.then<void>((error) {
      cancelled.add(cropName);
      throw error;
    });
  }

  @override
  Future<void> waitForDownload(String cropName) async {
    try {
      await _transfers[cropName];
    } on DioException catch (error) {
      if (!CancelToken.isCancel(error)) rethrow;
    }
  }

  @override
  Future<void> deleteModel(String cropName) async {
    installed.remove(cropName);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

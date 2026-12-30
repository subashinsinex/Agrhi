import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/views/features/crop_care/crop_care_stats.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget app(Widget home, {double scale = 1}) => ChangeNotifierProvider(
    create: (_) => LanguageController(),
    child: MaterialApp(
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: home,
      ),
    ),
  );

  testWidgets('farm figures stay whole at the largest text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: SingleChildScrollView(
              child: CropCareStatsPanel(
                stats: [
                  (icon: Icons.eco, label: 'Total Farms', value: '3'),
                  (icon: Icons.eco, label: 'Total Area', value: '1234.50 Ac'),
                  (icon: Icons.eco, label: 'Total Crops', value: '0'),
                  (icon: Icons.eco, label: 'Used Area', value: '0.00 Ac'),
                  (icon: Icons.eco, label: 'Available', value: '1234.50 Ac'),
                ],
              ),
            ),
          ),
          scale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1234.50 Ac'), findsNWidgets(2));
      for (final text in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        expect(text.didExceedMaxLines, isFalse);
      }
    }
  });

  testWidgets('shared app bar has standard height and goes back', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(
                  appBar: CustomAppBar(title: 'Farms', showOnlineStatus: false),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AppBar)).height, kToolbarHeight);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });
}

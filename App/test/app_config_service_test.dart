import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/services/app_config_service.dart';
import 'package:agrhi/views/shared/update_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  const play = 'https://play.google.com/store/apps/details?id=app.agrhi.com';
  const apple = 'https://apps.apple.com/in/app/agrhi/id12345';

  test('only the configured store and app are accepted', () {
    Uri? store(String url, String platform, [String id = '12345']) =>
        AppConfigService.storeForPlatform(url, platform, approvedAppleId: id);
    expect(store(play, 'android'), Uri.parse(play));
    expect(store(apple, 'ios'), Uri.parse(apple));
    expect(store(apple, 'android'), isNull);
    expect(store(play, 'ios'), isNull);
    expect(store(apple, 'ios', ''), isNull);
    expect(store(apple, 'ios', '12346'), isNull);
    expect(store('$play&id=other', 'android'), isNull);
    expect(store(play, 'linux'), isNull);
  });

  test('only an applicable newer build can block startup', () {
    bool required(Map<String, dynamic> overrides) =>
        AppConfigService.requiresUpdate(
          {
            'platform': 'android',
            'package_name': 'app.agrhi.com',
            'current_build_number': 10,
            'latest_build_number': 11,
            'needs_update': true,
            'store_url': play,
            ...overrides,
          },
          'android',
          10,
        );
    expect(required({}), isTrue);
    for (final mismatch in [
      {'platform': 'ios'},
      {'platform': null},
      {'package_name': 'other'},
      {'needs_update': false},
      {'latest_build_number': 10},
      {'latest_build_number': '11'},
      {'current_build_number': 9},
      {'store_url': apple},
      {'update_message': 42},
    ]) {
      expect(required(mismatch), isFalse, reason: mismatch.toString());
    }
  });

  testWidgets('pending work can be kept without syncing or deleting', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => LanguageController(),
        child: const MaterialApp(
          home: UpdateScreen(config: {}, hasUnsyncedData: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep Data & Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Update Now'), findsOneWidget);
    expect(find.text('Delete Data & Update'), findsNothing);
  });
}

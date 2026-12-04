import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/utils/routes.dart';
import 'package:agrhi/views/auth/login_screen.dart';
import 'package:agrhi/views/auth/signup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('sign-in keeps its phone number after returning from signup', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(_app(const LoginScreen()));
    await tester.pumpAndSettle();

    final phone = find.byType(TextFormField).first;
    await tester.enterText(phone, '9867534210');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    final toggle = find.byTooltip('Show password');
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide password'), findsOneWidget);

    await tester.ensureVisible(find.text('Create an account'));
    await tester.tap(find.text('Create an account'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byType(SignupScreen), findsOneWidget);

    final signIn = find.text('Sign In');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byTooltip('Show password'), findsOneWidget);
    final phoneEditor = find.descendant(
      of: find.byType(TextFormField).first,
      matching: find.byType(EditableText),
    );
    expect(
      tester.widget<EditableText>(phoneEditor).controller.text,
      '9867534210',
    );
  });

  testWidgets('signup validates consent on a narrow screen with large text', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(320, 730));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _app(const SignupScreen(), scaler: const TextScaler.linear(1.8)),
    );
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Sahana Kumar');
    await tester.enterText(fields.at(1), '9867534210');
    await tester.enterText(fields.at(2), 'sahana@example.test');

    await tester.ensureVisible(fields.at(3));
    await tester.tap(fields.at(3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final category = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(category);
    await tester.tap(category);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Farmer').last);
    await tester.pumpAndSettle();

    await tester.enterText(fields.at(4), '12 Market Road, Coimbatore');
    await tester.enterText(fields.at(5), '641001');
    await tester.enterText(fields.at(6), 'Example123');
    await tester.enterText(fields.at(7), 'Example123');

    final submit = find.text('Sign Up');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    final consentError = find.text('Please accept the Terms & Conditions');
    expect(consentError, findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      false,
    );
    expect(find.text('Checking registration terms...'), findsNothing);

    final agreement = find.text('I agree to the AGRHI Terms & Conditions');
    await tester.ensureVisible(agreement);
    await tester.tap(agreement);
    await tester.pumpAndSettle();
    expect(consentError, findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Widget _app(Widget home, {TextScaler scaler = TextScaler.noScaling}) {
  return ChangeNotifierProvider(
    create: (_) => LanguageController(),
    child: MaterialApp(
      home: home,
      routes: {
        Routes.login: (_) => const LoginScreen(),
        Routes.signup: (_) => const SignupScreen(),
      },
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: scaler),
        child: child!,
      ),
    ),
  );
}

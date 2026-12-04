import 'dart:async';
import 'dart:convert';

import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/models/api_response.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/views/auth/email_verify_screen.dart';
import 'package:agrhi/views/auth/forgot_password_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'reset validates and normalizes the number and shows a neutral receipt',
    (tester) async {
      final api = _RecoveryApi();
      await tester.pumpWidget(
        _app(
          ForgotPasswordScreen(
            api: api,
            loginRoute: () =>
                MaterialPageRoute(builder: (_) => const Text('Sign-in route')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please enter a valid 10-digit mobile number'),
        findsOneWidget,
      );
      expect(api.mobile, isNull);

      await tester.enterText(find.byType(TextFormField), '98675 34210');
      await tester.tap(find.text('Send reset link'));
      await tester.pump();
      expect(api.mobile, '9867534210');
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.text('Requesting reset link...'), findsOneWidget);
      api.reset.complete(ApiResponse.success({'success': true}, 200));
      await tester.pumpAndSettle();

      expect(find.text('Check your email'), findsOneWidget);
      expect(
        find.textContaining('If this number is registered'),
        findsOneWidget,
      );
      expect(find.textContaining('9867534210'), findsNothing);
      await tester.tap(find.text('Back to sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Sign-in route'), findsOneWidget);
    },
  );

  testWidgets(
    'verification retries status and preserves a pasted code on server failure',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 730));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.view.resetViewInsets);
      _cachedAccount();
      final api = _RecoveryApi()..statusCode = 503;
      await tester.pumpWidget(_app(EmailVerifyScreen(api: api), scale: 1.8));
      await tester.pumpAndSettle();
      await _tap(tester, 'Try again', beforeTap: () => api.statusCode = 200);
      expect(find.text('s***@example.test'), findsOneWidget);
      expect(find.text('New code available in'), findsOneWidget);

      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).autofillHints, [
        AutofillHints.oneTimeCode,
      ]);
      await tester.enterText(field, '12 34-56');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      await _tap(tester, 'Verify email');
      expect(api.submittedCode, '123456');
      expect(tester.widget<TextField>(field).controller!.text, '123456');
      expect(find.text('5'), findsOneWidget);
      expect(
        find.textContaining('verification service is unavailable'),
        findsOneWidget,
      );

      api.verifyStatus = 400;
      await _tap(tester, 'Verify email');
      expect(find.text('That code is incorrect. Try again.'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('successful verification updates the cache and returns true', (
    tester,
  ) async {
    _cachedAccount();
    final api = _RecoveryApi()..verifyStatus = 200;
    bool? result;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => EmailVerifyScreen(api: api),
                  ),
                );
              },
              child: const Text('Open verification'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open verification'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '123456');
    await _tap(tester, 'Verify email');
    expect(find.text('Email verified'), findsOneWidget);
    final profile = jsonDecode((await StorageHelper().getUserProfile())!);
    expect(profile['email_verified'], true);
    expect(result, isNull);
    await _tap(tester, 'Done');
    expect(result, true);
  });

  testWidgets('an expired code can be replaced and starts a resend cooldown', (
    tester,
  ) async {
    _cachedAccount();
    final api = _RecoveryApi()
      ..expired = true
      ..cooldown = 0;
    await tester.pumpWidget(_app(EmailVerifyScreen(api: api)));
    await tester.pumpAndSettle();

    expect(
      find.text('This code has expired. Request a new code.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    await _tap(tester, 'Resend code');
    expect(api.resendRequests, 1);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Verification code sent.'), findsOneWidget);
    expect(find.text('New code available in'), findsOneWidget);
  });
}

Future<void> _tap(
  WidgetTester tester,
  String label, {
  VoidCallback? beforeTap,
}) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  beforeTap?.call();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void _cachedAccount() {
  FlutterSecureStorage.setMockInitialValues({
    'access_token': 'test-account-token',
    'user_profile': jsonEncode({
      'email': 'sahana@example.test',
      'email_verified': false,
    }),
  });
}

Widget _app(Widget home, {double scale = 1}) {
  SharedPreferences.setMockInitialValues({});
  return ChangeNotifierProvider(
    create: (_) => LanguageController(),
    child: MaterialApp(
      home: home,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
    ),
  );
}

class _RecoveryApi implements ApiService {
  final reset = Completer<ApiResponse>();
  String? mobile;
  String? submittedCode;
  int statusCode = 200;
  int verifyStatus = 503;
  int cooldown = 40;
  int resendRequests = 0;
  bool expired = false;

  @override
  Future<ApiResponse> post(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? body,
    Duration? timeout,
    bool requiresAuth = true,
  }) {
    expect(endpoint, '/forgot-password/request');
    expect(requiresAuth, false);
    mobile = body!['mobile'] as String;
    return reset.future;
  }

  @override
  Future<http.Response> sendAccountRequest(
    String method,
    String endpoint,
    String token, {
    Map<String, dynamic>? body,
  }) async {
    expect(token, 'test-account-token');
    if (endpoint.endsWith('/status')) {
      expect(method, 'GET');
      return http.Response(
        jsonEncode({
          'success': statusCode == 200,
          'emailVerified': false,
          'hasEmail': true,
          'emailHint': 's***@example.test',
          'hasPendingOTP': true,
          'otpExpiresAt': DateTime.now()
              .add(Duration(minutes: expired ? -1 : 9))
              .toIso8601String(),
          'attemptsRemaining': 5,
          'cooldownSeconds': cooldown,
        }),
        statusCode,
      );
    }

    if (endpoint.endsWith('/resend-otp')) {
      expect(method, 'POST');
      resendRequests++;
      return http.Response(
        jsonEncode({'success': true, 'expiresIn': 600}),
        200,
      );
    }

    expect(endpoint, '/email-verification/verify-otp');
    expect(method, 'POST');
    submittedCode = body!['otp'] as String;
    return http.Response(
      jsonEncode({
        'success': verifyStatus == 200,
        'message': verifyStatus == 400 ? 'Invalid OTP' : null,
      }),
      verifyStatus,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

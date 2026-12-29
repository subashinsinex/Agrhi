import 'dart:async';
import 'dart:convert';

import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/models/api_response.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/session_data_service.dart';
import 'package:agrhi/views/features/delete_account.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

class _Online extends ChangeNotifier implements ConnectivityController {
  @override
  bool get isOnline => true;
  @override
  bool get isSyncing => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DeletionApi extends Fake implements ApiService {
  bool removed = false;
  final requests = <String>[];
  Map<String, dynamic>? consent;
  @override
  Future<http.Response> sendAccountRequest(
    String method,
    String endpoint,
    String token, {
    Map<String, dynamic>? body,
  }) async {
    requests.add(endpoint);
    if (removed) return http.Response('{"code":"ACCOUNT_REMOVAL"}', 410);
    if (token != 'access' || method != 'POST') return http.Response('{}', 401);
    if (endpoint.endsWith('/send-otp')) {
      return http.Response('{"success":true}', 200);
    }
    if (endpoint.endsWith('/verify-otp') && body?['otp'] == '012345') {
      return http.Response('{"success":true,"verificationToken":"grant"}', 200);
    }
    if (endpoint.endsWith('/request')) {
      consent = body;
      return http.Response(
        '{"success":true,"state":"queued","receipt":"private","canCancel":true}',
        202,
      );
    }
    return http.Response('{}', 400);
  }

  @override
  Future<ApiResponse> post(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? body,
    Duration? timeout,
    bool requiresAuth = true,
  }) async {
    if (requiresAuth || body?['receipt'] != 'private') {
      return ApiResponse.clientError(404);
    }
    requests.add(endpoint);
    final cancel = endpoint.endsWith('/cancel');
    return ApiResponse.success({
      'state': cancel ? 'canceled' : 'queued',
      'canCancel': !cancel,
    }, 200);
  }
}

void main() {
  const storage = FlutterSecureStorage();
  late _DeletionApi api;
  bool pending = false;
  Future<void> open(WidgetTester tester, {bool verified = true}) async {
    api = _DeletionApi();
    FlutterSecureStorage.setMockInitialValues({
      'user_profile': jsonEncode({
        'email': 'user@example.test',
        'email_verified': verified,
      }),
      'access_token': 'access',
      'refresh_token': 'refresh',
      'local_data_user_id': 'owner',
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageController()),
          ChangeNotifierProvider<ConnectivityController>(
            create: (_) => _Online(),
          ),
        ],
        child: MaterialApp(
          home: DeleteAccountScreen.withServices(
            api: api,
            hasPendingWork: () async => pending,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('an unverified account must verify its email first', (
    tester,
  ) async {
    await open(tester, verified: false);
    expect(find.text('Verify Email'), findsOneWidget);
    expect(find.text('Send Verification Code'), findsNothing);
    expect(api.requests, isEmpty);
  });

  testWidgets(
    'OTP, pending work, explicit confirmation, receipt status and cancellation',
    (tester) async {
      await open(tester);
      await tap(tester, 'Send Verification Code');
      for (var i = 0; i < 6; i++) {
        await tester.enterText(find.byType(TextFormField).at(i), i.toString());
      }
      await tap(tester, 'Verify Identity');
      const submit = 'Submit Account Deletion Request';
      pending = true;
      await tap(tester, submit);
      expect(find.text('Submit Request'), findsNothing);
      expect(api.consent, isNull);
      pending = false;
      await tester.pump(const Duration(seconds: 5));
      await tap(tester, submit);
      await tap(tester, 'Keep Account');
      expect(api.consent, isNull);
      await tap(tester, submit);
      await tap(tester, 'Submit Request');
      expect(api.consent, {'confirmed': true, 'verificationToken': 'grant'});
      expect(await storage.read(key: 'account_deletion_receipt'), 'private');
      expect(api.requests, contains('account-deletion/status'));
      await tester.pump(const Duration(seconds: 5));
      await tap(tester, 'Cancel deletion request');
      expect(find.text('Canceled'), findsOneWidget);
      expect(await storage.read(key: 'account_deletion_receipt'), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'removal signs out, drains active work and isolates pending offline edits',
    (tester) async {
      await open(tester);
      final session = SessionCoordinator.instance;
      final service = SessionDataService(
        hasPendingWork: () async => true,
        clearData: () async => fail('pending edits discarded'),
      );
      bool? retained;
      service.observeAccountRemoval((value) => retained = value);
      final gate = Completer<void>();
      final active = session.run(() => gate.future);
      final generation = session.generation;
      api.removed = true;
      await tap(tester, 'Send Verification Code');
      expect(session.isClosing, isTrue);
      await expectLater(session.run(() async {}), throwsStateError);
      gate.complete();
      await active;
      await tester.pumpAndSettle();
      expect(retained, isTrue);
      expect(session.generation, greaterThan(generation));
      expect(await storage.read(key: 'access_token'), isNull);
      expect(await storage.read(key: 'refresh_token'), isNull);
      await expectLater(
        service.signIn(userId: 'other', accessToken: 'x', refreshToken: 'y'),
        throwsA(SessionDataService.pendingWork),
      );
      expect(await storage.read(key: 'local_data_user_id'), 'owner');
      session.signalAccountRemoval(generation);
      expect(session.isClosing, isFalse);
    },
  );
}

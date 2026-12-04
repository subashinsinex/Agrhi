import 'dart:async';

import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/models/chat_models.dart';
import 'package:agrhi/services/chat_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/ai_chat/ai_chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _question = 'How do I plan drip irrigation for vegetables?';
const _reply =
    'Check soil moisture before deciding when to irrigate.\n\nWater when the soil needs it.';

void main() {
  testWidgets('suggestions fill an editable draft and offline mode keeps it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.view.resetViewInsets);
    final chat = _FakeChat();
    final connection = _Connection(false);
    await tester.pumpWidget(_app(chat, connection, scale: 1.8));
    await tester.pumpAndSettle();

    final prompt = find.text(_question);
    await tester.dragUntilVisible(
      prompt.hitTestable(),
      find.byType(ListView).first,
      const Offset(0, -180),
    );
    await tester.tap(prompt);
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();

    expect(_draft(tester), _question);
    expect(chat.sends, 0);
    expect(tester.widget<IconButton>(_sendButton).onPressed, isNull);
    connection.setOnline(true);
    await tester.pumpAndSettle();
    expect(_draft(tester), _question);
    expect(tester.widget<IconButton>(_sendButton).onPressed, isNotNull);

    await tester.tap(_sendButton);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(chat.sends, 1);
    expect(_draft(tester), isEmpty);
    expect(find.text(_reply), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an unconfirmed send keeps its draft and recovers a saved reply',
    (tester) async {
      final response = Completer<Map<String, String>>();
      final chat = _FakeChat()..response = response.future;
      await tester.pumpWidget(_app(chat, _Connection(true)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), _question);
      await tester.pump();
      await tester.tap(_sendButton);
      await tester.pump();
      expect(find.text('AGRHI is replying'), findsOneWidget);
      final firstFrame = _dotOpacities(tester);
      expect(firstFrame, hasLength(3));
      await tester.pump(const Duration(milliseconds: 120));
      expect(_dotOpacities(tester), isNot(firstFrame));
      expect(chat.sends, 1);

      response.completeError(
        const ChatRequestFailure(
          'Reply unconfirmed',
          'Could not confirm a reply. Check for a reply before sending again.',
          deliveryUnknown: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(_draft(tester), _question);
      expect(tester.widget<IconButton>(_sendButton).onPressed, isNull);

      chat.messages = _exchange;
      await tester.tap(find.text('Check for reply'));
      await tester.pumpAndSettle();
      expect(_draft(tester), isEmpty);
      expect(find.text(_reply), findsOneWidget);
      expect(find.byTooltip('Copy reply'), findsOneWidget);
      expect(chat.sends, 1);
    },
  );

  testWidgets('an empty reply check lets the user resend the draft', (
    tester,
  ) async {
    final firstSend = Completer<Map<String, String>>();
    final chat = _FakeChat()..response = firstSend.future;
    await tester.pumpWidget(_app(chat, _Connection(true)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), _question);
    await tester.pump();
    await tester.tap(_sendButton);
    await tester.pump();
    firstSend.completeError(
      const ChatRequestFailure(
        'Reply unconfirmed',
        'Could not confirm a reply. Check for a reply before sending again.',
        deliveryUnknown: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check for reply'));
    await tester.pumpAndSettle();
    expect(
      find.text('No reply found. You can resend your draft.'),
      findsOneWidget,
    );
    expect(_draft(tester), _question);
    expect(chat.sends, 1);
    expect(tester.widget<IconButton>(_sendButton).onPressed, isNotNull);

    chat.response = null;
    await tester.tap(_sendButton);
    await tester.pump();
    expect(find.text('Check '), findsOneWidget);
    expect(find.text(_reply), findsNothing);
    await tester.pump(const Duration(milliseconds: 35));
    expect(find.text('Check soil '), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(chat.sends, 2);
    expect(_draft(tester), isEmpty);
    expect(find.text(_reply), findsOneWidget);
  });

  testWidgets('reduced motion keeps reply feedback visible without animation', (
    tester,
  ) async {
    final response = Completer<Map<String, String>>();
    final chat = _FakeChat()..response = response.future;
    await tester.pumpWidget(_app(chat, _Connection(true), reduceMotion: true));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), _question);
    await tester.pump();
    await tester.tap(_sendButton);
    await tester.pumpAndSettle();
    expect(find.text('AGRHI is replying'), findsOneWidget);
    expect(_dotOpacities(tester), [0.7, 0.7, 0.7]);

    response.complete({
      'userMessageId': 'question',
      'assistantMessageId': 'answer',
      'reply': _reply,
    });
    await tester.pump();
    await tester.pump();
    expect(find.text(_reply), findsOneWidget);
    expect(find.text('Check '), findsNothing);
  });

  testWidgets(
    'history retries failed loads and opens the selected conversation',
    (tester) async {
      final chat = _FakeChat()
        ..historyUnavailable = true
        ..messages = _exchange;
      await tester.pumpWidget(_app(chat, _Connection(true)));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Chat history'));
      await tester.pumpAndSettle();
      expect(find.text('Could not load chat history.'), findsOneWidget);
      expect(find.text('No saved chats yet'), findsNothing);

      chat.historyUnavailable = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Irrigation plan'));
      await tester.pumpAndSettle();
      expect(find.text(_reply), findsOneWidget);

      const draft = 'What about sandy soil?';
      await tester.enterText(find.byType(TextField), draft);
      await tester.tap(find.byTooltip('New chat'));
      await tester.pumpAndSettle();
      expect(_draft(tester), isEmpty);

      await tester.tap(find.byTooltip('Chat history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Irrigation plan'));
      await tester.pumpAndSettle();
      expect(_draft(tester), draft);

      SessionCoordinator.instance.invalidateAccount();
      await tester.pump();
      expect(find.text(_reply), findsNothing);
      expect(find.byType(TextField), findsNothing);
    },
  );
}

final _sendButton = find.byWidgetPredicate(
  (widget) => widget is IconButton && widget.tooltip == 'Send message',
);

String _draft(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

List<double> _dotOpacities(WidgetTester tester) => tester
    .widgetList<Opacity>(
      find.descendant(
        of: find.byKey(const ValueKey('chat-reply-dots')),
        matching: find.byType(Opacity),
      ),
    )
    .map((dot) => dot.opacity)
    .toList();

final _session = ChatSession(
  sessionId: 'irrigation',
  title: 'Irrigation plan',
  createdAt: '2026-12-03T10:00:00',
  updatedAt: '2026-12-03T10:00:00',
  messageCount: 2,
);
final _exchange = [
  ChatMessage(
    messageId: 'question',
    role: 'user',
    content: _question,
    createdAt: _session.createdAt,
  ),
  ChatMessage(
    messageId: 'answer',
    role: 'assistant',
    content: _reply,
    createdAt: _session.updatedAt,
  ),
];

class _FakeChat implements ChatService {
  @override
  final rateLimiter = ChatRateLimiter();

  int sends = 0;
  bool historyUnavailable = false;
  Future<Map<String, String>>? response;
  List<ChatMessage> messages = [];

  @override
  Future<void> init() async {}

  @override
  Future<ChatSession> createSession({String title = 'New Chat'}) async =>
      _session;

  @override
  Future<List<ChatSession>> getSessions() async {
    if (historyUnavailable) {
      throw const AppFailure(
        'Chat unavailable',
        'Could not load chat history.',
      );
    }
    return [_session];
  }

  @override
  Future<List<ChatMessage>> getMessages(String sessionId) async => messages;

  @override
  Future<Map<String, String>> sendMessage(
    String sessionId,
    String message,
  ) async {
    sends++;
    return response ??
        {
          'userMessageId': 'question',
          'assistantMessageId': 'answer',
          'reply': _reply,
        };
  }

  @override
  Future<void> deleteSession(String sessionId) async {}
}

class _Connection extends ChangeNotifier implements ConnectivityController {
  _Connection(this.isOnline);

  @override
  bool isOnline;

  void setOnline(bool value) {
    isOnline = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(
  _FakeChat chat,
  _Connection connection, {
  double scale = 1,
  bool reduceMotion = false,
}) {
  SharedPreferences.setMockInitialValues({});
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageController()),
      ChangeNotifierProvider<ConnectivityController>(create: (_) => connection),
    ],
    child: MaterialApp(
      home: AiChatScreen(service: chat),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
    ),
  );
}

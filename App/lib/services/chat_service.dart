import 'package:shared_preferences/shared_preferences.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/models/api_response.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/models/chat_models.dart';

// Sliding window rate limiter — respects 30 req/min & 14000 req/day free tier
class ChatRateLimiter {
  ChatRateLimiter({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  static const int _maxPerMinute = 28; // 2 buffer below 30
  static const int _maxPerDay = 13500; // 500 buffer below 14000

  final List<DateTime> _minuteWindow = [];
  int _dailyCount = 0;
  String _dailyDate = '';

  // Load persisted daily count from storage
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _clock().toIso8601String().substring(0, 10);
    _dailyDate = prefs.getString('chat_daily_date') ?? '';
    _dailyCount = _dailyDate == today
        ? (prefs.getInt('chat_daily_count') ?? 0)
        : 0;
    if (_dailyDate != today) {
      _dailyDate = today;
      await _persist(prefs);
    }
  }

  Future<void> _persist([SharedPreferences? prefs]) async {
    prefs ??= await SharedPreferences.getInstance();
    await prefs.setInt('chat_daily_count', _dailyCount);
    await prefs.setString('chat_daily_date', _dailyDate);
  }

  // Returns null if safe to send, or Duration to wait
  Duration? checkLimit() {
    final now = _clock();
    _rollOverDay(now);
    _minuteWindow.removeWhere((t) => now.difference(t).inSeconds >= 60);

    if (_dailyCount >= _maxPerDay) return const Duration(hours: 24);

    if (_minuteWindow.length >= _maxPerMinute) {
      final oldest = _minuteWindow.first;
      final waitSecs = 60 - now.difference(oldest).inSeconds + 1;
      return Duration(seconds: waitSecs.clamp(1, 60));
    }

    return null;
  }

  // Count each provider request attempt.
  Future<void> record() async {
    final now = _clock();
    _rollOverDay(now);
    _minuteWindow.add(now);
    _dailyCount++;
    await _persist();
  }

  void _rollOverDay(DateTime now) {
    final today = now.toIso8601String().substring(0, 10);
    if (_dailyDate != today) {
      _dailyDate = today;
      _dailyCount = 0;
    }
  }

  bool get isDailyLimitHit {
    checkLimit();
    return _dailyCount >= _maxPerDay;
  }

  int get dailyRemaining {
    checkLimit();
    return _maxPerDay - _dailyCount;
  }

  int get minuteRemaining {
    checkLimit();
    return _maxPerMinute - _minuteWindow.length;
  }
}

class ChatRequestFailure extends AppFailure {
  const ChatRequestFailure(
    super.title,
    super.message, {
    this.deliveryUnknown = false,
  });

  final bool deliveryUnknown;
}

class ChatService {
  ChatService._();
  static final instance = ChatService._();

  final rateLimiter = ChatRateLimiter();
  Future<void>? _initializing;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    await (_initializing ??= rateLimiter.init().whenComplete(
      () => _initializing = null,
    ));
    _initialized = true;
  }

  Future<List<ChatSession>> getSessions() async {
    final response = await ApiService.instance.get(
      '/chatbot/getSessions',
      requiresAuth: true,
    );
    _checkResponse(response, 'Could not load chat history.');
    final data = response.data as List<dynamic>;
    return data
        .map((json) => ChatSession.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  Future<ChatSession> createSession({String title = 'New Chat'}) async {
    final response = await ApiService.instance.post(
      '/chatbot/createSession',
      body: {'title': title},
      requiresAuth: true,
    );
    _checkResponse(response, 'Could not start a chat.');
    final session = ChatSession.fromJson(response.data as Map<String, dynamic>);
    if (session.sessionId.isEmpty) {
      throw const FormatException('Missing chat ID');
    }
    return session;
  }

  Future<List<ChatMessage>> getMessages(String sessionId) async {
    final response = await ApiService.instance.get(
      '/chatbot/getMessages/${Uri.encodeComponent(sessionId)}',
      requiresAuth: true,
    );
    _checkResponse(response, 'Could not load this conversation.');
    final data = response.data as List<dynamic>;
    return data
        .map((json) => ChatMessage.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, String>> sendMessage(
    String sessionId,
    String message,
  ) => SessionCoordinator.instance.run(() async {
    await rateLimiter.record();
    if (SessionCoordinator.instance.isClosing) {
      throw const ChatRequestFailure(
        'Chat unavailable',
        'Sign in again to send a message.',
      );
    }
    final response = await ApiService.instance.post(
      '/chatbot/chat/${Uri.encodeComponent(sessionId)}',
      body: {'message': message},
      requiresAuth: true,
    );
    _checkResponse(response, 'Could not send the message.', sending: true);
    final data = response.data;
    if (data is! Map ||
        data['reply'] is! String ||
        (data['reply'] as String).trim().isEmpty) {
      throw const ChatRequestFailure(
        'Reply unconfirmed',
        'Could not confirm a reply. Check for a reply before sending again.',
        deliveryUnknown: true,
      );
    }
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return {
      'reply': data['reply'] as String,
      'userMessageId': data['userMessageId']?.toString() ?? 'user_$timestamp',
      'assistantMessageId':
          data['assistantMessageId']?.toString() ?? 'ai_$timestamp',
    };
  });

  Future<void> deleteSession(String sessionId) async {
    final response = await ApiService.instance.delete(
      '/chatbot/deleteSession/${Uri.encodeComponent(sessionId)}',
      requiresAuth: true,
    );
    _checkResponse(response, 'Could not delete this conversation.');
  }

  void _checkResponse(
    ApiResponse response,
    String message, {
    bool sending = false,
  }) {
    if (response.isSuccess) return;
    if (response.isAccountRemoved ||
        response.isUnauthenticated ||
        response.isUnauthorized) {
      throw const ChatRequestFailure(
        'Sign-in required',
        'Sign in again to use AI Chatbot.',
      );
    }
    if (response.isOffline) throw AppFailure.offline;
    if (response.statusCode == 429) {
      throw const ChatRequestFailure(
        'Chat limit reached',
        'Wait a moment before trying again.',
      );
    }
    if (sending &&
        [
          ApiErrorType.timeout,
          ApiErrorType.network,
          ApiErrorType.server,
          ApiErrorType.format,
          ApiErrorType.unknown,
        ].contains(response.errorType)) {
      throw const ChatRequestFailure(
        'Reply unconfirmed',
        'Could not confirm a reply. Check for a reply before sending again.',
        deliveryUnknown: true,
      );
    }
    throw ChatRequestFailure('Chat unavailable', message);
  }
}

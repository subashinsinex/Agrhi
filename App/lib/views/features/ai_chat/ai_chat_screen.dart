import 'dart:async';

import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/models/chat_models.dart';
import 'package:agrhi/services/chat_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

part 'chat_history_sheet.dart';

const _background = Color(0xFFF3F5EF);
const _ink = Color(0xFF183B2B);
const _border = Color(0xFFDCE4D8);

class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, this.service});

  final ChatService? service;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

typedef _UnconfirmedPrompt = ({String text, Set<String> previousMessageIds});

class _AiChatScreenState extends State<AiChatScreen> {
  late final ChatService _chat = widget.service ?? ChatService.instance;
  final _account = SessionCoordinator.instance;
  late final int _generation;
  final _composer = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _drafts = <String?, String>{};
  final _unconfirmedPrompts = <String, _UnconfirmedPrompt>{};
  final _revealedText = ValueNotifier<String?>(null);
  Timer? _replyRevealTimer;

  ChatSession? _conversation;
  List<ChatMessage> _messages = [];
  String? _arrivingReplyId;
  String? _pendingPrompt;
  String? _notice;
  bool _sending = false;
  bool _loading = false;
  bool _loadFailed = false;
  bool _showLatest = false;
  bool _morePrompts = false;
  int _loadRequest = 0;
  int _secondsLeft = 0;
  Timer? _limitTimer;

  static const _prompts = [
    (
      Icons.water_drop_outlined,
      'How do I plan drip irrigation for vegetables?',
    ),
    (Icons.eco_outlined, 'Why are my crop leaves turning yellow?'),
    (Icons.science_outlined, 'How do I collect a soil sample for testing?'),
    (Icons.calendar_month_outlined, 'Which crops grow well in the monsoon?'),
    (Icons.grass_outlined, 'What are the benefits of rotating crops?'),
    (Icons.bug_report_outlined, 'How can I spot aphids on my plants?'),
    (Icons.compost_outlined, 'How do I make compost from farm waste?'),
    (Icons.agriculture_outlined, 'When is the best time to plant onions?'),
  ];

  bool get _sameAccount => mounted && _generation == _account.generation;
  bool get _activeAccount => _sameAccount && !_account.isClosing;
  String? get _conversationId => _conversation?.sessionId;
  bool get _needsReplyCheck => _unconfirmedPrompts.containsKey(_conversationId);

  @override
  void initState() {
    super.initState();
    _generation = _account.generation;
    _account.accountChanges.addListener(_onAccountChanged);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _account.accountChanges.removeListener(_onAccountChanged);
    _limitTimer?.cancel();
    _composer.dispose();
    _focus.dispose();
    _scroll.dispose();
    _replyRevealTimer?.cancel();
    _revealedText.dispose();
    super.dispose();
  }

  void _onAccountChanged() {
    _limitTimer?.cancel();
    _finishReplyReveal();
    _composer.clear();
    _focus.unfocus();
    _drafts.clear();
    _unconfirmedPrompts.clear();
    setState(() {
      _conversation = null;
      _messages = [];
      _arrivingReplyId = null;
      _pendingPrompt = null;
      _notice = null;
    });
  }

  void _onScroll() {
    final showLatest = _scroll.offset > 140;
    if (showLatest != _showLatest) setState(() => _showLatest = showLatest);
  }

  void _goToLatest({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_sameAccount || !_scroll.hasClients) return;
      if (animate && !MediaQuery.disableAnimationsOf(context)) {
        unawaited(
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          ),
        );
      } else {
        _scroll.jumpTo(0);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _switchConversation(ChatSession? session, {bool saveDraft = true}) {
    if (!_activeAccount || _sending || _conversationId == session?.sessionId) {
      return;
    }
    _finishReplyReveal();
    if (saveDraft) _drafts[_conversationId] = _composer.text;
    _setDraft(_drafts[session?.sessionId] ?? '');
    _focus.unfocus();
    _loadRequest++;
    setState(() {
      _conversation = session;
      _messages = [];
      _arrivingReplyId = null;
      _notice = null;
      _loading = false;
      _loadFailed = false;
      _showLatest = false;
    });
    if (session != null) unawaited(_loadConversation(session));
  }

  Future<void> _loadConversation(ChatSession session) async {
    if (!_activeAccount || _sending || _loading) return;
    final request = ++_loadRequest;
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final messages = await _chat.getMessages(session.sessionId);
      if (!_activeAccount || request != _loadRequest) return;

      final unconfirmed = _unconfirmedPrompts.remove(session.sessionId);
      if (unconfirmed != null) {
        final savedPrompt = messages.any(
          (message) =>
              message.role == 'user' &&
              message.content == unconfirmed.text &&
              !unconfirmed.previousMessageIds.contains(message.messageId),
        );
        if (savedPrompt && _composer.text.trim() == unconfirmed.text) {
          _composer.clear();
        }
        _notice = savedPrompt
            ? 'Reply recovered from chat history.'
            : 'No reply found. You can resend your draft.';
      }
      setState(() => _messages = List.of(messages));
      _goToLatest();
    } catch (error) {
      if (_activeAccount && request == _loadRequest) {
        setState(() {
          _loadFailed = true;
          _notice = _failureText(error, 'Could not load this conversation.');
        });
      }
    } finally {
      if (_sameAccount && request == _loadRequest) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _openHistory() async {
    if (!_activeAccount || _sending) return;
    _focus.unfocus();
    final selected = await showModalBottomSheet<ChatSession>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: _background,
      builder: (context) => ValueListenableBuilder<int>(
        valueListenable: _account.accountChanges,
        builder: (context, generation, _) => generation != _generation
            ? const SizedBox.shrink()
            : _ChatHistorySheet(
                service: _chat,
                selectedId: _conversationId,
                onDeleted: _onConversationDeleted,
              ),
      ),
    );
    if (selected != null && _activeAccount) {
      if (selected.sessionId == _conversationId) {
        if (_loadFailed || _needsReplyCheck) await _loadConversation(selected);
      } else {
        _switchConversation(selected);
      }
    }
  }

  void _onConversationDeleted(String sessionId) {
    if (!_activeAccount) return;
    _drafts.remove(sessionId);
    _unconfirmedPrompts.remove(sessionId);
    if (_conversationId == sessionId) {
      _switchConversation(null, saveDraft: false);
    }
  }

  void _setDraft(String value) {
    _composer.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  Future<void> _usePrompt(String prompt) async {
    if (!_activeAccount || _sending || _loading || _needsReplyCheck) return;
    _setDraft(prompt);
    _focus.requestFocus();
    final language = context.read<LanguageController>();
    final locale = language.currentLocale;
    final request = _loadRequest;
    if (locale.languageCode == 'en') return;
    try {
      final translated = await language.translateWithValidation(prompt);
      if (_activeAccount &&
          !_sending &&
          request == _loadRequest &&
          _composer.text == prompt &&
          language.currentLocale == locale) {
        _setDraft(translated);
      }
    } catch (_) {
      // The original prompt remains editable.
    }
  }

  Future<void> _send() async {
    final prompt = _composer.text.trim();
    if (!_activeAccount ||
        _sending ||
        _loading ||
        _loadFailed ||
        _needsReplyCheck ||
        _secondsLeft > 0 ||
        prompt.isEmpty ||
        !context.read<ConnectivityController>().isOnline) {
      return;
    }
    _finishReplyReveal();
    setState(() {
      _sending = true;
      _notice = null;
      _arrivingReplyId = null;
    });
    _goToLatest();

    try {
      await _chat.init();
      if (!_activeAccount) return;
      final wait = _chat.rateLimiter.checkLimit();
      if (wait != null) {
        _showLimit(wait);
        return;
      }

      final title = prompt.characters.take(40).toString();
      final session =
          _conversation ??
          await _chat.createSession(
            title: title == prompt ? title : '$title\u2026',
          );
      if (!_activeAccount) return;
      setState(() {
        _conversation = session;
        _pendingPrompt = prompt;
      });
      _drafts.remove(null);
      _composer.clear();
      _goToLatest();

      final result = await _chat.sendMessage(session.sessionId, prompt);
      if (!mounted || !_activeAccount) return;
      final timestamp = DateTime.now().toIso8601String();
      final replyId = result['assistantMessageId']!;
      final reply = result['reply']!;
      final animateReply = !MediaQuery.disableAnimationsOf(context);
      final followLatest = !_scroll.hasClients || _scroll.offset < 100;
      setState(() {
        _arrivingReplyId = animateReply ? replyId : null;
        _messages.addAll([
          ChatMessage(
            messageId: result['userMessageId']!,
            role: 'user',
            content: prompt,
            createdAt: timestamp,
          ),
          ChatMessage(
            messageId: replyId,
            role: 'assistant',
            content: reply,
            createdAt: timestamp,
          ),
        ]);
      });
      if (animateReply) _startReplyReveal(reply);
      if (followLatest) _goToLatest();
    } catch (error) {
      if (!_activeAccount) return;
      if (_pendingPrompt != null) _setDraft(prompt);
      final id = _conversationId;
      if (id != null && error is ChatRequestFailure && error.deliveryUnknown) {
        _unconfirmedPrompts[id] = (
          text: prompt,
          previousMessageIds: _messages
              .map((message) => message.messageId)
              .toSet(),
        );
      }
      setState(
        () => _notice = _failureText(error, 'Could not send your message.'),
      );
    } finally {
      if (_sameAccount) {
        setState(() {
          _sending = false;
          _pendingPrompt = null;
        });
      }
    }
  }

  void _startReplyReveal(String reply) {
    final wordEnds = RegExp(
      r'\S+\s*',
      unicode: true,
    ).allMatches(reply).map((word) => word.end).toList(growable: false);
    if (wordEnds.length < 2) return;

    _revealedText.value = reply.substring(0, wordEnds.first);
    var word = 1;
    _replyRevealTimer = Timer.periodic(const Duration(milliseconds: 35), (_) {
      if (word == wordEnds.length - 1) {
        _finishReplyReveal();
      } else {
        _revealedText.value = reply.substring(0, wordEnds[word]);
        word++;
      }
    });
  }

  void _finishReplyReveal() {
    _replyRevealTimer?.cancel();
    _replyRevealTimer = null;
    _revealedText.value = null;
  }

  void _showLimit(Duration wait) {
    if (_chat.rateLimiter.isDailyLimitHit) {
      setState(
        () => _notice = 'Daily chat limit reached. Your draft is still here.',
      );
      return;
    }
    _limitTimer?.cancel();
    final remaining = Stopwatch()..start();
    setState(() => _secondsLeft = (wait.inMilliseconds / 1000).ceil());
    _limitTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_sameAccount) {
        timer.cancel();
        return;
      }
      final seconds = ((wait - remaining.elapsed).inMilliseconds / 1000).ceil();
      setState(() => _secondsLeft = seconds.clamp(0, _secondsLeft));
      if (seconds <= 0) timer.cancel();
    });
  }

  Future<void> _copy(String text) async {
    if (!_activeAccount) return;
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      message = 'Reply copied';
    } catch (_) {
      message = 'Could not copy the reply.';
    }
    if (!mounted || !_activeAccount) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: SmartReTranslator(text: message)));
  }

  @override
  Widget build(BuildContext context) {
    final online = context.select<ConnectivityController, bool>(
      (c) => c.isOnline,
    );
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        foregroundColor: _ink,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: AppSystemUi.overlayStyle,
        title: const SmartReTranslator(
          text: 'AI Chatbot',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Chat history',
            onPressed: _activeAccount && !_sending ? _openHistory : null,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: 'New chat',
            onPressed: _activeAccount && !_sending && _conversation != null
                ? () => _switchConversation(null)
                : null,
            icon: const Icon(Icons.add_comment_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: !_sameAccount
            ? const Center(
                child: SmartReTranslator(
                  text: 'Sign in again to use AI Chatbot.',
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    children: [
                      if (!online)
                        const _ChatNotice(
                          icon: Icons.cloud_off_outlined,
                          message:
                              'You’re offline. You can keep writing your draft.',
                        ),
                      if (_conversation case final session?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 5, 16, 4),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              session.title,
                              style: Theme.of(
                                context,
                              ).textTheme.titleSmall?.copyWith(color: _ink),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _buildConversation(),
                            if (_showLatest &&
                                _messages.isNotEmpty &&
                                !_loading)
                              PositionedDirectional(
                                end: 16,
                                bottom: 10,
                                child: IconButton.filledTonal(
                                  tooltip: 'Jump to latest message',
                                  onPressed: () => _goToLatest(animate: true),
                                  icon: const Icon(
                                    Icons.arrow_downward_rounded,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if ((!_loadFailed || _messages.isNotEmpty) &&
                          (_notice != null || _needsReplyCheck))
                        _ChatNotice(
                          icon: Icons.info_outline_rounded,
                          message:
                              _notice ??
                              'Check for a reply before sending again.',
                          action: _needsReplyCheck && online && !_loading
                              ? TextButton(
                                  onPressed: () =>
                                      _loadConversation(_conversation!),
                                  child: const SmartReTranslator(
                                    text: 'Check for reply',
                                  ),
                                )
                              : null,
                        ),
                      _buildComposer(online),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildConversation() {
    if (_loading && _messages.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          semanticsLabel: 'Loading conversation',
        ),
      );
    }
    if (_loadFailed && _messages.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: LoadErrorNotice(
            message: _notice ?? 'Could not load this conversation.',
            onRetry: () => _loadConversation(_conversation!),
          ),
        ),
      );
    }
    if (_messages.isEmpty && !_sending) return _buildWelcome();

    final pending = _pendingPrompt;
    final added = (_sending ? 1 : 0) + (pending == null ? 0 : 1);
    return ListView.builder(
      reverse: true,
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      itemCount: _messages.length + added,
      itemBuilder: (context, index) {
        if (_sending && index == 0) {
          return _ChatNotice(
            icon: Icons.hourglass_top_rounded,
            message: pending == null
                ? 'Preparing your message'
                : 'AGRHI is replying',
            trailing: pending == null ? null : const _ReplyDots(),
          );
        }
        final messageIndex = index - added;
        if (messageIndex < 0) {
          return _MessageBubble(text: pending!, fromUser: true);
        }
        final message = _messages[_messages.length - 1 - messageIndex];
        final fromUser = message.role == 'user';
        return _MessageBubble(
          text: message.content,
          fromUser: fromUser,
          createdAt: DateTime.tryParse(message.createdAt)?.toLocal(),
          onCopy: fromUser ? null : () => _copy(message.content),
          revealedText:
              !fromUser &&
                  message.messageId == _arrivingReplyId &&
                  !MediaQuery.disableAnimationsOf(context)
              ? _revealedText
              : null,
        );
      },
    );
  }

  Widget _buildWelcome() {
    final text = Theme.of(context).textTheme;
    final prompts = _morePrompts ? _prompts.skip(4) : _prompts.take(4);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ColoredBox(
            color: _ink,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Image.asset(
                    'assets/images/dashboard_bg.jpg',
                    fit: BoxFit.cover,
                    alignment: Alignment.bottomCenter,
                    cacheWidth: 1200,
                    excludeFromSemantics: true,
                  ),
                ),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.centerStart,
                        end: AlignmentDirectional.centerEnd,
                        colors: [Color(0xF9142F23), Color(0xAD142F23)],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: SmartReTranslator(
                          text: 'Ask AGRHI',
                          style: text.headlineSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SmartReTranslator(
                        text:
                            'Get help with crops, soil, irrigation and pests.',
                        style: text.bodyMedium?.copyWith(
                          color: const Color(0xFFE7F0E0),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: Semantics(
                header: true,
                child: SmartReTranslator(
                  text: 'Suggested questions',
                  style: text.titleMedium,
                ),
              ),
            ),
            Flexible(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => setState(() => _morePrompts = !_morePrompts),
                  child: const SmartReTranslator(text: 'More ideas'),
                ),
              ),
            ),
          ],
        ),
        for (final (icon, question) in prompts)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
                side: const BorderSide(color: _border),
              ),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
                contentPadding: const EdgeInsetsDirectional.fromSTEB(
                  12,
                  0,
                  8,
                  0,
                ),
                leading: Icon(icon, color: AppColors.primaryGreen, size: 21),
                title: SmartReTranslator(
                  text: question,
                  style: text.bodyMedium,
                ),
                trailing: const Icon(Icons.edit_outlined, size: 17),
                onTap: _needsReplyCheck ? null : () => _usePrompt(question),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildComposer(bool online) {
    final sendEnabled =
        online &&
        !_sending &&
        !_loading &&
        !_loadFailed &&
        !_needsReplyCheck &&
        _secondsLeft == 0;
    return Material(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
        child: Column(
          children: [
            if (_secondsLeft > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SmartReTranslator(
                  text: 'Try sending in $_secondsLeft seconds',
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _composer,
                    focusNode: _focus,
                    readOnly: _sending,
                    minLines: 1,
                    maxLines: 4,
                    // The server accepts up to 8000 UTF-16 units per message.
                    inputFormatters: [LengthLimitingTextInputFormatter(4000)],
                    textCapitalization: TextCapitalization.sentences,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hint: const SmartReTranslator(
                        text: 'Ask a farming question',
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF7F9F5),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 13,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: AppColors.primaryGreen,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _composer,
                  builder: (context, value, _) => IconButton.filled(
                    tooltip: 'Send message',
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                    onPressed: sendEnabled && value.text.trim().isNotEmpty
                        ? _send
                        : null,
                    icon: const Icon(Icons.send_rounded, size: 21),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _failureText(Object error, String fallback) =>
    error is AppFailure ? error.message : fallback;

class _ChatNotice extends StatelessWidget {
  const _ChatNotice({
    required this.icon,
    required this.message,
    this.action,
    this.trailing,
  });

  final IconData icon;
  final String message;
  final Widget? action;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFE6EDE2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: AppColors.primaryGreen, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: SmartReTranslator(
                      text: message,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
                if (trailing case final indicator?) ...[
                  const SizedBox(width: 8),
                  indicator,
                ],
              ],
            ),
            if (action case final button?)
              Align(alignment: AlignmentDirectional.centerEnd, child: button),
          ],
        ),
      ),
    ),
  );
}

class _ReplyDots extends StatefulWidget {
  const _ReplyDots();

  @override
  State<_ReplyDots> createState() => _ReplyDotsState();
}

class _ReplyDotsState extends State<_ReplyDots>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    const dot = DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.primaryGreen,
        shape: BoxShape.circle,
      ),
      child: SizedBox.square(dimension: 6),
    );
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) => Row(
          key: const ValueKey('chat-reply-dots'),
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            for (var index = 0; index < 3; index++)
              Opacity(
                opacity: reducedMotion ? 0.7 : _dotOpacity(index),
                child: dot,
              ),
          ],
        ),
      ),
    );
  }

  double _dotOpacity(int index) {
    final phase = (_pulse.value - index / 3) % 1;
    return 1 - 0.65 * (2 * phase - 1).abs();
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.text,
    required this.fromUser,
    this.createdAt,
    this.onCopy,
    this.revealedText,
  });

  final String text;
  final bool fromUser;
  final DateTime? createdAt;
  final VoidCallback? onCopy;
  final ValueListenable<String?>? revealedText;

  Widget _buildText(TextStyle? style) {
    final fullText = SelectableText(text, style: style);
    final reveal = revealedText;
    if (reveal == null) return fullText;

    return ValueListenableBuilder<String?>(
      valueListenable: reveal,
      child: fullText,
      builder: (context, visible, child) => visible == null
          ? child!
          : Semantics(
              label: text,
              excludeSemantics: true,
              child: Text(visible, style: style),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final time = createdAt;
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: LayoutBuilder(
        builder: (context, space) => Align(
          alignment: fromUser
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: space.maxWidth * (fromUser ? 0.83 : 0.96),
            ),
            child: Material(
              color: fromUser ? const Color(0xFF24543B) : Colors.white,
              shape: RoundedRectangleBorder(
                side: BorderSide(
                  color: fromUser ? Colors.transparent : _border,
                ),
                borderRadius: BorderRadiusDirectional.only(
                  topStart: const Radius.circular(16),
                  topEnd: const Radius.circular(16),
                  bottomStart: Radius.circular(fromUser ? 16 : 5),
                  bottomEnd: Radius.circular(fromUser ? 5 : 16),
                ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(13, fromUser ? 11 : 0, 13, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!fromUser)
                      Row(
                        children: [
                          const Icon(
                            Icons.eco_outlined,
                            size: 18,
                            color: AppColors.primaryGreen,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'AGRHI',
                              style: theme.labelLarge?.copyWith(color: _ink),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy reply',
                            onPressed: onCopy,
                            icon: const Icon(Icons.copy_outlined, size: 17),
                          ),
                        ],
                      ),
                    _buildText(
                      theme.bodyMedium?.copyWith(
                        color: fromUser ? Colors.white : _ink,
                        height: 1.45,
                      ),
                    ),
                    if (time != null) ...[
                      const SizedBox(height: 5),
                      Text(
                        TimeOfDay.fromDateTime(time).format(context),
                        style: theme.bodySmall?.copyWith(
                          color: fromUser
                              ? const Color(0xFFDCEBDA)
                              : const Color(0xFF52685A),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

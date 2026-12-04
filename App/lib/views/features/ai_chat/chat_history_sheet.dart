part of 'ai_chat_screen.dart';

class _ChatHistorySheet extends StatefulWidget {
  const _ChatHistorySheet({
    required this.service,
    required this.selectedId,
    required this.onDeleted,
  });

  final ChatService service;
  final String? selectedId;
  final ValueChanged<String> onDeleted;

  @override
  State<_ChatHistorySheet> createState() => _ChatHistorySheetState();
}

class _ChatHistorySheetState extends State<_ChatHistorySheet> {
  late Future<List<ChatSession>> _sessions = widget.service.getSessions();
  final _deleted = <String>{};
  bool _deleting = false;
  String? _deleteError;

  void _refresh() {
    final sessions = widget.service.getSessions();
    setState(() {
      _sessions = sessions;
      _deleteError = null;
    });
  }

  Future<void> _delete(ChatSession session) async {
    if (_deleting) return;
    setState(() {
      _deleting = true;
      _deleteError = null;
    });
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const SmartReTranslator(text: 'Delete conversation?'),
          content: const SmartReTranslator(
            text: 'This chat will be removed from your history.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const SmartReTranslator(text: 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB3261E),
              ),
              child: const SmartReTranslator(text: 'Delete'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;

      await widget.service.deleteSession(session.sessionId);
      if (!mounted) return;
      setState(() => _deleted.add(session.sessionId));
      widget.onDeleted(session.sessionId);
    } catch (error) {
      if (mounted) {
        setState(
          () => _deleteError = _failureText(
            error,
            'Could not delete this conversation.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_deleting,
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.67,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(18, 0, 10, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: SmartReTranslator(
                          text: 'Chat history',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh chat history',
                      onPressed: _deleting ? null : _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      onPressed: _deleting
                          ? null
                          : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              if (_deleting)
                const LinearProgressIndicator(
                  minHeight: 2,
                  semanticsLabel: 'Updating chat history',
                ),
              if (_deleteError case final error?)
                _ChatNotice(icon: Icons.error_outline_rounded, message: error),
              Expanded(
                child: FutureBuilder<List<ChatSession>>(
                  future: _sessions,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: 'Loading chat history',
                        ),
                      );
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: LoadErrorNotice(
                          message: _failureText(
                            snapshot.error!,
                            'Could not load chat history.',
                          ),
                          onRetry: _refresh,
                        ),
                      );
                    }
                    final sessions = snapshot.requireData
                        .where((s) => !_deleted.contains(s.sessionId))
                        .toList();
                    if (sessions.isEmpty) {
                      return const Center(
                        child: SmartReTranslator(text: 'No saved chats yet'),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      itemCount: sessions.length,
                      itemBuilder: (context, index) =>
                          _sessionTile(sessions[index]),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _sessionTile(ChatSession session) {
    final date = DateTime.tryParse(session.updatedAt)?.toLocal();
    final selected = widget.selectedId == session.sessionId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected ? const Color(0xFFE6EDE2) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          selected: selected,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: const Icon(
            Icons.forum_outlined,
            color: AppColors.primaryGreen,
          ),
          title: Text(
            session.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: date == null
              ? null
              : Text(MaterialLocalizations.of(context).formatMediumDate(date)),
          onTap: _deleting ? null : () => Navigator.pop(context, session),
          trailing: IconButton(
            tooltip: 'Delete conversation',
            onPressed: _deleting ? null : () => _delete(session),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ),
      ),
    );
  }
}

import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/user_safety_service.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/report_content_dialog.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/shared/user_safety_actions.dart';
import 'package:flutter/material.dart';

class AccountSafetyScreen extends StatefulWidget {
  const AccountSafetyScreen({super.key, this.notices = false});

  final bool notices;

  @override
  State<AccountSafetyScreen> createState() => _AccountSafetyScreenState();
}

class _AccountSafetyScreenState extends State<AccountSafetyScreen> {
  static const _systemNotices = {
    'Community participation is restricted. Contact AGRHI support.',
    'Community participation has been restored.',
    'Marketplace publication is restricted. Contact AGRHI support.',
    'Marketplace publication has been restored.',
  };
  final _generation = SessionCoordinator.instance.generation;
  final _safety = UserSafetyService.instance;
  final _items = <Map<String, dynamic>>[];
  final _acknowledging = <String>{};
  String? _cursor;
  String? _error;
  bool _loading = false;

  bool get _active => mounted && _safety.isCurrent(_generation);

  @override
  void initState() {
    super.initState();
    SessionCoordinator.instance.accountChanges.addListener(_clearAccount);
    _load();
  }

  @override
  void dispose() {
    SessionCoordinator.instance.accountChanges.removeListener(_clearAccount);
    super.dispose();
  }

  void _clearAccount() {
    setState(() {
      _items.clear();
      _acknowledging.clear();
      _cursor = null;
      _loading = false;
      _error = null;
    });
  }

  Future<void> _load({bool more = false}) async {
    if (_loading || !_active) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _safety.page(
        widget.notices ? 'my-notices' : 'blocks',
        cursor: more ? _cursor : null,
      );
      if (!_active) return;
      setState(() {
        if (!more) _items.clear();
        _items.addAll(result.items);
        _cursor = result.cursor;
      });
    } catch (error) {
      if (_active) setState(() => _error = AppFailure.from(error).message);
    } finally {
      if (_active) setState(() => _loading = false);
    }
  }

  Future<void> _acknowledge(Map<String, dynamic> notice) async {
    final id = notice['id'] as String;
    if (!_active || !_acknowledging.add(id)) return;
    setState(() {});
    try {
      await _safety.readNotice(id);
      if (_active) {
        setState(() => notice['read_at'] = DateTime.now().toIso8601String());
      }
    } catch (error) {
      if (mounted && _safety.isCurrent(_generation)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: SmartReTranslator(text: AppFailure.from(error).message),
          ),
        );
      }
    } finally {
      if (_active) setState(() => _acknowledging.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.notices ? 'Account notices' : 'Blocked users';
    return Scaffold(
      appBar: CustomAppBar(title: title, showOnlineStatus: true),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: _items.length + 1,
          itemBuilder: (context, index) {
            if (index < _items.length) {
              final item = _items[index];
              final id = item['id'] as String;
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.notices)
                        _noticeText(item['member_message'] as String)
                      else
                        Text(
                          item['display_name'] as String? ?? 'AGRHI member',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      if (widget.notices && item['read_at'] == null)
                        TextButton(
                          onPressed: _acknowledging.contains(id)
                              ? null
                              : () => _acknowledge(item),
                          child: const SmartReTranslator(text: 'Mark as read'),
                        ),
                      if (!widget.notices)
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: () async {
                                if (!_active) return;
                                final result = await updateBlock(
                                  context,
                                  id,
                                  blocked: false,
                                );
                                if (_active && result) {
                                  setState(
                                    () => _items.removeWhere(
                                      (row) => row['id'] == id,
                                    ),
                                  );
                                }
                              },
                              child: const SmartReTranslator(
                                text: 'Unblock user',
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                if (mounted && _safety.isCurrent(_generation)) {
                                  showReportContentDialog(
                                    context,
                                    contentType: 'user',
                                    contentId: id,
                                  );
                                }
                              },
                              child: const SmartReTranslator(
                                text: 'Report user',
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            }
            if (_loading) {
              return const Center(child: CircularProgressIndicator());
            }
            final error = _error;
            if (error != null) {
              return LoadErrorNotice(
                message: error,
                onRetry: () => _load(more: _items.isNotEmpty),
              );
            }
            if (_cursor != null) {
              return TextButton(
                onPressed: () => _load(more: true),
                child: const SmartReTranslator(text: 'Load more'),
              );
            }
            if (_items.isEmpty) {
              return Center(
                child: SmartReTranslator(
                  text: widget.notices
                      ? 'No account notices'
                      : 'You have no blocked users',
                ),
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _noticeText(String message) => _systemNotices.contains(message)
      ? SmartReTranslator(text: message)
      : Text(message);
}

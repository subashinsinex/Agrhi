import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:flutter/material.dart';
import 'package:agrhi/services/report_service.dart';

class MyReportedContentScreen extends StatefulWidget {
  const MyReportedContentScreen({super.key});

  @override
  State<MyReportedContentScreen> createState() =>
      _MyReportedContentScreenState();
}

class _MyReportedContentScreenState extends State<MyReportedContentScreen> {
  late Future<List<Map<String, dynamic>>> _items;

  @override
  void initState() {
    super.initState();
    _items = ReportService.getMyReportedContent();
  }

  Future<void> _contactAdmin(Map<String, dynamic> item) async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => const _ContactAdminDialog(),
    );
    if (message == null || !mounted) return;
    try {
      await ReportService.contactAdmin(
        moderationId: item['moderation_id'].toString(),
        message: message,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Request sent. Check Help & Support → History for the admin reply.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(e).message)));
      }
    }
  }

  Future<void> _refresh() async {
    final request = ReportService.getMyReportedContent();
    setState(() => _items = request);
    // Keep the refresh indicator visible until the request completes. The
    // FutureBuilder continues to own and display any resulting error.
    try {
      await request;
    } catch (_) {}
  }

  String _label(String type) => switch (type) {
    'farm_product' => 'Farm product',
    'retail_product' => 'Retail product',
    'community_post' => 'Community post',
    'community_comment' => 'Community comment',
    _ => 'Content',
  };

  String _status(String value) => switch (value) {
    'visible' => 'Visible',
    'hidden' => 'Hidden from others',
    'suspended' => 'Suspended',
    'removed' => 'Removed',
    _ => 'Under review',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const CustomAppBar(
      title: 'My reported content',
      showOnlineStatus: false,
    ),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _items,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: LoadErrorNotice(
              message: 'Could not load your reported content.',
              onRetry: _refresh,
            ),
          );
        }
        final items = snapshot.data ?? const [];
        if (items.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'You have no reported content.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final title = (item['title'] ?? '').toString().trim();
              final description = (item['description'] ?? '').toString().trim();
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _label(item['content_type']?.toString() ?? ''),
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                          Text(
                            '${item['report_count'] ?? 0} reports',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        title.isEmpty ? 'Reported content' : title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (description.isNotEmpty && description != title)
                        Text(
                          description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _status(item['status']?.toString() ?? ''),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          TextButton.icon(
                            onPressed: () => _contactAdmin(item),
                            icon: const Icon(Icons.support_agent, size: 18),
                            label: const Text('Contact admin'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    ),
  );
}

class _ContactAdminDialog extends StatefulWidget {
  const _ContactAdminDialog();

  @override
  State<_ContactAdminDialog> createState() => _ContactAdminDialogState();
}

class _ContactAdminDialogState extends State<_ContactAdminDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _validationMessage;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Contact AGRHI support'),
    content: TextField(
      controller: _controller,
      minLines: 3,
      maxLines: 6,
      maxLength: 2000,
      decoration: InputDecoration(
        hintText: 'Ask about the status or request a review',
        helperText: _validationMessage == null
            ? 'Admin replies appear in Help & Support → History.'
            : null,
        errorText: _validationMessage,
        border: const OutlineInputBorder(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final text = _controller.text.trim();
          if (text.length < 10 || text.length > 2000) {
            setState(
              () => _validationMessage =
                  'Enter a message between 10 and 2000 characters.',
            );
            return;
          }
          Navigator.pop(context, text);
        },
        child: const Text('Send'),
      ),
    ],
  );
}

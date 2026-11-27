import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:flutter/material.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/services/report_service.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';

class ModerationScreen extends StatefulWidget {
  const ModerationScreen({super.key});
  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _reports = [];
  String? _error;

  String _reasonLabel(String value) =>
      const {
        'inappropriate': 'Inappropriate or offensive content',
        'misleading': 'Misleading or false information',
        'spam': 'Spam or duplicate content',
        'fraud': 'Fraudulent or suspicious activity',
        'harassment': 'Harassment or abusive content',
        'copyright': 'Copyright or ownership violation',
        'other': 'Other',
      }[value] ??
      value;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ReportService.adminGet('moderation/admin/reports');
      if (!mounted) return;
      setState(() {
        _reports = List<Map<String, dynamic>>.from(data['reports'] ?? const []);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = AppFailure.from(e).message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _act(Map<String, dynamic> item, String action) async {
    final remarks = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${action[0].toUpperCase()}${action.substring(1)} content'),
        content: TextField(
          controller: remarks,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Moderator remarks (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, remarks.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (value == null) {
      remarks.dispose();
      return;
    }
    remarks.dispose();
    try {
      await ReportService.adminPost(
        'moderation/admin/reports/${item['moderation_id']}/actions',
        {'action': action, 'remarks': value},
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(e).message)));
      }
    }
  }

  Future<void> _showHistory(Map<String, dynamic> item) async {
    try {
      final data = await ReportService.adminGet(
        'moderation/admin/reports/${item['moderation_id']}/history',
      );
      if (!mounted) return;
      final history = List<Map<String, dynamic>>.from(
        data['history'] ?? const [],
      );
      showModalBottomSheet(
        context: context,
        builder: (context) => SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Moderation history',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              if (history.isEmpty)
                const ListTile(title: Text('No actions recorded yet')),
              ...history.map(
                (row) => ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(row['action'].toString()),
                  subtitle: Text(
                    '${row['admin_name'] ?? 'Admin'} • ${row['created_at']}${row['remarks'] == null ? '' : '\n${row['remarks']}'}',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(e).message)));
      }
    }
  }

  Future<void> _settings() async {
    try {
      final data = await ReportService.adminGet('moderation/admin/settings');
      final current = Map<String, dynamic>.from(data['settings']);
      final high = TextEditingController(
        text: '${current['high_priority_threshold']}',
      );
      final hide = TextEditingController(
        text: '${current['auto_hide_threshold']}',
      );
      final critical = TextEditingController(
        text: '${current['critical_threshold']}',
      );
      if (!mounted) return;
      final save = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Report thresholds'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: high,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'High priority'),
              ),
              TextField(
                controller: hide,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Automatically hide',
                ),
              ),
              TextField(
                controller: critical,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Critical escalation',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (save == true) {
        await ReportService.adminPut('moderation/admin/settings', {
          'high_priority_threshold': int.tryParse(high.text),
          'auto_hide_threshold': int.tryParse(hide.text),
          'critical_threshold': int.tryParse(critical.text),
        });
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Thresholds updated')));
        }
      }
      high.dispose();
      hide.dispose();
      critical.dispose();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(e).message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: CustomAppBar(
      title: 'Moderation',
      showOnlineStatus: false,
      actions: [
        IconButton(
          tooltip: 'Thresholds',
          onPressed: _settings,
          icon: const Icon(Icons.tune),
        ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: LoadErrorNotice(message: _error!, onRetry: _load),
          )
        : _reports.isEmpty
        ? const Center(child: Text('No reported content'))
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _reports.length,
              itemBuilder: (context, index) {
                final item = _reports[index];
                final content = Map<String, dynamic>.from(
                  item['content'] ?? const {},
                );
                final reports = List<Map<String, dynamic>>.from(
                  item['reports'] ?? const [],
                );
                final status = item['status'].toString();
                final priority = item['priority'].toString();
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              "${item['content_type']} / ${item['content_id']}",
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Chip(
                              label: Text('$priority / $status'),
                              backgroundColor: priority == 'critical'
                                  ? Colors.red.shade100
                                  : priority == 'high'
                                  ? Colors.orange.shade100
                                  : Colors.green.shade100,
                            ),
                          ],
                        ),
                        Text(
                          (content['title'] ?? 'Content unavailable')
                              .toString(),
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${item['report_count']} unique reports',
                          style: const TextStyle(
                            color: AppColors.primaryGreen,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Divider(),
                        if (content['description'] != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(content['description'].toString()),
                          ),
                        ...reports.map(
                          (report) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              _reasonLabel(report['reason'].toString()),
                            ),
                            subtitle: Text(
                              '${report['description'] ?? 'No details'}\n${report['created_at']}',
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            TextButton(
                              onPressed: () => _showHistory(item),
                              child: const Text('History'),
                            ),
                            if (status != 'hidden')
                              TextButton(
                                onPressed: () => _act(item, 'hide'),
                                child: const Text('Hide'),
                              ),
                            if (status != 'visible')
                              TextButton(
                                onPressed: () => _act(item, 'restore'),
                                child: const Text('Restore'),
                              ),
                            TextButton(
                              onPressed: () => _act(item, 'suspend'),
                              child: const Text('Suspend'),
                            ),
                            TextButton(
                              onPressed: () => _act(item, 'remove'),
                              child: const Text('Remove'),
                            ),
                            TextButton(
                              onPressed: () => _act(item, 'review'),
                              child: const Text('Mark reviewed'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
  );
}

import 'package:agrhi/core/errors/app_failure.dart';
import 'package:flutter/material.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/services/report_service.dart';
import 'package:agrhi/services/user_safety_service.dart';
import 'package:agrhi/services/session_coordinator.dart';

const _reportReasons = <(String, String)>[
  ('inappropriate', 'Inappropriate or offensive content'),
  ('misleading', 'Misleading or false information'),
  ('spam', 'Spam or duplicate content'),
  ('fraud', 'Fraudulent or suspicious activity'),
  ('harassment', 'Harassment or abusive content'),
  ('copyright', 'Copyright or ownership violation'),
  ('other', 'Other'),
];

const _userReasons = <(String, String)>[
  ('harassment', 'Harassment or abuse'),
  ('impersonation', 'Impersonation'),
  ('spam', 'Spam'),
  ('fraud', 'Suspected fraud'),
  ('inappropriate', 'Inappropriate behavior'),
  ('other', 'Other'),
];

Future<void> showReportContentDialog(
  BuildContext context, {
  required String contentType,
  required String contentId,
  String? sourceType,
  String? sourceId,
}) async {
  final generation = SessionCoordinator.instance.generation;
  final isAccount = contentType == 'user';
  final submitted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    isDismissible: false,
    builder: (_) => ValueListenableBuilder<int>(
      valueListenable: SessionCoordinator.instance.accountChanges,
      builder: (context, current, _) {
        if (current != generation) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: const SmartReTranslator(
                  text: 'Account changed. Close report.',
                ),
              ),
            ),
          );
        }
        return _ReportContentSheet(
          title: isAccount ? 'Report user' : 'Report content',
          reasons: isAccount ? _userReasons : _reportReasons,
          onSubmit: (reason, description) async {
            if (!UserSafetyService.instance.isCurrent(generation)) {
              throw const AppFailure(
                'Account changed',
                'Reopen this screen to report.',
              );
            }
            await ReportService.submit(
              contentType: contentType,
              contentId: contentId,
              reason: reason,
              description: description,
              sourceType: sourceType,
              sourceId: sourceId,
            );
          },
        );
      },
    ),
  );
  if (submitted == true &&
      context.mounted &&
      UserSafetyService.instance.isCurrent(generation)) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: SmartReTranslator(text: 'Report submitted')),
    );
  }
}

class _ReportContentSheet extends StatefulWidget {
  const _ReportContentSheet({
    required this.onSubmit,
    required this.title,
    required this.reasons,
  });

  final Future<void> Function(String reason, String description) onSubmit;
  final String title;
  final List<(String, String)> reasons;

  @override
  State<_ReportContentSheet> createState() => _ReportContentSheetState();
}

class _ReportContentSheetState extends State<_ReportContentSheet> {
  final _descriptionController = TextEditingController();
  late String _selectedReason = widget.reasons.first.$1;

  bool _submitting = false;
  String? _error;

  Future<void> _submit() async {
    if (_submitting) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_selectedReason, _descriptionController.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = AppFailure.from(error).message;
      });
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_submitting,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: SmartReTranslator(
                                text: widget.title,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close report',
                            onPressed: _submitting
                                ? null
                                : () => Navigator.pop(context),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const SmartReTranslator(
                        text:
                            'Choose a reason. AGRHI moderators review reports.',
                      ),
                      const SizedBox(height: 8),
                      RadioGroup<String>(
                        groupValue: _selectedReason,
                        onChanged: (value) {
                          if (!_submitting && value != null) {
                            setState(() => _selectedReason = value);
                          }
                        },
                        child: Column(
                          children: [
                            for (final (value, label) in widget.reasons)
                              RadioListTile<String>(
                                value: value,
                                enabled: !_submitting,
                                contentPadding: EdgeInsets.zero,
                                title: SmartReTranslator(text: label),
                              ),
                          ],
                        ),
                      ),
                      TextField(
                        controller: _descriptionController,
                        readOnly: _submitting,
                        maxLength: 500,
                        minLines: 2,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Additional details (optional)',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error case final message?)
                      Semantics(
                        liveRegion: true,
                        child: SmartReTranslator(
                          text: message,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: Semantics(
                        liveRegion: _submitting,
                        child: SmartReTranslator(
                          text: _submitting
                              ? 'Submitting report\u2026'
                              : 'Submit report',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

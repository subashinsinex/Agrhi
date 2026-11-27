import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/publishing_terms.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

Future<T> withPublishingTerms<T>(
  BuildContext context,
  Future<T> Function() action,
) => PublishingTerms.withPrompt(action, (policy) async {
  if (!context.mounted) return false;
  final accepted = await showPublishingTerms(context, policy);
  return context.mounted && accepted;
});

Future<bool> showPublishingTerms(
  BuildContext context,
  PublishingPolicy policy, {
  bool signup = false,
}) async {
  final session = SessionCoordinator.instance;
  final generation = session.generation;
  final accepted = await showDialog<bool>(
    context: context,
    builder: (_) => _PublishingTermsDialog(
      policy: policy,
      confirm: () async {
        if (session.isClosing || session.generation != generation) return false;
        if (signup) return true;
        final result = await ApiService.instance.post(
          '/terms/accept',
          body: policy.acceptance,
        );
        final data = result.data;
        return result.isSuccess &&
            data is Map &&
            data['accepted'] == true &&
            session.generation == generation;
      },
    ),
  );
  return accepted == true &&
      session.generation == generation &&
      !session.isClosing;
}

class _PublishingTermsDialog extends StatefulWidget {
  const _PublishingTermsDialog({required this.policy, required this.confirm});
  final PublishingPolicy policy;
  final Future<bool> Function() confirm;

  @override
  State<_PublishingTermsDialog> createState() => _PublishingTermsDialogState();
}

class _PublishingTermsDialogState extends State<_PublishingTermsDialog> {
  bool _accepted = false;
  bool _saving = false;
  String? _error;

  Future<void> _open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Show the same recovery message if a platform handler is unavailable.
    }
    if (mounted) {
      setState(() => _error = 'Unable to open the document. Try again.');
    }
  }

  Future<void> _confirm() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final accepted = await widget.confirm();
    if (!mounted) return;
    if (accepted) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _error =
          'Unable to record acceptance. Try again or return to your draft.';
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const SmartReTranslator(text: 'Terms of Use'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SmartReTranslator(
          text: 'Review the publishing rules before sharing content on AGRHI.',
        ),
        const SizedBox(height: 8),
        Text(widget.policy.version),
        TextButton(
          onPressed: () => _open(widget.policy.terms),
          child: const SmartReTranslator(text: 'Read the Terms of Use'),
        ),
        TextButton(
          onPressed: () => _open(widget.policy.guidelines),
          child: const SmartReTranslator(text: 'Read the Community Guidelines'),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _accepted,
          onChanged: _saving
              ? null
              : (value) => setState(() => _accepted = value ?? false),
          title: const SmartReTranslator(text: 'I accept these Terms of Use'),
        ),
        if (_saving) const LinearProgressIndicator(),
        if (_error case final error?)
          Semantics(liveRegion: true, child: SmartReTranslator(text: error)),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const SmartReTranslator(text: 'Cancel'),
      ),
      FilledButton(
        onPressed: !_accepted || _saving ? null : _confirm,
        child: const SmartReTranslator(text: 'Accept and continue'),
      ),
    ],
  );
}

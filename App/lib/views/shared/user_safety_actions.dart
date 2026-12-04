import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/user_safety_service.dart';
import 'package:agrhi/views/shared/report_content_dialog.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

class UserSafetyActions extends StatelessWidget {
  const UserSafetyActions({
    super.key,
    required this.userId,
    required this.sourceType,
    required this.sourceId,
    this.tooltip,
    this.onBlock,
  });

  final String userId;
  final String sourceType;
  final String sourceId;
  final String? tooltip;
  final VoidCallback? onBlock;

  @override
  Widget build(BuildContext context) {
    final generation = SessionCoordinator.instance.generation;
    return PopupMenuButton<String>(
      tooltip: tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
      onSelected: (value) {
        if (!context.mounted ||
            !UserSafetyService.instance.isCurrent(generation)) {
          return;
        }
        if (value == 'report') {
          showReportContentDialog(
            context,
            contentType: 'user',
            contentId: userId,
            sourceType: sourceType,
            sourceId: sourceId,
          );
        } else if (onBlock case final callback?) {
          callback();
        } else {
          updateBlock(
            context,
            userId,
            blocked: true,
            sourceType: sourceType,
            sourceId: sourceId,
          );
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'report',
          child: SmartReTranslator(text: 'Report user'),
        ),
        PopupMenuItem(
          value: 'block',
          child: SmartReTranslator(text: 'Block user'),
        ),
      ],
    );
  }
}

Future<bool> updateBlock(
  BuildContext context,
  String userId, {
  required bool blocked,
  String? sourceType,
  String? sourceId,
}) async {
  final safety = UserSafetyService.instance;
  final generation = SessionCoordinator.instance.generation;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      var saving = false;
      String? error;
      return StatefulBuilder(
        builder: (context, setState) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            scrollable: true,
            title: SmartReTranslator(
              text: blocked ? 'Block user?' : 'Unblock user?',
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SmartReTranslator(
                  text: blocked
                      ? 'You will stop seeing each other in Community and Marketplace. The user will not be notified.'
                      : 'This removes your block. A block from the other user still applies.',
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: SmartReTranslator(text: error!),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(context, false),
                child: const SmartReTranslator(text: 'Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!safety.isCurrent(generation)) {
                          Navigator.pop(context, false);
                          return;
                        }
                        setState(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          await safety.setBlock(
                            userId,
                            blocked: blocked,
                            sourceType: sourceType,
                            sourceId: sourceId,
                          );
                          if (context.mounted) Navigator.pop(context, true);
                        } catch (failure) {
                          if (!context.mounted) return;
                          setState(() {
                            saving = false;
                            error = AppFailure.from(failure).message;
                          });
                        }
                      },
                child: SmartReTranslator(
                  text: saving
                      ? 'Saving…'
                      : blocked
                      ? 'Block user'
                      : 'Unblock user',
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (result == true && context.mounted && safety.isCurrent(generation)) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: SmartReTranslator(
          text: blocked ? 'User blocked' : 'User unblocked',
        ),
      ),
    );
    return true;
  }
  return false;
}

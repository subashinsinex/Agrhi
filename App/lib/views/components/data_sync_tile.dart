import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class DataSyncTile extends StatelessWidget {
  const DataSyncTile({
    super.key,
    required this.onSync,
    this.color = const Color(0xFFE6EDE2),
  });

  final VoidCallback onSync;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final (online, syncing, status) = context
        .select<ConnectivityController, (bool, bool, String)>(
          (controller) => (
            controller.isOnline,
            controller.isSyncing,
            controller.syncStatusMessage,
          ),
        );
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(14),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: Icon(
          online ? Icons.cloud_sync_outlined : Icons.cloud_off_outlined,
          color: AppColors.primaryGreen,
        ),
        title: const SmartReTranslator(text: 'Data sync'),
        subtitle: Semantics(
          liveRegion: true,
          child: SmartReTranslator(text: status),
        ),
        trailing: syncing
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : online
            ? IconButton(
                tooltip: 'Sync now',
                onPressed: onSync,
                icon: const Icon(
                  Icons.sync_rounded,
                  color: AppColors.primaryGreen,
                ),
              )
            : null,
      ),
    );
  }
}

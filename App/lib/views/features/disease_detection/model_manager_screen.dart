import 'dart:async';

import 'package:agrhi/controllers/model_manager_controller.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/errors/error_reporter.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/routes.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/models/model_download_status.dart';
import 'package:agrhi/services/model_download_service.dart';
import 'package:agrhi/services/notification_service.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

const _libraryBackground = Color(0xFFF3F5EF);
const _libraryInk = Color(0xFF183B2B);
const _libraryBorder = Color(0xFFDCE4D8);

class ModelManagerScreen extends StatefulWidget {
  const ModelManagerScreen({super.key});

  @override
  State<ModelManagerScreen> createState() => _ModelManagerScreenState();
}

class _ModelManagerScreenState extends State<ModelManagerScreen> {
  final _actions = <String>{};
  final _cancellations = <String, Future<void>>{};
  bool _downloadedOnly = false;
  bool _confirmingExit = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(context.read<ModelManagerController>().initialize());
      }
    });
  }

  Future<void> _confirmExit(ModelManagerController controller) async {
    if (_confirmingExit) return;
    final crops = controller.modelStatuses.entries
        .where((entry) => entry.value == ModelDownloadStatus.downloading)
        .map((entry) => entry.key)
        .toList();
    if (crops.isEmpty) return;

    setState(() => _confirmingExit = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const SmartReTranslator(text: 'Leave Model Library?'),
          content: const SmartReTranslator(
            text:
                'Leaving will cancel the downloads in progress. Installed models will stay on this device.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const SmartReTranslator(text: 'Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const SmartReTranslator(
                text: 'Cancel downloads and leave',
              ),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await Future.wait(crops.map((crop) => _cancelDownload(controller, crop)));
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => _confirmingExit = false);
    }
  }

  Future<void> _cancelDownload(
    ModelManagerController controller,
    String crop,
  ) async {
    final existing = _cancellations[crop];
    if (existing != null) return existing;
    final cancellation = controller.cancelDownload(crop);
    setState(() {
      _cancellations[crop] = cancellation;
    });
    try {
      await cancellation;
    } finally {
      _cancellations.remove(crop);
      if (mounted) setState(() {});
    }
  }

  Future<void> _download(ModelManagerController controller, String crop) async {
    if (_confirmingExit || !_actions.add(crop)) return;
    setState(() {});
    try {
      await controller.downloadModel(crop);
      if (controller.modelStatuses[crop] != ModelDownloadStatus.downloaded) {
        return;
      }
      _showNotice('Model downloaded and ready to use offline.');
      await ErrorReporter.background(
        'model_ready_notification',
        () => NotificationService.showNotification(
          id: crop.hashCode,
          title: '$crop model ready',
          body: 'Tap to open Model Library',
          payload: Routes.modelManager,
        ),
      );
    } catch (error) {
      _showNotice(AppFailure.from(error).message, error: true);
      await ErrorReporter.background(
        'model_failed_notification',
        () => NotificationService.showNotification(
          id: crop.hashCode + 50000,
          title: 'Model download failed',
          body: '$crop download failed. Tap to retry.',
          payload: Routes.modelManager,
        ),
      );
    } finally {
      _actions.remove(crop);
      if (mounted) setState(() {});
    }
  }

  Future<void> _remove(ModelManagerController controller, String crop) async {
    if (_confirmingExit || !_actions.add(crop)) return;
    setState(() {});
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const SmartReTranslator(text: 'Remove crop model?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              SmartReTranslator(
                text: crop,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SmartReTranslator(
                text:
                    'This frees storage on this device. You can download the model again later.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const SmartReTranslator(text: 'Keep model'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              child: const SmartReTranslator(text: 'Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await controller.deleteModel(crop);
      _showNotice('Model removed from this device.');
    } catch (error, stack) {
      ErrorReporter.report(error, stack, operation: 'delete_model');
      _showNotice(AppFailure.from(error).message, error: true);
    } finally {
      _actions.remove(crop);
      if (mounted) setState(() {});
    }
  }

  void _showNotice(String message, {bool error = false}) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final colors = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: error ? colors.error : AppColors.primaryGreen,
          content: SmartReTranslator(
            text: message,
            style: TextStyle(color: error ? colors.onError : Colors.white),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.read<ModelManagerController>();
    final (loading, failure, size, hasDownloads) = context
        .select<ModelManagerController, (bool, AppFailure?, double, bool)>(
          (controller) => (
            controller.isLoading ||
                (controller.modelStatuses.isEmpty &&
                    controller.failure == null),
            controller.failure,
            controller.totalSize,
            controller.modelStatuses.containsValue(
              ModelDownloadStatus.downloading,
            ),
          ),
        );
    final downloaded = context.select<ModelManagerController, List<String>>(
      (controller) => controller.modelStatuses.entries
          .where((entry) => entry.value == ModelDownloadStatus.downloaded)
          .map((entry) => entry.key)
          .toList(),
    );
    final catalog = ModelDownloadService.modelInfo;
    final crops = _downloadedOnly ? downloaded : catalog.keys.toList();

    return PopScope(
      canPop: !hasDownloads && !_confirmingExit,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmExit(controller));
      },
      child: Scaffold(
        backgroundColor: _libraryBackground,
        appBar: AppBar(
          title: const SmartReTranslator(text: 'Model Library'),
          foregroundColor: _libraryInk,
          backgroundColor: _libraryBackground,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: AppSystemUi.overlayStyle,
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, viewport) {
              final inset = viewport.maxWidth > 732
                  ? (viewport.maxWidth - 700) / 2
                  : 16.0;
              return RefreshIndicator(
                onRefresh: controller.refresh,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 6, inset, 10),
                      sliver: SliverToBoxAdapter(
                        child: _LibrarySummary(
                          ready: failure == null && !loading
                              ? downloaded.length
                              : null,
                          total: catalog.length,
                          size: size,
                        ),
                      ),
                    ),
                    if (failure != null)
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: inset - 16),
                        sliver: SliverToBoxAdapter(
                          child: LoadErrorNotice(
                            message: failure.message,
                            onRetry: controller.initialize,
                          ),
                        ),
                      )
                    else if (loading)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 30),
                          child: Center(
                            child: CircularProgressIndicator(
                              semanticsLabel: 'Loading crop models',
                            ),
                          ),
                        ),
                      )
                    else ...[
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(inset, 0, inset, 8),
                        sliver: SliverToBoxAdapter(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              _buildFilter('All models', downloadedOnly: false),
                              _buildFilter('Downloaded', downloadedOnly: true),
                            ],
                          ),
                        ),
                      ),
                      if (crops.isEmpty)
                        SliverPadding(
                          padding: EdgeInsets.symmetric(horizontal: inset),
                          sliver: SliverToBoxAdapter(
                            child: _LibraryEmpty(
                              onBrowse: () =>
                                  setState(() => _downloadedOnly = false),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(inset, 0, inset, 20),
                          sliver: SliverList.builder(
                            itemCount: crops.length,
                            itemBuilder: (context, index) {
                              final crop = crops[index];
                              return _LibraryModelRow(
                                key: ValueKey(crop),
                                crop: crop,
                                size: catalog[crop]!.size,
                                busy:
                                    _confirmingExit ||
                                    _actions.contains(crop) ||
                                    _cancellations.containsKey(crop),
                                cancelling: _cancellations.containsKey(crop),
                                onDownload: () => _download(controller, crop),
                                onRemove: () => _remove(controller, crop),
                                onCancel: _confirmingExit
                                    ? null
                                    : () => _cancelDownload(controller, crop),
                              );
                            },
                          ),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildFilter(String label, {required bool downloadedOnly}) {
    return ChoiceChip(
      label: SmartReTranslator(text: label),
      selected: _downloadedOnly == downloadedOnly,
      showCheckmark: false,
      selectedColor: const Color(0xFFE3EEDC),
      backgroundColor: Colors.white,
      side: BorderSide(
        color: _downloadedOnly == downloadedOnly
            ? const Color(0xFFB8CDB0)
            : _libraryBorder,
      ),
      onSelected: (_) => setState(() => _downloadedOnly = downloadedOnly),
    );
  }
}

class _LibrarySummary extends StatelessWidget {
  const _LibrarySummary({
    required this.ready,
    required this.total,
    required this.size,
  });

  final int? ready;
  final int total;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: _libraryInk,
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
                    colors: [Color(0xF9142F23), Color(0xBD142F23)],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 5,
                children: [
                  Semantics(
                    header: true,
                    child: SmartReTranslator(
                      text: 'Offline crop models',
                      style: text.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SmartReTranslator(
                    text:
                        'Download models to scan crops in Plant Doctor without internet.',
                    style: text.bodyMedium?.copyWith(
                      color: const Color(0xFFE7F0E0),
                    ),
                  ),
                  if (ready case final count?) ...[
                    const Divider(height: 18, color: Color(0x669FBBA6)),
                    Wrap(
                      spacing: 24,
                      runSpacing: 10,
                      children: [
                        _LibraryMetric(
                          value: '$count / $total',
                          label: 'Models ready',
                        ),
                        _LibraryMetric(
                          value: '${size.toStringAsFixed(1)} MB',
                          label: 'Storage used',
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryMetric extends StatelessWidget {
  const _LibraryMetric({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: text.titleMedium?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        SmartReTranslator(
          text: label,
          style: text.bodySmall?.copyWith(color: const Color(0xFFE7F0E0)),
        ),
      ],
    );
  }
}

class _LibraryEmpty extends StatelessWidget {
  const _LibraryEmpty({required this.onBrowse});

  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) => _LibraryPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        SmartReTranslator(
          text: 'No downloaded models',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: _libraryInk,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SmartReTranslator(
          text: 'Browse the library and download the crops you work with.',
        ),
        TextButton(
          onPressed: onBrowse,
          child: const SmartReTranslator(text: 'Browse all models'),
        ),
      ],
    ),
  );
}

class _LibraryModelRow extends StatelessWidget {
  const _LibraryModelRow({
    super.key,
    required this.crop,
    required this.size,
    required this.busy,
    required this.cancelling,
    required this.onDownload,
    required this.onRemove,
    required this.onCancel,
  });

  final String crop;
  final double size;
  final bool busy;
  final bool cancelling;
  final VoidCallback onDownload;
  final VoidCallback onRemove;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final (status, progress) = context
        .select<ModelManagerController, (ModelDownloadStatus, double)>(
          (controller) => (
            controller.modelStatuses[crop] ?? ModelDownloadStatus.notDownloaded,
            controller.downloadProgress[crop] ?? 0.0,
          ),
        );
    final statusLabel = switch (status) {
      ModelDownloadStatus.downloaded => 'Ready offline',
      ModelDownloadStatus.downloading =>
        cancelling ? 'Cancelling…' : 'Downloading',
      ModelDownloadStatus.error => 'Download failed',
      ModelDownloadStatus.notDownloaded => null,
    };
    final ready = status == ModelDownloadStatus.downloaded;
    final downloading = status == ModelDownloadStatus.downloading;
    final percent = '${(progress * 100).floor()}%';
    final text = Theme.of(context).textTheme;
    final caption = text.bodySmall?.copyWith(color: const Color(0xFF506257));
    final leading = DecoratedBox(
      decoration: BoxDecoration(
        color: ready ? const Color(0xFFE8F1DB) : const Color(0xFFF0F4ED),
        borderRadius: BorderRadius.circular(10),
      ),
      child: SizedBox.square(
        dimension: 40,
        child: Icon(
          ready ? Icons.offline_pin_outlined : Icons.eco_outlined,
          size: 20,
          color: AppColors.primaryGreen,
        ),
      ),
    );
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        SmartReTranslator(
          text: crop,
          style: text.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: _libraryInk,
          ),
        ),
        Wrap(
          spacing: 7,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${size.toStringAsFixed(1)} MB', style: caption),
            if (statusLabel != null)
              SmartReTranslator(
                text: statusLabel,
                style: caption?.copyWith(
                  color: status == ModelDownloadStatus.error
                      ? Theme.of(context).colorScheme.error
                      : ready
                      ? AppColors.primaryGreen
                      : null,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (downloading && !cancelling && progress > 0)
              Text(percent, style: caption),
          ],
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _LibraryPanel(
        child: LayoutBuilder(
          builder: (context, space) {
            final iconOnly =
                space.maxWidth < 290 ||
                MediaQuery.textScalerOf(context).scale(14) > 18;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  children: [
                    leading,
                    const SizedBox(width: 10),
                    Expanded(child: description),
                    const SizedBox(width: 6),
                    _action(status, iconOnly: iconOnly),
                  ],
                ),
                if (downloading)
                  LinearProgressIndicator(
                    value: cancelling || progress == 0 ? null : progress,
                    minHeight: 3,
                    borderRadius: BorderRadius.circular(3),
                    semanticsLabel: '$crop download progress',
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _action(ModelDownloadStatus status, {required bool iconOnly}) {
    final (label, icon, onPressed) = switch (status) {
      ModelDownloadStatus.downloaded => (
        'Remove',
        Icons.delete_outline_rounded,
        busy ? null : onRemove,
      ),
      ModelDownloadStatus.downloading => (
        'Cancel',
        Icons.close_rounded,
        cancelling ? null : onCancel,
      ),
      ModelDownloadStatus.error => (
        'Retry',
        Icons.refresh_rounded,
        busy ? null : onDownload,
      ),
      ModelDownloadStatus.notDownloaded => (
        'Download',
        Icons.download_outlined,
        busy ? null : onDownload,
      ),
    };
    if (iconOnly ||
        status == ModelDownloadStatus.downloaded ||
        status == ModelDownloadStatus.downloading) {
      return IconButton(
        tooltip: '$label $crop model',
        onPressed: onPressed,
        icon: Icon(icon, size: 21),
      );
    }
    return Tooltip(
      message: '$label $crop model',
      child: TextButton.icon(
        onPressed: onPressed,
        style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
        icon: Icon(icon, size: 18),
        label: SmartReTranslator(text: label),
      ),
    );
  }
}

class _LibraryPanel extends StatelessWidget {
  const _LibraryPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: _libraryBorder),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: child,
    ),
  );
}

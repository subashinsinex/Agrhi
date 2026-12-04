import 'dart:async';

import 'package:flutter/material.dart';

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/crop_care/add_edit_crop_screen.dart';
import 'package:agrhi/views/features/crop_care/crop_care_screen.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';

class UpcomingNotificationCard extends StatefulWidget {
  const UpcomingNotificationCard({super.key, this.daysAhead = 365});

  final int daysAhead;

  @override
  State<UpcomingNotificationCard> createState() =>
      UpcomingNotificationCardState();
}

class UpcomingNotificationCardState extends State<UpcomingNotificationCard> {
  final _session = SessionCoordinator.instance;
  late final int _accountGeneration;
  Future<void>? _refresh;
  bool _loading = true;
  bool _loadFailed = false;
  bool _opening = false;
  List<Map<String, dynamic>> _reminders = [];

  bool get _isCurrent =>
      mounted &&
      _accountGeneration == _session.generation &&
      !_session.isClosing;

  @override
  void initState() {
    super.initState();
    _accountGeneration = _session.generation;
    unawaited(refresh());
  }

  Future<void> refresh() {
    if (!_isCurrent) return Future.value();
    return _refresh ??= _load().whenComplete(() => _refresh = null);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });

    try {
      final data = await _session.run(
        () => DatabaseHelper.instance.getUpcomingReminders(
          daysAhead: widget.daysAhead,
        ),
      );
      if (!_isCurrent) return;
      setState(() {
        _reminders = data.where((item) {
          final cropId = item['cropid'];
          return cropId is String && cropId.isNotEmpty;
        }).toList();
      });
    } catch (_) {
      if (_isCurrent) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCropCare() async {
    if (!_isCurrent || _opening) return;
    await Navigator.push(context, smoothPageRoute(const CropCareScreen()));
    if (_isCurrent) await refresh();
  }

  Future<void> _openCrop(String cropId) async {
    if (!_isCurrent || _opening) return;
    setState(() => _opening = true);
    try {
      final crop = await _session.run(
        () => DatabaseHelper.instance.getCropById(cropId),
      );
      if (!mounted ||
          !_isCurrent ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (crop == null || crop['isactive'] != 1) {
        _showNotice('This crop is no longer active.');
        await refresh();
        return;
      }
      await Navigator.push(context, smoothPageRoute(AddCropScreen(crop: crop)));
      if (_isCurrent) await refresh();
    } catch (_) {
      if (_isCurrent) {
        _showNotice('Could not open this crop. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _showNotice(String text) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: SmartReTranslator(text: text)));
  }

  Future<void> _showSchedule() async {
    if (!_isCurrent || _opening) return;
    final reminders = _reminders;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        builder: (context, controller) => ListView.builder(
          controller: controller,
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 12,
          ),
          itemCount: reminders.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Semantics(
                  header: true,
                  child: SmartReTranslator(
                    text: 'Harvest schedule',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              );
            }
            final reminder = reminders[index - 1];
            final cropId = reminder['cropid'] as String;
            return _reminderTile(
              context,
              reminder,
              onTap: () => Navigator.pop(context, cropId),
            );
          },
        ),
      ),
    );

    if (choice != null && _isCurrent) await _openCrop(choice);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFDCE4D8)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: Semantics(
                header: true,
                child: SmartReTranslator(
                  text: 'Harvest reminders',
                  style: theme.titleLarge?.copyWith(
                    color: const Color(0xFF183B2B),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            if (_reminders.length > 1)
              Flexible(
                flex: 2,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: _opening ? null : _showSchedule,
                    child: const SmartReTranslator(text: 'View schedule'),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loadFailed)
          LoadErrorNotice(
            message: _reminders.isEmpty
                ? 'Could not load harvest reminders.'
                : 'Could not refresh harvest reminders. Showing previous reminders.',
            onRetry: refresh,
          ),
        if (!_loadFailed || _reminders.isNotEmpty)
          Material(
            color: Colors.white,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (_reminders.isNotEmpty)
                  _reminderTile(
                    context,
                    _reminders.first,
                    onTap: _opening
                        ? null
                        : () => _openCrop(_reminders.first['cropid'] as String),
                  )
                else if (_loading)
                  const ListTile(
                    leading: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    title: SmartReTranslator(text: 'Loading harvest reminders'),
                  )
                else
                  ListTile(
                    onTap: _openCropCare,
                    leading: const _HarvestIcon(),
                    title: const SmartReTranslator(
                      text: 'No upcoming harvests',
                    ),
                    subtitle: const SmartReTranslator(text: 'Open Crop Care'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                  ),
                if ((_loading && _reminders.isNotEmpty) || _opening)
                  const LinearProgressIndicator(minHeight: 2),
              ],
            ),
          ),
      ],
    );
  }

  Widget _reminderTile(
    BuildContext context,
    Map<String, dynamic> reminder, {
    required VoidCallback? onTap,
  }) {
    final crop = reminder['plantname']?.toString().trim() ?? '';
    final date = DateTime.tryParse(reminder['harvestdate']?.toString() ?? '');
    final days = reminder['daysuntilharvest'];
    final countdown = switch (days) {
      0 => 'Ready today',
      1 => 'Harvest tomorrow',
      _ => '$days days until harvest',
    };
    return ListTile(
      onTap: onTap,
      leading: const _HarvestIcon(),
      title: SmartReTranslator(
        text: crop.isEmpty ? 'Crop' : crop,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SmartReTranslator(text: countdown),
          if (date != null)
            Text(MaterialLocalizations.of(context).formatMediumDate(date)),
        ],
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
    );
  }
}

class _HarvestIcon extends StatelessWidget {
  const _HarvestIcon();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFE8F1DB),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const SizedBox.square(
        dimension: 38,
        child: Icon(
          Icons.event_available_outlined,
          color: AppColors.primaryGreen,
        ),
      ),
    );
  }
}

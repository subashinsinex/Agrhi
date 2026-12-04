import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/crop_care/add_edit_crop_screen.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

part 'crop_history_layout.dart';

class CropHistoryScreen extends StatefulWidget {
  const CropHistoryScreen({super.key, this.database});

  final DatabaseHelper? database;

  @override
  State<CropHistoryScreen> createState() => _CropHistoryScreenState();
}

class _CropHistoryScreenState extends State<CropHistoryScreen> {
  final _search = TextEditingController();
  final _session = SessionCoordinator.instance;
  late final _account = _session.generation;
  List<_PastCrop> _crops = [];
  bool _loading = false;
  String? _error;

  DatabaseHelper get _db => widget.database ?? DatabaseHelper.instance;
  bool get _sameAccount => _account == _session.generation;
  bool get _active => mounted && _sameAccount && !_session.isClosing;

  @override
  void initState() {
    super.initState();
    _session.accountChanges.addListener(_accountChanged);
    _load();
  }

  @override
  void dispose() {
    _session.accountChanges.removeListener(_accountChanged);
    _search.dispose();
    super.dispose();
  }

  void _accountChanged() {
    if (_sameAccount) return;
    setState(() => _crops = []);
    _search.clear();
  }

  void _searchChanged(String _) => setState(() {});

  void _clearSearch() {
    _search.clear();
    _searchChanged('');
  }

  Future<void> _load() async {
    if (_loading || !_active) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _session.run(_db.getAllCrops);
      if (!_active) return;
      final crops =
          [
            for (final row in rows)
              if (row['isactive'] == 0) _PastCrop(row),
          ]..sort((a, b) {
            final left = a.harvest;
            final right = b.harvest;
            if (left == null && right != null) return 1;
            if (left != null && right == null) return -1;
            final dateOrder = left != null && right != null
                ? right.compareTo(left)
                : 0;
            return dateOrder != 0 ? dateOrder : a.id.compareTo(b.id);
          });
      setState(() => _crops = crops);
    } catch (error) {
      if (_active) setState(() => _error = AppFailure.from(error).message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _guard(Widget page) => ValueListenableBuilder<int>(
    valueListenable: _session.accountChanges,
    child: page,
    builder: (_, generation, child) =>
        generation == _account ? child! : const _HistorySignedOut(),
  );

  void _openDetails(_PastCrop crop) {
    if (!_active) return;
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      smoothPageRoute(
        _guard(
          _CropHistoryDetails(
            crop: crop,
            reactivate: (context) => _reactivate(context, crop),
          ),
        ),
      ),
    );
  }

  Future<bool> _reactivate(BuildContext detailContext, _PastCrop crop) async {
    if (!_active || crop.id.isEmpty) return false;
    final confirmed = await showDialog<bool>(
      context: detailContext,
      builder: (context) => _guard(
        AlertDialog(
          title: const SmartReTranslator(text: 'Reactivate crop?'),
          content: const SmartReTranslator(
            text:
                'This crop will return to your active crops. A current or future harvest date is required.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const SmartReTranslator(text: 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const SmartReTranslator(text: 'Reactivate'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !_active || !detailContext.mounted) return false;

    var edited = false;
    try {
      Future<bool> activateIfEligible() => _session.run(() async {
        if (!await _db.canActivateCrop(crop.id)) return false;
        if (!_active ||
            !detailContext.mounted ||
            ModalRoute.of(detailContext)?.isCurrent != true) {
          return false;
        }
        await _db.updateCropActiveStatus(cropId: crop.id, isActive: 1);
        return true;
      });

      var activated = await activateIfEligible();
      if (!_active || !detailContext.mounted) return false;
      if (!activated) {
        edited =
            await Navigator.of(detailContext).push<bool>(
              smoothPageRoute(_guard(AddCropScreen(crop: crop.row))),
            ) ==
            true;
        if (!edited || !_active || !detailContext.mounted) return false;
        activated = await activateIfEligible();
      }
      if (!_active) return false;
      if (activated) {
        _notice('Crop reactivated successfully');
      } else {
        _notice('Set a current or future harvest date to reactivate this crop');
      }
      await _load();
      return activated || edited;
    } catch (error) {
      if (_active) {
        _notice(AppFailure.from(error).message, isError: true);
        if (edited) await _load();
      }
      return edited;
    }
  }

  void _notice(String message, {bool isError = false}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: SmartReTranslator(text: message),
        backgroundColor: isError
            ? Theme.of(context).colorScheme.error
            : AppColors.primaryGreen,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _buildHistory(context);
}

class _PastCrop {
  _PastCrop(this.row)
    : id = _value(row['usercropid']) ?? '',
      name =
          _value(row['plant_name']) ??
          _value(row['plantname']) ??
          'Unknown crop',
      type = _value(row['crop_type']) ?? _value(row['croptype']),
      survey = _value(row['survey_number']),
      soil = _value(row['soil_type']) ?? _value(row['soiltype']),
      status = _value(row['status']) ?? 'Inactive',
      area = double.tryParse(row['fieldsize']?.toString() ?? ''),
      planted = _date(row['plantingdate']),
      harvest = _date(row['harvestdate']);

  final Map<String, dynamic> row;
  final String id;
  final String name;
  final String? type;
  final String? survey;
  final String? soil;
  final String status;
  final double? area;
  final DateTime? planted;
  final DateTime? harvest;

  bool get pending => row['isdirty'] == 1 || row['isuploaded'] == 0;

  int? get duration {
    final start = planted;
    final end = harvest;
    if (start == null || end == null || end.isBefore(start)) return null;
    return end.difference(start).inDays;
  }

  bool matches(String query) => [
    name,
    type,
    survey,
  ].any((value) => value?.toLowerCase().contains(query) ?? false);

  static String? _value(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static DateTime? _date(Object? value) {
    final raw = _value(value);
    if (raw == null) return null;
    // These fields are calendar dates. Keep the saved day across time zones.
    final date = DateTime.tryParse(
      raw.length > 10 ? raw.substring(0, 10) : raw,
    );
    return date == null ? null : DateTime.utc(date.year, date.month, date.day);
  }
}

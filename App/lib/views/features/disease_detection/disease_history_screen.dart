import 'dart:async';
import 'dart:io';

import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/sync_service.dart';
import 'package:agrhi/views/features/disease_detection/disease_detection_screen.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

part 'disease_history_layout.dart';

class DiseaseHistoryItem {
  DiseaseHistoryItem.fromJson(Map<String, dynamic> json)
    : id = json['id']?.toString() ?? '',
      imageId = json['image_id']?.toString(),
      plantName = json['plant_name']?.toString() ?? 'Unknown Plant',
      diseaseName = json['disease_name']?.toString() ?? 'Unknown Disease',
      severity = json['severity']?.toString() ?? 'Unknown',
      confidence = (json['confidence'] as num?)?.toDouble(),
      localPath = json['local_path']?.toString() ?? '',
      serverImageUrl = json['server_image_url']?.toString(),
      date = DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal(),
      remedies = _parseGuidance(json['remedies']),
      preventions = _parseGuidance(json['preventions']);

  final String id;
  final String? imageId;
  final String plantName;
  final String diseaseName;
  final String severity;
  final double? confidence;
  final String localPath;
  final String? serverImageUrl;
  final DateTime? date;
  final List<String> remedies;
  final List<String> preventions;

  String get prediction => diseaseName.replaceAll('_', ' ');
  String? get confidencePercent {
    final score = confidence;
    if (score == null || !score.isFinite || score < 0 || score > 1) return null;
    return '${(score * 100).toStringAsFixed(1)}%';
  }

  static List<String> _parseGuidance(Object? value) => (value as String? ?? '')
      .split('|||')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toSet()
      .toList(growable: false);
}

class DiseaseHistoryScreen extends StatefulWidget {
  const DiseaseHistoryScreen({
    super.key,
    this.fromPlantDoctor = false,
    this.database,
  });

  final bool fromPlantDoctor;
  final DatabaseHelper? database;

  @override
  State<DiseaseHistoryScreen> createState() => _DiseaseHistoryScreenState();
}

class _DiseaseHistoryScreenState extends State<DiseaseHistoryScreen> {
  static const _pageSize = 12;

  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _storage = StorageHelper();
  final _account = SessionCoordinator.instance;
  late final int _generation;
  late final _db = widget.database ?? DatabaseHelper.instance;

  final _items = <DiseaseHistoryItem>[];
  final _resolvedImages = <(String, String), String>{};
  Future<void> _thumbnailQueue = Future.value();
  Timer? _searchDebounce;
  String _query = '';
  String? _error;
  int _request = 0;
  int _offset = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _pageFailed = false;
  bool _showScrollToTop = false;

  bool get _sameAccount => mounted && _generation == _account.generation;
  bool get _active => _sameAccount && !_account.isClosing;

  @override
  void initState() {
    super.initState();
    _generation = _account.generation;
    _account.accountChanges.addListener(_clearAccount);
    _scroll.addListener(_onScroll);
    unawaited(_reload());
  }

  @override
  void dispose() {
    _account.accountChanges.removeListener(_clearAccount);
    _searchDebounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _clearAccount() {
    _searchDebounce?.cancel();
    _search.clear();
    _resolvedImages.clear();
    setState(_items.clear);
  }

  Future<List<DiseaseHistoryItem>> _readPage(int offset, String query) =>
      _account.run(() async {
        final userId =
            await _storage.read('user_id') ?? await _storage.getUserId();
        if (userId == null || userId.isEmpty) {
          throw const AppFailure(
            'Sign-in required',
            'Sign in again to see your detection history.',
          );
        }
        final rows = await _db.getUserAnalysesPaginated(
          userId,
          limit: _pageSize,
          offset: offset,
          search: query,
        );
        return rows.map(DiseaseHistoryItem.fromJson).toList();
      });

  Future<void> _reload() async {
    if (!_active) return;
    _searchDebounce?.cancel();
    final request = ++_request;
    final query = _query;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _pageFailed = false;
      _error = null;
    });

    try {
      final items = await _readPage(0, query);
      if (!_active || request != _request) return;
      setState(() {
        _items
          ..clear()
          ..addAll(items);
        _offset = items.length;
        _hasMore = items.length == _pageSize;
      });
    } catch (error) {
      if (_active && request == _request) {
        setState(() {
          _error = error is AppFailure
              ? error.message
              : 'Could not load detection history. Try again.';
        });
      }
    } finally {
      if (_sameAccount && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (!_active || _loading || _loadingMore || !_hasMore || _error != null) {
      return;
    }
    final request = _request;
    final query = _query;
    setState(() {
      _loadingMore = true;
      _pageFailed = false;
    });

    try {
      final items = await _readPage(_offset, query);
      if (!_active || request != _request) return;
      final known = _items.map((item) => item.id).toSet();
      setState(() {
        _items.addAll(items.where((item) => known.add(item.id)));
        _offset += items.length;
        _hasMore = items.length == _pageSize;
      });
    } catch (_) {
      if (_active && request == _request) setState(() => _pageFailed = true);
    } finally {
      if (_sameAccount && request == _request) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _searchChanged(String value) {
    final query = value.trim().toLowerCase().replaceAll('_', ' ');
    if (query == _query) {
      setState(() {});
      return;
    }
    _searchDebounce?.cancel();
    _request++;
    setState(() {
      _query = query;
      _items.clear();
      _loading = true;
      _loadingMore = false;
      _hasMore = false;
      _pageFailed = false;
      _error = null;
    });
    if (query.isEmpty) {
      unawaited(_reload());
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 230), _reload);
    }
  }

  void _clearSearch() {
    _search.clear();
    _searchChanged('');
  }

  void _onScroll() {
    if (!_active || !_scroll.hasClients) return;
    final showTop = _scroll.offset > 320;
    if (showTop != _showScrollToTop) setState(() => _showScrollToTop = showTop);
    if (_scroll.position.extentAfter < 220 && !_pageFailed) {
      unawaited(_loadMore());
    }
  }

  void _scrollToTop() {
    if (!_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  Future<void> _newScan() async {
    if (!_active) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.fromPlantDoctor && Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      await Navigator.push(
        context,
        smoothPageRoute(const DetectDiseaseScreen()),
      );
      if (_active) await _reload();
    }
  }

  Future<void> _openDetails(DiseaseHistoryItem item) async {
    if (!_active) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.push(
      context,
      smoothPageRoute(
        ValueListenableBuilder<int>(
          valueListenable: _account.accountChanges,
          builder: (context, generation, child) => generation == _generation
              ? _HistoryDetails(item: item, loadImage: _loadImage)
              : const Scaffold(
                  body: Center(
                    child: SmartReTranslator(
                      text: 'Sign in again to see detection history.',
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Future<String?> _loadImage(
    DiseaseHistoryItem item,
    bool Function() stillNeeded,
  ) async {
    final id = item.imageId;
    final url = item.serverImageUrl;
    final request = _request;
    bool current() => _active && request == _request && stillNeeded();

    final local = item.localPath;
    if (!current()) return null;
    if (local.isNotEmpty && await File(local).exists()) {
      return current() ? local : null;
    }
    if (!current() ||
        id == null ||
        id.isEmpty ||
        url == null ||
        url.isEmpty ||
        url == '/uploads/images/pending') {
      return null;
    }

    final cached = _resolvedImages[(id, url)];
    if (cached != null && await File(cached).exists()) {
      return current() ? cached : null;
    }

    final next = _thumbnailQueue.then((_) async {
      if (!current()) return null;
      final resolved = _resolvedImages[(id, url)];
      if (resolved != null && await File(resolved).exists()) {
        return current() ? resolved : null;
      }
      final token = await _storage.getAccessToken();
      if (token == null || !current()) return null;
      final path = await SyncService.instance.downloadImageOnDemand(
        id,
        url,
        token,
      );
      if (path != null && _active) _resolvedImages[(id, url)] = path;
      return current() ? path : null;
    });
    _thumbnailQueue = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return next;
  }

  @override
  Widget build(BuildContext context) => _buildHistory(context);
}

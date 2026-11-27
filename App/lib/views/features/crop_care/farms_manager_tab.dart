part of 'crop_care_screen.dart';

class FarmsManagerTab extends StatefulWidget {
  final VoidCallback onDataChanged;

  const FarmsManagerTab({super.key, required this.onDataChanged});

  @override
  State<FarmsManagerTab> createState() => _FarmsManagerTabState();
}

class _FarmsManagerTabState extends State<FarmsManagerTab>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _farms = [];
  Map<String, List<Map<String, dynamic>>> _activeCropsByFarm = {};
  Map<String, dynamic> _farmStatistics = const {};

  Future<Map<String, List<Map<String, dynamic>>>> _loadActiveCropsByFarm(
    DatabaseHelper db,
  ) async {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final crop in await db.getAllCrops()) {
      if (crop['isactive'] == 1) {
        grouped.putIfAbsent(crop['farmid'].toString(), () => []).add(crop);
      }
    }
    return grouped;
  }

  int _readRequest = 0;
  bool _isLoading = true;
  String? _error;
  int _pendingCount = 0;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadFarms();
  }

  Future<String?> _getAccessToken() async {
    return await _storage.read(key: 'access_token');
  }

  Future<void> _loadFarms() async {
    if (!mounted) return;
    final request = ++_readRequest;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final db = DatabaseHelper.instance;
      final farmsList = await db.getAllFarmsWithRelations();
      final pending = await db.getPendingFarms();
      final activeCrops = farmsList.isEmpty
          ? <String, List<Map<String, dynamic>>>{}
          : await _loadActiveCropsByFarm(db);

      if (!mounted || request != _readRequest) return;
      setState(() {
        _farms = farmsList;
        _activeCropsByFarm = activeCrops;
        _farmStatistics = _calculateFarmStatistics();
        _pendingCount = pending.length;
        _isLoading = false;
      });

      final token = await _getAccessToken();
      if (mounted && request == _readRequest && token != null) {
        CropCareSyncService.instance
            .performFullSync(token)
            .then((result) {
              if (result['success'] == true && mounted) {
                _refreshDataSilently();
              }
            })
            .catchError((e) {
              debugPrint('⚠️ Background sync error: $e');
            });
      }
    } catch (e) {
      if (!mounted || request != _readRequest) return;
      setState(() {
        _error = AppFailure.from(e).message;
        _isLoading = false;
      });
    }
  }

  Future<void> _refreshDataSilently() async {
    if (!mounted || _isLoading) return;
    final request = ++_readRequest;
    try {
      final db = DatabaseHelper.instance;
      final farmsList = await db.getAllFarmsWithRelations();
      final pending = await db.getPendingFarms();
      final activeCrops = farmsList.isEmpty
          ? <String, List<Map<String, dynamic>>>{}
          : await _loadActiveCropsByFarm(db);

      if (mounted && request == _readRequest) {
        setState(() {
          _farms = farmsList;
          _activeCropsByFarm = activeCrops;
          _farmStatistics = _calculateFarmStatistics();
          _pendingCount = pending.length;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('⚠️ Silent refresh error: $e');
    }
  }

  void _editFarm(Map<String, dynamic> farm) {
    Navigator.push(context, smoothPageRoute(AddFarmScreen(farm: farm))).then((
      updated,
    ) {
      if (updated == true) widget.onDataChanged();
    });
  }

  Future<void> _deleteFarm(Map<String, dynamic> farm) async {
    final farmId = farm['farmid'].toString();
    final surveyNumber = farm['surveynumber']?.toString() ?? 'this farm';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const SmartReTranslator(
          text: 'Delete Farm?',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: SmartReTranslator(
          text:
              'Are you sure you want to delete farm $surveyNumber? This will also delete all associated crops.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const SmartReTranslator(text: 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.errorColor),
            child: const SmartReTranslator(text: 'Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final db = DatabaseHelper.instance;
      final result = await db.markFarmAsDeleted(farmId);

      if (result['success'] == true) {
        debugPrint('✅ Farm deletion: ${result['message']}');

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: SmartReTranslator(
                text: result['message'] ?? 'Farm deleted',
              ),
              backgroundColor: Colors.red,
            ),
          );
          widget.onDataChanged();
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: SmartReTranslator(
                text: result['message'] ?? 'Failed to delete farm',
              ),
              backgroundColor: AppColors.errorColor,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('❌ Error deleting farm: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: SmartReTranslator(text: AppFailure.from(e).message),
            backgroundColor: AppColors.errorColor,
          ),
        );
      }
    }
  }

  Map<String, dynamic> _calculateFarmStatistics() {
    int totalCrops = 0;
    double totalUsedArea = 0.0;
    final totalArea = _farms.fold(
      0.0,
      (sum, f) => sum + _toDouble(f['farmsize']),
    );

    for (var farm in _farms) {
      final farmId = farm['farmid']?.toString() ?? '';
      final activeCrops = _activeCropsByFarm[farmId] ?? const [];

      totalCrops += activeCrops.length;
      totalUsedArea += activeCrops.fold(
        0.0,
        (sum, crop) => sum + _toDouble(crop['fieldsize']),
      );
    }

    final availableArea = totalArea - totalUsedArea;
    final avgUtilization = totalArea > 0
        ? (totalUsedArea / totalArea) * 100
        : 0.0;

    return {
      'totalFarms': _farms.length,
      'totalArea': totalArea,
      'totalCrops': totalCrops,
      'usedArea': totalUsedArea,
      'availableArea': availableArea,
      'avgUtilization': avgUtilization,
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: AppColors.primaryGreen),
            const SizedBox(height: 16),
            const SmartReTranslator(
              text: 'Loading farms...',
              style: TextStyle(fontSize: 16, color: Colors.grey),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      );
    }

    if (_error != null && _farms.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: AppColors.errorColor),
            const SizedBox(height: 16),
            const SmartReTranslator(
              text: 'Error loading farms',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadFarms,
              icon: const Icon(Icons.refresh),
              label: const SmartReTranslator(
                text: 'Retry',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
              ),
            ),
          ],
        ),
      );
    }

    return CustomScrollView(
      slivers: [
        if (_pendingCount > 0)
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange.shade200),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_upload,
                    color: Colors.orange.shade700,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SmartReTranslator(
                      text: '$_pendingCount farm(s) pending sync',
                      style: TextStyle(
                        color: Colors.orange.shade900,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onDataChanged,
                    child: const SmartReTranslator(
                      text: 'Sync now',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_error != null && _farms.isNotEmpty)
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.cloud_off, color: Colors.blue.shade700, size: 20),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: SmartReTranslator(
                      text: 'Offline mode - showing local data',
                      style: TextStyle(
                        color: Colors.black87,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_farms.isNotEmpty)
          SliverToBoxAdapter(
            child: Builder(
              builder: (context) {
                final stats = _farmStatistics;
                return Container(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF082E1B),
                        const Color(0xFF005A2B),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF005A2B).withOpacity(0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _buildUniformStatItem(
                              icon: Icons.agriculture,
                              label: 'Total Farms',
                              value: stats['totalFarms'].toString(),
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 60,
                            color: Colors.white.withOpacity(0.3),
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          Expanded(
                            child: _buildUniformStatItem(
                              icon: Icons.landscape,
                              label: 'Total Area',
                              value: '${_formatNumber(stats['totalArea'])} Ac',
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 60,
                            color: Colors.white.withOpacity(0.3),
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          Expanded(
                            child: _buildUniformStatItem(
                              icon: Icons.eco,
                              label: 'Total Crops',
                              value: stats['totalCrops'].toString(),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        height: 1,
                        color: Colors.white.withOpacity(0.3),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _buildUniformStatItem(
                              icon: Icons.crop_square,
                              label: 'Used Area',
                              value: '${_formatNumber(stats['usedArea'])} Ac',
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 60,
                            color: Colors.white.withOpacity(0.3),
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          Expanded(
                            child: _buildUniformStatItem(
                              icon: Icons.check_circle_outline,
                              label: 'Available',
                              value:
                                  '${_formatNumber(stats['availableArea'])} Ac',
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 60,
                            color: Colors.white.withOpacity(0.3),
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          Expanded(
                            child: _buildUniformStatItem(
                              icon: Icons.analytics_outlined,
                              label: 'Utilization',
                              value:
                                  '${stats['avgUtilization'].toStringAsFixed(0)}%',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        _farms.isEmpty
            ? SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.agriculture,
                          size: 100,
                          color: Colors.grey.shade300,
                        ),
                        const SizedBox(height: 24),
                        const SmartReTranslator(
                          text: 'No Farms Found',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 12),
                        const SmartReTranslator(
                          text:
                              'You haven\'t created any farms yet. Start by adding your first farm to manage your crops better.',
                          style: TextStyle(
                            fontSize: 15,
                            color: Colors.grey,
                            height: 1.5,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 32),
                        ElevatedButton.icon(
                          onPressed: () async {
                            final result = await Navigator.push(
                              context,
                              smoothPageRoute(const AddFarmScreen()),
                            );
                            if (result == true) widget.onDataChanged();
                          },
                          icon: const Icon(Icons.add, color: Colors.white),
                          label: const SmartReTranslator(
                            text: 'Add Farm',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryGreen,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 32,
                              vertical: 16,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final farm = _farms[index];
                    return _buildFarmCard(farm);
                  }, childCount: _farms.length),
                ),
              ),
      ],
    );
  }

  Widget _buildFarmCard(Map<String, dynamic> farm) {
    final farmId = farm['farmid']?.toString() ?? '';
    final isPending = (farm['isdirty'] == 1 || farm['isuploaded'] == 0);

    final soilTypes = (farm['soil_types'] as List<dynamic>?) ?? [];
    final irrigations = (farm['irrigations'] as List<dynamic>?) ?? [];
    final waterSources = (farm['water_sources'] as List<dynamic>?) ?? [];

    final soilTypeNames = soilTypes
        .map((s) => s['name']?.toString() ?? '')
        .where((n) => n.isNotEmpty)
        .join(', ');

    final irrigationNames = irrigations
        .map((i) => i['methodname']?.toString() ?? '')
        .where((n) => n.isNotEmpty)
        .join(', ');

    final waterSourceNames = waterSources
        .map((w) => w['source']?.toString() ?? '')
        .where((n) => n.isNotEmpty)
        .join(', ');

    final activeCrops = _activeCropsByFarm[farmId] ?? const [];
    final totalFarmArea = _toDouble(farm['farmsize']);
    final usedArea = activeCrops.fold(
      0.0,
      (sum, crop) => sum + _toDouble(crop['fieldsize']),
    );
    final usagePercentage = totalFarmArea > 0
        ? (usedArea / totalFarmArea * 100).clamp(0, 100)
        : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: isPending
            ? Border.all(color: Colors.orange.shade300, width: 2)
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.agriculture,
                    color: AppColors.primaryGreen,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        farm['surveynumber']?.toString() ?? 'N/A',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.landscape,
                            size: 14,
                            color: Colors.grey.shade600,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${_formatNumber(farm['farmsize'])} ',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SmartReTranslator(
                            text: 'Ac',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(width: 12),
                          Icon(
                            Icons.eco,
                            size: 14,
                            color: Colors.grey.shade600,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${activeCrops.length} ',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SmartReTranslator(
                            text: 'Crops',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (isPending)
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.orange,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.cloud_upload,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: usagePercentage >= 90
                        ? Colors.red
                        : usagePercentage >= 70
                        ? Colors.orange
                        : AppColors.successColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${usagePercentage.toStringAsFixed(0)}%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            if (soilTypeNames.isNotEmpty ||
                irrigationNames.isNotEmpty ||
                waterSourceNames.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    if (soilTypeNames.isNotEmpty)
                      _buildCompactInfo(
                        Icons.terrain,
                        soilTypeNames,
                        Colors.brown.shade700,
                      ),
                    if (soilTypeNames.isNotEmpty && irrigationNames.isNotEmpty)
                      const SizedBox(height: 6),
                    if (irrigationNames.isNotEmpty)
                      _buildCompactInfo(
                        Icons.water_drop,
                        irrigationNames,
                        Colors.blue.shade700,
                      ),
                    if (irrigationNames.isNotEmpty &&
                        waterSourceNames.isNotEmpty)
                      const SizedBox(height: 6),
                    if (waterSourceNames.isNotEmpty)
                      _buildCompactInfo(
                        Icons.water,
                        waterSourceNames,
                        Colors.cyan.shade700,
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => _editFarm(farm),
                  icon: const Icon(Icons.edit, size: 16),
                  label: const SmartReTranslator(
                    text: 'Edit',
                    style: TextStyle(fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primaryGreen,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: () => _deleteFarm(farm),
                  icon: const Icon(Icons.delete, size: 16),
                  label: const SmartReTranslator(
                    text: 'Delete',
                    style: TextStyle(fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.errorColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactInfo(IconData icon, String text, Color color) {
    return Row(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: SmartReTranslator(
            text: text,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade700,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildUniformStatItem({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Column(
      children: [
        Icon(icon, color: Colors.white, size: 28),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        SmartReTranslator(
          text: label,
          style: TextStyle(
            fontSize: 11,
            color: Colors.white.withOpacity(0.9),
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

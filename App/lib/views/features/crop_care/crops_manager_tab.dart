part of 'crop_care_screen.dart';

class CropsManagerTab extends StatefulWidget {
  final VoidCallback onDataChanged;
  final TabController? parentTabController; // ✅ ADD THIS

  const CropsManagerTab({
    super.key,
    required this.onDataChanged,
    this.parentTabController, // ✅ ADD THIS
  });

  @override
  State<CropsManagerTab> createState() => _CropsManagerTabState();
}

class _CropsManagerTabState extends State<CropsManagerTab>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _crops = [];
  bool _hasFarms = false;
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
    _loadCrops();
  }

  Future<String?> _getAccessToken() async {
    return await _storage.read(key: 'access_token');
  }

  String _formatDateOnly(String? dateTimeString) {
    if (dateTimeString == null || dateTimeString.isEmpty) return '';
    try {
      if (dateTimeString.contains('T')) {
        return dateTimeString.split('T')[0];
      }
      if (dateTimeString.contains(' ')) {
        return dateTimeString.split(' ')[0];
      }
      return dateTimeString;
    } catch (e) {
      return dateTimeString;
    }
  }

  Future<void> _loadCrops() async {
    if (!mounted) return;
    final request = ++_readRequest;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final db = DatabaseHelper.instance;
      final allCrops = await db.getAllCrops();
      final activeCrops = allCrops
          .where((crop) => crop['isactive'] == 1)
          .toList();
      final pending = await db.getPendingCrops();
      final hasFarms = activeCrops.isNotEmpty || await db.hasFarms();

      if (!mounted || request != _readRequest) return;
      setState(() {
        _crops = activeCrops;
        _hasFarms = hasFarms;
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
      final allCrops = await db.getAllCrops();
      final activeCrops = allCrops
          .where((crop) => crop['isactive'] == 1)
          .toList();
      final pending = await db.getPendingCrops();
      final hasFarms = activeCrops.isNotEmpty || await db.hasFarms();

      if (mounted && request == _readRequest) {
        setState(() {
          _crops = activeCrops;
          _hasFarms = hasFarms;
          _pendingCount = pending.length;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('⚠️ Silent refresh error: $e');
    }
  }

  void _editCrop(Map<String, dynamic> crop) {
    Navigator.push(context, smoothPageRoute(AddCropScreen(crop: crop))).then((
      updated,
    ) {
      if (updated == true) widget.onDataChanged();
    });
  }

  Future<void> _deactivateCrop(Map<String, dynamic> crop) async {
    final cropId = crop['usercropid'].toString();
    final plantName =
        crop['plantname']?.toString() ??
        crop['plant_name']?.toString() ??
        'this crop';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const SmartReTranslator(
          text: 'Deactivate Crop?',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: SmartReTranslator(
          text:
              'Are you sure you want to deactivate $plantName? It will be hidden from the list.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const SmartReTranslator(text: 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.orange),
            child: const SmartReTranslator(text: 'Deactivate'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final db = DatabaseHelper.instance;
      await db.updateCropActiveStatus(cropId: cropId, isActive: 0);
      debugPrint('✅ Crop $cropId deactivated');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: SmartReTranslator(
              text: 'Crop deactivated and hidden from list',
            ),
            backgroundColor: Colors.orange,
          ),
        );
        _loadCrops();
      }
    } catch (e) {
      debugPrint('❌ Error deactivating crop: $e');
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
              text: 'Loading crops...',
              style: TextStyle(fontSize: 16, color: Colors.grey),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      );
    }

    if (_error != null && _crops.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: AppColors.errorColor),
            const SizedBox(height: 16),
            const SmartReTranslator(
              text: 'Error loading crops',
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
              onPressed: _loadCrops,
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

    final totalAcres = _crops.fold(
      0.0,
      (sum, c) => sum + _toDouble(c['fieldsize']),
    );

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
                      text: '$_pendingCount crop(s) pending sync',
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
        if (_error != null && _crops.isNotEmpty)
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
        if (_crops.isNotEmpty)
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [const Color(0xFF082E1B), const Color(0xFF005A2B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryGreen.withOpacity(0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildStatItem(
                    icon: Icons.eco,
                    label: 'Active Crops',
                    value: _crops.length.toString(),
                  ),
                  Container(
                    width: 1,
                    height: 60,
                    color: Colors.white.withOpacity(0.3),
                  ),
                  _buildStatItem(
                    icon: Icons.landscape,
                    label: 'Total Area',
                    value: '${_formatNumber(totalAcres)} Ac',
                  ),
                ],
              ),
            ),
          ),
        // ✅ FIXED: Check if farms exist before showing button
        _crops.isEmpty
            ? SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.eco, size: 100, color: Colors.grey.shade300),
                        const SizedBox(height: 24),
                        const SmartReTranslator(
                          text: 'No Active Crops',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 12),
                        // ✅ CONDITIONAL INSTRUCTION TEXT
                        SmartReTranslator(
                          text: _hasFarms
                              ? 'You haven\'t added any active crops yet. Start by creating your first crop.'
                              : 'To add crops, you need to create a farm first. Go to the Farms tab and add your first farm.',
                          style: const TextStyle(
                            fontSize: 15,
                            color: Colors.grey,
                            height: 1.5,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 32),
                        // ✅ CONDITIONAL BUTTON
                        if (_hasFarms)
                          ElevatedButton.icon(
                            onPressed: () async {
                              final result = await Navigator.push(
                                context,
                                smoothPageRoute(const AddCropScreen()),
                              );
                              if (result == true) widget.onDataChanged();
                            },
                            icon: const Icon(Icons.add, color: Colors.white),
                            label: const SmartReTranslator(
                              text: 'Add Crop',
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
                          )
                        else
                          ElevatedButton.icon(
                            onPressed: () {
                              // ✅ SWITCH TO FARMS TAB
                              widget.parentTabController?.animateTo(1);
                            },
                            icon: const Icon(
                              Icons.agriculture,
                              color: Colors.white,
                            ),
                            label: const SmartReTranslator(
                              text: 'Go to Farms',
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
                    final crop = _crops[index];
                    return _buildCropCard(crop);
                  }, childCount: _crops.length),
                ),
              ),
      ],
    );
  }

  Widget _buildCropCard(Map<String, dynamic> crop) {
    final isPending = (crop['isdirty'] == 1 || crop['isuploaded'] == 0);

    String? plantingDate = _formatDateOnly(crop['plantingdate']?.toString());
    String? harvestDate = _formatDateOnly(crop['harvestdate']?.toString());

    final plantName =
        crop['plantname']?.toString() ??
        crop['plant_name']?.toString() ??
        'Unknown';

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
                    color: AppColors.successColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.eco,
                    color: AppColors.successColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SmartReTranslator(
                        text: plantName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (crop['croptype'] != null) ...[
                        const SizedBox(height: 2),
                        SmartReTranslator(
                          text: crop['croptype'] as String,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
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
                InkWell(
                  onTap: () => _deactivateCrop(crop),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.successColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const SmartReTranslator(
                      text: 'Active',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.location_on,
                                  size: 14,
                                  color: Colors.grey.shade600,
                                ),
                                const SizedBox(width: 4),
                                const SmartReTranslator(
                                  text: 'Survey',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              crop['survey_number']?.toString() ?? 'N/A',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade800,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.crop_landscape,
                                  size: 14,
                                  color: AppColors.primaryGreen,
                                ),
                                const SizedBox(width: 4),
                                const SmartReTranslator(
                                  text: 'Area',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Text(
                                  '${_formatNumber(crop['fieldsize'])} ',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade800,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SmartReTranslator(
                                  text: 'Ac',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade800,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.calendar_month,
                                  size: 14,
                                  color: Colors.green.shade700,
                                ),
                                const SizedBox(width: 4),
                                const SmartReTranslator(
                                  text: 'Planted',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              plantingDate.isNotEmpty ? plantingDate : 'N/A',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade800,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.event_available,
                                  size: 14,
                                  color: Colors.amber.shade800,
                                ),
                                const SizedBox(width: 4),
                                const SmartReTranslator(
                                  text: 'Harvest',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              harvestDate.isNotEmpty ? harvestDate : 'N/A',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade800,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (crop['soiltype'] != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          Icons.terrain,
                          size: 14,
                          color: Colors.brown.shade700,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: SmartReTranslator(
                            text: crop['soiltype'] as String,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _editCrop(crop),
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
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem({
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
        ),
      ],
    );
  }
}

import 'package:agrhi/core/errors/app_failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/services/crop_care_sync_service.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/features/crop_care/add_edit_farm_screen.dart';
import 'package:agrhi/views/features/crop_care/add_edit_crop_screen.dart';
import 'package:agrhi/views/features/crop_care/crop_care_stats.dart';

import 'package:agrhi/core/utils/page_transitions.dart';

part 'crops_manager_tab.dart';
part 'farms_manager_tab.dart';

class CropCareScreen extends StatefulWidget {
  const CropCareScreen({super.key});

  @override
  State<CropCareScreen> createState() => _CropCareScreenState();
}

class _CropCareScreenState extends State<CropCareScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  final GlobalKey<_FarmsManagerTabState> _farmsTabKey = GlobalKey();
  final GlobalKey<_CropsManagerTabState> _cropsTabKey = GlobalKey();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this, initialIndex: 0);
    _syncCropCareIfOnline();
  }

  // ✅ HELPER METHOD: Check if device is connected
  Future<bool> _isConnected() async {
    final connectivityResult = await Connectivity().checkConnectivity();
    return connectivityResult.contains(ConnectivityResult.mobile) ||
        connectivityResult.contains(ConnectivityResult.wifi) ||
        connectivityResult.contains(ConnectivityResult.ethernet);
  }

  Future<void> _syncCropCareIfOnline() async {
    if (!await _isConnected()) return;

    // Preserve the existing trigger's credential key. The individual tabs
    // already own their refresh using the current access_token key.
    final token = await _storage.read(key: 'accesstoken');
    if (token == null || token.isEmpty) return;

    final result = await CropCareSyncService.instance.performFullSync(token);
    if (result['success'] == true) _loadTabs();
  }

  void _loadTabs() {
    _cropsTabKey.currentState?._loadCrops();
    _farmsTabKey.currentState?._loadFarms();
  }

  void _refreshBothTabs() {
    _loadTabs();
    _syncCropCareIfOnline();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // ✅ CustomAppBar WITHOUT TabBar
      appBar: CustomAppBar(title: 'Crop Care Manager', showOnlineStatus: true),
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add a crop or farm',
        onPressed: () async {
          bool changed = false;

          // ✅ If on Crops tab, check if farms exist first
          if (_tabController.index == 0) {
            // Check if farms exist
            final db = DatabaseHelper.instance;
            final hasFarms = await db.hasFarms();

            if (!hasFarms) {
              if (!context.mounted) return;
              _tabController.animateTo(1);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: SmartReTranslator(
                    text: 'Add a farm first, then you can add crops to it.',
                  ),
                ),
              );
              return;
            }

            // Farms exist, proceed to add crop
            if (!context.mounted) return;
            final result = await Navigator.push(
              context,
              smoothPageRoute(const AddCropScreen()),
            );
            changed = result == true;
          } else {
            // On Farms tab, directly add farm
            final result = await Navigator.push(
              context,
              smoothPageRoute(const AddFarmScreen()),
            );
            changed = result == true;
          }

          if (changed) _refreshBothTabs();
        },
        backgroundColor: AppColors.primaryGreen,
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: Column(
        children: [
          // ✅ TabBar BELOW AppBar
          Container(
            color: Colors.transparent,
            child: TabBar(
              controller: _tabController,
              indicatorColor: AppColors.primaryGreen,
              labelColor: AppColors.primaryGreen,
              unselectedLabelColor: AppColors.textPrimary,
              tabs: [
                Tab(
                  height: 48 + MediaQuery.textScalerOf(context).scale(14),
                  icon: const Icon(Icons.eco, size: 20),
                  child: SmartReTranslator(
                    text: 'Crops',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Tab(
                  height: 48 + MediaQuery.textScalerOf(context).scale(14),
                  icon: const Icon(Icons.agriculture, size: 20),
                  child: SmartReTranslator(
                    text: 'Farms',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          // ✅ TabBarView takes remaining space
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                CropsManagerTab(
                  key: _cropsTabKey,
                  onDataChanged: _refreshBothTabs,
                  parentTabController: _tabController, // ✅ PASS CONTROLLER
                ),
                FarmsManagerTab(
                  key: _farmsTabKey,
                  onDataChanged: _refreshBothTabs,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatNumber(Object? value) {
  final number = value is num
      ? value
      : value is String
      ? double.tryParse(value)
      : null;
  return number?.toStringAsFixed(2) ?? '0';
}

double _toDouble(Object? value) => switch (value) {
  num number => number.toDouble(),
  String text => double.tryParse(text) ?? 0.0,
  _ => 0.0,
};

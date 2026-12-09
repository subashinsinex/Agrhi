import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/services/farm_store_service.dart';
import 'package:agrhi/views/features/farm_store/add_edit_farm_product_screen.dart';
import 'package:agrhi/views/features/market_place/marketplace_style.dart';
import 'package:agrhi/views/shared/store_inventory_screen.dart';
import 'package:flutter/material.dart';

class FarmProductsScreen extends StatelessWidget {
  const FarmProductsScreen({
    super.key,
    this.loadProducts = FarmStoreService.getAllFarmProducts,
    this.toggleStatus = FarmStoreService.toggleFarmProductStatus,
  });

  final Future<List<Map<String, dynamic>>> Function(String) loadProducts;
  final Future<Map<String, dynamic>> Function(String) toggleStatus;

  Future<String?> _resolveFarmerId() async {
    final storage = StorageHelper();
    return await storage.read('user_id') ?? await storage.getUserId();
  }

  Future<bool> _toggleListing(String productId) async {
    final result = await toggleStatus(productId);
    if (result['success'] != true) {
      throw AppFailure(
        'Listing update failed',
        MarketplaceStyle.text(
          result['message'],
          fallback: 'Could not update the listing. Try again.',
        ),
      );
    }
    final value = result['is_available'];
    return value == null || value == true || value == 1;
  }

  @override
  Widget build(BuildContext context) {
    return StoreInventoryScreen(
      title: 'Farm Store',
      kind: StoreInventoryKind.farm,
      resolveOwnerId: _resolveFarmerId,
      loadProducts: loadProducts,
      toggleStatus: _toggleListing,
      buildEditor: (farmerId, product) =>
          AddEditFarmProductScreen(farmerId: farmerId, product: product),
    );
  }
}

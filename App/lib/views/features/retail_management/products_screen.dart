import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/retail_service.dart';
import 'package:agrhi/views/features/retail_management/add_edit_product_screen.dart';
import 'package:agrhi/views/shared/store_inventory_screen.dart';
import 'package:flutter/material.dart';

class ManageProductsScreen extends StatelessWidget {
  const ManageProductsScreen({
    super.key,
    required this.retailerId,
    this.shopName,
    this.loadProducts = RetailService.getProductsByRetailer,
    this.toggleStatus = RetailService.toggleProductStatus,
  });

  final String retailerId;
  final String? shopName;
  final Future<List<Map<String, dynamic>>> Function(String) loadProducts;
  final Future<Map<String, dynamic>> Function(String) toggleStatus;

  Future<bool> _toggleListing(String productId) async {
    final result = await toggleStatus(productId);
    final active = result['is_active'];
    if (active is bool) return active;
    throw const AppFailure(
      'Listing update failed',
      'Could not update the listing. Try again.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = shopName?.trim();
    return StoreInventoryScreen(
      key: ValueKey(retailerId),
      title: title == null || title.isEmpty ? 'Manage Products' : title,
      kind: StoreInventoryKind.retail,
      resolveOwnerId: () async => retailerId,
      loadProducts: loadProducts,
      toggleStatus: _toggleListing,
      buildEditor: (id, product) =>
          AddEditProductScreen(retailerId: id, product: product),
    );
  }
}

import 'package:agrhi/core/errors/app_failure.dart';
// lib/services/retail_service.dart

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http_parser/http_parser.dart';
import 'package:agrhi/services/api_service.dart';

class RetailService {
  static final ApiService _apiService = ApiService.instance;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // ✅ Timeout duration for multipart uploads
  static const Duration _uploadTimeout = Duration(seconds: 30);

  // Get Current User ID
  static Future<String?> _getCurrentUserId() async {
    try {
      final profileJson = await _storage.read(key: 'user_profile');
      if (profileJson == null) return null;

      final profile = jsonDecode(profileJson) as Map<String, dynamic>;
      return profile['user_id'];
    } catch (e) {
      debugPrint('❌ Error getting user ID (${e.runtimeType})');
      return null;
    }
  }

  // ✅ Create Shop (Step 1: Create retailer details, returns retailer_id)
  static Future<Map<String, dynamic>> createRetailer(
    Map<String, dynamic> data,
  ) async {
    try {
      debugPrint('📤 Creating new retailer...');
      debugPrint('📦 Request data: ${jsonEncode(data)}');

      final response = await _apiService.post(
        'retail/createretailers',
        body: data,
        requiresAuth: true,
      );

      if (response.isSuccess) {
        final result = response.data as Map<String, dynamic>;
        final retailerId = result['retailer_id'];

        if (retailerId == null) {
          throw Exception('No retailer_id returned from server');
        }

        debugPrint('✅ Shop created successfully with ID: $retailerId');
        return result;
      } else {
        final errorMsg = response.error ?? 'Failed to create shop';
        debugPrint('❌ Create shop failed: $errorMsg');
        throw Exception(errorMsg);
      }
    } catch (e) {
      debugPrint('❌ Error creating shop (${e.runtimeType})');
      rethrow;
    }
  }

  // ✅ Upload Shop Image (Step 2: Upload image with retailer_id)
  static Future<Map<String, dynamic>> uploadShopImage(
    String retailerId,
    File imageFile,
  ) async {
    final response = await _apiService.uploadFile(
      endpoint: '/shop-images/upload',
      file: imageFile,
      fieldName: 'image',
      additionalFields: {'retailer_id': retailerId},
      contentType: MediaType('image', 'jpeg'),
      filename:
          'shop_${retailerId}_${DateTime.now().millisecondsSinceEpoch}.jpg',
      timeout: _uploadTimeout,
    );
    if (!response.isSuccess) throw Exception(response.error);
    final data = response.data;
    return data is Map<String, dynamic>
        ? data
        : {'success': true, 'message': 'Image uploaded successfully'};
  }

  // ✅ Get All Shops for Current User
  static Future<List<Map<String, dynamic>>> getAllShops() async {
    final userId = await _getCurrentUserId();
    if (userId == null) {
      throw const AppFailure(
        'Profile unavailable',
        'Sign in again to load your shops.',
      );
    }
    final response = await _apiService.get(
      'retail/getretailers/$userId',
      requiresAuth: true,
    );
    if (response.isOffline) throw AppFailure.offline;
    final shops = response.data;
    if (!response.isSuccess || shops is! List) {
      throw const AppFailure(
        'Shops unavailable',
        'Could not load shops. Please try again.',
      );
    }
    return List<Map<String, dynamic>>.from(shops);
  }

  // ✅ Get Single Shop by ID
  static Future<Map<String, dynamic>?> getShopById(String retailerId) async {
    try {
      debugPrint('🔍 Fetching shop by ID: $retailerId');

      final response = await _apiService.get(
        'retail/getretail/$retailerId',
        requiresAuth: true,
      );

      if (response.isSuccess) {
        final result = response.data as Map<String, dynamic>;
        debugPrint('✅ Shop fetched successfully: $retailerId');
        return result;
      } else if (response.statusCode == 404) {
        debugPrint('⚠️ Shop not found: $retailerId');
        return null;
      } else if (response.isOffline) {
        debugPrint('⚠️ Offline - Cannot fetch shop');
        return null;
      } else {
        debugPrint('❌ Failed to fetch shop: ${response.error}');
        return null;
      }
    } catch (e) {
      debugPrint('❌ Error fetching shop (${e.runtimeType})');
      return null;
    }
  }

  // ✅ Update Shop
  static Future<void> updateRetailer(
    String retailerId,
    Map<String, dynamic> data,
  ) async {
    try {
      debugPrint('🔄 Updating retailer: $retailerId');
      debugPrint('📦 Update data: ${jsonEncode(data)}');

      final response = await _apiService.put(
        'retail/updateretailers/$retailerId',
        body: data,
        requiresAuth: true,
      );

      if (response.isSuccess) {
        debugPrint('✅ Shop updated successfully: $retailerId');
      } else {
        final errorMsg = response.error ?? 'Failed to update shop';
        debugPrint('❌ Update shop failed: $errorMsg');
        throw Exception(errorMsg);
      }
    } catch (e) {
      debugPrint('❌ Error updating shop (${e.runtimeType})');
      rethrow;
    }
  }

  // ✅ Create Product
  static Future<Map<String, dynamic>> createProduct(
    Map<String, dynamic> data,
  ) async {
    try {
      debugPrint('📤 Creating new product...');
      debugPrint('📦 Request data: ${jsonEncode(data)}');

      final response = await _apiService.post(
        'retail/createproducts',
        body: data,
        requiresAuth: true,
      );

      if (response.isSuccess) {
        final result = response.data as Map<String, dynamic>;
        final productId = result['product_id'];
        debugPrint('✅ Product created successfully: $productId');
        return result;
      } else {
        final errorMsg = response.error ?? 'Failed to create product';
        debugPrint('❌ Create product failed: $errorMsg');
        throw Exception(errorMsg);
      }
    } catch (e) {
      debugPrint('❌ Error creating product (${e.runtimeType})');
      rethrow;
    }
  }

  // ✅ Upload Product Image
  static Future<Map<String, dynamic>> uploadProductImage(
    String productId,
    File imageFile,
  ) async {
    final response = await _apiService.uploadFile(
      endpoint: '/product-images/upload',
      file: imageFile,
      fieldName: 'image',
      additionalFields: {'product_id': productId},
      contentType: MediaType('image', 'jpeg'),
      filename:
          'product_${productId}_${DateTime.now().millisecondsSinceEpoch}.jpg',
      timeout: _uploadTimeout,
    );
    if (!response.isSuccess) throw Exception(response.error);
    final data = response.data;
    return data is Map<String, dynamic>
        ? data
        : {'success': true, 'message': 'Image uploaded successfully'};
  }

  // ✅ Get Products by Shop
  static Future<List<Map<String, dynamic>>> getProductsByRetailer(
    String retailerId,
  ) async {
    final response = await _apiService.get(
      'retail/getproducts/retailer/$retailerId',
      requiresAuth: true,
    );
    if (response.isOffline) throw AppFailure.offline;
    final products = response.data;
    if (!response.isSuccess || products is! List) {
      throw const AppFailure(
        'Products unavailable',
        'Could not load products. Please try again.',
      );
    }
    return List<Map<String, dynamic>>.from(products);
  }

  // ✅ Update Product
  static Future<void> updateProduct(
    String productId,
    Map<String, dynamic> data,
  ) async {
    try {
      debugPrint('🔄 Updating product: $productId');
      debugPrint('📦 Update data: ${jsonEncode(data)}');

      final response = await _apiService.put(
        'retail/updateproducts/$productId',
        body: data,
        requiresAuth: true,
      );

      if (response.isSuccess) {
        debugPrint('✅ Product updated successfully: $productId');
      } else {
        final errorMsg = response.error ?? 'Failed to update product';
        debugPrint('❌ Update product failed: $errorMsg');
        throw Exception(errorMsg);
      }
    } catch (e) {
      debugPrint('❌ Error updating product (${e.runtimeType})');
      rethrow;
    }
  }

  // ✅ Toggle Product Active/Inactive Status
  static Future<Map<String, dynamic>> toggleProductStatus(
    String productId,
  ) async {
    try {
      debugPrint('🔄 Toggling product status: $productId');

      final response = await _apiService.post(
        'retail/products/$productId/toggle-status',
        requiresAuth: true,
      );

      if (response.isSuccess) {
        final result = response.data as Map<String, dynamic>;
        final isActive = result['is_active'] ?? false;
        debugPrint(
          '✅ Product status toggled successfully: $productId (Active: $isActive)',
        );
        return result;
      } else {
        final errorMsg = response.error ?? 'Failed to toggle product status';
        debugPrint('❌ Toggle product status failed: $errorMsg');
        throw Exception(errorMsg);
      }
    } catch (e) {
      debugPrint('❌ Error toggling product status (${e.runtimeType})');
      rethrow;
    }
  }

  // ✅ Clear cache
  static Future<void> clearCache() async {
    debugPrint('🧹 Retail cache cleared');
  }
}

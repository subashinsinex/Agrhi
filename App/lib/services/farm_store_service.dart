import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
// lib/services/farm_store_service.dart

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http_parser/http_parser.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'dart:convert';
import 'package:agrhi/services/api_service.dart';

class FarmStoreService {
  static final ApiService _apiService = ApiService.instance;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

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

  // ===== SHOP PLACE METHODS =====

  /// Add or update farmer shop location
  static Future<Map<String, dynamic>> addFarmerShopPlace({
    required double latitude,
    required double longitude,
  }) async {
    try {
      debugPrint('📍 Saving farmer shop location...');
      debugPrint('Latitude: $latitude, Longitude: $longitude');

      final response = await _apiService.post(
        'farmstore/add-farmer-shop-places',
        body: {'latitude': latitude, 'longitude': longitude},
        requiresAuth: true,
      );

      if (response.isSuccess) {
        debugPrint('✅ Shop place created successfully');
        return {
          'success': true,
          'data': response.data,
          'shopPlace': response.data['shopPlace'],
        };
      } else {
        debugPrint('❌ Failed to create shop place: ${response.error}');

        if (response.isOffline) {
          return {
            'success': false,
            'message': 'No internet connection',
            'isOffline': true,
          };
        } else if (response.isUnauthenticated || response.isUnauthorized) {
          return {
            'success': false,
            'message': 'Authentication required',
            'needsAuth': true,
          };
        } else {
          return {
            'success': false,
            'message': response.error ?? 'Failed to save location',
          };
        }
      }
    } catch (e) {
      debugPrint('❌ Exception in addFarmerShopPlace (${e.runtimeType})');
      return {'success': false, 'message': 'Error saving location: $e'};
    }
  }

  /// Get current farmer's shop location
  static Future<Map<String, dynamic>> getMyShopPlace() async {
    try {
      final token = await StorageHelper().getAccessToken();
      final userId = token == null
          ? null
          : JwtDecoder.decode(token)['user_id']?.toString();

      if (userId == null || userId.trim().isEmpty) {
        return {
          'success': false,
          'message': 'User not found',
          'needsAuth': true,
        };
      }

      final response = await _apiService.get(
        'farmstore/farmer-shop-places/${Uri.encodeComponent(userId)}',
        requiresAuth: true,
      );

      if (response.isSuccess) {
        final places = response.data as List;
        debugPrint('✅ Fetched ${places.length} shop place(s)');

        if (places.isNotEmpty) {
          return {
            'success': true,
            'shopPlace': places.first,
            'hasLocation': true,
            'latitude': places.first['latitude'],
            'longitude': places.first['longitude'],
          };
        } else {
          return {
            'success': true,
            'hasLocation': false,
            'message': 'No location set yet',
          };
        }
      } else {
        return {
          'success': false,
          'message': response.error ?? 'Failed to fetch location',
          'isOffline': response.isOffline,
        };
      }
    } catch (e) {
      debugPrint('❌ Error fetching my shop place (${e.runtimeType})');
      return {'success': false, 'message': 'Could not check your shop setup'};
    }
  }

  // ===== FARM PRODUCT METHODS =====

  /// Create new farm product (Step 1: returns product_id)
  static Future<Map<String, dynamic>> createFarmProduct(
    Map<String, dynamic> data,
  ) async {
    try {
      debugPrint('📤 Creating new farm product...');
      debugPrint('📦 Request data: ${jsonEncode(data)}');

      final response = await _apiService.post(
        'farmstore/farm-products',
        body: data,
        requiresAuth: true,
      );

      if (response.isSuccess) {
        final result = response.data as Map<String, dynamic>;
        final productId = result['product_id'];

        if (productId == null) {
          throw Exception('No product_id returned from server');
        }

        debugPrint('✅ Product created successfully with ID: $productId');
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

  /// Upload product image (Step 2: Upload image with product_id)
  static Future<Map<String, dynamic>> uploadFarmProductImage(
    String productId,
    File imageFile,
  ) async {
    final response = await _apiService.uploadFile(
      endpoint: '/product-images/upload-farm',
      file: imageFile,
      fieldName: 'image',
      additionalFields: {'product_id': productId},
      contentType: MediaType('image', 'jpeg'),
      filename:
          'farm_product_${productId}_${DateTime.now().millisecondsSinceEpoch}.jpg',
      timeout: _uploadTimeout,
    );
    if (!response.isSuccess) throw Exception(response.error);
    final data = response.data;
    return data is Map<String, dynamic>
        ? data
        : {'success': true, 'message': 'Image uploaded successfully'};
  }

  /// Get all products for current farmer
  static Future<List<Map<String, dynamic>>> getAllFarmProducts([
    String? farmerId,
  ]) async {
    final userId = farmerId ?? await _getCurrentUserId();
    if (userId == null) {
      throw const AppFailure(
        'Profile unavailable',
        'Sign in again to load your products.',
      );
    }

    final response = await _apiService.get(
      'farmstore/farm-products/farmer/$userId',
      requiresAuth: true,
    );
    if (response.isOffline) throw AppFailure.offline;
    final data = response.data;
    final products = data is Map ? data['products'] : data;
    if (!response.isSuccess || products is! List) {
      throw const AppFailure(
        'Products unavailable',
        'Could not load products. Please try again.',
      );
    }
    return List<Map<String, dynamic>>.from(products);
  }

  /// Update existing product
  static Future<void> updateFarmProduct(
    String productId,
    Map<String, dynamic> data,
  ) async {
    try {
      debugPrint('🔄 Updating product: $productId');
      debugPrint('📦 Update data: ${jsonEncode(data)}');

      final response = await _apiService.put(
        'farmstore/farm-products/$productId',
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

  /// Toggle product availability status
  static Future<Map<String, dynamic>> toggleFarmProductStatus(
    String productId,
  ) async {
    try {
      debugPrint('🔄 Toggling product status: $productId');

      final response = await _apiService.put(
        'farmstore/farm-products/$productId/toggle-status',
        body: {},
        requiresAuth: true,
      );

      if (response.isSuccess) {
        final result = response.data as Map<String, dynamic>;
        final isAvailable = result['is_available'] ?? false;
        debugPrint(
          '✅ Product status toggled successfully: $productId (Available: $isAvailable)',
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
}

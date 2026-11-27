import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class StorageHelper {
  // Singleton pattern - ensure only one configured instance
  static final StorageHelper _instance = StorageHelper.withStorage(
    const FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock,
        synchronizable: false,
      ),
    ),
  );
  factory StorageHelper() => _instance;

  @visibleForTesting
  StorageHelper.withStorage(this._storage);

  final FlutterSecureStorage _storage;

  /// A successful read of an absent or empty value needs no retry.
  Future<String?> read(String key, {int maxRetries = 3}) async {
    for (int i = 0; i < maxRetries; i++) {
      try {
        final value = await _storage.read(key: key);
        return value == null || value.isEmpty ? null : value;
      } on Exception {
        if (i == maxRetries - 1) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 100 * (i + 1)));
      }
    }
    return null;
  }

  /// Write to storage
  Future<void> write(String key, String value) async {
    await _storage.write(key: key, value: value);
  }

  /// Delete from storage
  Future<void> delete(String key) async {
    await _storage.delete(key: key);
  }

  /// Get access token
  Future<String?> getAccessToken() async {
    return await read('access_token');
  }

  /// Get refresh token
  Future<String?> getRefreshToken() async {
    return await read('refresh_token');
  }

  /// Get user profile
  Future<String?> getUserProfile() async {
    return await read('user_profile');
  }

  /// Get user id from profile
  Future<String?> getUserId() async {
    final profileJson = await getUserProfile();
    if (profileJson != null) {
      try {
        final profileMap = Map<String, dynamic>.from(
          jsonDecode(profileJson) as Map<String, dynamic>,
        );
        return profileMap['user_id'] as String?;
      } catch (_) {
        debugPrint('Could not read the stored profile identifier');
      }
    }
    return null;
  }
}

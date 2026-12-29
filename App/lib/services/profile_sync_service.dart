import 'dart:convert';
import 'dart:io';

import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/media_download_service.dart';
import 'package:agrhi/services/profile_edits.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Remote profile refresh and pending edit delivery for the active session.
class ProfileSyncService {
  ProfileSyncService._(this._api);

  static final instance = ProfileSyncService._(ApiService.instance);
  final ApiService _api;

  @visibleForTesting
  ProfileSyncService.withApi(ApiService api) : this._(api);

  bool _isSyncingProfileData = false;
  bool _isUploadingProfilePicture = false;
  String? _uploadingProfilePhotoPath;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
      synchronizable: false,
    ),
  );

  // ================= PROFILE SYNC =================

  /// Get count of pending profile updates (for UI display)
  Future<int> getPendingProfileUpdatesCount() async {
    return SessionCoordinator.instance.run(() async {
      try {
        int count = 0;

        if (await ProfileEdits.hasPendingData()) count++;
        if (await ProfileEdits.hasPendingPhoto()) count++;
        return count;
      } catch (e) {
        debugPrint(
          '❌ Error getting pending profile updates count (${e.runtimeType})',
        );
        return 0;
      }
    });
  }

  /// Sync all profile updates (data + picture)
  Future<Map<String, dynamic>> syncPendingUpdates() async {
    return SessionCoordinator.instance.run(() async {
      try {
        debugPrint('🔄 Starting profile sync...');

        int processed = 0;
        final errors = <String>[];

        // 1️⃣ Sync profile data updates
        final dataResult = await _syncProfileData();
        if (dataResult['success']) {
          processed++;
        } else if (dataResult['skipped'] != true) {
          errors.add('profile_data: ${dataResult['error']}');
        }

        // 2️⃣ Sync profile picture upload
        final pictureResult = await _syncProfilePicture();
        if (pictureResult['success']) {
          processed++;
        } else if (pictureResult['skipped'] != true) {
          errors.add('profile_picture: ${pictureResult['error']}');
        }

        return {
          'success': errors.isEmpty,
          'processed': processed,
          'errors': errors,
          'timestamp': DateTime.now().toIso8601String(),
        };
      } catch (e) {
        debugPrint('❌ Profile sync error (${e.runtimeType})');
        return {
          'success': false,
          'processed': 0,
          'error': AppFailure.from(e).message,
        };
      }
    });
  }

  /// Sync profile data (name, email, address, etc.)
  Future<Map<String, dynamic>> _syncProfileData() async {
    if (_isSyncingProfileData) return {'success': false, 'skipped': true};
    _isSyncingProfileData = true;
    try {
      final updatesJson = await ProfileEdits.withStorage(
        () => _storage.read(key: ProfileEdits.dataPayload),
      );
      if (updatesJson == null || updatesJson.isEmpty) {
        return {'success': true, 'skipped': true};
      }

      final updates = jsonDecode(updatesJson) as Map<String, dynamic>;
      final userId = await _storage.read(key: 'user_id');

      if (userId == null) {
        return {'success': false, 'error': 'User ID not found'};
      }

      // Send updates to server
      final response = await _api.put(
        '/profile/updateUser/$userId',
        body: updates,
        requiresAuth: true,
        timeout: const Duration(seconds: 30),
      );

      if (response.isSuccess || response.statusCode == 200) {
        await ProfileEdits.acknowledgeData(updatesJson);

        debugPrint('✅ Profile data synced successfully');
        return {'success': true};
      } else if (response.isOffline) {
        debugPrint('⚠️ Profile data sync skipped - offline');
        return {'success': false, 'error': 'offline', 'skipped': true};
      } else {
        debugPrint('❌ Profile data sync failed: ${response.error}');
        return {'success': false, 'error': response.error};
      }
    } catch (e) {
      debugPrint('❌ Profile data sync error (${e.runtimeType})');
      return {'success': false, 'error': AppFailure.from(e).message};
    } finally {
      _isSyncingProfileData = false;
    }
  }

  /// ✅ FIXED: Sync profile picture upload with lock to prevent duplicates
  Future<Map<String, dynamic>> _syncProfilePicture() async {
    // ✅ Check if already uploading
    if (_isUploadingProfilePicture) {
      debugPrint('⏭️ Profile picture upload already in progress - skipping');
      return {
        'success': false,
        'error': 'Upload already in progress',
        'skipped': true,
      };
    }

    _isUploadingProfilePicture = true; // ✅ Lock upload

    try {
      final imageLocalPath = await ProfileEdits.withStorage(() async {
        final path = await ProfileEdits.pendingPhotoPath();
        _uploadingProfilePhotoPath = path;
        return path;
      });
      if (imageLocalPath == null) return {'success': true, 'skipped': true};
      if (imageLocalPath.isEmpty || !await File(imageLocalPath).exists()) {
        return {
          'success': false,
          'error': 'Pending profile photo is unavailable',
        };
      }
      final file = File(imageLocalPath);

      // ✅ Upload using ApiService (no additionalFields - user_id from JWT)
      final response = await _api.uploadFile(
        endpoint: '/profile/upload-photo',
        file: file,
        fieldName: 'image',
      );

      if (response.isSuccess) {
        final data = response.data;
        if (data is! Map<String, dynamic>) {
          throw const FormatException('Invalid profile upload response');
        }
        final picUrl = data['pic_url'] as String?;

        if (data['success'] != true ||
            picUrl == null ||
            !RegExp(
              r'^/uploads/profile_images/[a-zA-Z0-9_-]+\.(?:jpe?g|png|webp)$',
              caseSensitive: false,
            ).hasMatch(picUrl)) {
          throw const FormatException('Invalid profile photo confirmation');
        }
        if (!await ProfileEdits.acknowledgePhoto(imageLocalPath, picUrl)) {
          return {'success': false, 'skipped': true};
        }
        return {'success': true, 'pic_url': picUrl};
      }

      debugPrint('❌ Profile picture upload failed: ${response.error}');
      return {'success': false, 'error': response.error};
    } catch (e) {
      debugPrint('❌ Error uploading profile picture (${e.runtimeType})');
      return {'success': false, 'error': AppFailure.from(e).message};
    } finally {
      final path = _uploadingProfilePhotoPath;
      try {
        if (path != null && path.isNotEmpty) {
          await ProfileEdits.withStorage(() async {
            _uploadingProfilePhotoPath = null;
            if (await _storage.read(key: ProfileEdits.photoPath) != path &&
                await ProfileEdits.pendingPhotoPath() != path) {
              await removeSupersededProfilePhoto(path);
            }
          });
        }
      } finally {
        _uploadingProfilePhotoPath = null;
        _isUploadingProfilePicture = false;
      }
    }
  }

  Future<bool> runProfilePhotoRemoval(Future<bool> Function() remove) =>
      SessionCoordinator.instance.run(() async {
        if (_isUploadingProfilePicture) {
          throw const AppFailure(
            'Photo sync in progress',
            'Wait for the profile photo to finish syncing, then try again.',
          );
        }
        _isUploadingProfilePicture = true;
        try {
          return await remove();
        } finally {
          _isUploadingProfilePicture = false;
        }
      });

  Future<void> removeSupersededProfilePhoto(String path) async {
    if (_uploadingProfilePhotoPath == path) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      debugPrint('Could not clear superseded profile photo');
    }
  }

  /// Refresh profile fields and reconcile the photo confirmed by the server.
  Future<void> refreshStoredProfile() async {
    try {
      if (await ProfileEdits.hasPendingData() ||
          await ProfileEdits.hasPendingPhoto()) {
        return;
      }
      final userId = await _storage.read(key: 'user_id');
      if (userId == null) return;

      final initialProfile = await _storage.read(key: ProfileEdits.profile);
      final response = await _api.get(
        '/profile/getUserDetails/$userId',
        requiresAuth: true,
        timeout: const Duration(seconds: 30),
      );
      final data = response.data;
      if (!response.isSuccess || data is! Map<String, dynamic>) return;

      final accepted = await ProfileEdits.withStorage(() async {
        if (await ProfileEdits.hasPendingData() ||
            await ProfileEdits.hasPendingPhoto()) {
          return false;
        }
        final profileJson = await _storage.read(key: ProfileEdits.profile);
        if (profileJson != initialProfile) return false;

        final local = profileJson == null
            ? null
            : jsonDecode(profileJson) as Map<String, dynamic>;
        final localUpdatedAt = DateTime.tryParse(
          local?['updated_at']?.toString() ?? '',
        );
        final remoteUpdatedAt = DateTime.tryParse(
          data['updated_at']?.toString() ?? '',
        );
        if (local == null ||
            (remoteUpdatedAt != null &&
                (localUpdatedAt == null ||
                    remoteUpdatedAt.isAfter(localUpdatedAt)))) {
          await _storage.write(
            key: ProfileEdits.profile,
            value: jsonEncode(data),
          );
        } else if (data.containsKey('pic_url')) {
          // Local profile edits use the device clock. Reconcile the server photo
          // even when that clock makes the cached profile timestamp newer.
          local['pic_url'] = data['pic_url'];
          await _storage.write(
            key: ProfileEdits.profile,
            value: jsonEncode(local),
          );
        }
        return data.containsKey('pic_url');
      });
      if (accepted) await syncCachedProfilePhoto();
    } catch (e) {
      debugPrint('⚠️ Profile sync error (${e.runtimeType})');
    }
  }

  static const _cachedPhotoUrlKey = 'profile_image_server_url';

  Future<String?> _storedPhotoUrl() async {
    final profileJson = await _storage.read(key: ProfileEdits.profile);
    if (profileJson == null) return null;
    final profile = jsonDecode(profileJson) as Map<String, dynamic>;
    if (!profile.containsKey('pic_url')) return null;
    final url = profile['pic_url'];
    if (url == null) return 'no-image';
    return url is String && url.isNotEmpty ? url : null;
  }

  Future<void> syncCachedProfilePhoto() async {
    try {
      await SessionCoordinator.instance.run(() async {
        final pendingDownload = await ProfileEdits.withStorage(() async {
          if (await ProfileEdits.hasPendingPhoto()) return null;
          final url = await _storedPhotoUrl();
          if (url == null) return null;

          final previousPath = await _storage.read(key: ProfileEdits.photoPath);
          if (url == 'no-image') {
            await _storage.delete(key: ProfileEdits.photoPath);
            await _storage.delete(key: _cachedPhotoUrlKey);
            await _storage.delete(key: 'profile_image_id');
            if (previousPath != null) {
              final directory = await getApplicationDocumentsDirectory();
              if (previousPath.startsWith(
                '${directory.path}/profile_pictures/',
              )) {
                await removeSupersededProfilePhoto(previousPath);
              }
            }
            return null;
          }

          if (await _storage.read(key: _cachedPhotoUrlKey) == url &&
              previousPath != null &&
              await File(previousPath).exists()) {
            return null;
          }
          return (url: url, previousPath: previousPath);
        });
        if (pendingDownload == null) return;

        final token = await _storage.read(key: 'access_token');
        if (token == null || token.isEmpty) return;
        final response = await MediaDownloadService.get(
          pendingDownload.url,
          token,
        );
        if (response.statusCode != 200 || response.bodyBytes.isEmpty) return;

        await ProfileEdits.withStorage(() async {
          // A local edit or a newer server profile can supersede this download.
          if (await ProfileEdits.hasPendingPhoto() ||
              await _storedPhotoUrl() != pendingDownload.url ||
              await _storage.read(key: ProfileEdits.photoPath) !=
                  pendingDownload.previousPath) {
            return;
          }
          final directory = await getApplicationDocumentsDirectory();
          final profileDir = await Directory(
            '${directory.path}/profile_pictures',
          ).create(recursive: true);
          final timestamp = DateTime.now().microsecondsSinceEpoch;
          final file = File('${profileDir.path}/profile_$timestamp');
          await file.writeAsBytes(response.bodyBytes);
          await _storage.write(key: ProfileEdits.photoPath, value: file.path);
          await _storage.write(
            key: _cachedPhotoUrlKey,
            value: pendingDownload.url,
          );
          final previousPath = pendingDownload.previousPath;
          if (previousPath != null &&
              previousPath.startsWith('${profileDir.path}/')) {
            await removeSupersededProfilePhoto(previousPath);
          }
        });
      });
    } catch (error) {
      debugPrint('Profile picture sync failed (${error.runtimeType})');
    }
  }
}

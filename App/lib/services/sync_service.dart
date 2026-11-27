import 'package:agrhi/services/catalog_sync_service.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/media_download_service.dart';
import 'package:agrhi/services/profile_sync_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
// lib/services/sync_service.dart

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/api_service.dart';

/// Service for two-way sync of disease analysis, images, and profile
class SyncService {
  static final SyncService instance = SyncService._init();
  SyncService._init();

  final DatabaseHelper _db = DatabaseHelper.instance;

  // ✅ Sync locks to prevent duplicate operations
  bool _isSyncing = false;
  final _imagesDownloading = <String, Future<String?>>{};

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
      synchronizable: false,
    ),
  );

  // ================= FULL SYNC =================

  /// Perform full sync: catalogs + analyses + images + profile
  Future<Map<String, dynamic>> performFullSync(
    String accessToken, {
    bool refreshProfile = true,
  }) async {
    return SessionCoordinator.instance.run(() async {
      // ✅ Check if already syncing
      if (_isSyncing) {
        debugPrint('⏭️ Disease sync already in progress - skipping');
        return {
          'success': false,
          'error': 'Sync already in progress',
          'skipped': true,
        };
      }

      _isSyncing = true; // ✅ Lock sync

      try {
        debugPrint('🔄 Starting full sync...');

        // Step 1: Sync catalogs (diseases, remedies, plants, etc.)
        final catalogResult = await CatalogSyncService.instance
            .smartSyncCatalogs(accessToken);

        // Step 2: Two-way sync for analyses and images
        final twoWayResult = await performTwoWaySync(accessToken);

        // Step 3: Sync profile based on updated_at
        if (refreshProfile) {
          await ProfileSyncService.instance.refreshStoredProfile();
        }

        // Step 4: Sync pending profile updates (data + picture)
        final profileSyncResult = await ProfileSyncService.instance
            .syncPendingUpdates();

        final success =
            catalogResult['success'] == true &&
            twoWayResult['success'] == true &&
            profileSyncResult['success'] == true;

        if (success) {
          debugPrint('✅ Full sync completed');
        }

        return {
          'success': success,
          'catalogs': catalogResult,
          'two_way_sync': twoWayResult,
          'profile_sync': profileSyncResult,
          'timestamp': DateTime.now().toIso8601String(),
        };
      } catch (e) {
        debugPrint('❌ Full sync error (${e.runtimeType})');
        return {'success': false, 'error': AppFailure.from(e).message};
      } finally {
        _isSyncing = false; // ✅ Unlock sync
      }
    });
  }

  // ================= TWO-WAY SYNC FOR DISEASE ANALYSIS =================

  /// Complete two-way sync: upload pending analyses/images and download analysis metadata changes
  Future<Map<String, dynamic>> performTwoWaySync(String accessToken) async {
    return SessionCoordinator.instance.run(() async {
      try {
        debugPrint('🔄 Starting two-way sync...');

        // Step 1: Push local changes to server (upload pending analyses)
        final uploadResult = await uploadPendingAnalyses(accessToken);

        // Step 2: Pull server updates (download new/changed analyses)
        final downloadResult = await downloadServerAnalyses(accessToken);

        // Step 3: Upload local images that haven't been uploaded
        final imageUploadResult = await syncImages();

        final allSuccess =
            uploadResult['success'] &&
            downloadResult['success'] &&
            imageUploadResult['success'];

        return {
          'success': allSuccess,
          'upload': uploadResult,
          'download': downloadResult,
          'image_upload': imageUploadResult,
          'timestamp': DateTime.now().toIso8601String(),
        };
      } catch (e) {
        debugPrint('❌ Two-way sync error (${e.runtimeType})');
        return {'success': false, 'error': AppFailure.from(e).message};
      }
    });
  }

  // ================= UPLOAD (PUSH LOCAL TO SERVER) =================

  /// Upload pending disease analyses to server as JSON batch
  Future<Map<String, dynamic>> uploadPendingAnalyses(String accessToken) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final pending = await _db.getPendingAnalyses();
        debugPrint('📤 Uploading ${pending.length} pending analyses...');

        if (pending.isEmpty) {
          return {
            'success': true,
            'message': 'No pending analyses',
            'uploaded': 0,
          };
        }

        final analysesToUpload = <Map<String, dynamic>>[];

        for (final analysis in pending) {
          analysesToUpload.add({
            'id': analysis['id'],
            'user_id': analysis['user_id'],
            'plant_id': analysis['plant_id'],
            'image_id': analysis['image_id'],
            'disease_id': analysis['disease_id'],
            'confidence': analysis['confidence'],
            'created_at': analysis['created_at'],
          });
        }

        // ✅ USE ApiService
        final response = await ApiService.instance.post(
          '/sync/batch-upload',
          body: {'analyses': analysesToUpload},
          requiresAuth: true,
        );

        debugPrint('📡 Upload response: ${response.statusCode}');

        if (response.isSuccess) {
          final responseData = response.data;
          final uploadedIds =
              (responseData['uploaded_ids'] as List?)
                  ?.map((id) => id.toString())
                  .toList() ??
              [];

          // Mark uploaded analyses as synced
          for (final id in uploadedIds) {
            await _db.markAsUploaded(id, null);
          }

          debugPrint('✅ Uploaded ${uploadedIds.length} analyses');

          return {
            'success': true,
            'uploaded': uploadedIds.length,
            'uploaded_ids': uploadedIds,
          };
        }

        debugPrint('❌ Upload failed: ${response.statusCode}');
        debugPrint('Response error: ${response.error}');
        return {
          'success': false,
          'message': 'Upload failed: ${response.error}',
          'uploaded': 0,
        };
      } catch (e) {
        debugPrint('❌ Upload error (${e.runtimeType})');
        return {
          'success': false,
          'error': AppFailure.from(e).message,
          'uploaded': 0,
        };
      }
    });
  }

  // ================= DOWNLOAD (PULL FROM SERVER) =================

  /// Download disease analyses from server as JSON
  Future<Map<String, dynamic>> downloadServerAnalyses(
    String accessToken, {
    String? since,
  }) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final lastSync = since ?? await _getLastSyncTimestamp();

        debugPrint('📥 Downloading analyses since: ${lastSync ?? "beginning"}');

        // ✅ USE ApiService
        final response = await ApiService.instance.get(
          '/sync/changes',
          queryParams: lastSync != null ? {'since': lastSync} : null,
          requiresAuth: true,
        );

        debugPrint('📡 Download response: ${response.statusCode}');

        if (response.isSuccess) {
          final data = response.data;
          final analyses =
              (data['analyses'] as List?)?.cast<Map<String, dynamic>>() ?? [];
          final deletedIds =
              (data['deleted_ids'] as List?)
                  ?.map((id) => id.toString())
                  .toList() ??
              [];

          debugPrint(
            '📦 Received ${analyses.length} analyses, ${deletedIds.length} deletions',
          );

          // Apply server changes locally
          await _applyServerChanges(analyses, deletedIds);

          // Update sync timestamp in secure storage
          await _updateLastSyncTimestamp(data['server_timestamp']);

          return {
            'success': true,
            'downloaded': analyses.length,
            'deleted': deletedIds.length,
          };
        }

        debugPrint('❌ Download failed: ${response.statusCode}');
        debugPrint('Response error: ${response.error}');
        return {
          'success': false,
          'message': 'Download failed: ${response.error}',
          'downloaded': 0,
          'deleted': 0,
        };
      } catch (e) {
        debugPrint('❌ Download error (${e.runtimeType})');
        return {
          'success': false,
          'error': AppFailure.from(e).message,
          'downloaded': 0,
          'deleted': 0,
        };
      }
    });
  }

  /// Apply server changes to local database
  Future<void> _applyServerChanges(
    List<Map<String, dynamic>> analyses,
    List<String> deletedIds,
  ) async {
    final db = await _db.database;

    await db.transaction((txn) async {
      // Apply analyses from server
      for (final analysis in analyses) {
        // Handle image if present
        if (analysis['image_id'] != null) {
          final imageExists = await txn.query(
            'images',
            where: 'image_id = ?',
            whereArgs: [analysis['image_id']],
            limit: 1,
          );

          final serverImageUrl = analysis['server_image_url'] as String?;

          // Check: Is this a placeholder URL or real URL?
          final isPlaceholder =
              serverImageUrl == null ||
              serverImageUrl == '/uploads/images/pending' ||
              serverImageUrl.isEmpty;

          if (imageExists.isEmpty) {
            // Insert new image record
            await txn.insert('images', {
              'image_id': analysis['image_id'],
              'local_path': '',
              'server_image_url': serverImageUrl,
              'is_uploaded': isPlaceholder ? 0 : 1,
            });
            debugPrint(
              '📥 Created image record: ${analysis['image_id']} (uploaded: ${!isPlaceholder})',
            );
          } else {
            // Update existing image record
            final existingLocalPath =
                imageExists.first['local_path'] as String?;

            await txn.update(
              'images',
              {
                'server_image_url': serverImageUrl,
                'is_uploaded': isPlaceholder ? 0 : 1,
                if (existingLocalPath != null && existingLocalPath.isNotEmpty)
                  'local_path': existingLocalPath,
              },
              where: 'image_id = ?',
              whereArgs: [analysis['image_id']],
            );
            debugPrint(
              '📥 Updated image record: ${analysis['image_id']} (uploaded: ${!isPlaceholder})',
            );
          }
        }

        // Handle analysis
        final exists = await txn.query(
          'disease_analysis_results',
          where: 'id = ?',
          whereArgs: [analysis['id']],
          limit: 1,
        );

        if (exists.isEmpty) {
          await txn.insert('disease_analysis_results', {
            'id': analysis['id'],
            'user_id': analysis['user_id'],
            'plant_id': analysis['plant_id'],
            'image_id': analysis['image_id'],
            'disease_id': analysis['disease_id'],
            'confidence': analysis['confidence'],
            'created_at': analysis['created_at'],
            'is_uploaded': 1,
            'is_dirty': 0,
          });
        } else {
          await txn.update(
            'disease_analysis_results',
            {
              'user_id': analysis['user_id'],
              'plant_id': analysis['plant_id'],
              'image_id': analysis['image_id'],
              'disease_id': analysis['disease_id'],
              'confidence': analysis['confidence'],
              'is_uploaded': 1,
              'is_dirty': 0,
            },
            where: 'id = ?',
            whereArgs: [analysis['id']],
          );
        }
      }

      // Handle deletions
      for (final id in deletedIds) {
        await txn.delete(
          'disease_analysis_results',
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    });

    debugPrint(
      '✅ Applied ${analyses.length} updates and ${deletedIds.length} deletions',
    );
  }

  // ================= IMAGE UPLOAD (LOCAL TO SERVER) =================

  /// Sync images: upload local images to server
  Future<Map<String, dynamic>> syncImages() async {
    return SessionCoordinator.instance.run(() async {
      try {
        final pendingImages = await _db.getPendingAnalysisImages();

        debugPrint('📤 Syncing ${pendingImages.length} images...');

        int uploaded = 0;

        for (final image in pendingImages) {
          final localPath = image['local_path'] as String;
          final imageId = image['image_id'] as String;

          if (File(localPath).existsSync()) {
            debugPrint('Uploading a queued diagnosis image');
            final result = await _uploadImage(imageId, localPath);
            if (result['success']) {
              uploaded++;
            } else {
              debugPrint('Queued diagnosis image upload failed');
            }
          } else {
            debugPrint('Queued diagnosis image file is missing');
          }
        }

        return {
          'success': uploaded == pendingImages.length,
          'uploaded': uploaded,
          'total': pendingImages.length,
        };
      } catch (e) {
        debugPrint('❌ Image sync error (${e.runtimeType})');
        return {
          'success': false,
          'error': AppFailure.from(e).message,
          'uploaded': 0,
        };
      }
    });
  }

  /// Upload single image file to server
  Future<Map<String, dynamic>> _uploadImage(
    String imageId,
    String localPath,
  ) async {
    try {
      final response = await ApiService.instance.uploadFile(
        endpoint: '/sync/images/upload',
        file: File(localPath),
        fieldName: 'image',
        additionalFields: {'image_id': imageId},
        timeout: const Duration(seconds: 30),
        retryTerms: false,
      );
      final data = response.data;
      if (response.isSuccess && data is Map) {
        final serverUrl = data['server_image_url'] ?? data['url'];
        if (serverUrl is! String || serverUrl.isEmpty) {
          return {'success': false, 'message': 'Missing image location'};
        }

        // Update local database with server URL
        final db = await _db.database;
        await db.update(
          'images',
          {'server_image_url': serverUrl, 'is_uploaded': 1},
          where: 'image_id = ?',
          whereArgs: [imageId],
        );

        return {'success': true, 'server_url': serverUrl};
      }

      debugPrint('❌ Image upload failed: ${response.statusCode}');
      return {'success': false, 'message': 'HTTP ${response.statusCode}'};
    } catch (e) {
      debugPrint('❌ Image upload error (${e.runtimeType})');
      return {'success': false, 'error': AppFailure.from(e).message};
    }
  }

  // ================= IMAGE DOWNLOAD (SERVER TO LOCAL) =================

  /// Download images from server that don't exist locally
  Future<Map<String, dynamic>> downloadServerImages(String accessToken) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final db = await _db.database;

        // Find images that have server URLs but no local copy
        final imagesToDownload = await db.query(
          'images',
          where: """
          server_image_url IS NOT NULL 
          AND server_image_url != '' 
          AND server_image_url != '/uploads/images/pending'
          AND (local_path IS NULL OR local_path = '')
        """,
        );

        debugPrint(
          '📥 Downloading ${imagesToDownload.length} images from server...',
        );

        int downloaded = 0;
        final errors = <String>[];

        for (final image in imagesToDownload) {
          final imageId = image['image_id'] as String;
          final serverUrl = image['server_image_url'] as String;

          try {
            final localPath = await _downloadImage(
              imageId,
              serverUrl,
              accessToken,
            );
            if (localPath != null) {
              downloaded++;
              debugPrint('✅ Image downloaded: $imageId -> $localPath');
            }
          } catch (e) {
            debugPrint(
              '❌ Failed to download image $imageId (${e.runtimeType})',
            );
            errors.add(imageId);
          }
        }

        return {
          'success': errors.isEmpty,
          'downloaded': downloaded,
          'total': imagesToDownload.length,
          'errors': errors,
        };
      } catch (e) {
        debugPrint('❌ Image download error (${e.runtimeType})');
        return {
          'success': false,
          'error': AppFailure.from(e).message,
          'downloaded': 0,
        };
      }
    });
  }

  /// Public helper for downloading a single image on demand
  Future<String?> downloadImageOnDemand(
    String imageId,
    String serverUrl,
    String accessToken,
  ) async {
    return SessionCoordinator.instance.run(() async {
      if (serverUrl.isEmpty || serverUrl == '/uploads/images/pending') {
        return null;
      }

      return _imagesDownloading[imageId] ??=
          _downloadImage(imageId, serverUrl, accessToken).whenComplete(() {
            _imagesDownloading.remove(imageId);
          });
    });
  }

  /// Download single image from server and save locally
  Future<String?> _downloadImage(
    String imageId,
    String serverUrl,
    String accessToken,
  ) async {
    try {
      final response = await MediaDownloadService.get(serverUrl, accessToken);

      if (response.statusCode != 200) {
        debugPrint('❌ Download failed: ${response.statusCode}');
        return null;
      }

      // Get app directory for storing images
      final directory = await getApplicationDocumentsDirectory();
      final imagesDir = Directory('${directory.path}/disease_images');

      if (!await imagesDir.exists()) {
        await imagesDir.create(recursive: true);
      }

      // Generate local filename
      final extension = serverUrl.split('.').last.split('?').first;
      final filename = '$imageId.$extension';
      final localPath = '${imagesDir.path}/$filename';

      // Save image to local file
      final file = File(localPath);
      await file.writeAsBytes(response.bodyBytes);

      debugPrint('💾 Image saved to: $localPath');

      // Update database with local path
      final db = await _db.database;
      await db.update(
        'images',
        {'local_path': localPath},
        where: 'image_id = ?',
        whereArgs: [imageId],
      );

      return localPath;
    } catch (e) {
      debugPrint('❌ Image download error (${e.runtimeType})');
      return null;
    }
  }

  // ================= SYNC TIMESTAMP MANAGEMENT =================

  /// Get last sync timestamp from secure storage
  Future<String?> _getLastSyncTimestamp() async {
    try {
      final timestamp = await _storage.read(key: 'disease_analysis_last_sync');
      debugPrint('📅 Last sync timestamp from storage: $timestamp');
      return timestamp;
    } catch (e) {
      debugPrint('⚠️ Error reading last sync timestamp (${e.runtimeType})');
      return null;
    }
  }

  /// Update last sync timestamp in secure storage
  Future<void> _updateLastSyncTimestamp(String? timestamp) async {
    if (timestamp == null) return;

    try {
      await _storage.write(key: 'disease_analysis_last_sync', value: timestamp);
      debugPrint('✅ Saved last sync timestamp to storage: $timestamp');
    } catch (e) {
      debugPrint('⚠️ Error saving last sync timestamp (${e.runtimeType})');
    }
  }

  // ================= UTILITIES =================

  /// Get sync status
  Future<Map<String, dynamic>> getSyncStatus() async {
    return SessionCoordinator.instance.run(() async {
      return await _db.getSyncStatus();
    });
  }
}

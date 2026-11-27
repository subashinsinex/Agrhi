import 'dart:async';
import 'dart:convert';

import 'package:agrhi/core/utils/storage_helper.dart';

/// Serializes local profile changes and sync acknowledgments. Network requests
/// run outside this queue so the user can keep editing while offline or syncing.
class ProfileEdits {
  static const dataPending = 'profile_data_pending';
  static const dataPayload = 'profile_pending_updates';
  static const photoPending = 'profile_picture_pending_upload';
  static const photoPath = 'profile_image_local_path';
  static const photoPayload = 'profile_pending_photo_path';
  static const profile = 'user_profile';

  static final _storage = StorageHelper();
  static Future<void> _tail = Future.value();

  static Future<T> withStorage<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static Future<void> saveData(Map<String, dynamic> changes) =>
      withStorage(() async {
        final pending = await _storage.read(dataPayload, maxRetries: 1);
        final existing = await _storage.read(profile, maxRetries: 1);
        final updates = <String, dynamic>{
          if (pending != null) ...jsonDecode(pending) as Map<String, dynamic>,
          ...changes,
        };
        final local = <String, dynamic>{
          if (existing != null) ...jsonDecode(existing) as Map<String, dynamic>,
          ...updates,
          'updated_at': DateTime.now().toIso8601String(),
        };
        // The payload is authoritative. Its presence also covers a partially
        // completed save if writing the flag or cached profile fails.
        await _storage.write(dataPayload, jsonEncode(updates));
        await _storage.write(dataPending, 'true');
        await _storage.write(profile, jsonEncode(local));
      });

  static Future<bool> hasPendingData() async {
    return await _storage.read(dataPayload, maxRetries: 1) != null ||
        await _storage.read(dataPending, maxRetries: 1) == 'true';
  }

  static Future<String?> pendingPhotoPath() async {
    final staged = await _storage.read(photoPayload, maxRetries: 1);
    if (staged != null) return staged;
    if (await _storage.read(photoPending, maxRetries: 1) != 'true') return null;
    return await _storage.read(photoPath, maxRetries: 1) ?? '';
  }

  static Future<bool> hasPendingPhoto() async =>
      await pendingPhotoPath() != null;

  static Future<void> acknowledgeData(String sent) => withStorage(() async {
    if (await _storage.read(dataPayload, maxRetries: 1) != sent) return;
    await _storage.delete(dataPending);
    await _storage.delete(dataPayload);
  });

  static Future<bool> acknowledgePhoto(String path, String url) =>
      withStorage(() async {
        if (await pendingPhotoPath() != path) return false;
        await _storage.write(photoPath, path);
        final cached = await _storage.read(profile, maxRetries: 1);
        if (cached != null) {
          final local = jsonDecode(cached) as Map<String, dynamic>;
          local['pic_url'] = url;
          await _storage.write(profile, jsonEncode(local));
        }
        await _storage.delete(photoPending);
        await _storage.delete(photoPayload);
        return true;
      });
}

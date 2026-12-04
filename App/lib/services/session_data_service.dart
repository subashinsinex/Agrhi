import 'dart:io';
import 'dart:async';

import 'package:agrhi/controllers/post_upload_controller.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/account_cache.dart';
import 'package:agrhi/services/pending_work_service.dart';
import 'package:agrhi/services/reminders_manager.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

class SessionDataService {
  static final instance = SessionDataService(
    hasPendingWork: PendingWorkService.hasPendingWork,
    clearData: _clearAccountData,
  );

  @visibleForTesting
  SessionDataService({required this._hasPendingWork, required this._clearData});

  final Future<bool> Function() _hasPendingWork;
  final Future<void> Function() _clearData;
  bool _observingRemoval = false;
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static const pendingWork = AppFailure(
    'Changes waiting to sync',
    'Sync your saved changes and retry any failed posts before signing out or switching accounts.',
  );

  void observeAccountRemoval(void Function(bool preservedWork) onClosed) {
    if (_observingRemoval) return;
    _observingRemoval = true;
    final session = SessionCoordinator.instance;
    final bindingZone = Zone.current;
    session.accountRemoval.addListener(() {
      final generation = session.accountRemoval.value;
      if (generation == null) return;
      // Do not await an exclusive transition from inside an active API operation.
      bindingZone.run(() => unawaited(_removeSession(generation, onClosed)));
    });
  }

  Future<void> _removeSession(
    int generation,
    void Function(bool) onClosed,
  ) async {
    final session = SessionCoordinator.instance;
    if (generation != session.generation || session.isClosing) return;
    var preserved = true;
    await _transition(() async {
      if (generation != session.generation) return;
      session.invalidateAccount();
      // Sign access out first, even if database or file cleanup subsequently fails.
      await _storage.delete(key: 'access_token');
      await _storage.delete(key: 'refresh_token');
      try {
        preserved = await _hasPendingWork();
        if (!preserved) await _clearData();
      } catch (_) {
        preserved = true;
      }
    });
    onClosed(preserved);
  }

  Future<void> signOut() => _transition(() async {
    await _requireNoPendingWork();
    // Revoke local access before cleanup that can fail on disk or in a plugin.
    await _storage.delete(key: 'access_token');
    SessionCoordinator.instance.invalidateAccount();
    await _storage.delete(key: 'refresh_token');
    await _clearData();
  });

  Future<void> signIn({
    required String userId,
    required String accessToken,
    required String refreshToken,
  }) => _transition(() async {
    final previous =
        await _storage.read(key: 'local_data_user_id') ??
        await _storage.read(key: 'user_id');
    if (previous != userId) {
      await _requireNoPendingWork();
      await _invalidateAndClear();
    }
    await _storage.write(key: 'local_data_user_id', value: userId);
    await _storage.write(key: 'user_id', value: userId);
    await _storage.write(key: 'access_token', value: accessToken);
    await _storage.write(key: 'refresh_token', value: refreshToken);
  });

  static Future<void> _transition(Future<void> Function() action) async {
    final session = SessionCoordinator.instance;
    await session.beginClose();
    try {
      await action();
    } finally {
      session.reopen();
    }
  }

  Future<void> _requireNoPendingWork() async {
    if (await _hasPendingWork()) throw pendingWork;
  }

  Future<void> _invalidateAndClear() async {
    SessionCoordinator.instance.invalidateAccount();
    await _clearData();
  }

  static Future<void> _clearAccountData() async {
    await AccountCache.clear();
    await RemindersManager.instance.clearAllNotificationsOnLogout();
    await DatabaseHelper.instance.resetDatabase();

    final documents = await getApplicationDocumentsDirectory();
    final support = await getApplicationSupportDirectory();
    for (final directory in [
      Directory('${documents.path}/diseaseimages'),
      Directory('${documents.path}/profile_pictures'),
      Directory('${support.path}/diseaseimages'),
    ]) {
      if (await directory.exists()) await directory.delete(recursive: true);
    }
    final temporary = await getTemporaryDirectory();
    await for (final entry in temporary.list(followLinks: false)) {
      await entry.delete(recursive: entry is Directory);
    }
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    PostUploadController.instance.clearFinishedTasks();
    await _storage.deleteAll();
  }
}

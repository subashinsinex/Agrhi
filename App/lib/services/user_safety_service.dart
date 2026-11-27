import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/account_cache.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/connectivity_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:flutter/foundation.dart';

class UserSafetyService {
  UserSafetyService._() {
    _session.accountChanges.addListener(() => changes.value++);
  }

  static final instance = UserSafetyService._();
  final changes = ValueNotifier<int>(0);
  final _api = ApiService.instance;
  final _session = SessionCoordinator.instance;
  bool _observingConnectivity = false;

  void observeConnectivity(Listenable source, bool Function() isOnline) {
    if (_observingConnectivity) return;
    _observingConnectivity = true;
    var online = isOnline();
    source.addListener(() {
      final next = isOnline();
      if (next && !online) changes.value++;
      online = next;
    });
  }

  bool isCurrent(int generation) =>
      generation == _session.generation && !_session.isClosing;

  Future<({List<Map<String, dynamic>> items, String? cursor})> page(
    String resource, {
    String? cursor,
  }) async {
    final generation = _session.generation;
    final response = await _session.run(
      () => _api.get('moderation/$resource', queryParams: {'cursor': ?cursor}),
    );
    if (!isCurrent(generation)) throw StateError('Account changed');
    if (!response.isSuccess) {
      throw AppFailure(
        'Could not load data',
        response.error ?? 'Please try again.',
      );
    }
    final data = response.data as Map;
    return (
      items: (data['items'] as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList(),
      cursor: data['next_cursor'] as String?,
    );
  }

  Future<void> setBlock(
    String userId, {
    required bool blocked,
    String? sourceType,
    String? sourceId,
  }) async {
    final generation = _session.generation;
    await _session.run(() async {
      if (!await ConnectivityService().hasInternetConnection()) {
        throw AppFailure.offline;
      }
      if (!isCurrent(generation)) throw StateError('Account changed');
      await AccountCache.discardMarketplaceProducts();
      final endpoint = 'moderation/blocks/$userId';
      final response = blocked
          ? await _api.put(
              endpoint,
              body: {'source_type': ?sourceType, 'source_id': ?sourceId},
            )
          : await _api.delete(endpoint);
      if (!response.isOffline && isCurrent(generation)) {
        changes.value++;
        await AccountCache.discardMarketplaceProducts();
      }
      if (!response.isSuccess) {
        throw AppFailure(
          'Could not update block',
          response.error ?? 'Please try again.',
        );
      }
    });
  }

  Future<void> readNotice(String id) async {
    final response = await _session.run(
      () => _api.put('moderation/my-notices/$id/read'),
    );
    if (!response.isSuccess) {
      throw AppFailure(
        'Could not mark notice as read',
        response.error ?? 'Please try again.',
      );
    }
  }
}

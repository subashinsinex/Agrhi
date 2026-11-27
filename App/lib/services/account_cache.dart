import 'package:agrhi/services/session_coordinator.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AccountCache {
  static Future<void> _marketplaceWrites = Future.value();
  static const marketplaceLocation = 'marketplace_location_cache';
  static const marketplaceProducts = 'marketplace_products_cache';
  static const marketplaceLastSync = 'marketplace_last_sync';
  static const productLocation = 'product_detail_location_cache';
  static const geocodePrefix = 'geocode_cache_';
  static const weather = 'weather_card_cache_v2';

  static Future<void> write(
    int generation,
    Map<String, String> values, {
    bool Function()? isCurrent,
  }) async {
    final session = SessionCoordinator.instance;
    if (session.isClosing || generation != session.generation) return;
    await session.run(() async {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in values.entries) {
        if (entry.key == marketplaceProducts) {
          await _queueMarketplace(() async {
            if (isCurrent?.call() ?? true) {
              await prefs.setString(entry.key, entry.value);
            }
          });
        } else {
          await prefs.setString(entry.key, entry.value);
        }
      }
    });
  }

  static Future<void> _queueMarketplace(Future<void> Function() action) {
    final next = _marketplaceWrites.then((_) => action());
    _marketplaceWrites = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  static Future<void> discardMarketplaceProducts() =>
      _queueMarketplace(() async {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.remove(marketplaceProducts)) {
          throw StateError('Unable to discard saved Marketplace results');
        }
      });

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    const keys = {
      marketplaceLocation,
      marketplaceProducts,
      marketplaceLastSync,
      productLocation,
      weather,
    };
    for (final key in prefs.getKeys()) {
      if (keys.contains(key) || key.startsWith(geocodePrefix)) {
        if (!await prefs.remove(key)) {
          throw StateError('Unable to clear account cache');
        }
      }
    }
  }
}

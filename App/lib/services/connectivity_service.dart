import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';

class ConnectivityService {
  factory ConnectivityService() => _shared;

  static final _shared = ConnectivityService.withChecks(
    hasAdapter: () async {
      final adapters = await Connectivity().checkConnectivity();
      return !adapters.contains(ConnectivityResult.none);
    },
    probeInternet: () => InternetConnection().hasInternetAccess,
  );

  @visibleForTesting
  ConnectivityService.withChecks({
    required this._hasAdapter,
    required this._probeInternet,
  });

  final Future<bool> Function() _hasAdapter;
  final Future<bool> Function() _probeInternet;
  bool? _lastKnownStatus;
  DateTime? _lastCheckTime;
  Future<bool>? _inFlight;
  int _revision = 0;
  static const _cacheValidDuration = Duration(seconds: 5);

  Future<bool> hasInternetConnection({bool forceCheck = false}) {
    final lastCheck = _lastCheckTime;
    final known = _lastKnownStatus;
    if (!forceCheck &&
        known != null &&
        lastCheck != null &&
        DateTime.now().difference(lastCheck) < _cacheValidDuration) {
      return Future.value(known);
    }
    return _inFlight ??= _check(_revision).whenComplete(() => _inFlight = null);
  }

  Future<bool> _check(int revision) async {
    try {
      final connected =
          await _hasAdapter() &&
          await _probeInternet().timeout(
            const Duration(seconds: 5),
            onTimeout: () => false,
          );
      // Prefer a newer platform status if the network changed mid-probe.
      if (_revision != revision) return _lastKnownStatus ?? connected;
      _updateCache(connected);
      return connected;
    } catch (_) {
      return _lastKnownStatus ?? false;
    }
  }

  void _updateCache(bool status) {
    _lastKnownStatus = status;
    _lastCheckTime = DateTime.now();
  }

  Stream<bool> get onConnectivityChanged => InternetConnection().onStatusChange
      .map((status) {
        final connected = status == InternetStatus.connected;
        _revision++;
        _updateCache(connected);
        return connected;
      })
      .handleError((Object error) {
        _revision++;
        _updateCache(false);
        debugPrint('Connectivity stream failed (${error.runtimeType})');
      });
}

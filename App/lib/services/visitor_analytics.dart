import 'dart:async';

import 'package:agrhi/services/api_transport.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class VisitorAnalytics with WidgetsBindingObserver {
  VisitorAnalytics._();

  static final instance = VisitorAnalytics._();
  static const _storageKey = 'agrhi_analytics_visitor';

  bool _started = false;
  bool _recordNextOpen = true;
  Future<String?>? _visitorId;

  void start() {
    if (_started ||
        kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }

    _started = true;
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    if (binding.lifecycleState == AppLifecycleState.resumed) {
      didChangeAppLifecycleState(AppLifecycleState.resumed);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _recordNextOpen = true;
    } else if (state == AppLifecycleState.resumed && _recordNextOpen) {
      _recordNextOpen = false;
      unawaited(_recordOpen());
    }
  }

  Future<void> _recordOpen() async {
    try {
      final visitorId = await (_visitorId ??= _loadVisitorId());
      if (visitorId == null) {
        _visitorId = null;
        return;
      }
      await ApiTransport.sendJson(
        method: 'POST',
        uri: ApiTransport.uri('/analytics/visit', null),
        headers: const {'Content-Type': 'application/json'},
        body: {'source': 'app', 'visitorId': visitorId},
        timeout: const Duration(seconds: 5),
      );
    } catch (_) {
      // Offline or unavailable analytics must not interrupt an app open.
    }
  }

  Future<String?> _loadVisitorId() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final existingId = preferences.getString(_storageKey);
      if (existingId != null) return existingId;

      final visitorId = const Uuid().v4();
      return await preferences.setString(_storageKey, visitorId)
          ? visitorId
          : null;
    } catch (_) {
      return null;
    }
  }
}

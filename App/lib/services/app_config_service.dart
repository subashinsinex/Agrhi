// lib/services/app_config_service.dart

import 'package:agrhi/services/native_app_service.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:agrhi/services/api_service.dart';

class AppConfigService {
  static const _package = 'app.agrhi.com';
  static const _appleId = String.fromEnvironment('AGRHI_IOS_APP_STORE_ID');

  static Uri? approvedStoreUri(Object? value) =>
      storeForPlatform(value, Platform.operatingSystem);

  @visibleForTesting
  static Uri? storeForPlatform(
    Object? value,
    String platform, {
    String approvedAppleId = _appleId,
  }) {
    if (value is! String || value.length > 1024) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.authority.contains('@') ||
        uri.hasPort ||
        uri.hasFragment) {
      return null;
    }
    if (platform == 'android' && uri.host == 'play.google.com') {
      final ids = uri.queryParametersAll['id'];
      if (uri.path == '/apps/testing/app.agrhi.com' ||
          (uri.path == '/store/apps/details' &&
              ids?.length == 1 &&
              ids!.single == _package)) {
        return uri;
      }
    }
    final appleId = RegExp(
      r'^/(?:[a-z]{2}/)?app/(?:[^/]+/)?id(\d+)$',
    ).firstMatch(uri.path)?.group(1);
    if (platform == 'ios' &&
        uri.host == 'apps.apple.com' &&
        RegExp(r'^[1-9][0-9]*$').hasMatch(approvedAppleId) &&
        appleId == approvedAppleId) {
      return uri;
    }
    return null;
  }

  @visibleForTesting
  static bool requiresUpdate(
    Map<String, dynamic> data,
    String platform,
    int build,
  ) {
    final latest = data['latest_build_number'];
    return data['needs_update'] == true &&
        data['platform'] == platform &&
        data['package_name'] == _package &&
        data['current_build_number'] == build &&
        latest is int &&
        latest > build &&
        latest <= 2147483647 &&
        (data['update_message'] == null || data['update_message'] is String) &&
        storeForPlatform(data['store_url'], platform) != null;
  }

  static Future<Map<String, dynamic>?> checkAppConfig() async {
    try {
      if (!Platform.isAndroid && !Platform.isIOS) return null;
      final platform = Platform.operatingSystem;
      final packageInfo = await NativeAppService.packageInfo();
      final build = int.tryParse(packageInfo['buildNumber'] ?? '');
      if (packageInfo['packageName'] != _package || build == null || build <= 0) {
        return null;
      }
      final response = await ApiService.instance.post(
        '/developer/config',
        body: {
          'build_number': packageInfo['buildNumber'],
          'platform': platform,
          'package_name': packageInfo['packageName'],
        },
        timeout: const Duration(seconds: 10),
        requiresAuth: false,
      );
      if (response.isSuccess) {
        final data = response.data;
        if (data is! Map<String, dynamic>) return null;
        if (data['needs_update'] == true &&
            !requiresUpdate(data, platform, build)) {
          return null;
        }
        return data;
      } else if (response.isOffline) {
        debugPrint('⚠️ Offline - skipping config check');
        return null;
      } else {
        debugPrint('⚠️ Server check failed: ${response.error}');
        return null;
      }
    } catch (e) {
      debugPrint('❌ Error checking with server (${e.runtimeType})');
      return null;
    }
  }
}

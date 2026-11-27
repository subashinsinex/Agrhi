// lib/services/app_config_service.dart

import 'package:agrhi/services/native_app_service.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:agrhi/services/api_service.dart';

class AppConfigService {
  static Uri? approvedStoreUri(Object? value) {
    if (value is! String || value.length > 1024) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.authority.contains('@') ||
        uri.hasPort ||
        uri.hasFragment) {
      return null;
    }
    if (uri.host == 'play.google.com') {
      final ids = uri.queryParametersAll['id'];
      if (uri.path == '/apps/testing/app.agrhi.com' ||
          (uri.path == '/store/apps/details' &&
              ids?.length == 1 &&
              ids!.single == 'app.agrhi.com')) {
        return uri;
      }
    }
    const approvedAppleId = String.fromEnvironment('AGRHI_IOS_APP_STORE_ID');
    final appleId = RegExp(
      r'^/(?:[a-z]{2}/)?app/(?:[^/]+/)?id(\d+)$',
    ).firstMatch(uri.path)?.group(1);
    if (uri.host == 'apps.apple.com' &&
        approvedAppleId.isNotEmpty &&
        appleId == approvedAppleId) {
      return uri;
    }
    return null;
  }

  static Future<Map<String, dynamic>?> checkAppConfig() async {
    try {
      final packageInfo = await NativeAppService.packageInfo();
      final response = await ApiService.instance.post(
        '/developer/config',
        body: {
          'build_number': packageInfo['buildNumber'],
          'platform': Platform.isAndroid ? 'android' : 'ios',
          'package_name': packageInfo['packageName'],
        },
        timeout: const Duration(seconds: 10),
        requiresAuth: false,
      );
      if (response.isSuccess) {
        final data = response.data;
        if (data is! Map<String, dynamic>) return null;
        if (data['needs_update'] == true &&
            approvedStoreUri(data['store_url']) == null) {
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

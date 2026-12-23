import 'package:flutter/foundation.dart';

// production url = 'https://farmlead.in/v1/api'
// local url = 'http://10.21.79.141:5000/api'

class AppConstants {
  static const _apiEnvironment = _ApiEnvironment(
    String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: kReleaseMode ? '' : 'https://farmlead.in/v1/api',
    ),
  );

  static final String baseUrl = validateApiBaseUrl(
    _apiEnvironment.url,
    requireHttps: kReleaseMode,
  ).toString();

  static Uri validateApiBaseUrl(String value, {required bool requireHttps}) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' && (requireHttps || uri.scheme != 'http'))) {
      throw const FormatException('Invalid AGRHI API configuration');
    }
    return uri.replace(path: uri.path.replaceFirst(RegExp(r'/+$'), ''));
  }

  // Files are served beside /api under the same backend mount.
  static String backendPath(Uri api) =>
      api.path.replaceFirst(RegExp(r'/api/?$'), '');

  static const String appVersion = '1.1.3';

  // Validation Constants
  static const int minPasswordLength = 4;
  static const int maxPasswordLength = 50;
  static const int minPhoneLength = 7;
  static const int maxPhoneLength = 15;
  static const int minNameLength = 2;
  static const int maxNameLength = 50;
}

class _ApiEnvironment {
  const _ApiEnvironment(this.url)
    : assert(!kReleaseMode || url != '', 'Release builds require API_BASE_URL');

  final String url;
}

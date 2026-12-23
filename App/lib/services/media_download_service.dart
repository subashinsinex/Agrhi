import 'dart:async';

import 'package:agrhi/core/utils/constants.dart';
import 'package:http/http.dart' as http;

/// Rechecks each redirect before deciding whether to attach a session token.
class MediaDownloadService {
  static Future<http.Response> get(String url, String accessToken) async {
    final client = http.Client();
    try {
      return await download(
        client,
        Uri.parse(AppConstants.baseUrl),
        url,
        accessToken,
      ).timeout(const Duration(seconds: 30));
    } finally {
      client.close();
    }
  }

  static Future<http.Response> download(
    http.Client client,
    Uri api,
    String url,
    String accessToken,
  ) async {
    final reference = Uri.parse(url);
    final uploadPath = reference.path.startsWith('/')
        ? reference.path
        : '/${reference.path}';
    final backendPath = AppConstants.backendPath(api);
    var target =
        !reference.hasScheme &&
            !reference.hasAuthority &&
            uploadPath.startsWith('/uploads/')
        ? api.resolveUri(reference.replace(path: '$backendPath$uploadPath'))
        : api.resolve('/').resolveUri(reference);
    var maySendToken = true;
    for (var redirects = 0; redirects <= 5; redirects++) {
      final sameOrigin =
          target.scheme == api.scheme &&
          target.host == api.host &&
          target.port == api.port;
      if (target.host.isEmpty ||
          target.authority.contains('@') ||
          (target.scheme != 'https' &&
              !(maySendToken && sameOrigin && api.scheme == 'http'))) {
        throw const FormatException('Invalid media destination');
      }
      maySendToken = maySendToken && sameOrigin;
      final request = http.Request('GET', target)..followRedirects = false;
      if (maySendToken && accessToken.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $accessToken';
      }
      final response = await client.send(request);
      final location = response.headers['location'];
      if (location == null ||
          !const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        return http.Response.fromStream(response);
      }
      await response.stream.drain<void>();
      target = target.resolve(location);
    }
    throw const FormatException('Too many media redirects');
  }
}

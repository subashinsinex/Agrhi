import 'dart:async';
import 'dart:convert';

import 'package:agrhi/core/utils/constants.dart';
import 'package:agrhi/models/api_response.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Configured API origin and HTTP mechanics shared by authenticated requests
/// and credential refresh. This transport never reads stored credentials.
abstract final class ApiTransport {
  /// Build URI with query parameters
  static Uri uri(String endpoint, Map<String, dynamic>? queryParams) {
    final path = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    final url = '${AppConstants.baseUrl}$path';

    if (queryParams != null && queryParams.isNotEmpty) {
      return Uri.parse(url).replace(
        queryParameters: queryParams.map(
          (key, value) => MapEntry(key, value.toString()),
        ),
      );
    }

    return Uri.parse(url);
  }

  static Future<http.Response> sendJson({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    Map<String, dynamic>? body,
    required Duration timeout,
  }) async {
    if (!const {'GET', 'POST', 'PUT', 'DELETE'}.contains(method)) {
      throw UnsupportedError('HTTP method not supported');
    }
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    return send(request, timeout);
  }

  static Future<http.Response> send(
    http.BaseRequest request,
    Duration timeout,
  ) async {
    request.followRedirects = false;
    final client = http.Client();
    try {
      // The deadline covers headers AND body; closing the client aborts I/O.
      return await (() async {
        final streamed = await client.send(request);
        return await http.Response.fromStream(streamed);
      })().timeout(timeout);
    } finally {
      client.close();
    }
  }

  /// Handle HTTP response
  static ApiResponse decode(http.Response response) {
    debugPrint('📡 Response status: ${response.statusCode}');

    if (response.statusCode >= 200 && response.statusCode < 300) {
      // Success
      try {
        final data = jsonDecode(response.body);
        return ApiResponse.success(data, response.statusCode);
      } catch (_) {
        // Response is not JSON (might be plain text)
        return ApiResponse.success(response.body, response.statusCode);
      }
    } else if (response.statusCode == 428) {
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['code'] == 'TERMS_ACCEPTANCE_REQUIRED') {
          return ApiResponse.termsRequired(data);
        }
      } on FormatException {
        return ApiResponse.clientError(428);
      }
      return ApiResponse.clientError(428);
    } else if (response.statusCode == 410) {
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['code'] == 'ACCOUNT_REMOVAL') {
          return ApiResponse.accountRemoved();
        }
      } on FormatException {
        return ApiResponse.clientError(410);
      }
      return ApiResponse.clientError(410);
    } else if (response.statusCode == 401) {
      // Unauthorized - token might be invalid
      debugPrint('❌ Unauthorized (401) - Token may be invalid');
      return ApiResponse.unauthorized();
    } else if (response.statusCode == 403) {
      // Forbidden
      debugPrint('❌ Forbidden (403)');
      return ApiResponse.forbidden();
    } else if (response.statusCode == 404) {
      // Not found
      debugPrint('❌ Not found (404)');
      return ApiResponse.notFound();
    } else if (response.statusCode >= 500) {
      // Server error
      return ApiResponse.serverError(response.statusCode);
    } else {
      // Other client errors
      return ApiResponse.clientError(response.statusCode);
    }
  }
}

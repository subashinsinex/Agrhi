import 'package:agrhi/models/auth_result.dart';
import 'package:agrhi/models/api_response.dart';
import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:agrhi/services/connectivity_service.dart';
import 'package:agrhi/services/auth_service.dart';
import 'package:agrhi/services/api_transport.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/core/utils/constants.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/publishing_terms.dart';

/// Centralized API service with automatic connectivity checks,
/// token refresh, and error handling
class ApiService {
  static final ApiService instance = ApiService._();
  ApiService._();

  final _connectivityService = ConnectivityService();
  final _authService = AuthService();
  final _storageHelper = StorageHelper();

  static String get baseUrl => AppConstants.baseUrl;
  static const Duration defaultTimeout = Duration(seconds: 30);

  /// GET request with automatic connectivity check and token refresh
  Future<ApiResponse> get(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? queryParams,
    Duration? timeout,
    bool requiresAuth = true,
  }) async {
    return _makeRequest(
      method: 'GET',
      endpoint: endpoint,
      headers: headers,
      queryParams: queryParams,
      timeout: timeout,
      requiresAuth: requiresAuth,
    );
  }

  /// POST request with automatic connectivity check and token refresh
  Future<ApiResponse> post(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? body,
    Duration? timeout,
    bool requiresAuth = true,
  }) async {
    return _makeRequest(
      method: 'POST',
      endpoint: endpoint,
      headers: headers,
      body: body,
      timeout: timeout,
      requiresAuth: requiresAuth,
    );
  }

  /// PUT request with automatic connectivity check and token refresh
  Future<ApiResponse> put(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? body,
    Duration? timeout,
    bool requiresAuth = true,
  }) async {
    return _makeRequest(
      method: 'PUT',
      endpoint: endpoint,
      headers: headers,
      body: body,
      timeout: timeout,
      requiresAuth: requiresAuth,
    );
  }

  /// DELETE request with automatic connectivity check and token refresh
  Future<ApiResponse> delete(
    String endpoint, {
    Map<String, String>? headers,
    Duration? timeout,
    bool requiresAuth = true,
  }) async {
    return _makeRequest(
      method: 'DELETE',
      endpoint: endpoint,
      headers: headers,
      timeout: timeout,
      requiresAuth: requiresAuth,
    );
  }

  /// ✅ Upload file (multipart/form-data)
  /// Used for profile pictures and other file uploads
  Future<ApiResponse> uploadFile({
    required String endpoint,
    required File file,
    required String fieldName,
    Map<String, String>? additionalFields,
    Map<String, String>? headers,
    Duration? timeout,
    MediaType? contentType,
    String? filename,
    bool retryTerms = true,
  }) async {
    final generation = SessionCoordinator.instance.generation;
    try {
      // Check connectivity
      final isOnline = await _connectivityService.hasInternetConnection();
      if (!isOnline) {
        debugPrint('❌ Upload blocked - No internet connection');
        return ApiResponse.offline();
      }

      // Check authentication
      final authStatus = await _authService.checkAuthStatus();
      if (authStatus == AuthStatus.unauthenticated) {
        debugPrint('❌ Upload blocked - Not authenticated');
        return ApiResponse.unauthenticated();
      }

      if (authStatus == AuthStatus.authenticatedOffline) {
        debugPrint('❌ Upload blocked - Offline mode');
        return ApiResponse.offline();
      }

      // Get token
      final token = await _storageHelper.getAccessToken();
      if (token == null) {
        return ApiResponse.unauthenticated();
      }

      // Verify file exists
      if (!await file.exists()) {
        return ApiResponse.error();
      }

      // Build multipart request
      final uri = ApiTransport.uri(endpoint, null);

      final request = http.MultipartRequest('POST', uri);

      // Add authorization header
      request.headers['Authorization'] = 'Bearer $token';

      // Add custom headers (excluding Content-Type as it's set automatically)
      if (headers != null) {
        for (final entry in headers.entries) {
          if (entry.key.toLowerCase() != 'content-type') {
            request.headers[entry.key] = entry.value;
          }
        }
      }

      // Add additional fields
      if (additionalFields != null) {
        request.fields.addAll(additionalFields);
      }

      // Add file
      final multipartFile = await http.MultipartFile.fromPath(
        fieldName,
        file.path,
        contentType: contentType,
        filename: filename,
      );
      request.files.add(multipartFile);

      debugPrint('📦 File size: ${await file.length()} bytes');

      if (SessionCoordinator.instance.generation != generation) {
        return ApiResponse.unauthenticated();
      }
      final response = await ApiTransport.send(
        request,
        timeout ?? defaultTimeout,
      );

      final result = _decodeAccountResponse(response, generation, true);
      if (retryTerms &&
          await PublishingTerms.retryAfterAcceptance(
            result.statusCode,
            result.data,
          )) {
        return await uploadFile(
          endpoint: endpoint,
          file: file,
          fieldName: fieldName,
          additionalFields: additionalFields,
          headers: headers,
          timeout: timeout,
          contentType: contentType,
          filename: filename,
          retryTerms: false,
        );
      }
      return result;
    } on SocketException {
      return ApiResponse.networkError();
    } on TimeoutException {
      return ApiResponse.timeout();
    } catch (_) {
      return ApiResponse.error();
    }
  }

  /// Core request handler with all automatic checks
  Future<ApiResponse> _makeRequest({
    required String method,
    required String endpoint,
    Map<String, String>? headers,
    Map<String, dynamic>? body,
    Map<String, dynamic>? queryParams,
    Duration? timeout,
    bool requiresAuth = true,
  }) async {
    final generation = SessionCoordinator.instance.generation;
    try {
      // ✅ STEP 1: Check connectivity
      final isOnline = await _connectivityService.hasInternetConnection();

      if (!isOnline) {
        debugPrint('❌ API call blocked - No internet connection');
        return ApiResponse.offline();
      }

      // ✅ STEP 2: Check authentication and refresh token if needed
      if (requiresAuth) {
        final authStatus = await _authService.checkAuthStatus();

        if (authStatus == AuthStatus.unauthenticated) {
          debugPrint('❌ API call blocked - Not authenticated');
          return ApiResponse.unauthenticated();
        }

        if (authStatus == AuthStatus.authenticatedOffline) {
          debugPrint(
            '❌ API call blocked - Offline mode (cannot reach auth server)',
          );
          return ApiResponse.offline();
        }
      }

      // ✅ STEP 3: Build request
      final uri = ApiTransport.uri(endpoint, queryParams);
      final requestHeaders = await _buildHeaders(headers, requiresAuth);
      if (requiresAuth &&
          SessionCoordinator.instance.generation != generation) {
        return ApiResponse.unauthenticated();
      }

      // ✅ STEP 4: Execute request
      var response = await ApiTransport.sendJson(
        method: method,
        uri: uri,
        headers: requestHeaders,
        body: body,
        timeout: timeout ?? defaultTimeout,
      );

      if (requiresAuth && response.statusCode == 401) {
        if (SessionCoordinator.instance.generation != generation) {
          return ApiResponse.unauthenticated();
        }
        await _authService.refreshAccessToken();
        final refreshedHeaders = await _buildHeaders(headers, true);
        if (SessionCoordinator.instance.generation != generation) {
          return ApiResponse.unauthenticated();
        }
        response = await ApiTransport.sendJson(
          method: method,
          uri: uri,
          headers: refreshedHeaders,
          body: body,
          timeout: timeout ?? defaultTimeout,
        );
      }
      // ✅ STEP 5: Handle response
      final result = _decodeAccountResponse(response, generation, requiresAuth);
      if (requiresAuth &&
          await PublishingTerms.retryAfterAcceptance(
            result.statusCode,
            result.data,
          )) {
        final updatedHeaders = await _buildHeaders(headers, true);
        if (SessionCoordinator.instance.generation != generation) {
          return ApiResponse.unauthenticated();
        }
        response = await ApiTransport.sendJson(
          method: method,
          uri: uri,
          headers: updatedHeaders,
          body: body,
          timeout: timeout ?? defaultTimeout,
        );
        return _decodeAccountResponse(response, generation, true);
      }
      return result;
    } on SocketException {
      return ApiResponse.networkError();
    } on TimeoutException {
      return ApiResponse.timeout();
    } on FormatException {
      return ApiResponse.formatError();
    } catch (_) {
      return ApiResponse.error();
    }
  }

  ApiResponse _decodeAccountResponse(
    http.Response response,
    int generation,
    bool authenticated,
  ) {
    final result = ApiTransport.decode(response);
    if (authenticated && result.isAccountRemoved) {
      SessionCoordinator.instance.signalAccountRemoval(generation);
    }
    return result;
  }

  /// Build request headers with authentication
  Future<Map<String, String>> _buildHeaders(
    Map<String, String>? customHeaders,
    bool requiresAuth,
  ) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      ...?customHeaders,
    };

    if (requiresAuth) {
      final token = await _storageHelper.getAccessToken();
      if (token != null) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    return headers;
  }

  /// Execute HTTP request
  /// Account verification flows handle structured error fields such as attempt
  /// counts themselves. Keep the request on the configured API origin.
  Future<http.Response> sendAccountRequest(
    String method,
    String endpoint,
    String token, {
    Map<String, dynamic>? body,
  }) => ApiTransport.sendJson(
    method: method,
    uri: ApiTransport.uri(endpoint, null),
    headers: {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    },
    body: body,
    timeout: const Duration(seconds: 30),
  );
}

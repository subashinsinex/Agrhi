import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/session_coordinator.dart';

class ReportService {
  static final ApiService _api = ApiService.instance;

  static Future<Map<String, dynamic>> submit({
    required String contentType,
    required String contentId,
    required String reason,
    String? description,
    String? sourceType,
    String? sourceId,
  }) async {
    final response = await SessionCoordinator.instance.run(
      () => _api.post(
        'moderation/reports',
        body: {
          'content_type': contentType,
          'content_id': contentId,
          'reason': reason,
          'source_type': ?sourceType,
          'source_id': ?sourceId,
          if (description != null && description.trim().isNotEmpty)
            'description': description.trim(),
        },
        requiresAuth: true,
      ),
    );
    if (!response.isSuccess) {
      throw AppFailure(
        'Could not submit report',
        response.error ?? 'Please try again.',
      );
    }
    return Map<String, dynamic>.from(response.data as Map);
  }

  static Future<List<Map<String, dynamic>>> getMyReportedContent() async {
    final response = await _api.get(
      'moderation/my-content',
      requiresAuth: true,
    );
    if (!response.isSuccess) {
      throw AppFailure(
        'Could not load reported content',
        response.error ?? 'Please try again.',
      );
    }
    final data = Map<String, dynamic>.from(response.data as Map);
    return (data['items'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  static Future<void> contactAdmin({
    required String moderationId,
    required String message,
  }) async {
    final response = await _api.post(
      'moderation/my-content/$moderationId/contact',
      body: {'message': message},
      requiresAuth: true,
    );
    if (!response.isSuccess) {
      throw AppFailure(
        'Could not contact AGRHI support',
        response.error ?? 'Please try again.',
      );
    }
  }

  static Future<Map<String, dynamic>> adminGet(String endpoint) async {
    final response = await _api.get(endpoint, requiresAuth: true);
    if (!response.isSuccess) {
      throw AppFailure(
        'Could not load moderation data',
        response.error ?? 'Please try again.',
      );
    }
    return Map<String, dynamic>.from(response.data as Map);
  }

  static Future<Map<String, dynamic>> adminPost(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final response = await _api.post(endpoint, body: body, requiresAuth: true);
    if (!response.isSuccess) {
      throw AppFailure(
        'Could not apply moderation action',
        response.error ?? 'Please try again.',
      );
    }
    return Map<String, dynamic>.from(response.data as Map);
  }

  static Future<Map<String, dynamic>> adminPut(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final response = await _api.put(endpoint, body: body, requiresAuth: true);
    if (!response.isSuccess) {
      throw AppFailure(
        'Could not update moderation settings',
        response.error ?? 'Please try again.',
      );
    }
    return Map<String, dynamic>.from(response.data as Map);
  }
}

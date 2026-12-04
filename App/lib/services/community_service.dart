import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/models/auth_result.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/publishing_terms.dart';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:agrhi/core/utils/constants.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/services/auth_service.dart';

typedef CommunityMemberPage = ({
  String userId,
  String name,
  String? photoUrl,
  String? category,
  bool isSelf,
  bool followingAvailable,
  bool following,
  bool hasMore,
  List<Map<String, dynamic>> posts,
});

class CommunityService {
  static final _storageHelper = StorageHelper();

  // ─── Shared Dio instance ───────────────────────────────────────────────────

  static final Dio _dio = _createDio();

  static Future<Response<dynamic>> _publish(
    Future<Response<dynamic>> Function() send,
  ) async {
    try {
      return await send();
    } on DioException catch (error) {
      if (await PublishingTerms.retryAfterAcceptance(
        error.response?.statusCode,
        error.response?.data,
      )) {
        return send();
      }
      if (error.response?.statusCode == 428) {
        throw const AppFailure(
          'Terms of Use',
          'Review the current Terms of Use and retry to publish your content.',
        );
      }
      rethrow;
    }
  }

  static Dio _createDio() {
    final client = Dio(
      BaseOptions(
        baseUrl: AppConstants.baseUrl,
        followRedirects: false,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(minutes: 3),
        sendTimeout: const Duration(minutes: 3),
      ),
    );
    client.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) async {
          final request = error.requestOptions;
          if (error.response?.statusCode != 401 ||
              request.extra['authRetried'] == true) {
            handler.next(error);
            return;
          }
          try {
            await AuthService().refreshAccessToken();
            request.extra['authRetried'] = true;
            final token = await _storageHelper.getAccessToken();
            if (token == null || token.isEmpty) {
              handler.next(error);
              return;
            }
            request.headers['Authorization'] = 'Bearer $token';
            if (request.data is FormData) {
              request.data = (request.data as FormData).clone();
            }
            handler.resolve(await client.fetch<dynamic>(request));
          } catch (_) {
            handler.next(error);
          }
        },
      ),
    );
    return client;
  }

  // ─── Auth ──────────────────────────────────────────────────────────────────

  static Future<String> _getToken() async {
    final status = await AuthService().checkAuthStatus();
    if (status != AuthStatus.authenticated) {
      if (status == AuthStatus.authenticatedOffline) throw AppFailure.offline;
      throw const AppFailure('Sign-in required', 'Please log in again.');
    }
    final token = await _storageHelper.getAccessToken();
    if (token == null) throw Exception('No access token found');
    return token;
  }

  static Options _authOptions(String token) =>
      Options(headers: {'Authorization': 'Bearer $token'});

  static Future<Map<String, String>> mediaHeaders(
    Iterable<Map<String, dynamic>> posts,
  ) async {
    if (!posts.any((post) => post['media_url'] != null)) return const {};
    final token = await _storageHelper.getAccessToken();
    return token == null || token.isEmpty
        ? const {}
        : {'Authorization': 'Bearer $token'};
  }

  static Future<CommunityMemberPage> getMember(int postId, int page) =>
      SessionCoordinator.instance.run(() async {
        final token = await _getToken();
        final response = await _dio.get<Map<String, dynamic>>(
          '/community/posts/$postId/author',
          queryParameters: {'page': page},
          options: _authOptions(token),
        );
        final data = response.data!;
        return (
          userId: data['user_id'] as String,
          name: data['name'] as String,
          photoUrl: data['photo_url'] as String?,
          category: data['category'] as String?,
          isSelf: data['is_self'] == true,
          followingAvailable: data['following_available'] != false,
          following: data['is_following'] == true,
          hasMore: data['has_more'] == true,
          posts: List<Map<String, dynamic>>.from(data['posts'] as List),
        );
      });

  static Future<bool> setMemberFollow(int postId, bool following) =>
      SessionCoordinator.instance.run(() async {
        final token = await _getToken();
        final response = await _dio.request<Map<String, dynamic>>(
          '/community/posts/$postId/author/follow',
          options: _authOptions(
            token,
          ).copyWith(method: following ? 'PUT' : 'DELETE'),
        );
        return response.data?['is_following'] == true;
      });

  // ─── Posts ─────────────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> getPosts({
    int page = 1,
    int limit = 10,
    String? category,
  }) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();
        final response = await _dio.get(
          '/community/getPosts',
          queryParameters: {
            'page': page,
            'limit': limit,
            if (category != null && category != 'all') 'category': category,
          },
          options: _authOptions(token),
        );
        return List<Map<String, dynamic>>.from(response.data);
      } catch (e) {
        _log('getPosts', e);
        rethrow;
      }
    });
  }

  static Future<List<Map<String, dynamic>>> getMyPosts({
    int page = 1,
    int limit = 20,
  }) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();
        final response = await _dio.get(
          '/community/getMyPosts',
          queryParameters: {'page': page, 'limit': limit},
          options: _authOptions(token),
        );
        final data = response.data;
        if (data is List) return List<Map<String, dynamic>>.from(data);
        if (data is Map && data['posts'] != null) {
          return List<Map<String, dynamic>>.from(data['posts']);
        }
        throw const AppFailure(
          'Posts unavailable',
          'Could not load your posts.',
        );
      } catch (e) {
        _log('getMyPosts', e);
        rethrow;
      }
    });
  }

  // ─── Create Post ───────────────────────────────────────────────────────────

  static Future<Map<String, dynamic>> createPost({
    required String content,
    required String category,
    File? mediaFile,
    void Function(int sent, int total)? onSendProgress,
  }) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();

        final formData = FormData.fromMap({
          'content': content,
          'category': category,
          if (mediaFile != null)
            'media': await MultipartFile.fromFile(
              mediaFile.path,
              filename: mediaFile.path.split(Platform.pathSeparator).last,
            ),
        });

        final response = await _publish(
          () => _dio.post(
            '/community/createPost',
            data: formData.clone(),
            options: _authOptions(token),
            onSendProgress: onSendProgress,
          ),
        );
        return Map<String, dynamic>.from(response.data);
      } catch (e) {
        _log('createPost', e);
        rethrow;
      }
    });
  }

  // ─── Update Post ───────────────────────────────────────────────────────────

  static Future<Map<String, dynamic>> updatePost({
    required int postId,
    required String content,
  }) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();
        final response = await _publish(
          () => _dio.put(
            '/community/updatePost/$postId',
            data: {'content': content},
            options: _authOptions(token),
          ),
        );
        return Map<String, dynamic>.from(response.data);
      } catch (e) {
        _log('updatePost', e);
        rethrow;
      }
    });
  }

  // ─── Delete Post ───────────────────────────────────────────────────────────

  static Future<void> deletePost(int postId) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();
        await _dio.delete(
          '/community/deletePost/$postId',
          options: _authOptions(token),
        );
      } catch (e) {
        _log('deletePost', e);
        rethrow;
      }
    });
  }

  // ─── Likes ─────────────────────────────────────────────────────────────────

  static Future<Map<String, dynamic>> toggleLike(int postId) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();
        final response = await _dio.post(
          '/community/toggleLike/$postId',
          options: _authOptions(token),
        );
        return Map<String, dynamic>.from(response.data);
      } catch (e) {
        _log('toggleLike', e);
        rethrow;
      }
    });
  }

  // ─── Comments ──────────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> getComments(int postId) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();
        final response = await _dio.get(
          '/community/getComments/$postId',
          options: _authOptions(token),
        );
        return List<Map<String, dynamic>>.from(response.data);
      } catch (e) {
        _log('getComments', e);
        rethrow;
      }
    });
  }

  static Future<Map<String, dynamic>> addComment({
    required int postId,
    required String content,
    int? parentCommentId,
  }) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();
        final body = <String, dynamic>{'content': content};
        if (parentCommentId != null) {
          body['parent_comment_id'] = parentCommentId;
        }
        final response = await _publish(
          () => _dio.post(
            '/community/addComment/$postId',
            data: body,
            options: _authOptions(token),
          ),
        );
        return Map<String, dynamic>.from(response.data);
      } catch (e) {
        _log('addComment', e);
        rethrow;
      }
    });
  }

  static Future<void> deleteComment({
    required int postId,
    required int commentId,
  }) async {
    return SessionCoordinator.instance.run(() async {
      try {
        final token = await _getToken();
        await _dio.delete(
          '/community/deleteComment/$postId/$commentId',
          options: _authOptions(token),
        );
      } catch (e) {
        _log('deleteComment', e);
        rethrow;
      }
    });
  }

  // ─── Helpers ───────────────────────────────────────────────────────────────

  static void _log(String method, Object error) {
    final status = error is DioException ? error.response?.statusCode : null;
    debugPrint(
      'CommunityService.$method failed (${error.runtimeType}, status $status)',
    );
  }
}

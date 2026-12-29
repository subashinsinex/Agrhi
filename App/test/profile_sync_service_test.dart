import 'dart:convert';
import 'dart:io';

import 'package:agrhi/models/api_response.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/profile_edits.dart';
import 'package:agrhi/services/profile_sync_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const storage = FlutterSecureStorage();
  const serverUrlKey = 'profile_image_server_url';
  late Directory documents;
  late File photo;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('profile-sync-test-');
    photo = File('${documents.path}/profile_pictures/cached.jpg');
    await photo.create(recursive: true);
    messenger.setMockMethodCallHandler(paths, (call) async {
      expect(call.method, 'getApplicationDocumentsDirectory');
      return documents.path;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(paths, null);
    await documents.delete(recursive: true);
  });

  void queuePhoto() {
    FlutterSecureStorage.setMockInitialValues({
      'user_id': 'user',
      'access_token': 'test-token',
      ProfileEdits.profile:
          '{"name":"Local","pic_url":"/uploads/profile_images/old.jpg"}',
      ProfileEdits.photoPath: photo.path,
      ProfileEdits.photoPayload: photo.path,
      ProfileEdits.photoPending: 'true',
    });
  }

  test(
    'offline photo survives refresh and is retried before downloading the confirmed image',
    () async {
      queuePhoto();
      final api = _ProfileApi();
      final sync = ProfileSyncService.withApi(api);
      expect((await sync.syncPendingUpdates())['success'], isFalse);
      await sync.refreshStoredProfile();
      expect(api.refreshes, 0);
      expect(await ProfileEdits.pendingPhotoPath(), photo.path);
      expect(await photo.exists(), isTrue);

      api.upload = () async =>
          ApiResponse.success({'success': true, 'pic_url': _newUrl}, 200);
      expect((await sync.syncPendingUpdates())['success'], isTrue);
      expect(api.uploads, [photo.path, photo.path]);
      expect(await ProfileEdits.hasPendingPhoto(), isFalse);
      expect(
        jsonDecode((await storage.read(key: ProfileEdits.profile))!)['pic_url'],
        _newUrl,
      );
      await http.runWithClient(
        sync.refreshStoredProfile,
        () => MockClient((request) async {
          expect(request.url.path, endsWith(_newUrl));
          return http.Response.bytes([7, 8], 200);
        }),
      );
      expect(api.refreshes, 1);
      expect(await storage.read(key: serverUrlKey), _newUrl);
      expect(await photo.exists(), isFalse);
    },
  );

  test('invalid confirmation cannot discard a queued upload', () async {
    queuePhoto();
    final api = _ProfileApi()
      ..upload = () async =>
          ApiResponse.success({'success': false, 'pic_url': 'no-image'}, 200);
    final result = await ProfileSyncService.withApi(api).syncPendingUpdates();
    expect(result['success'], isFalse);
    expect(await ProfileEdits.pendingPhotoPath(), photo.path);
    expect(await photo.exists(), isTrue);
  });

  test(
    'a late upload response cannot clear a newer photo or pending fields',
    () async {
      queuePhoto();
      final newer = await photo.copy(
        '${documents.path}/profile_pictures/new.jpg',
      );
      final api = _ProfileApi()
        ..upload = () async {
          await ProfileEdits.saveData({'name': 'New'});
          await storage.write(
            key: ProfileEdits.photoPayload,
            value: newer.path,
          );
          await storage.write(key: ProfileEdits.photoPath, value: newer.path);
          return ApiResponse.success({
            'success': true,
            'pic_url': _newUrl,
          }, 200);
        };
      final sync = ProfileSyncService.withApi(api);
      await sync.syncPendingUpdates();
      await sync.refreshStoredProfile();
      expect(await ProfileEdits.pendingPhotoPath(), newer.path);
      expect(await ProfileEdits.hasPendingData(), isTrue);
      expect(await newer.exists(), isTrue);
      expect(await photo.exists(), isFalse);
      expect(api.refreshes, 0);
    },
  );

  test('clears the cached photo after server-confirmed removal', () async {
    FlutterSecureStorage.setMockInitialValues({
      ProfileEdits.profile: '{"pic_url":"no-image"}',
      ProfileEdits.photoPath: photo.path,
      serverUrlKey: '/uploads/profile_images/cached.jpg',
      'profile_image_id': 'local-photo',
    });

    await ProfileSyncService.instance.syncCachedProfilePhoto();

    expect(await storage.read(key: ProfileEdits.photoPath), isNull);
    expect(await storage.read(key: serverUrlKey), isNull);
    expect(await storage.read(key: 'profile_image_id'), isNull);
    expect(await photo.exists(), isFalse);
  });

  for (final statusCode in [200, 404]) {
    test('reconciles a replacement photo with HTTP $statusCode', () async {
      const newUrl = '/uploads/profile_images/replacement.jpg';
      FlutterSecureStorage.setMockInitialValues({
        ProfileEdits.profile: '{"pic_url":"$newUrl"}',
        ProfileEdits.photoPath: photo.path,
        serverUrlKey: '/uploads/profile_images/cached.jpg',
        'access_token': 'test-token',
      });
      final mockClient = MockClient((request) async {
        expect(request.url.path, endsWith(newUrl));
        return http.Response.bytes([1, 2, 3], statusCode);
      });

      await http.runWithClient(
        ProfileSyncService.instance.syncCachedProfilePhoto,
        () => mockClient,
      );

      final cachedPath = await storage.read(key: ProfileEdits.photoPath);
      if (statusCode == 200) {
        expect(cachedPath, isNot(photo.path));
        expect(await File(cachedPath!).readAsBytes(), [1, 2, 3]);
        expect(await storage.read(key: serverUrlKey), newUrl);
        expect(await photo.exists(), isFalse);
      } else {
        expect(cachedPath, photo.path);
        expect(await photo.exists(), isTrue);
      }
    });
  }

  test('keeps an upload queued when the server has no photo', () async {
    FlutterSecureStorage.setMockInitialValues({
      ProfileEdits.profile: '{"pic_url":"no-image"}',
      ProfileEdits.photoPath: photo.path,
      ProfileEdits.photoPayload: photo.path,
    });

    await ProfileSyncService.instance.syncCachedProfilePhoto();

    expect(await storage.read(key: ProfileEdits.photoPath), photo.path);
    expect(await ProfileEdits.pendingPhotoPath(), photo.path);
    expect(await photo.exists(), isTrue);
  });

  test('keeps the cached photo when the profile omits photo status', () async {
    FlutterSecureStorage.setMockInitialValues({
      ProfileEdits.profile: '{}',
      ProfileEdits.photoPath: photo.path,
      serverUrlKey: '/uploads/profile_images/cached.jpg',
    });

    await ProfileSyncService.instance.syncCachedProfilePhoto();

    expect(await storage.read(key: ProfileEdits.photoPath), photo.path);
    expect(await photo.exists(), isTrue);
  });
}

const _newUrl = '/uploads/profile_images/new.jpg';

class _ProfileApi extends Fake implements ApiService {
  final uploads = <String>[];
  int refreshes = 0;
  Future<ApiResponse> Function() upload = () async => ApiResponse.offline();

  @override
  Future<ApiResponse> uploadFile({
    required String endpoint,
    required File file,
    required String fieldName,
    Map<String, String>? additionalFields,
    Map<String, String>? headers,
    Duration? timeout,
    Object? contentType,
    String? filename,
    bool retryTerms = true,
  }) {
    expect(endpoint, '/profile/upload-photo');
    expect(fieldName, 'image');
    uploads.add(file.path);
    return upload();
  }

  @override
  Future<ApiResponse> get(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? queryParams,
    Duration? timeout,
    bool requiresAuth = true,
  }) async {
    expect(endpoint, '/profile/getUserDetails/user');
    refreshes++;
    return ApiResponse.success({'pic_url': _newUrl}, 200);
  }
}

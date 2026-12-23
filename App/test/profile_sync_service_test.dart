import 'dart:io';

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

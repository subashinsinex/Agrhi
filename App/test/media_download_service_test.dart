import 'package:agrhi/services/media_download_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('uploads resolve under the deployed backend mount', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('', 200);
    });
    addTearDown(client.close);
    final api = Uri.parse('https://example.com/v1/api');

    await MediaDownloadService.download(
      client,
      api,
      '/uploads/images/detection.jpg?version=2',
      'session-token',
    );
    await MediaDownloadService.download(
      client,
      api,
      'uploads/profile_images/photo.jpg',
      'session-token',
    );
    await MediaDownloadService.download(
      client,
      api,
      '/v1/uploads/images/detection.jpg',
      'session-token',
    );

    expect(requests.map((request) => request.url.toString()), [
      'https://example.com/v1/uploads/images/detection.jpg?version=2',
      'https://example.com/v1/uploads/profile_images/photo.jpg',
      'https://example.com/v1/uploads/images/detection.jpg',
    ]);
    expect(
      requests.map((request) => request.headers['authorization']),
      everyElement('Bearer session-token'),
    );
  });

  test('a backend mounted at the root still serves root uploads', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'http://localhost:5000/uploads/photo.jpg');
      return http.Response('', 200);
    });
    addTearDown(client.close);

    await MediaDownloadService.download(
      client,
      Uri.parse('http://localhost:5000/api'),
      '/uploads/photo.jpg',
      'session-token',
    );
  });

  test('an off-origin redirect receives no authorization header', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return requests.length == 1
          ? http.Response(
              '',
              302,
              headers: {'location': 'https://images.example.net/photo.jpg'},
            )
          : http.Response('', 200);
    });
    addTearDown(client.close);

    await MediaDownloadService.download(
      client,
      Uri.parse('https://example.com/v1/api'),
      '/uploads/photo.jpg',
      'session-token',
    );

    expect(requests.first.headers['authorization'], 'Bearer session-token');
    expect(requests.last.url.host, 'images.example.net');
    expect(requests.last.headers['authorization'], isNull);
  });
}

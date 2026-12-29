import 'dart:io';

import 'package:agrhi/controllers/post_upload_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const native = MethodChannel('app.agrhi.com/native');
  late Directory temp;
  late PostUploadController controller;
  late List<String> sent;
  late List<Object> errors;
  late bool offline;
  late bool failCodec;
  late int encodes;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('community-test-');
    sent = [];
    errors = [];
    offline = false;
    failCodec = false;
    encodes = 0;
    messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    messenger.setMockMethodCallHandler(native, (call) async {
      expect(call.method, 'compressImage');
      encodes++;
      final output = File(call.arguments['destination'] as String);
      await output.writeAsBytes([1, 2, 3]);
      if (failCodec) throw PlatformException(code: 'compression');
      return output.path;
    });
    controller = PostUploadController(
      createPost:
          ({
            required content,
            required category,
            mediaFile,
            onSendProgress,
          }) async {
            sent.add(mediaFile!.path);
            expect(await mediaFile.exists(), isTrue);
            if (offline) throw const SocketException('offline');
            return {'id': 1};
          },
    );
  });

  tearDown(() async {
    controller.dispose();
    messenger.setMockMethodCallHandler(paths, null);
    messenger.setMockMethodCallHandler(native, null);
    await temp.delete(recursive: true);
  });

  Future<File> submit(String ext, int bytes) async {
    final input = File('${temp.path}${Platform.pathSeparator}camera.$ext');
    await input.writeAsBytes(List.filled(bytes, 9));
    await controller.submitPost(
      content: 'Farm',
      category: 'general',
      mediaFile: input,
      onSuccess: (_) {},
      onError: errors.add,
    );
    expect(await input.length(), bytes);
    expect(await temp.list().map((file) => file.path).toList(), [input.path]);
    return input;
  }

  test(
    'native failure discards partial JPEG and retries original after offline upload',
    () async {
      offline = failCodec = true;
      final input = await submit('jpg', 600000);
      final pending = controller.activeTasks.single;
      expect(pending.isFailed, isTrue);
      expect(pending.mediaFile?.path, input.path);
      expect(sent.single, input.path);
      offline = false;
      await controller.retryTask(pending.tempId, (_) {}, errors.add);
      expect(sent, [input.path, input.path]);
      expect(errors, hasLength(1));
      expect(controller.activeTasks, isEmpty);
      expect(await temp.list().length, 1);
    },
  );

  test(
    'successful compression cleans outputs after failed and successful sends',
    () async {
      offline = true;
      final input = await submit('jpeg', 600000);
      offline = false;
      await controller.retryTask(
        controller.activeTasks.single.tempId,
        (_) {},
        errors.add,
      );
      expect(encodes, 2);
      expect(sent.toSet(), hasLength(2));
      for (final name in sent) {
        expect(name, isNot(input.path));
        expect(await File(name).exists(), isFalse);
      }
      expect(await input.exists(), isTrue);
      expect(controller.activeTasks, isEmpty);
    },
  );

  for (final ext in ['jpg', 'png', 'webp']) {
    test('keeps optimized $ext without another lossy encode', () async {
      final input = await submit(ext, ext == 'jpg' ? 8000 : 600000);
      expect(sent.single, input.path);
      expect(encodes, 0);
    });
  }

  test(
    'failed HEIC conversion retains the source without sending an unsupported file',
    () async {
      failCodec = true;
      final input = await submit('heic', 1000);
      expect(controller.activeTasks.single.mediaFile?.path, input.path);
      expect(controller.activeTasks.single.isFailed, isTrue);
      expect(sent, isEmpty);
    },
  );
}

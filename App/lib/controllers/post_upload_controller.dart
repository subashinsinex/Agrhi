import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/models/post_upload_task.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:agrhi/services/native_app_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:agrhi/services/video_processing_service.dart';
import 'package:agrhi/services/community_service.dart';

typedef _CreatePost =
    Future<Map<String, dynamic>> Function({
      required String content,
      required String category,
      File? mediaFile,
      void Function(int, int)? onSendProgress,
    });

class PostUploadController extends ChangeNotifier {
  @visibleForTesting
  PostUploadController({required this._createPost});

  static final instance = PostUploadController(
    createPost: CommunityService.createPost,
  );

  final _CreatePost _createPost;
  final List<PostUploadTask> _tasks = [];
  List<PostUploadTask> get activeTasks => List.unmodifiable(_tasks);

  void _notify() => notifyListeners();
  void clearFinishedTasks() {
    _tasks.removeWhere(
      (task) => task.isFailed || task.phase == UploadPhase.done,
    );
    _notify();
  }

  // ── Determine media type from file extension ──────────────────────────────
  static String? _detectMediaType(File? file) {
    if (file == null) return null;
    final ext = file.path.split('.').last.toLowerCase();
    const videoExts = {'mp4', 'mov', 'avi', 'mkv', 'webm', '3gp'};
    const imageExts = {'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'};
    if (videoExts.contains(ext)) return 'video';
    if (imageExts.contains(ext)) return 'image';
    return null;
  }

  static const _imageLimit = 20 * 1024 * 1024;

  static Future<void> _discardImage(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      debugPrint('Could not remove temporary Community image');
    }
  }

  static Future<File> _prepareImage(File original, String taskId) async {
    final ext = original.path.split('.').last.toLowerCase();
    final bytes = await original.length();
    final jpeg = ext == 'jpg' || ext == 'jpeg';
    final preserveAlpha = ext == 'png' || ext == 'webp';
    final canSendOriginal =
        (jpeg || preserveAlpha) && bytes > 0 && bytes <= _imageLimit;
    if (canSendOriginal && (preserveAlpha || bytes <= 512 * 1024)) {
      return original;
    }
    // Native compression produces JPEG. Keep PNG/WebP alpha for Sharp.
    if (!preserveAlpha) {
      File? output;
      try {
        final dir = await getTemporaryDirectory();
        output = File(
          '${dir.path}/community_${taskId}_${DateTime.now().microsecondsSinceEpoch}.jpg',
        );
        final compressed = await NativeAppService.compressImage(
          original.path,
          output.path,
        );
        final size = await compressed.length();
        if (compressed.path == output.path &&
            size <= _imageLimit &&
            (!canSendOriginal || size < bytes)) {
          return compressed;
        }
      } catch (error) {
        debugPrint('Community image compression failed (${error.runtimeType})');
      }
      if (output != null) await _discardImage(output);
    }
    if (canSendOriginal) return original;
    throw const AppFailure(
      'Image unavailable',
      'Select a JPEG, PNG or WebP image up to 20 MB and try again.',
    );
  }

  static Future<File> _compress(
    PostUploadTask task,
    File original,
    void Function() notify,
  ) async {
    if (task.mediaType == 'image') {
      task.compressProgress = 0.2;
      notify();
      return _prepareImage(original, task.tempId);
    }
    if (task.mediaType == 'video') {
      try {
        return await VideoProcessingService.process(
          original,
          onProgress: (progress) {
            task.compressProgress = progress.clamp(0.0, 0.95);
            notify();
          },
        );
      } catch (error) {
        debugPrint('Video compression failed (${error.runtimeType})');
      }
    }
    return original;
  }

  // ── Submit a new post ─────────────────────────────────────────────────────
  Future<void> submitPost({
    required String content,
    required String category,
    File? mediaFile,
    String? mediaType,
    required void Function(Map<String, dynamic> post) onSuccess,
    required void Function(Object error) onError,
  }) async {
    return SessionCoordinator.instance.run(() async {
      final task = PostUploadTask(
        tempId: DateTime.now().microsecondsSinceEpoch.toString(),
        content: content,
        category: category,
        mediaFile: mediaFile,
        mediaType: mediaType ?? _detectMediaType(mediaFile),
      );
      _tasks.add(task);
      _notify();

      await _upload(task, onSuccess, onError);
    });
  }

  Future<void> retryTask(
    String tempId,
    void Function(Map<String, dynamic> post) onSuccess,
    void Function(Object error) onError,
  ) async {
    final session = SessionCoordinator.instance;
    if (session.isClosing) return;
    await session.run(() async {
      final index = _tasks.indexWhere((task) => task.tempId == tempId);
      if (index == -1 || !_tasks[index].isFailed) return;
      final task = _tasks[index];
      task.phase = UploadPhase.preparing;
      task.compressProgress = 0;
      task.uploadProgress = 0;
      task.errorMessage = null;
      _notify();
      await _upload(task, onSuccess, onError);
    });
  }

  Future<void> _upload(
    PostUploadTask task,
    void Function(Map<String, dynamic>) onSuccess,
    void Function(Object) onError,
  ) async {
    final Map<String, dynamic> post;
    var media = task.mediaFile;
    try {
      if (media != null) {
        task.phase = UploadPhase.compressing;
        _notify();
        media = await _compress(task, media, _notify);
        task.compressProgress = 1;
      }

      task.phase = UploadPhase.uploading;
      _notify();
      post = await _createPost(
        content: task.content,
        category: task.category,
        mediaFile: media,
        onSendProgress: (sent, total) {
          if (total > 0) {
            task.uploadProgress = sent / total;
            _notify();
          }
        },
      );
    } catch (error) {
      task.phase = UploadPhase.failed;
      task.errorMessage = AppFailure.from(error).message;
      _notify();
      onError(error);
      return;
    } finally {
      if (task.mediaType == 'image' &&
          media != null &&
          media.path != task.mediaFile?.path) {
        await _discardImage(media);
      }
    }

    task.phase = UploadPhase.done;
    task.uploadProgress = 1;
    _notify();
    try {
      onSuccess(post);
    } finally {
      await Future.delayed(const Duration(seconds: 1));
      _tasks.remove(task);
      _notify();
    }
  }

  // ── Cancel / dismiss a failed task ───────────────────────────────────────
  void dismissTask(String tempId) {
    _tasks.removeWhere((t) => t.tempId == tempId);
    _notify();
  }
}

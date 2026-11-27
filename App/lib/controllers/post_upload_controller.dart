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

  // ── Real compression — returns compressed File or original on failure ──────
  static Future<File> _compress(
    PostUploadTask task,
    File original,
    void Function() notify,
  ) async {
    final mediaType = task.mediaType ?? _detectMediaType(original);

    try {
      if (mediaType == 'video') {
        return await VideoProcessingService.process(
          original,
          onProgress: (progress) {
            task.compressProgress = progress.clamp(0.0, 0.95);
            notify();
          },
        );
      } else if (mediaType == 'image') {
        // ── Image compression via native codecs ────────────────────
        task.compressProgress = 0.2;
        notify();

        final outDir = await getTemporaryDirectory();
        final outPath =
            '${outDir.path}/compressed_${DateTime.now().millisecondsSinceEpoch}.jpg';

        task.compressProgress = 0.5;
        notify();

        final result = await NativeAppService.compressImage(
          original.path,
          outPath,
        );

        task.compressProgress = 0.9;
        notify();

        return result;
      }
    } catch (e) {
      // Compression failed — fall back to original file, upload continues
      debugPrint('[PostUploadController] Compression error (${e.runtimeType})');
    }

    return original; // fallback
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
    try {
      var media = task.mediaFile;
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

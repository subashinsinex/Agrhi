import 'package:agrhi/controllers/post_upload_controller.dart';
import 'package:agrhi/data/database/database_helper.dart';
import 'package:agrhi/services/profile_edits.dart';

class PendingWorkService {
  static Future<bool> hasPendingWork() async {
    if (PostUploadController.instance.activeTasks.any(
      (task) => task.isFailed,
    )) {
      return true;
    }
    final db = DatabaseHelper.instance;
    final rows = await Future.wait([
      db.getPendingFarms(),
      db.getPendingCrops(),
      db.getPendingAnalyses(),
      db.getPendingFarmDeletions(),
      db.getPendingCropDeletions(),
      db.getPendingAnalysisImages(limit: 1),
    ]);
    if (rows.any((items) => items.isNotEmpty)) return true;
    return await ProfileEdits.hasPendingData() ||
        await ProfileEdits.hasPendingPhoto();
  }
}

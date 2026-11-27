import 'package:agrhi/services/ml/inference_worker.dart';

class ModelService {
  static final _worker = InferenceWorker();
  static Future<void> loadGateModel(String path) async {
    await _worker.request('gate', [path]);
  }

  static Future<void> loadModel(String path) async {
    await _worker.request('model', [path]);
  }

  static Future<Map<String, dynamic>> runGateInference(String path) async =>
      Map<String, dynamic>.from(await _worker.request('detect', [path]) as Map);
  static Future<List<Map<String, dynamic>>> runInference(
    String path,
    List<String> labels,
    String crop, {
    double gateThreshold = 0.7,
  }) async =>
      (await _worker.request('infer', [path, labels, crop, gateThreshold])
              as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
  static Future<void> close() => _worker.close();
}

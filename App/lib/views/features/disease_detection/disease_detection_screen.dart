import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/core/utils/routes.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/services/disease_analysis_service.dart';
import 'package:agrhi/services/ml/crop_preprocessors.dart';
import 'package:agrhi/services/ml/disease_labels.dart';
import 'package:agrhi/services/ml/model_service.dart';
import 'package:agrhi/services/model_download_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/sync_service.dart';
import 'package:agrhi/views/features/disease_detection/disease_history_screen.dart';
import 'package:agrhi/views/features/disease_detection/smart_camera_screen.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:path_provider/path_provider.dart';

part 'plant_doctor_layout.dart';

class DetectDiseaseScreen extends StatefulWidget {
  const DetectDiseaseScreen({super.key, this.downloads, this.loadCropModel});

  final ModelDownloadService? downloads;
  final Future<void> Function(String crop)? loadCropModel;

  @override
  State<DetectDiseaseScreen> createState() => _DetectDiseaseScreenState();
}

class _DetectDiseaseScreenState extends State<DetectDiseaseScreen> {
  final _picker = ImagePicker();
  final _session = SessionCoordinator.instance;
  final _storage = StorageHelper();
  final _resultKey = GlobalKey();
  late final int _generation;
  late final _downloads = widget.downloads ?? ModelDownloadService.instance;

  List<String> _crops = [];
  String? _crop;
  String? _photo;
  Map<String, dynamic>? _result;
  String? _photoError;
  String? _analysisStage;
  bool _checking = false;
  bool _loadingModel = false;
  bool _choosing = false;
  bool _gateReady = false;
  bool _modelReady = false;
  bool _nativeModelRequested = false;
  bool _saved = false;
  AppFailure? _catalogError;
  AppFailure? _modelError;

  bool get _current => mounted && _generation == _session.generation;
  bool get _active => _current && !_session.isClosing;
  bool get _busy =>
      _checking || _loadingModel || _choosing || _analysisStage != null;
  bool get _canChoose => _active && !_busy && _modelReady && _crop != null;

  @override
  void initState() {
    super.initState();
    _generation = _session.generation;
    _session.accountChanges.addListener(_onAccountChange);
    unawaited(_checkModels());
  }

  @override
  void dispose() {
    _session.accountChanges.removeListener(_onAccountChange);
    if (_nativeModelRequested) {
      unawaited(ModelService.close().catchError((Object _) {}));
    }
    super.dispose();
  }

  void _onAccountChange() => setState(_clearScan);

  void _clearScan() {
    _photo = null;
    _result = null;
    _photoError = null;
    _analysisStage = null;
    _saved = false;
  }

  void _resetScan() {
    if (_active && !_busy) setState(_clearScan);
  }

  Future<void> _checkModels() async {
    if (!_active || _busy) return;
    setState(() {
      _checking = true;
      _catalogError = null;
      _modelError = null;
      _modelReady = false;
    });
    try {
      final crops = <String>[];
      for (final crop in ModelDownloadService.modelInfo.keys) {
        final downloaded = await _downloads.isModelDownloaded(crop);
        if (!_active) return;
        if (downloaded) crops.add(crop);
      }

      final crop = crops.contains(_crop) ? _crop : crops.firstOrNull;
      setState(() {
        if (_crop != crop) _clearScan();
        _crops = crops;
        _crop = crop;
      });
      if (crop != null) await _loadModel(crop);
    } catch (_) {
      if (_active) {
        setState(
          () => _catalogError = const AppFailure(
            'Could not check models',
            'Could not check the downloaded crop models. Try again.',
          ),
        );
      }
    } finally {
      if (_current) setState(() => _checking = false);
    }
  }

  Future<void> _loadNativeModel(String crop) async {
    if (!_gateReady) {
      final dir = await getApplicationDocumentsDirectory();
      final gate = File('${dir.path}/models/plant_detector_cpu.tflite');
      if (!await gate.exists()) {
        final data = await rootBundle.load(
          'assets/models/plant_detector_cpu.tflite',
        );
        await gate.parent.create(recursive: true);
        await gate.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      }
      if (!_active) return;
      _nativeModelRequested = true;
      await ModelService.loadGateModel(gate.path);
      if (!_active) return;
      _gateReady = true;
    }
    final path = await _downloads.getModelFilePath(crop);
    if (_active) await ModelService.loadModel(path);
  }

  Future<void> _loadModel(String crop) async {
    if (!_active || _loadingModel) return;
    setState(() {
      if (_crop != crop) _clearScan();
      _crop = crop;
      _loadingModel = true;
      _modelError = null;
      _modelReady = false;
    });
    try {
      await (widget.loadCropModel ?? _loadNativeModel)(crop);
      if (_active) setState(() => _modelReady = true);
    } catch (_) {
      if (_active) {
        setState(
          () => _modelError = const AppFailure(
            'Could not load model',
            'This crop model could not be opened. Retry or check it in Model Library.',
          ),
        );
      }
    } finally {
      if (_current) setState(() => _loadingModel = false);
    }
  }

  Future<void> _openModels() async {
    if (!_active || _busy) return;
    await Navigator.pushNamed(context, Routes.modelManager);
    if (_active) await _checkModels();
  }

  Future<void> _openCamera() => _choosePhoto(
    (crop) => Navigator.push<String>(
      context,
      smoothPageRoute(SmartCameraScreen(cropName: crop)),
    ),
  );

  Future<void> _openGallery() => _choosePhoto((_) async {
    final image = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );
    return image?.path;
  });

  Future<void> _choosePhoto(
    Future<String?> Function(String crop) choose,
  ) async {
    final crop = _crop;
    if (!_canChoose || crop == null) return;
    setState(() {
      _choosing = true;
      _photoError = null;
    });
    try {
      final photo = await choose(crop);
      if (!_active || photo == null) return;
      setState(() {
        _clearScan();
        _photo = photo;
      });
      await _analyze(photo, crop);
    } catch (error) {
      if (_active) setState(() => _photoError = AppFailure.from(error).message);
    } finally {
      if (_current) setState(() => _choosing = false);
    }
  }

  Future<void> _analyze(String path, String crop) async {
    setState(() => _analysisStage = 'Preparing your photo...');
    try {
      final preprocessor = preprocessMap[crop];
      final input = preprocessor == null ? path : await preprocessor(path);
      if (!_active) return;
      setState(() => _analysisStage = 'Analyzing crop photo...');
      final labels = diseaseLabels[crop] ?? const ['Healthy', 'Unknown'];
      final rows = await ModelService.runInference(input, labels, crop);
      if (!_active) return;

      final prediction = rows.isEmpty
          ? <String, dynamic>{'label': 'Unknown', 'confidence': 0.0}
          : rows.first;
      var saved = false;
      if (!prediction.containsKey('error') &&
          prediction['label'] != 'undefined') {
        setState(() => _analysisStage = 'Saving to detection history...');
        saved = await _savePrediction(path, crop, prediction);
        if (!_active) return;
        if (saved) unawaited(_syncAfterSave());
      }
      setState(() {
        _result = prediction.containsKey('error')
            ? {'error': 'Could not analyze this image. Try another photo.'}
            : prediction;
        _saved = saved;
      });
    } catch (error) {
      if (_active) {
        setState(() => _result = {'error': AppFailure.from(error).message});
      }
    } finally {
      if (_current) {
        setState(() => _analysisStage = null);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final target = _resultKey.currentContext;
          if (_active &&
              target != null &&
              ModalRoute.of(target)?.isCurrent == true) {
            unawaited(
              Scrollable.ensureVisible(
                target,
                duration: MediaQuery.disableAnimationsOf(target)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
              ),
            );
          }
        });
      }
    }
  }

  Future<bool> _savePrediction(
    String path,
    String crop,
    Map<String, dynamic> prediction,
  ) async {
    try {
      return await _session.run(() async {
        final userId = await _readUserId();
        if (!_active || userId == null || userId.isEmpty) return false;
        final saved = await DiseaseAnalysisService.instance
            .saveDetectionByPlantName(
              userId: userId,
              plantName: crop,
              detectedLabel: (prediction['label'] ?? 'Unknown').toString(),
              confidence: (prediction['confidence'] as num?)?.toDouble() ?? 0,
              localImagePath: path,
            );
        return saved['success'] == true;
      });
    } catch (_) {
      return false;
    }
  }

  Future<String?> _readUserId() async {
    final stored = await _storage.read('user_id');
    if (stored != null) return stored;
    final raw = await _storage.getUserProfile();
    if (raw != null) {
      try {
        final profile = jsonDecode(raw) as Map<String, dynamic>;
        final id = profile['user_id'] ?? profile['id'];
        if (id != null && id.toString().isNotEmpty) return id.toString();
      } catch (_) {}
    }
    final token = await _storage.getAccessToken();
    if (token == null) return null;
    try {
      final claims = JwtDecoder.decode(token);
      return (claims['sub'] ?? claims['user_id'] ?? claims['uid'])?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> _syncAfterSave() async {
    try {
      await _session.run(() async {
        final token = await _storage.getAccessToken();
        if (_active && token != null) {
          await SyncService.instance.performFullSync(token);
        }
      });
    } catch (_) {
      // The saved scan remains available for the regular sync flow.
    }
  }

  @override
  Widget build(BuildContext context) => _buildScreen(context);
}

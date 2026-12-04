part of 'disease_detection_screen.dart';

const _doctorBackground = Color(0xFFF3F5EF);
const _doctorInk = Color(0xFF183B2B);
const _doctorBorder = Color(0xFFDCE4D8);

extension _PlantDoctorLayout on _DetectDiseaseScreenState {
  Widget _buildScreen(BuildContext context) {
    final prediction = _result;
    final photo = _photo;
    return Scaffold(
      backgroundColor: _doctorBackground,
      appBar: AppBar(
        backgroundColor: _doctorBackground,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _doctorInk,
        systemOverlayStyle: AppSystemUi.overlayStyle,
        title: const SmartReTranslator(
          text: 'Plant Doctor',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Detection history',
            onPressed: _active && !_choosing
                ? () => Navigator.push(
                    context,
                    smoothPageRoute(
                      const DiseaseHistoryScreen(fromPlantDoctor: true),
                    ),
                  )
                : null,
            icon: const Icon(Icons.history_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: !_current
            ? const Center(
                child: SmartReTranslator(
                  text: 'Sign in again to use Plant Doctor.',
                ),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 660),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        const _DoctorHero(),
                        _buildSetup(context),
                        if (_analysisStage case final stage?)
                          _DoctorPanel(
                            children: [
                              Semantics(
                                liveRegion: true,
                                child: SmartReTranslator(text: stage),
                              ),
                              const LinearProgressIndicator(minHeight: 3),
                            ],
                          ),
                        if (prediction != null)
                          _DoctorResult(
                            key: _resultKey,
                            crop: _crop,
                            prediction: prediction,
                            saved: _saved,
                            onReset: _busy ? null : _resetScan,
                          ),
                        if (photo != null) _DoctorPhoto(path: photo),
                        if (photo == null && _crops.isNotEmpty)
                          const _DoctorPanel(
                            children: [
                              _DoctorHeading('Photo tips'),
                              _DoctorNote(
                                icon: Icons.center_focus_strong_outlined,
                                text: 'Fill the frame with one affected leaf.',
                              ),
                              _DoctorNote(
                                icon: Icons.wb_sunny_outlined,
                                text:
                                    'Use even light and keep the leaf in focus.',
                              ),
                            ],
                          ),
                        const Padding(
                          padding: EdgeInsets.fromLTRB(4, 3, 4, 0),
                          child: _DoctorNote(
                            icon: Icons.info_outline_rounded,
                            text:
                                'AI results are for reference only. Accuracy depends on image quality and conditions. Always consult an expert before taking action. AGRHI is not liable for crop losses based on these predictions.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildSetup(BuildContext context) {
    final theme = Theme.of(context);
    final selected = _crop;

    return _DoctorPanel(
      children: [
        Row(
          children: [
            const Expanded(flex: 3, child: _DoctorHeading('Crop model')),
            if (_crops.isNotEmpty || _catalogError != null)
              Flexible(
                flex: 2,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: _busy ? null : _openModels,
                    child: const SmartReTranslator(
                      text: 'Model Library',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_catalogError case final error?) ...[
          _DoctorNote(icon: Icons.error_outline_rounded, text: error.message),
          FilledButton(
            onPressed: _busy ? null : _checkModels,
            child: const SmartReTranslator(text: 'Try again'),
          ),
        ] else if (_checking) ...[
          Semantics(
            liveRegion: true,
            child: SmartReTranslator(
              text: _loadingModel
                  ? 'Preparing the crop model...'
                  : 'Checking downloaded models...',
            ),
          ),
          const LinearProgressIndicator(minHeight: 3),
        ] else if (_crops.isEmpty) ...[
          const _DoctorNote(
            icon: Icons.download_outlined,
            text:
                'Download a crop model to start scanning. Downloaded models work offline.',
          ),
          FilledButton.icon(
            onPressed: _openModels,
            icon: const Icon(Icons.download_outlined),
            label: const SmartReTranslator(text: 'Download a crop model'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ] else ...[
          DropdownButtonFormField<String>(
            key: ValueKey(selected),
            initialValue: selected,
            isExpanded: true,
            itemHeight: null,
            borderRadius: BorderRadius.circular(12),
            dropdownColor: Colors.white,
            decoration: InputDecoration(
              label: const SmartReTranslator(text: 'Crop'),
              prefixIcon: const Icon(
                Icons.eco_outlined,
                color: AppColors.primaryGreen,
              ),
              filled: true,
              fillColor: const Color(0xFFF7F9F5),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _doctorBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: AppColors.primaryGreen,
                  width: 1.5,
                ),
              ),
            ),
            items: [
              for (final crop in _crops)
                DropdownMenuItem(
                  value: crop,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: SmartReTranslator(text: crop),
                  ),
                ),
            ],
            selectedItemBuilder: (context) => [
              for (final crop in _crops)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SmartReTranslator(
                    text: crop,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (crop) {
                    if (crop != null && crop != selected) {
                      unawaited(_loadModel(crop));
                    }
                  },
          ),
          if (_loadingModel) ...[
            const SmartReTranslator(text: 'Preparing the crop model...'),
            const LinearProgressIndicator(minHeight: 3),
          ] else if (_modelError case final error?) ...[
            _DoctorNote(icon: Icons.error_outline_rounded, text: error.message),
            TextButton(
              onPressed: selected == null ? null : () => _loadModel(selected),
              child: const SmartReTranslator(text: 'Retry model'),
            ),
          ] else
            const _DoctorNote(
              icon: Icons.offline_pin_outlined,
              text: 'Model ready for offline scanning',
            ),
          if (_photoError case final error?)
            _DoctorNote(icon: Icons.error_outline_rounded, text: error),
          const Divider(height: 1),
          _DoctorHeading(
            _photo == null ? 'Add a leaf photo' : 'Use another photo',
          ),
          LayoutBuilder(
            builder: (context, space) {
              final sideBySide =
                  space.maxWidth >= 320 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 18;
              final camera = _PhotoAction(
                icon: Icons.photo_camera_outlined,
                label: 'Smart Camera',
                onTap: _canChoose ? _openCamera : null,
                primary: true,
              );
              final gallery = _PhotoAction(
                icon: Icons.photo_library_outlined,
                label: 'Gallery',
                onTap: _canChoose ? _openGallery : null,
              );
              return sideBySide
                  ? Row(
                      spacing: 8,
                      children: [
                        Expanded(child: camera),
                        Expanded(child: gallery),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [camera, gallery],
                    );
            },
          ),
          SmartReTranslator(
            text: 'Analysis starts after you select a photo.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _DoctorHero extends StatelessWidget {
  const _DoctorHero();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: _doctorInk,
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/dashboard_bg.jpg',
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                cacheWidth: 1200,
                excludeFromSemantics: true,
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.centerStart,
                    end: AlignmentDirectional.centerEnd,
                    colors: [Color(0xF9142F23), Color(0xAD142F23)],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 5,
                children: [
                  Semantics(
                    header: true,
                    child: SmartReTranslator(
                      text: 'Scan a crop',
                      style: text.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SmartReTranslator(
                    text:
                        'Select a crop and add a clear leaf photo to check it for signs of disease.',
                    style: text.bodyMedium?.copyWith(
                      color: const Color(0xFFE7F0E0),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoctorPanel extends StatelessWidget {
  const _DoctorPanel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: _doctorBorder),
    ),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: children,
      ),
    ),
  );
}

class _DoctorHeading extends StatelessWidget {
  const _DoctorHeading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: SmartReTranslator(
      text: title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: _doctorInk,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _DoctorNote extends StatelessWidget {
  const _DoctorNote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 19, color: AppColors.primaryGreen),
      const SizedBox(width: 8),
      Expanded(
        child: SmartReTranslator(
          text: text,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}

class _PhotoAction extends StatelessWidget {
  const _PhotoAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final content = SmartReTranslator(text: label, textAlign: TextAlign.center);
    final style = FilledButton.styleFrom(
      minimumSize: const Size(0, 52),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      backgroundColor: primary
          ? AppColors.primaryGreen
          : const Color(0xFFE6EEE2),
      foregroundColor: primary ? Colors.white : _doctorInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    return FilledButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      label: content,
      style: style,
    );
  }
}

class _DoctorResult extends StatelessWidget {
  const _DoctorResult({
    super.key,
    required this.crop,
    required this.prediction,
    required this.saved,
    this.onReset,
  });

  final String? crop;
  final Map<String, dynamic> prediction;
  final bool saved;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final label = (prediction['label'] ?? 'Unknown').toString();
    final error = prediction['error'];
    final unusable = label == 'undefined';
    final unknown = label.toLowerCase() == 'unknown';
    final valid = error == null && !unusable && !unknown;
    final score = (prediction['confidence'] as num?)?.toDouble() ?? 0;
    final confidence = score.isFinite ? score.clamp(0.0, 1.0).toDouble() : 0.0;
    final title = error != null
        ? 'Could not analyze this photo'
        : unusable
        ? 'No clear leaf detected'
        : unknown
        ? 'No prediction available'
        : label.replaceAll('_', ' ');

    return _DoctorPanel(
      children: [
        const _DoctorHeading('Detection result'),
        if (crop != null)
          SmartReTranslator(text: crop!, style: theme.bodySmall),
        Semantics(
          liveRegion: true,
          child: SmartReTranslator(
            text: title,
            style: theme.titleLarge?.copyWith(
              color: _doctorInk,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (valid) ...[
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const SmartReTranslator(text: 'Model confidence'),
              Text('${(confidence * 100).toStringAsFixed(1)}%'),
            ],
          ),
          LinearProgressIndicator(
            value: confidence,
            minHeight: 5,
            semanticsLabel: 'Model confidence',
          ),
        ] else
          SmartReTranslator(
            text:
                error?.toString() ??
                'Try a brighter, closer photo with the leaf filling the frame.',
          ),
        if (valid || saved)
          _DoctorNote(
            icon: saved
                ? Icons.bookmark_added_outlined
                : Icons.info_outline_rounded,
            text: saved
                ? 'Saved to detection history'
                : 'This result could not be saved to detection history.',
          ),
        TextButton.icon(
          onPressed: onReset,
          icon: const Icon(Icons.refresh_rounded),
          label: const SmartReTranslator(text: 'Start another scan'),
        ),
      ],
    );
  }
}

class _DoctorPhoto extends StatelessWidget {
  const _DoctorPhoto({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) => _DoctorPanel(
    children: [
      const _DoctorHeading('Scanned photo'),
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: _doctorBackground,
          child: SizedBox(
            height: 190,
            child: Image.file(
              File(path),
              cacheWidth: 1000,
              fit: BoxFit.contain,
              semanticLabel: 'Crop photo',
              errorBuilder: (context, error, stack) => const Center(
                child: SmartReTranslator(text: 'Photo preview unavailable'),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

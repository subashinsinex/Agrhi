part of 'map.dart';

const _mapSurface = Color(0xFFF3F5EF);
const _mapInk = Color(0xFF183B2B);
const _mapMuted = Color(0xFF465649);
const _mapBorder = Color(0xFFDCE4D8);
const _mapTint = Color(0xFFE9F0E5);
const _locationBlue = Color(0xFF1A73E8);
const _radiusOptions = [1.0, 5.0, 10.0, 20.0, 30.0, 40.0, 50.0];

String _km(double distance) => '${distance.toStringAsFixed(0)} km';

extension _StoreMapLayout on _MapScreenState {
  Widget _buildMapPage(BuildContext context) {
    final results = _results.value;
    final location = _position;
    return Scaffold(
      backgroundColor: _mapSurface,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        backgroundColor: _mapSurface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _mapInk,
        systemOverlayStyle: AppSystemUi.overlayStyle,
        title: const SmartReTranslator(
          text: 'Store map',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh store locations',
            onPressed: results.loading ? null : _loadStores,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, space) => Stack(
                  fit: StackFit.expand,
                  children: [
                    FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        backgroundColor: const Color(0xFFF2F3F2),
                        initialCenter:
                            location ?? _MapScreenState._defaultCenter,
                        initialZoom: _zoom,
                        minZoom: _MapScreenState._minZoom,
                        maxZoom: _MapScreenState._maxZoom,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.all,
                          pinchZoomThreshold: 0.5,
                          pinchZoomWinGestures: MultiFingerGesture.pinchZoom,
                          pinchMoveThreshold: 40,
                          enableMultiFingerGestureRace: true,
                        ),
                        onMapReady: _onMapReady,
                        onPositionChanged: _onPositionChanged,
                      ),
                      children: [
                        if (_basemap case final style?)
                          vector.VectorTileLayer(
                            theme: style.theme,
                            tileProviders: style.providers,
                            tileOffset: vector.TileOffset.mapbox,
                          )
                        else if (!_loadingStyle)
                          TileLayer(
                            urlTemplate:
                                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'app.agrhi.com',
                            maxZoom: _MapScreenState._maxZoom,
                            tileProvider: _tileProvider,
                          ),
                        MarkerLayer(
                          markers: [
                            ..._storeMarkers,
                            if (location != null) _userMarker(location),
                          ],
                        ),
                      ],
                    ),
                    if (location == null && space.maxHeight >= 195)
                      PositionedDirectional(
                        start: 12,
                        end: 12,
                        top: 12,
                        child: Center(child: _locationNotice()),
                      ),
                    PositionedDirectional(
                      start: 8,
                      end: 12,
                      bottom: 8,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(child: _mapCredit(location)),
                          const SizedBox(width: 6),
                          if (space.maxHeight >= 260 && space.maxWidth > 230)
                            _mapControls()
                          else
                            _mapControls(compact: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (results.loading || _loadingStyle)
              LinearProgressIndicator(
                minHeight: 2,
                semanticsLabel: _loadingStyle
                    ? 'Loading map'
                    : 'Loading stores',
              ),
            _StoreDock(results: results, onTap: _browseStores),
          ],
        ),
      ),
    );
  }

  Widget _locationNotice() {
    final (message, action) = switch (_locationAccess) {
      _LocationAccess.checking => ('Finding your location…', null),
      _LocationAccess.ready => ('Waiting for your location…', null),
      _LocationAccess.permission => (
        'Use your location to sort stores by distance.',
        'Use location',
      ),
      _LocationAccess.blocked => (
        'Location access is turned off for AGRHI.',
        'App settings',
      ),
      _LocationAccess.disabled => (
        'Device location is turned off.',
        'Settings',
      ),
      _LocationAccess.unavailable => (
        'Could not find your location.',
        'Try again',
      ),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 450),
      child: Material(
        elevation: 2,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: _mapBorder),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 5, 4),
          child: Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                color: AppColors.primaryGreen,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: SmartReTranslator(
                  text: message,
                  style: const TextStyle(
                    color: _mapInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (action != null)
                Flexible(
                  flex: 2,
                  child: TextButton(
                    onPressed: _locationAction,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 48),
                    ),
                    child: SmartReTranslator(
                      text: action,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mapCredit(LatLng? location) => Align(
    alignment: AlignmentDirectional.bottomStart,
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: AbsorbPointer(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (location != null)
                Text(
                  '${location.latitude.toStringAsFixed(5)}, ${location.longitude.toStringAsFixed(5)}',
                  style: const TextStyle(fontSize: 11, color: _mapMuted),
                ),
              const Text(
                '© OpenStreetMap',
                style: TextStyle(fontSize: 11, color: _mapInk),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _mapControls({bool compact = false}) {
    final controls = [
      IconButton(
        tooltip: 'Zoom in',
        onPressed: _ready && _zoom < _MapScreenState._maxZoom
            ? () => _zoomBy(1)
            : null,
        icon: const Icon(Icons.add_rounded),
      ),
      IconButton(
        tooltip: 'Zoom out',
        onPressed: _ready && _zoom > _MapScreenState._minZoom
            ? () => _zoomBy(-1)
            : null,
        icon: const Icon(Icons.remove_rounded),
      ),
      IconButton(
        tooltip: _position != null
            ? 'Center on my location'
            : 'Use my location',
        onPressed: _locating ? null : _locationAction,
        isSelected: _position != null && _following,
        icon: const Icon(Icons.my_location_outlined),
        selectedIcon: const Icon(Icons.my_location_rounded),
        style: IconButton.styleFrom(
          foregroundColor: _locationBlue,
          backgroundColor: _position != null && _following
              ? const Color(0xFFE8F0FE)
              : null,
        ),
      ),
    ];
    return Material(
      color: Colors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _mapBorder),
      ),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(foregroundColor: _mapInk),
        ),
        child: compact
            ? Row(mainAxisSize: MainAxisSize.min, children: controls)
            : Column(mainAxisSize: MainAxisSize.min, children: controls),
      ),
    );
  }

  Future<void> _browseStores() async {
    final store = await showModalBottomSheet<LocationData>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: _mapSurface,
      builder: (context) => AnimatedPadding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        duration: const Duration(milliseconds: 150),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.5,
          maxChildSize: 0.96,
          builder: (context, controller) => _StoreBrowser(
            results: _results,
            controller: controller,
            onRadiusChanged: _changeRadius,
            onRetry: _loadStores,
          ),
        ),
      ),
    );
    if (!mounted ||
        store == null ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _centerOnStore(store.position);
    await _showStore(store);
  }

  Future<void> _showStore(LocationData location) async {
    final action = await showModalBottomSheet<_StoreAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: _mapSurface,
      builder: (context) => ValueListenableBuilder(
        valueListenable: _results,
        builder: (context, _, _) => _StoreDetails(
          location: location,
          distance: _distanceTo(location.position),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _StoreAction.center:
        _centerOnStore(location.position);
      case _StoreAction.directions:
        await _openDirections(location.position);
      case null:
        break;
    }
  }
}

class _StoreDock extends StatelessWidget {
  const _StoreDock({required this.results, required this.onTap});

  final _StoreResults results;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = results.entries.length;
    final radius = results.radius;
    final summary = switch (results) {
      (loading: true, :final entries, radius: _, loadFailed: _)
          when entries.isEmpty =>
        'Loading store locations…',
      (loadFailed: true, :final entries, radius: _, loading: _)
          when entries.isEmpty =>
        'Could not load stores',
      (loadFailed: true, entries: _, radius: _, loading: _) =>
        'Showing last results',
      _ when radius != null && radius.isFinite =>
        '$count within ${_km(radius)}',
      _ when count == 0 => 'No stores available',
      _ => '$count available',
    };
    return ColoredBox(
      color: _mapSurface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Material(
              color: _mapInk,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const _PlaceIcon(
                        icon: Icons.storefront_outlined,
                        foreground: Colors.white,
                        background: Color(0xFF355844),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SmartReTranslator(
                              text: 'Browse stores',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                            SmartReTranslator(
                              text: summary,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: const Color(0xFFDAE8D7)),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.expand_less_rounded,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StoreBrowser extends StatefulWidget {
  const _StoreBrowser({
    required this.results,
    required this.controller,
    required this.onRadiusChanged,
    required this.onRetry,
  });

  final ValueListenable<_StoreResults> results;
  final ScrollController controller;
  final ValueChanged<double> onRadiusChanged;
  final VoidCallback onRetry;

  @override
  State<_StoreBrowser> createState() => _StoreBrowserState();
}

class _StoreBrowserState extends State<_StoreBrowser> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<_StoreResults>(
    valueListenable: widget.results,
    builder: (context, results, _) {
      final query = _search.text.trim().toLowerCase();
      final matches = query.isEmpty
          ? results.entries
          : results.entries.where((entry) {
              final store = entry.location;
              return [
                store.name,
                store.description,
                store.address ?? '',
              ].any((value) => value.toLowerCase().contains(query));
            }).toList();
      final radius = results.radius;
      return SafeArea(
        top: false,
        child: CustomScrollView(
          controller: widget.controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    Row(
                      children: [
                        const Expanded(child: _MapHeading('Browse stores')),
                        IconButton(
                          tooltip: 'Close store browser',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    _storeSearch(),
                    if (radius != null)
                      _RadiusChoices(
                        radius: radius,
                        onChanged: widget.onRadiusChanged,
                      )
                    else
                      const SmartReTranslator(
                        text: 'Turn on location to filter by distance.',
                        style: TextStyle(color: _mapMuted),
                      ),
                    if (results.loading)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Loading stores',
                      ),
                    if (results.loadFailed)
                      _BrowserNotice(
                        message: results.entries.isEmpty
                            ? 'Could not load store locations.'
                            : 'Could not refresh. Showing previous results.',
                        action: 'Retry',
                        onTap: widget.onRetry,
                      ),
                    if (matches.isEmpty &&
                        !results.loading &&
                        !results.loadFailed)
                      _BrowserNotice(
                        message: query.isNotEmpty
                            ? 'No stores match this search.'
                            : radius == null || radius.isInfinite
                            ? 'No store locations are available.'
                            : 'No stores found within ${_km(radius)}.',
                        action:
                            query.isEmpty && radius != null && radius.isFinite
                            ? 'Show all stores'
                            : null,
                        onTap: () => widget.onRadiusChanged(double.infinity),
                      ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              sliver: SliverList.builder(
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final entry = matches[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _StoreRow(
                      entry: entry,
                      onTap: () => Navigator.pop(context, entry.location),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _storeSearch() => TextField(
    controller: _search,
    onChanged: (_) => setState(() {}),
    textInputAction: TextInputAction.search,
    decoration: _fieldDecoration().copyWith(
      hint: const SmartReTranslator(
        text: 'Search by store or address',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      prefixIcon: const Icon(
        Icons.search_rounded,
        color: AppColors.primaryGreen,
      ),
      suffixIcon: _search.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear store search',
              onPressed: () {
                _search.clear();
                setState(() {});
              },
              icon: const Icon(Icons.close_rounded),
            ),
    ),
  );
}

class _RadiusChoices extends StatelessWidget {
  const _RadiusChoices({required this.radius, required this.onChanged});

  final double radius;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SmartReTranslator(
        text: 'Distance from you',
        style: Theme.of(context).textTheme.titleSmall?.copyWith(color: _mapInk),
      ),
      Wrap(
        spacing: 6,
        children: [
          for (final distance in const [..._radiusOptions, double.infinity])
            ChoiceChip(
              label: distance.isInfinite
                  ? const SmartReTranslator(text: 'All')
                  : Text(_km(distance)),
              labelStyle: TextStyle(
                color: distance == radius ? AppColors.primaryWhite : _mapInk,
              ),
              selected: distance == radius,
              selectedColor: AppColors.primaryGreen,
              backgroundColor: Colors.white,
              checkmarkColor: AppColors.primaryWhite,
              side: BorderSide(
                color: distance == radius ? AppColors.primaryGreen : _mapBorder,
              ),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (selected) {
                if (selected) onChanged(distance);
              },
            ),
        ],
      ),
    ],
  );
}

InputDecoration _fieldDecoration() => InputDecoration(
  filled: true,
  fillColor: Colors.white,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(13),
    borderSide: const BorderSide(color: _mapBorder),
  ),
);

class _BrowserNotice extends StatelessWidget {
  const _BrowserNotice({required this.message, this.action, this.onTap});

  final String message;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _MapPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SmartReTranslator(text: message),
        if (action case final label?)
          TextButton(
            onPressed: onTap,
            child: SmartReTranslator(text: label),
          ),
      ],
    ),
  );
}

class _StoreRow extends StatelessWidget {
  const _StoreRow({required this.entry, required this.onTap});

  final _StoreEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final store = entry.location;
    final text = Theme.of(context).textTheme;
    final address = store.address?.trim();
    return _MapPanel(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PlaceIcon(icon: _storeIcon(store.type)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  store.name,
                  style: text.titleMedium?.copyWith(
                    color: _mapInk,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (address != null && address.isNotEmpty)
                  Text(
                    address,
                    style: text.bodySmall?.copyWith(color: _mapMuted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  )
                else if (store.description.isNotEmpty)
                  SmartReTranslator(
                    text: store.description,
                    style: text.bodySmall,
                  ),
                if (entry.distanceKm case final distance?)
                  Text(
                    '${distance.toStringAsFixed(1)} km',
                    style: text.bodySmall?.copyWith(
                      color: AppColors.primaryGreen,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: _mapInk),
        ],
      ),
    );
  }
}

enum _StoreAction { center, directions }

class _StoreDetails extends StatelessWidget {
  const _StoreDetails({required this.location, required this.distance});

  final LocationData location;
  final double? distance;

  @override
  Widget build(BuildContext context) {
    final address = location.address?.trim();
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PlaceIcon(icon: _storeIcon(location.type)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          location.name,
                          style: text.headlineSmall?.copyWith(
                            color: _mapInk,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (location.description.isNotEmpty)
                        SmartReTranslator(
                          text: location.description,
                          style: text.bodyMedium?.copyWith(color: _mapMuted),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close store details',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            _MapPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  if (address != null && address.isNotEmpty) Text(address),
                  if (distance case final km?)
                    SmartReTranslator(
                      text: '${km.toStringAsFixed(1)} km from you',
                      style: text.bodyMedium?.copyWith(
                        color: AppColors.primaryGreen,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  SelectableText(
                    '${location.position.latitude.toStringAsFixed(5)}, ${location.position.longitude.toStringAsFixed(5)}',
                    style: text.bodySmall?.copyWith(color: _mapMuted),
                  ),
                ],
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: AppColors.primaryGreen,
                foregroundColor: AppColors.primaryWhite,
              ),
              onPressed: () => Navigator.pop(context, _StoreAction.directions),
              child: const SmartReTranslator(
                text: 'Get directions',
                textAlign: TextAlign.center,
              ),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => Navigator.pop(context, _StoreAction.center),
              child: const SmartReTranslator(text: 'Center on map'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapHeading extends StatelessWidget {
  const _MapHeading(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: SmartReTranslator(
      text: label,
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
        color: _mapInk,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _MapPanel extends StatelessWidget {
  const _MapPanel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: const EdgeInsets.all(12), child: child);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _mapBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

class _PlaceIcon extends StatelessWidget {
  const _PlaceIcon({
    required this.icon,
    this.foreground = AppColors.primaryGreen,
    this.background = _mapTint,
  });

  final IconData icon;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(11),
      ),
      child: SizedBox.square(
        dimension: 42,
        child: Icon(icon, color: foreground, size: 21),
      ),
    ),
  );
}

IconData _storeIcon(LocationType type) => switch (type) {
  LocationType.retailer => Icons.storefront_outlined,
  LocationType.farm => Icons.agriculture_outlined,
  LocationType.warehouse => Icons.warehouse_outlined,
  LocationType.other => Icons.place_outlined,
};

Marker _storeMarker(LocationData store, VoidCallback onTap) => Marker(
  point: store.position,
  alignment: Alignment.topCenter,
  rotate: true,
  width: 48,
  height: 48,
  child: Semantics(
    button: true,
    label: store.name,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _mapInk,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 5,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: SizedBox.square(
              dimension: 34,
              child: Icon(
                _storeIcon(store.type),
                color: Colors.white,
                size: 18,
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Marker _userMarker(LatLng position) => Marker(
  point: position,
  width: 44,
  height: 44,
  child: IgnorePointer(
    child: Semantics(
      label: 'Your location',
      child: const DecoratedBox(
        decoration: BoxDecoration(
          color: Color(0x301A73E8),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _locationBlue,
              shape: BoxShape.circle,
              border: Border.fromBorderSide(
                BorderSide(color: Colors.white, width: 3),
              ),
              boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 4)],
            ),
            child: SizedBox.square(dimension: 22),
          ),
        ),
      ),
    ),
  ),
);

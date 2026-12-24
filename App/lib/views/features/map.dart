import 'dart:async';
import 'dart:convert';

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/views/features/store_map_theme.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart' as vector;

part 'store_map_layout.dart';

class CachedTileProvider extends TileProvider {
  final CacheManager cacheManager;

  @override
  // ignore: overridden_fields
  final Map<String, String> headers;

  CachedTileProvider({required this.cacheManager, this.headers = const {}});

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    return CachedNetworkImageProvider(
      url,
      cacheManager: cacheManager,
      headers: headers,
    );
  }

  @override
  String getTileUrl(TileCoordinates coordinates, TileLayer options) {
    return options.urlTemplate!
        .replaceAll('{z}', coordinates.z.toString())
        .replaceAll('{x}', coordinates.x.toString())
        .replaceAll('{y}', coordinates.y.toString());
  }
}

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, this.loadStores, this.tileProvider});

  final Future<List<LocationData>> Function()? loadStores;
  final TileProvider? tileProvider;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with WidgetsBindingObserver {
  static const _defaultCenter = LatLng(13.0827, 80.2707);
  static const _minZoom = 5.0;
  static const _maxZoom = 19.0;
  static const _locationZoom = 15.0;
  static final _tileCache = CacheManager(
    Config(
      'mapTileCache',
      stalePeriod: const Duration(days: 90),
      maxNrOfCacheObjects: 2000,
      repo: JsonCacheInfoRepository(databaseName: 'mapTileCache'),
      fileService: HttpFileService(),
    ),
  );

  final _map = MapController();
  vector.Style? _basemap;
  bool _loadingStyle = false;
  final _results = ValueNotifier<_StoreResults>((
    entries: [],
    radius: null,
    loading: true,
    loadFailed: false,
  ));
  late final _tileProvider =
      widget.tileProvider ??
      CachedTileProvider(
        cacheManager: _tileCache,
        headers: {'User-Agent': 'app.agrhi.com'},
      );

  _LocationAccess _locationAccess = _LocationAccess.checking;
  LatLng? _position;
  StreamSubscription<Position>? _positionUpdates;
  Timer? _locationUpdateTimer;
  bool _ready = false;
  bool _following = true;
  bool _locating = false;
  bool _returningFromSettings = false;
  bool _loadingStores = false;
  bool _storeLoadFailed = false;
  double _zoom = 11;
  double _radius = 10;
  List<LocationData> _stores = [];
  List<_StoreEntry> _entries = [];
  List<Marker> _storeMarkers = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.tileProvider == null) {
      _loadingStyle = true;
      unawaited(_loadBasemap());
    }
    unawaited(_loadStores());
    unawaited(_locate());
  }

  Future<void> _loadBasemap() async {
    try {
      const headers = {'User-Agent': 'app.agrhi.com'};
      final file = await _tileCache
          .getSingleFile(
            'https://tiles.openfreemap.org/planet',
            headers: headers,
          )
          .timeout(const Duration(seconds: 5));
      final source =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      _basemap = vector.Style(
        theme: storeMapTheme(),
        providers: vector.TileProviders({
          'openmaptiles': vector.NetworkVectorTileProvider(
            urlTemplate: (source['tiles'] as List).first as String,
            maximumZoom: source['maxzoom'] as int? ?? 14,
            httpHeaders: headers,
          ),
        }),
      );
    } catch (error) {
      debugPrint('Using cached raster map provider: $error');
    } finally {
      if (mounted) setState(() => _loadingStyle = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _locationUpdateTimer?.cancel();
    _positionUpdates?.cancel();
    _results.dispose();
    _map.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _returningFromSettings) {
      _returningFromSettings = false;
      unawaited(_locate());
    }
  }

  Future<void> _locate({bool requestPermission = false}) async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locationAccess = _LocationAccess.checking;
    });
    var access = _LocationAccess.unavailable;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        access = _LocationAccess.disabled;
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (!mounted) return;
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      switch (permission) {
        case LocationPermission.deniedForever:
          access = _LocationAccess.blocked;
          return;
        case LocationPermission.denied || LocationPermission.unableToDetermine:
          access = _LocationAccess.permission;
          return;
        case LocationPermission.always || LocationPermission.whileInUse:
          break;
      }

      // Show a last known position while the device acquires a current fix.
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null && mounted) _acceptPosition(last);
      } catch (_) {
        // A missing last known fix should not prevent a current request.
      }
      if (!mounted) return;
      final current = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10),
      );
      if (!mounted) return;
      _acceptPosition(current);
      _listenForPosition();
      access = _LocationAccess.ready;
    } catch (_) {
      if (_position != null) access = _LocationAccess.ready;
    } finally {
      if (mounted) {
        setState(() {
          _locating = false;
          _locationAccess = access;
        });
      }
    }
  }

  void _listenForPosition() {
    _positionUpdates?.cancel();
    _positionUpdates =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 10,
          ),
        ).listen(
          (position) {
            _locationUpdateTimer?.cancel();
            _locationUpdateTimer = Timer(const Duration(milliseconds: 300), () {
              if (mounted) _acceptPosition(position);
            });
          },
          onError: (Object _) {
            // Keep the last position when live updates are interrupted.
          },
        );
  }

  void _acceptPosition(Position update) {
    final point = LatLng(update.latitude, update.longitude);
    final previous = _position;
    if (previous != null &&
        const Distance().as(LengthUnit.Meter, previous, point) <= 10) {
      return;
    }
    if (previous == null && _following) _zoom = _locationZoom;
    _position = point;
    _updateStores();
    if (_ready && _following) {
      if (previous == null && _entries.isNotEmpty) {
        _fitStores();
      } else {
        _map.move(point, _zoom);
      }
    }
  }

  Future<List<LocationData>> _fetchStores() async {
    final response = await ApiService.instance.get(
      '/retail/store-locations',
      requiresAuth: true,
    );
    final data = response.data;
    if (!response.isSuccess || data is! List) {
      throw StateError('Could not load store locations');
    }
    return [
      for (final item in data)
        if (item is Map<String, dynamic>)
          if (LocationData.tryFromRetailerJson(item) case final store?)
            if (store.hasValidCoordinates()) store,
    ];
  }

  Future<void> _loadStores() async {
    if (_loadingStores) return;
    _loadingStores = true;
    _storeLoadFailed = false;
    _publishResults();
    try {
      final stores = await (widget.loadStores ?? _fetchStores)();
      if (!mounted) return;
      _stores = stores;
    } catch (_) {
      if (mounted) _storeLoadFailed = true;
    } finally {
      if (mounted) {
        _loadingStores = false;
        _updateStores();
        if (_following && !_storeLoadFailed) _fitStores();
      }
    }
  }

  double? _distanceTo(LatLng destination) {
    final position = _position;
    return position == null
        ? null
        : const Distance().as(LengthUnit.Kilometer, position, destination);
  }

  void _publishResults() {
    _results.value = (
      entries: _entries,
      radius: _position == null ? null : _radius,
      loading: _loadingStores,
      loadFailed: _storeLoadFailed,
    );
    setState(() {});
  }

  void _updateStores() {
    final entries = <_StoreEntry>[];
    for (final store in _stores) {
      final distance = _distanceTo(store.position);
      if (distance == null || distance <= _radius) {
        entries.add((location: store, distanceKm: distance));
      }
    }
    if (_position != null) {
      entries.sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
    }
    _entries = entries;
    _storeMarkers = [
      for (final entry in entries)
        _storeMarker(entry.location, () => _showStore(entry.location)),
    ];
    _publishResults();
  }

  void _changeRadius(double radius) {
    if (radius == _radius) return;
    _radius = radius;
    _updateStores();
    _fitStores();
  }

  void _fitStores() {
    if (!_ready || _entries.isEmpty) return;
    final size = _map.camera.nonRotatedSize;
    final compact = size.height < 260 || size.width <= 230;
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: [
          ?_position,
          for (final entry in _entries) entry.location.position,
        ],
        padding: EdgeInsets.fromLTRB(
          32,
          _position == null && size.height >= 320 ? 140 : 56,
          compact ? 32 : 88,
          compact ? 80 : 60,
        ),
        maxZoom: _locationZoom,
      ),
    );
    setState(() => _zoom = _map.camera.zoom);
  }

  void _onMapReady() {
    if (!mounted) return;
    setState(() => _ready = true);
    _fitStores();
  }

  void _onPositionChanged(MapCamera camera, bool gesture) {
    if (!mounted || !gesture || (!_following && camera.zoom == _zoom)) return;
    setState(() {
      _following = false;
      _zoom = camera.zoom;
    });
  }

  void _zoomBy(double amount) {
    if (!_ready) return;
    final zoom = (_map.camera.zoom + amount).clamp(_minZoom, _maxZoom);
    _map.move(_map.camera.center, zoom);
    setState(() => _zoom = zoom);
  }

  Future<void> _locationAction() async {
    if (_locating) return;
    if (_position case final point?) {
      if (!_ready) return;
      setState(() {
        _following = true;
        if (_zoom < _locationZoom) _zoom = _locationZoom;
      });
      _map.move(point, _zoom);
      return;
    }
    if (_locationAccess == _LocationAccess.disabled ||
        _locationAccess == _LocationAccess.blocked) {
      _returningFromSettings = true;
      try {
        final opened = _locationAccess == _LocationAccess.disabled
            ? await Geolocator.openLocationSettings()
            : await Geolocator.openAppSettings();
        if (opened) return;
      } catch (_) {
        // Some platforms cannot launch a specific settings screen.
      }
      _returningFromSettings = false;
      if (mounted) _notice('Open device settings to enable location.');
      return;
    }
    setState(() => _following = true);
    await _locate(requestPermission: true);
  }

  void _centerOnStore(LatLng position) {
    if (!_ready) return;
    setState(() {
      _following = false;
      _zoom = 16;
    });
    _map.move(position, _zoom);
  }

  Future<void> _openDirections(LatLng destination) async {
    final origin = _position;
    final coordinates = '${destination.latitude},${destination.longitude}';
    final url = origin == null
        ? Uri.https('www.google.com', '/maps/search/', {
            'api': '1',
            'query': coordinates,
          })
        : Uri.https('www.google.com', '/maps/dir/', {
            'api': '1',
            'origin': '${origin.latitude},${origin.longitude}',
            'destination': coordinates,
            'travelmode': 'driving',
          });
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Show feedback if no external map application can handle the link.
    }
    if (mounted) _notice('Could not open directions.');
  }

  void _notice(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: SmartReTranslator(text: message)));
  }

  @override
  Widget build(BuildContext context) => _buildMapPage(context);
}

class LocationData {
  final String id;
  final String name;
  final LatLng position;
  final String description;
  final LocationType type;
  final String? address;

  LocationData({
    required this.id,
    required this.name,
    required this.position,
    required this.description,
    required this.type,
    this.address,
  });

  static LocationData? tryFromRetailerJson(Map<String, dynamic> json) {
    final latitude = _parseCoordinate(json['latitude'], isLatitude: true);
    final longitude = _parseCoordinate(json['longitude'], isLatitude: false);

    if (latitude == null || longitude == null) {
      return null;
    }

    return LocationData(
      id: (json['retailer_id'] ?? '').toString(),
      name: (json['shop_name'] ?? 'Unknown Store').toString(),
      position: LatLng(latitude, longitude),
      description: (json['business_type'] ?? '').toString(),
      type: _parseBusinessType((json['business_type'] ?? '').toString()),
      address: json['shop_address']?.toString(),
    );
  }

  static double? _parseCoordinate(dynamic value, {required bool isLatitude}) {
    if (value == null) return null;

    final double? parsed = switch (value) {
      double v => v,
      int v => v.toDouble(),
      String v => double.tryParse(v.trim()),
      _ => null,
    };

    if (parsed == null || !parsed.isFinite) return null;
    if (isLatitude && (parsed < -90 || parsed > 90)) return null;
    if (!isLatitude && (parsed < -180 || parsed > 180)) return null;

    // Keep this if backend uses 0 or 0.0 as unset coordinates.
    if (parsed == 0.0) return null;

    return parsed;
  }

  static LocationType _parseBusinessType(String type) {
    switch (type.toLowerCase()) {
      case 'fertilizer':
      case 'seeds':
      case 'equipment':
      case 'all':
        return LocationType.retailer;
      case 'farm':
        return LocationType.farm;
      case 'warehouse':
        return LocationType.warehouse;
      default:
        return LocationType.other;
    }
  }

  bool hasValidCoordinates() {
    return position.latitude.abs() <= 90 &&
        position.longitude.abs() <= 180 &&
        position.latitude != 0.0 &&
        position.longitude != 0.0;
  }
}

typedef _StoreEntry = ({LocationData location, double? distanceKm});
typedef _StoreResults = ({
  List<_StoreEntry> entries,
  double? radius,
  bool loading,
  bool loadFailed,
});

enum LocationType { retailer, farm, warehouse, other }

enum _LocationAccess {
  checking,
  ready,
  permission,
  blocked,
  disabled,
  unavailable,
}

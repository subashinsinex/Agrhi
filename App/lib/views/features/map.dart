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
  // Allow All to fit stores across regions on a compact screen.
  static const _minZoom = 2.0;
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
  static const _freshAge = Duration(seconds: 30);
  static const _cacheAge = Duration(minutes: 2);
  static const _maxAccuracyMeters = 100.0;
  static const _distance = Distance(roundResult: false);
  LatLng? _position;
  DateTime? _fixTime;
  bool get _recentFix {
    final time = _fixTime;
    if (time == null || _provisional) return false;
    final age = DateTime.now().difference(time);
    return !age.isNegative && age <= _freshAge;
  }

  bool _provisional = false;
  StreamSubscription<ServiceStatus>? _serviceUpdates;
  StreamSubscription<Position>? _positionUpdates;
  Timer? _retryTimer;
  int _retryCount = 0;
  int _generation = 0;
  bool _foreground = true;
  bool _ready = false;
  bool _following = true;
  bool _autoFit = true;
  bool _locating = false;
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
    _watchService();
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
    _stopMonitoring();
    _results.dispose();
    _map.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_foreground) _retryCount = 0;
      _foreground = true;
      _watchService();
      unawaited(_locate());
    } else if (state != AppLifecycleState.inactive && _foreground) {
      // A permission dialog can briefly make the app inactive.
      _stopMonitoring();
    }
  }

  void _stopMonitoring() {
    _foreground = false;
    _serviceUpdates?.cancel();
    _serviceUpdates = null;
    _stopPosition();
  }

  void _stopPosition() {
    _generation++;
    _locating = false;
    _retryTimer?.cancel();
    _positionUpdates?.cancel();
    _positionUpdates = null;
  }

  void _watchService() {
    _serviceUpdates ??= Geolocator.getServiceStatusStream().listen(
      (status) {
        if (!mounted || !_foreground) return;
        if (status == ServiceStatus.disabled) {
          _unavailable(_LocationAccess.disabled);
        } else if (_locationAccess != _LocationAccess.ready) {
          unawaited(_locate());
        }
      },
      onError: (Object _) => _serviceUpdates = null,
      onDone: () => _serviceUpdates = null,
      cancelOnError: true,
    );
  }

  void _unavailable(_LocationAccess access) {
    if (access != _LocationAccess.unavailable) {
      _stopPosition();
      _retryCount = 0;
    }
    _locationAccess = access;
    if (_position == null) {
      setState(() {});
      return;
    }
    _position = null;
    _fixTime = null;
    _provisional = false;
    _updateStores();
    if (_following) _fitStores();
  }

  void _retryLocation() {
    // A working stream can still supply the first fix. Limit additional GPS
    // requests, but keep recovering a broken subscription with backoff.
    if (_retryCount >= 2 && _positionUpdates != null) return;
    const delays = [5, 15, 30, 60];
    final delay = delays[_retryCount.clamp(0, delays.length - 1)];
    _retryCount++;
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: delay), () => _locate());
  }

  Future<void> _locate({bool requestPermission = false}) async {
    if (!_foreground || _locating) return;
    _retryTimer?.cancel();
    if (_position != null && !_recentFix) {
      _unavailable(_LocationAccess.unavailable);
    }
    final generation = _generation;
    bool active() => mounted && _foreground && generation == _generation;
    setState(() {
      _locating = true;
      _locationAccess = _LocationAccess.checking;
    });
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!active()) return;
      if (!enabled) return _unavailable(_LocationAccess.disabled);
      var permission = await Geolocator.checkPermission();
      if (!active()) return;
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (!active()) return;
      if (permission == LocationPermission.deniedForever) {
        return _unavailable(_LocationAccess.blocked);
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return _unavailable(_LocationAccess.permission);
      }

      if (_position == null && _retryCount == 0 && _positionUpdates == null) {
        try {
          final last = await Geolocator.getLastKnownPosition().timeout(
            const Duration(seconds: 2),
          );
          if (!active()) return;
          if (last != null) _acceptPosition(last, cached: true);
        } catch (_) {
          // Last-known positions are optional.
        }
      }
      if (!active()) return;
      try {
        final current = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 10),
        );
        if (!active()) return;
        _acceptPosition(current);
      } catch (_) {
        // Keep listening even if the one-shot request times out.
      }
      if (!active()) return;
      _listenForPosition();
      if (_locationAccess != _LocationAccess.ready) {
        _unavailable(_LocationAccess.unavailable);
        _retryLocation();
      }
    } catch (_) {
      if (!active()) return;
      _unavailable(_LocationAccess.unavailable);
      _retryLocation();
    } finally {
      if (active()) setState(() => _locating = false);
    }
  }

  void _listenForPosition() {
    final generation = _generation;
    void interrupted() {
      if (!mounted || generation != _generation) return;
      _stopPosition();
      _unavailable(_LocationAccess.unavailable);
      _retryLocation();
    }

    _positionUpdates ??=
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 10,
          ),
        ).listen(
          (position) {
            if (mounted && generation == _generation) {
              _acceptPosition(position, fromStream: true);
            }
          },
          onError: (Object _) => interrupted(),
          onDone: interrupted,
          cancelOnError: true,
        );
  }

  void _acceptPosition(
    Position update, {
    bool cached = false,
    bool fromStream = false,
  }) {
    final age = DateTime.now().difference(update.timestamp);
    if (age.isNegative ||
        age > (cached ? _cacheAge : _freshAge) ||
        !update.accuracy.isFinite ||
        update.accuracy <= 0 ||
        update.accuracy > _maxAccuracyMeters ||
        !update.latitude.isFinite ||
        update.latitude.abs() > 90 ||
        !update.longitude.isFinite ||
        update.longitude.abs() > 180 ||
        (_fixTime != null && update.timestamp.isBefore(_fixTime!))) {
      return;
    }
    final previous = _position;
    final firstLive = _provisional && !cached;
    final point = LatLng(update.latitude, update.longitude);
    _position = point;
    _fixTime = update.timestamp;
    _provisional = cached;
    if (!cached) {
      _retryTimer?.cancel();
      if (fromStream) _retryCount = 0;
      _locationAccess = _LocationAccess.ready;
    }
    if (previous == point && !firstLive) return;
    if (previous == null && _following) _zoom = _locationZoom;
    _updateStores();
    if (_ready && _following) {
      if (_autoFit && _entries.isNotEmpty) {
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
        : _distance.as(LengthUnit.Kilometer, position, destination);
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
    _autoFit = true;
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
    _autoFit = false;
    final zoom = (_map.camera.zoom + amount).clamp(_minZoom, _maxZoom);
    _map.move(_map.camera.center, zoom);
    setState(() => _zoom = zoom);
  }

  Future<void> _locationAction() async {
    if (_locating) return;
    if (_position case final point? when _recentFix) {
      if (!_ready) return;
      final recentering = !_following;
      _autoFit = false;
      setState(() {
        _following = true;
        if (_zoom < _locationZoom) _zoom = _locationZoom;
      });
      _map.move(point, _zoom);
      // A recent fix is enough to recenter after a pan. Tapping while
      // already following explicitly refreshes the GPS position.
      if (recentering && _positionUpdates != null) return;
    }
    if (_locationAccess == _LocationAccess.disabled ||
        _locationAccess == _LocationAccess.blocked) {
      try {
        final opened = _locationAccess == _LocationAccess.disabled
            ? await Geolocator.openLocationSettings()
            : await Geolocator.openAppSettings();
        if (opened) return;
      } catch (_) {
        // Some platforms cannot launch a specific settings screen.
      }
      if (mounted) _notice('Open device settings to enable location.');
      return;
    }
    _retryCount = 0;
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

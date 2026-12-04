import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/services/account_cache.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';

enum _WeatherStatus {
  loading,
  ready,
  permissionNeeded,
  appSettings,
  locationOff,
  unavailable,
}

class WeatherCard extends StatefulWidget {
  final bool useDeviceLocation;
  final Color? backgroundColor;

  const WeatherCard({
    super.key,
    this.useDeviceLocation = true,
    this.backgroundColor,
  });

  @override
  State<WeatherCard> createState() => WeatherCardState();
}

class WeatherCardState extends State<WeatherCard> {
  static const _timeout = Duration(seconds: 10);
  static const _cacheMaxAge = Duration(minutes: 10);
  static const _positionMaxAge = Duration(hours: 1);
  final _session = SessionCoordinator.instance;
  late final int _accountGeneration;
  _CachedWeather? _weather;
  _WeatherStatus _status = _WeatherStatus.loading;
  Future<void>? _refresh;
  bool _expanded = false;

  bool get _isCurrent =>
      mounted &&
      _accountGeneration == _session.generation &&
      !_session.isClosing;

  @override
  void initState() {
    super.initState();
    _accountGeneration = _session.generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isCurrent) unawaited(refreshWeather());
    });
  }

  Future<void> refreshWeather({
    bool forceRefresh = false,
    bool requestPermission = false,
  }) {
    if (!_isCurrent) return Future.value();
    return _refresh ??= _update(
      forceRefresh: forceRefresh,
      requestPermission: requestPermission,
    ).whenComplete(() => _refresh = null);
  }

  Future<void> _update({
    required bool forceRefresh,
    required bool requestPermission,
  }) async {
    setState(() => _status = _WeatherStatus.loading);
    try {
      final cached = _weather ?? await _readCache();
      if (!_isCurrent) return;
      if (cached != null) setState(() => _weather = cached);
      if (!widget.useDeviceLocation ||
          (!forceRefresh &&
              cached != null &&
              DateTime.now().difference(cached.updatedAt) < _cacheMaxAge)) {
        setState(
          () => _status = cached == null
              ? _WeatherStatus.unavailable
              : _WeatherStatus.ready,
        );
        return;
      }

      final locationEnabled = await Geolocator.isLocationServiceEnabled()
          .timeout(_timeout);
      if (!_isCurrent) return;
      if (!locationEnabled) {
        setState(() => _status = _WeatherStatus.locationOff);
        return;
      }

      var permission = await Geolocator.checkPermission().timeout(_timeout);
      if (!_isCurrent) return;
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (!_isCurrent) return;
      if (permission == LocationPermission.deniedForever) {
        setState(() => _status = _WeatherStatus.appSettings);
        return;
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        setState(() => _status = _WeatherStatus.permissionNeeded);
        return;
      }

      final position = await _getPosition();
      if (!_isCurrent) return;

      // Regional weather only needs approximate coordinates.
      final latitude = double.parse(position.latitude.toStringAsFixed(2));
      final longitude = double.parse(position.longitude.toStringAsFixed(2));
      final (weather, location) = await (
        _fetchWeather(latitude, longitude),
        _resolveLocationName(latitude, longitude),
      ).wait;

      if (!_isCurrent) return;
      final updated = _CachedWeather(
        locationName: location,
        temperature: weather.temperature,
        windSpeed: weather.windSpeed,
        condition: weather.condition,
        updatedAt: DateTime.now(),
      );

      setState(() {
        _weather = updated;
        _status = _WeatherStatus.ready;
      });

      try {
        await AccountCache.write(_accountGeneration, {
          AccountCache.weather: jsonEncode(updated.toJson()),
        });
      } catch (_) {
        // Current weather remains available if caching fails.
      }
    } catch (_) {
      if (_isCurrent) setState(() => _status = _WeatherStatus.unavailable);
    }
  }

  Future<_CachedWeather?> _readCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_isCurrent) return null;
      final raw = prefs.getString(AccountCache.weather);
      if (raw == null || raw.isEmpty) return null;
      return _CachedWeather.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<Position> _getPosition() async {
    try {
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        timeLimit: _timeout,
      );
    } catch (_) {
      final lastKnown = await Geolocator.getLastKnownPosition().timeout(
        _timeout,
      );
      if (lastKnown != null &&
          DateTime.now().difference(lastKnown.timestamp) <= _positionMaxAge) {
        return lastKnown;
      }
      rethrow;
    }
  }

  Future<({double temperature, double windSpeed, String condition})>
  _fetchWeather(double latitude, double longitude) async {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': latitude.toStringAsFixed(2),
      'longitude': longitude.toStringAsFixed(2),
      'current': 'temperature_2m,wind_speed_10m,weather_code',
      'timezone': 'auto',
    });

    final response = await http.get(uri).timeout(_timeout);
    if (response.statusCode != 200) {
      throw const FormatException('Weather unavailable');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final current = json['current'] as Map<String, dynamic>;
    final temperature = (current['temperature_2m'] as num).toDouble();
    final windSpeed = (current['wind_speed_10m'] as num).toDouble();
    if (!temperature.isFinite || !windSpeed.isFinite || windSpeed < 0) {
      throw const FormatException('Invalid weather data');
    }
    return (
      temperature: temperature,
      windSpeed: windSpeed,
      condition: _mapWeatherCode((current['weather_code'] as num).toInt()),
    );
  }

  Future<String> _resolveLocationName(double latitude, double longitude) async {
    try {
      final places = await placemarkFromCoordinates(
        latitude,
        longitude,
      ).timeout(_timeout);
      final place = places.first;
      for (final value in [
        place.locality,
        place.subAdministrativeArea,
        place.administrativeArea,
      ]) {
        if (value != null && value.trim().isNotEmpty) return value.trim();
      }
    } catch (_) {
      // Weather can still be displayed when reverse geocoding is unavailable.
    }
    return 'Current area';
  }

  String _mapWeatherCode(int code) => switch (code) {
    0 => 'Clear',
    1 || 2 || 3 => 'Partly Cloudy',
    45 || 48 => 'Fog',
    51 || 53 || 55 || 56 || 57 => 'Drizzle',
    61 || 63 || 65 => 'Rain',
    66 || 67 => 'Freezing Rain',
    71 || 73 || 75 || 77 || 85 || 86 => 'Snow',
    80 || 81 || 82 => 'Rain Showers',
    95 || 96 || 99 => 'Thunderstorm',
    _ => 'Weather',
  };

  IconData get _conditionIcon => switch (_weather?.condition) {
    'Clear' => Icons.wb_sunny_outlined,
    'Partly Cloudy' => Icons.wb_cloudy_outlined,
    'Fog' => Icons.blur_on_rounded,
    'Drizzle' ||
    'Rain' ||
    'Freezing Rain' ||
    'Rain Showers' => Icons.water_drop_outlined,
    'Snow' => Icons.ac_unit_rounded,
    'Thunderstorm' => Icons.thunderstorm_outlined,
    _ => Icons.cloud_outlined,
  };

  String? get _statusText => switch (_status) {
    _WeatherStatus.loading => 'Updating weather',
    _WeatherStatus.ready => null,
    _WeatherStatus.permissionNeeded => 'Allow location for local weather',
    _WeatherStatus.appSettings => 'Enable location access in app settings',
    _WeatherStatus.locationOff => 'Device location is turned off',
    _WeatherStatus.unavailable =>
      _weather == null
          ? 'Weather is unavailable'
          : 'Update failed. Showing saved weather.',
  };

  Future<void> _useLocation() async {
    if (!_isCurrent) return;
    if (_status == _WeatherStatus.appSettings ||
        _status == _WeatherStatus.locationOff) {
      try {
        final opened = _status == _WeatherStatus.appSettings
            ? await Geolocator.openAppSettings()
            : await Geolocator.openLocationSettings();
        if (!opened && _isCurrent) {
          setState(() => _status = _WeatherStatus.unavailable);
        }
      } catch (_) {
        if (_isCurrent) setState(() => _status = _WeatherStatus.unavailable);
      }
      return;
    }
    await refreshWeather(forceRefresh: true, requestPermission: true);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final weather = _weather;
    final status = _statusText;
    final loading = _status == _WeatherStatus.loading;
    final action = switch (_status) {
      _WeatherStatus.permissionNeeded => 'Use location',
      _WeatherStatus.appSettings ||
      _WeatherStatus.locationOff => 'Open settings',
      _ => 'Refresh weather',
    };
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFDCE4D8)),
    );
    final showDetails = _expanded || weather == null;

    return Material(
      color: widget.backgroundColor ?? Colors.white,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: weather == null
                ? null
                : () => setState(() => _expanded = !_expanded),
            child: Semantics(
              expanded: weather == null ? null : _expanded,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F1DB),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SizedBox.square(
                        dimension: 38,
                        child: Icon(
                          _conditionIcon,
                          color: AppColors.primaryGreen,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SmartReTranslator(
                            text: 'Local weather',
                            style: text.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (weather != null)
                            Text(
                              weather.locationName,
                              style: text.bodySmall,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    if (weather != null) ...[
                      const SizedBox(width: 5),
                      Expanded(
                        flex: 2,
                        child: Text(
                          '${weather.temperature.round()}\u00b0C',
                          textAlign: TextAlign.end,
                          style: text.titleLarge?.copyWith(
                            color: const Color(0xFF183B2B),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (showDetails)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (weather != null) ...[
                        SmartReTranslator(
                          text: weather.condition,
                          style: text.titleSmall,
                        ),
                        SmartReTranslator(
                          text:
                              'Wind: ${weather.windSpeed.toStringAsFixed(1)} km/h',
                          style: text.bodySmall,
                        ),
                        Text(
                          DateUtils.isSameDay(weather.updatedAt, DateTime.now())
                              ? TimeOfDay.fromDateTime(
                                  weather.updatedAt,
                                ).format(context)
                              : MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(weather.updatedAt),
                          style: text.bodySmall,
                        ),
                      ],
                      if (status != null)
                        Semantics(
                          liveRegion: true,
                          child: SmartReTranslator(
                            text: status,
                            style: text.bodySmall,
                          ),
                        ),
                    ],
                  ),
                  if (!loading && widget.useDeviceLocation)
                    TextButton(
                      onPressed: _useLocation,
                      child: SmartReTranslator(text: action),
                    ),
                ],
              ),
            )
          else if (status != null && !loading)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: SmartReTranslator(
                text: 'Showing saved weather',
                style: text.bodySmall,
              ),
            ),
          if (loading)
            const LinearProgressIndicator(
              minHeight: 2,
              semanticsLabel: 'Updating weather',
            ),
        ],
      ),
    );
  }
}

class _CachedWeather {
  final String locationName;
  final double temperature;
  final double windSpeed;
  final String condition;
  final DateTime updatedAt;

  const _CachedWeather({
    required this.locationName,
    required this.temperature,
    required this.windSpeed,
    required this.condition,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'locationName': locationName,
    'temperature': temperature,
    'windSpeed': windSpeed,
    'condition': condition,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory _CachedWeather.fromJson(Map<String, dynamic> json) {
    final temperature = (json['temperature'] as num).toDouble();
    final windSpeed = (json['windSpeed'] as num).toDouble();
    if (!temperature.isFinite || !windSpeed.isFinite || windSpeed < 0) {
      throw const FormatException('Invalid saved weather');
    }
    return _CachedWeather(
      locationName: json['locationName']?.toString() ?? 'Current area',
      temperature: temperature,
      windSpeed: windSpeed,
      condition: json['condition']?.toString() ?? 'Weather',
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }
}

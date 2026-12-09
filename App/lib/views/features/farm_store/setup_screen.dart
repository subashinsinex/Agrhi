import 'package:agrhi/views/shared/publishing_terms_dialog.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/features/market_place/marketplace_style.dart';
import 'package:agrhi/services/farm_store_service.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final MapController _mapController = MapController();
  LatLng? _currentPosition;
  LatLng? _selectedPosition;
  bool _isMapReady = false;
  bool _isLoadingLocation = false;
  String _currentAddress = '';
  bool _isLoadingAddress = false;
  int _addressRequest = 0;
  bool _isSavingLocation = false;
  final double _currentZoom = 17.0;
  final double _maxAdjustmentRadius = 100.0;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
      synchronizable: false,
    ),
  );

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _getAddressFromCoordinates(LatLng position) async {
    if (!mounted) return;
    final request = ++_addressRequest;
    setState(() => _isLoadingAddress = true);

    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );

      if (!mounted || request != _addressRequest) return;
      if (placemarks.isNotEmpty) {
        final place = placemarks.first;

        String fullAddress = [
          place.street,
          place.subLocality,
          place.locality,
          place.administrativeArea,
          place.postalCode,
          place.country,
        ].where((element) => element != null && element.isNotEmpty).join(', ');

        setState(() {
          _currentAddress = fullAddress.isNotEmpty
              ? fullAddress
              : 'Address not available';
          _isLoadingAddress = false;
        });
      } else {
        setState(() {
          _currentAddress = 'Address not available';
          _isLoadingAddress = false;
        });
      }
    } catch (e) {
      if (!mounted || request != _addressRequest) return;
      debugPrint('❌ Error getting address (${e.runtimeType})');
      setState(() {
        _currentAddress = 'Address not available';
        _isLoadingAddress = false;
      });
    }
  }

  Future<bool> _handleLocationPermission() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _showSnackBar(
        'Location services are disabled. Please enable them.',
        isError: true,
      );
      return false;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _showSnackBar('Location permission denied', isError: true);
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _showSnackBar(
        'Location permission permanently denied. Enable in settings.',
        isError: true,
      );
      return false;
    }

    return true;
  }

  Future<void> _getCurrentLocation() async {
    if (_isLoadingLocation) return;

    final addressRequest = _addressRequest;
    setState(() => _isLoadingLocation = true);

    final hasPermission = await _handleLocationPermission();
    if (!mounted) return;
    if (!hasPermission) {
      setState(() => _isLoadingLocation = false);
      return;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 15),
      );

      final currentPos = LatLng(position.latitude, position.longitude);

      if (mounted) {
        final selectionUnchanged = addressRequest == _addressRequest;
        setState(() {
          _currentPosition = currentPos;
          if (selectionUnchanged) _selectedPosition = currentPos;
          _isLoadingLocation = false;
        });

        if (_isMapReady && selectionUnchanged) {
          _mapController.move(currentPos, _currentZoom);
        }

        if (!selectionUnchanged) return;

        await _getAddressFromCoordinates(currentPos);
        _showSnackBar('Location acquired successfully', isError: false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingLocation = false);
        _showSnackBar(
          'Failed to get location. Please try again.',
          isError: true,
        );
      }
      debugPrint('Error getting location (${e.runtimeType})');
    }
  }

  double _calculateDistance(LatLng from, LatLng to) {
    const Distance distance = Distance();
    return distance.as(LengthUnit.Meter, from, to);
  }

  void _onMapTap(TapPosition tapPosition, LatLng tappedPoint) {
    if (_currentPosition == null) {
      _showSnackBar('Please get your current location first', isError: true);
      return;
    }

    final distance = _calculateDistance(_currentPosition!, tappedPoint);

    if (distance <= _maxAdjustmentRadius) {
      setState(() => _selectedPosition = tappedPoint);

      _getAddressFromCoordinates(tappedPoint);
    }
  }

  Future<void> _showAcknowledgmentDialog() async {
    final understood = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        backgroundColor: MarketplaceStyle.canvas,
        title: const SmartReTranslator(text: 'Before you share your location'),
        content: const SmartReTranslator(
          text:
              'Nearby buyers can see your selling location. This setting is permanent. Make sure you are at the place where you want to sell.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const SmartReTranslator(text: 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: _primaryButton,
            child: const SmartReTranslator(text: 'I understand'),
          ),
        ],
      ),
    );
    if (mounted && understood == true) await _getCurrentLocation();
  }

  void _showSnackBar(String message, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: SmartReTranslator(
          text: message,
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: isError
            ? AppColors.errorColor
            : AppColors.successColor,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: Duration(seconds: isError ? 4 : 2),
      ),
    );
  }

  List<CircleMarker> _buildCircles() {
    List<CircleMarker> circles = [];

    if (_currentPosition != null) {
      circles.add(
        CircleMarker(
          point: _currentPosition!,
          radius: _maxAdjustmentRadius,
          useRadiusInMeter: true,
          color: AppColors.primaryGreen.withOpacity(0.15),
          borderStrokeWidth: 3,
          borderColor: AppColors.primaryGreen,
        ),
      );
    }

    return circles;
  }

  List<Marker> _buildMarkers() {
    List<Marker> markers = [];

    if (_selectedPosition != null) {
      markers.add(
        Marker(
          point: _selectedPosition!,
          width: 50,
          height: 50,
          alignment: Alignment.topCenter,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 8,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.agriculture,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              Container(
                width: 4,
                height: 10,
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen,
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(2),
                    bottomRight: Radius.circular(2),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return markers;
  }

  void _confirmLocation() {
    final selected = _selectedPosition;
    if (selected == null) {
      _showSnackBar('Please set your location first', isError: true);
      return;
    }
    final original = _currentPosition;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        backgroundColor: MarketplaceStyle.canvas,
        title: const SmartReTranslator(text: 'Confirm selling location?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            const SmartReTranslator(
              text:
                  'Nearby buyers will see this location. It cannot be changed later.',
            ),
            Text(
              '${selected.latitude.toStringAsFixed(6)}, ${selected.longitude.toStringAsFixed(6)}',
            ),
            if (original != null && original != selected)
              SmartReTranslator(
                text:
                    '${_calculateDistance(original, selected).toStringAsFixed(1)} m from your GPS position',
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const SmartReTranslator(text: 'Review'),
          ),
          FilledButton(
            onPressed: () => _saveLocationToBackend(context),
            style: _primaryButton,
            child: const SmartReTranslator(text: 'Confirm'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveLocationToBackend(BuildContext dialogContext) async {
    final position = _selectedPosition;
    if (!mounted ||
        !dialogContext.mounted ||
        _isSavingLocation ||
        position == null) {
      return;
    }
    _isSavingLocation = true;
    Navigator.pop(dialogContext);

    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.primaryGreen),
                  SizedBox(height: 16),
                  SmartReTranslator(text: 'Saving location...'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    navigator.push(progress);
    Map<String, dynamic>? result;
    try {
      result = await SessionCoordinator.instance.run(() async {
        final response = await withPublishingTerms(
          context,
          () => FarmStoreService.addFarmerShopPlace(
            latitude: position.latitude,
            longitude: position.longitude,
          ),
        );
        if (response['success'] == true) {
          await _storage.write(key: 'has_shop_place', value: 'true');
          await _storage.write(
            key: 'shop_place_data',
            value: jsonEncode(response['shopPlace']),
          );
        }
        return response;
      });
    } catch (error) {
      if (mounted) _showSnackBar(AppFailure.from(error).message, isError: true);
    } finally {
      if (navigator.mounted && progress.isActive) {
        navigator.removeRoute(progress);
      }
      _isSavingLocation = false;
    }

    if (!mounted || result == null) return;
    if (result['success'] == true) {
      _showSnackBar('Location confirmed successfully!', isError: false);
      Navigator.pop(context);
    } else {
      final message = result['isOffline'] == true
          ? 'No internet connection. Please try again.'
          : result['needsAuth'] == true
          ? 'Session expired. Please login again.'
          : 'Failed to save location. Please try again.';
      _showSnackBar(message, isError: true);
    }
  }

  static final _primaryButton = FilledButton.styleFrom(
    backgroundColor: AppColors.primaryGreen,
    foregroundColor: Colors.white,
    minimumSize: const Size(0, 48),
  );

  @override
  Widget build(BuildContext context) {
    final current = _currentPosition;
    final selected = _selectedPosition;
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: MarketplaceStyle.canvas,
      appBar: const CustomAppBar(
        title: 'Farm Store setup',
        showOnlineStatus: false,
        foregroundColor: MarketplaceStyle.ink,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
              children: [
                if (current == null)
                  _setupPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        const Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Icon(
                            Icons.add_location_alt_outlined,
                            color: AppColors.primaryGreen,
                            size: 29,
                          ),
                        ),
                        SmartReTranslator(
                          text: 'Set your selling location',
                          style: theme.headlineSmall?.copyWith(
                            color: MarketplaceStyle.ink,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SmartReTranslator(
                          text:
                              'Use your location when you are at the place where buyers can find you.',
                        ),
                        FilledButton(
                          onPressed: _isLoadingLocation
                              ? null
                              : _showAcknowledgmentDialog,
                          style: _primaryButton,
                          child: SmartReTranslator(
                            text: _isLoadingLocation
                                ? 'Finding location…'
                                : 'Use my location',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(2, 0, 2, 10),
                    child: SmartReTranslator(
                      text:
                          'Tap the map to adjust the pin within 100 m of your GPS position.',
                      style: TextStyle(color: MarketplaceStyle.muted),
                    ),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: SizedBox(
                      height: 278,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          FlutterMap(
                            mapController: _mapController,
                            options: MapOptions(
                              initialCenter: current,
                              initialZoom: _currentZoom,
                              minZoom: _currentZoom,
                              maxZoom: _currentZoom,
                              interactionOptions: const InteractionOptions(
                                flags: InteractiveFlag.none,
                              ),
                              onMapReady: () {
                                if (mounted) setState(() => _isMapReady = true);
                              },
                              onTap: _onMapTap,
                            ),
                            children: [
                              TileLayer(
                                urlTemplate:
                                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName: 'app.agrhi.com',
                                maxZoom: 19,
                              ),
                              CircleLayer(circles: _buildCircles()),
                              MarkerLayer(markers: _buildMarkers()),
                            ],
                          ),
                          const PositionedDirectional(
                            end: 5,
                            bottom: 5,
                            child: ColoredBox(
                              color: Colors.white,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                child: Text(
                                  '© OpenStreetMap',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _setupPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        SmartReTranslator(
                          text: 'Selling location',
                          style: theme.titleMedium?.copyWith(
                            color: MarketplaceStyle.ink,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (_isLoadingAddress)
                          const SmartReTranslator(text: 'Finding the address…')
                        else if (_currentAddress.isNotEmpty)
                          Text(_currentAddress)
                        else
                          const SmartReTranslator(text: 'Address unavailable'),
                        if (selected != null)
                          Text(
                            '${selected.latitude.toStringAsFixed(6)}, ${selected.longitude.toStringAsFixed(6)}',
                            style: theme.bodySmall?.copyWith(
                              color: MarketplaceStyle.muted,
                            ),
                          ),
                        FilledButton(
                          onPressed: _isLoadingLocation || _isSavingLocation
                              ? null
                              : _confirmLocation,
                          style: _primaryButton,
                          child: const SmartReTranslator(
                            text: 'Confirm location',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        OutlinedButton(
                          onPressed: _isLoadingLocation || _isSavingLocation
                              ? null
                              : _getCurrentLocation,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                          ),
                          child: const SmartReTranslator(
                            text: 'Refresh location',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 3),
                  child: SmartReTranslator(
                    text:
                        'Your selling location is visible to nearby users and cannot be changed later. Set it carefully. AGRHI is not responsible for consequences of sharing your location.',
                    style: TextStyle(color: MarketplaceStyle.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _setupPanel({required Widget child}) => Material(
    color: Colors.white,
    shape: MarketplaceStyle.panelShape,
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );
}

import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/services/account_cache.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:agrhi/services/market_place_services.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/features/market_place/marketplace_style.dart';
import 'package:agrhi/views/shared/screen_state_notice.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/shared/report_content_dialog.dart';
import 'package:agrhi/views/shared/user_safety_actions.dart';
import 'package:agrhi/services/user_safety_service.dart';
import 'package:agrhi/core/utils/storage_helper.dart';

class ProductDetailsScreen extends StatefulWidget {
  final String productId;
  final String productType;
  final Future<Map<String, dynamic>?> Function({
    required String productId,
    required String productType,
  })
  loadDetails;

  const ProductDetailsScreen({
    super.key,
    required this.productId,
    required this.productType,
    this.loadDetails = MarketplaceService.getProductDetails,
  });

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  final _accountGeneration = SessionCoordinator.instance.generation;
  final _safety = UserSafetyService.instance;
  String? _viewerId;
  bool _checkingContact = false;
  Map<String, dynamic>? _product;
  bool _isLoading = false;
  bool _locating = false;
  AppFailure? _loadError;
  bool _isLoadingAddress = false;
  Position? _currentPosition;
  double? _distanceToShop;
  String? _formattedAddress;

  static const String _locationCacheKey = AccountCache.productLocation;
  static const String _addressCachePrefix = AccountCache.geocodePrefix;

  @override
  void initState() {
    super.initState();
    _safety.changes.addListener(_onVisibilityChanged);
    _loadCachedDataThenFetch();
  }

  @override
  void dispose() {
    _safety.changes.removeListener(_onVisibilityChanged);
    super.dispose();
  }

  void _onVisibilityChanged() {
    if (!mounted) return;
    setState(() {
      _product = null;
      _formattedAddress = null;
      _distanceToShop = null;
      _isLoadingAddress = false;
      _isLoading = false;
    });
    _loadProductDetails();
  }

  Future<void> _loadCachedDataThenFetch() async {
    _viewerId = await StorageHelper().getUserId();
    await _loadCachedLocation();
    if (!mounted) return;
    await _loadProductDetails();
    if (mounted) _updateLocationInBackground();
  }

  Future<void> _loadCachedLocation() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final locationJson = prefs.getString(_locationCacheKey);

      if (locationJson != null) {
        final data = jsonDecode(locationJson) as Map<String, dynamic>;
        final cachedTime = DateTime.parse(data['timestamp']);
        final age = DateTime.now().difference(cachedTime);

        if (age.inHours < 1 && mounted) {
          setState(() {
            _currentPosition = Position(
              latitude: data['latitude'],
              longitude: data['longitude'],
              timestamp: cachedTime,
              accuracy: 0,
              altitude: 0,
              heading: 0,
              speed: 0,
              speedAccuracy: 0,
              altitudeAccuracy: 0,
              headingAccuracy: 0,
            );
          });
        }
      }
    } catch (e) {
      debugPrint('❌ Error loading cached location: $e');
    }
  }

  Future<void> _cacheLocation(Position position) async {
    try {
      final locationData = {
        'latitude': position.latitude,
        'longitude': position.longitude,
        'timestamp': DateTime.now().toIso8601String(),
      };
      await AccountCache.write(_accountGeneration, {
        _locationCacheKey: jsonEncode(locationData),
      });
    } catch (e) {
      debugPrint('❌ Error caching location: $e');
    }
  }

  Future<void> _updateLocationInBackground() async {
    if (!mounted || _locating) return;
    _locating = true;
    try {
      Position? position = await Geolocator.getLastKnownPosition();

      if (!mounted) return;
      if (position != null && _currentPosition == null) {
        setState(() {
          _currentPosition = position;
        });
        await _cacheLocation(position);
        _calculateDistance();
      }

      if (!mounted) return;
      final accuratePosition = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        timeLimit: const Duration(seconds: 5),
      );

      if (!mounted) return;
      setState(() {
        _currentPosition = accuratePosition;
      });
      await _cacheLocation(accuratePosition);
      _calculateDistance();
    } catch (e) {
      debugPrint('⚠️ Background location update failed: $e');
    } finally {
      _locating = false;
    }
  }

  void _calculateDistance() {
    if (!mounted || _currentPosition == null || _product == null) return;

    final shopLat = double.tryParse(_product!['shop_latitude'].toString());
    final shopLng = double.tryParse(_product!['shop_longitude'].toString());

    if (shopLat != null &&
        shopLng != null &&
        shopLat.isFinite &&
        shopLng.isFinite) {
      final distance = Geolocator.distanceBetween(
        _currentPosition!.latitude,
        _currentPosition!.longitude,
        shopLat,
        shopLng,
      );

      setState(() {
        _distanceToShop = distance / 1000;
      });
    }
  }

  Future<void> _getAddressFromCoordinates(
    double latitude,
    double longitude,
  ) async {
    final revision = _safety.changes.value;
    bool current() =>
        mounted &&
        _safety.isCurrent(_accountGeneration) &&
        revision == _safety.changes.value;
    final cacheKey =
        '$_addressCachePrefix${latitude.toStringAsFixed(4)}_${longitude.toStringAsFixed(4)}';

    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedAddress = prefs.getString(cacheKey);

      if (cachedAddress != null) {
        final data = jsonDecode(cachedAddress) as Map<String, dynamic>;
        final cachedTime = DateTime.parse(data['timestamp']);
        final age = DateTime.now().difference(cachedTime);

        if (age.inDays < 7 && current()) {
          setState(() {
            _formattedAddress = data['address'];
          });
          return;
        }
      }
    } catch (e) {
      debugPrint('⚠️ Error loading cached address: $e');
    }

    if (!current()) return;
    setState(() => _isLoadingAddress = true);

    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(
        latitude,
        longitude,
      );

      if (!current()) return;
      if (placemarks.isNotEmpty) {
        Placemark place = placemarks.first;
        List<String> addressParts = [];

        if (place.street != null && place.street!.isNotEmpty) {
          addressParts.add(place.street!);
        }
        if (place.subLocality != null && place.subLocality!.isNotEmpty) {
          addressParts.add(place.subLocality!);
        }
        if (place.locality != null && place.locality!.isNotEmpty) {
          addressParts.add(place.locality!);
        }
        if (place.subAdministrativeArea != null &&
            place.subAdministrativeArea!.isNotEmpty) {
          addressParts.add(place.subAdministrativeArea!);
        }
        if (place.administrativeArea != null &&
            place.administrativeArea!.isNotEmpty) {
          addressParts.add(place.administrativeArea!);
        }
        if (place.postalCode != null && place.postalCode!.isNotEmpty) {
          addressParts.add(place.postalCode!);
        }

        final formattedAddress = addressParts.join(', ');

        setState(() {
          _formattedAddress = formattedAddress;
        });

        try {
          final addressData = {
            'address': formattedAddress,
            'timestamp': DateTime.now().toIso8601String(),
          };
          await AccountCache.write(_accountGeneration, {
            cacheKey: jsonEncode(addressData),
          });
        } catch (e) {
          debugPrint('⚠️ Error caching address: $e');
        }
      }
    } catch (e) {
      debugPrint('❌ Error getting address: $e');
      if (current()) {
        setState(() => _formattedAddress = 'Address not available');
      }
    } finally {
      if (current()) setState(() => _isLoadingAddress = false);
    }
  }

  Future<void> _loadProductDetails() async {
    if (!mounted || !_safety.isCurrent(_accountGeneration) || _isLoading) {
      return;
    }
    final revision = _safety.changes.value;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final product = await widget.loadDetails(
        productId: widget.productId,
        productType: widget.productType,
      );
      if (!mounted ||
          !_safety.isCurrent(_accountGeneration) ||
          revision != _safety.changes.value) {
        return;
      }
      if (product == null) {
        setState(() => _product = null);
        return;
      }
      setState(() => _product = product);
      _calculateDistance();

      final lat = double.tryParse(product['shop_latitude'].toString());
      final lng = double.tryParse(product['shop_longitude'].toString());
      final sellerAddress = product['seller_address']?.toString().trim() ?? '';
      if (lat != null &&
          lng != null &&
          lat.isFinite &&
          lng.isFinite &&
          (widget.productType == 'farm' || sellerAddress.isEmpty)) {
        await _getAddressFromCoordinates(lat, lng);
      }
    } catch (error) {
      if (mounted && revision == _safety.changes.value) {
        setState(() => _loadError = AppFailure.from(error));
      }
    } finally {
      if (mounted && revision == _safety.changes.value) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showSnackBar(String message, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: SmartReTranslator(
          text: message,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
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

  Future<Map<String, dynamic>?> _currentContact() async {
    if (_checkingContact || !_safety.isCurrent(_accountGeneration)) return null;
    final revision = _safety.changes.value;
    setState(() => _checkingContact = true);
    try {
      final product = await widget.loadDetails(
        productId: widget.productId,
        productType: widget.productType,
      );
      if (!mounted ||
          !_safety.isCurrent(_accountGeneration) ||
          revision != _safety.changes.value) {
        return null;
      }
      if (product == null) {
        setState(() => _product = null);
        _showSnackBar('Seller contact unavailable', isError: true);
      }
      return product;
    } catch (_) {
      if (mounted) {
        _showSnackBar(
          'Could not verify seller contact. Please try again.',
          isError: true,
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _checkingContact = false);
    }
  }

  Future<void> _makePhoneCall() async {
    final revision = _safety.changes.value;
    final product = await _currentContact();
    final phoneNumber = _safeText(product?['seller_phone']);
    if (phoneNumber.isEmpty) {
      if (product != null && mounted) {
        _showSnackBar('Seller contact unavailable', isError: true);
      }
      return;
    }
    final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
    if (await canLaunchUrl(launchUri)) {
      if (mounted &&
          _safety.isCurrent(_accountGeneration) &&
          revision == _safety.changes.value) {
        await launchUrl(launchUri);
      }
    } else if (mounted) {
      _showSnackBar('Could not launch phone dialer', isError: true);
    }
  }

  Future<void> _openMaps() async {
    final revision = _safety.changes.value;
    final product = await _currentContact();
    if (product == null) return;
    final lat = double.tryParse(product['shop_latitude'].toString());
    final lng = double.tryParse(product['shop_longitude'].toString());

    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
      _showSnackBar('Location not available', isError: true);
      return;
    }

    final googleMapsUri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$lat,$lng',
    );

    try {
      if (await canLaunchUrl(googleMapsUri)) {
        if (mounted &&
            _safety.isCurrent(_accountGeneration) &&
            revision == _safety.changes.value) {
          await launchUrl(googleMapsUri, mode: LaunchMode.externalApplication);
        }
      } else if (mounted) {
        _showSnackBar('Could not open maps', isError: true);
      }
    } catch (e) {
      debugPrint('❌ Error opening maps: $e');
      if (mounted) _showSnackBar('Error opening maps', isError: true);
    }
  }

  String _safeText(dynamic value, {String fallback = ''}) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    final sellerId = product?['seller_user_id'];
    final sameAccount = _safety.isCurrent(_accountGeneration);
    final sourceType = widget.productType == 'farm'
        ? 'farm_product'
        : 'retail_product';
    return Scaffold(
      backgroundColor: MarketplaceStyle.canvas,
      appBar: CustomAppBar(
        title: 'Product details',
        showOnlineStatus: false,
        foregroundColor: MarketplaceStyle.ink,
        actions: product == null || !sameAccount
            ? null
            : [
                if (_viewerId != null &&
                    sellerId is String &&
                    sellerId != _viewerId)
                  PopupMenuTheme(
                    data: const PopupMenuThemeData(
                      color: Colors.white,
                      surfaceTintColor: Colors.transparent,
                    ),
                    child: UserSafetyActions(
                      userId: sellerId,
                      sourceType: sourceType,
                      sourceId: widget.productId,
                    ),
                  ),
                IconButton(
                  tooltip: 'Report product',
                  icon: const Icon(Icons.flag_outlined),
                  onPressed: () => showReportContentDialog(
                    context,
                    contentType: sourceType,
                    contentId: widget.productId,
                  ),
                ),
              ],
      ),
      body: SafeArea(
        top: false,
        child: !sameAccount
            ? const Center(
                child: SmartReTranslator(
                  text: 'Sign in again to see product details.',
                ),
              )
            : product == null && _isLoading
            ? const Center(
                child: CircularProgressIndicator(
                  color: AppColors.primaryGreen,
                  semanticsLabel: 'Loading product',
                ),
              )
            : _loadError != null
            ? Center(
                child: LoadErrorNotice(
                  message: identical(_loadError, AppFailure.offline)
                      ? 'You are offline. Check your connection and try again.'
                      : _loadError!.message,
                  onRetry: _loadProductDetails,
                ),
              )
            : product == null
            ? ScreenStateNotice(
                icon: Icons.inventory_2_outlined,
                title: 'Product unavailable',
                message: 'This listing may have been removed.',
                actionLabel: 'Go back',
                onAction: () => Navigator.maybePop(context),
              )
            : _listing(context, product),
      ),
    );
  }

  Widget _listing(BuildContext context, Map<String, dynamic> product) {
    final read = MarketplaceStyle.text;
    final theme = Theme.of(context).textTheme;
    final name = read(product['product_name'], fallback: 'Unknown product');
    final price = read(product['price_per_unit']);
    final unit = read(product['unit']);
    final stock = read(product['quantity_available']);
    final variety = read(product['variety']);
    final description = read(product['description']);
    final farm = widget.productType == 'farm';
    final available = MarketplaceService.isProductAvailable(product);
    final image = read(product['image_url']);
    final hasPhoto = image.isNotEmpty && image != 'no-image';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 22),
          children: [
            Material(
              color: Colors.white,
              shape: MarketplaceStyle.panelShape,
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasPhoto)
                    SizedBox(
                      height: 228,
                      child: MarketplacePhoto(
                        path: image,
                        fit: BoxFit.contain,
                        fallbackIcon: farm
                            ? Icons.agriculture_outlined
                            : Icons.storefront_outlined,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          children: [
                            SmartReTranslator(
                              text: farm ? 'Farm product' : 'Retail product',
                              style: theme.labelLarge?.copyWith(
                                color: AppColors.primaryGreen,
                              ),
                            ),
                            SmartReTranslator(
                              text: available ? 'In stock' : 'Out of stock',
                              style: theme.labelLarge?.copyWith(
                                color: available
                                    ? MarketplaceStyle.muted
                                    : const Color(0xFF984620),
                              ),
                            ),
                          ],
                        ),
                        Semantics(
                          header: true,
                          child: SmartReTranslator(
                            text: name,
                            style: theme.headlineSmall?.copyWith(
                              color: MarketplaceStyle.ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (variety.isNotEmpty)
                          Text(variety, style: theme.bodyMedium),
                        const Divider(
                          height: 1,
                          color: MarketplaceStyle.border,
                        ),
                        Wrap(
                          spacing: 24,
                          runSpacing: 8,
                          children: [
                            _listingMetric(
                              context,
                              'Price',
                              price.isEmpty
                                  ? 'Unavailable'
                                  : '₹$price${unit.isEmpty ? '' : ' / $unit'}',
                            ),
                            if (stock.isNotEmpty)
                              _listingMetric(
                                context,
                                'Available stock',
                                unit.isEmpty ? stock : '$stock $unit',
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (description.isNotEmpty) ...[
              const SizedBox(height: 10),
              _section(context, 'Description', [
                SmartReTranslator(text: description),
              ]),
            ],
            const SizedBox(height: 10),
            _sellerSection(context, product),
            const SizedBox(height: 10),
            _locationSection(context, product),
          ],
        ),
      ),
    );
  }

  Widget _listingMetric(BuildContext context, String label, String value) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        SmartReTranslator(
          text: label,
          style: theme.bodySmall?.copyWith(color: MarketplaceStyle.muted),
        ),
        Text(
          value,
          style: theme.titleMedium?.copyWith(
            color: AppColors.primaryGreen,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _sellerSection(BuildContext context, Map<String, dynamic> product) {
    final read = MarketplaceStyle.text;
    final phone = read(product['seller_phone']);
    final name = read(product['seller_name'], fallback: 'Unknown seller');
    final category = read(product['category']);
    return _section(context, 'Seller', [
      Row(
        spacing: 10,
        children: [
          ClipOval(
            child: SizedBox.square(
              dimension: 43,
              child: MarketplacePhoto(
                path: product['seller_pic'],
                fallbackIcon: Icons.person_outline_rounded,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(name, style: Theme.of(context).textTheme.titleSmall),
                if (category.isNotEmpty && widget.productType == 'retail')
                  SmartReTranslator(text: category),
                if (phone.isNotEmpty) Text(phone),
              ],
            ),
          ),
        ],
      ),
      if (phone.isNotEmpty)
        FilledButton(
          onPressed: _checkingContact ? null : _makePhoneCall,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            backgroundColor: AppColors.primaryGreen,
            foregroundColor: Colors.white,
          ),
          child: const SmartReTranslator(
            text: 'Call seller',
            textAlign: TextAlign.center,
          ),
        ),
    ]);
  }

  Widget _locationSection(BuildContext context, Map<String, dynamic> product) {
    final address = MarketplaceStyle.text(product['seller_address']);
    final displayAddress = widget.productType == 'retail' && address.isNotEmpty
        ? address
        : _formattedAddress;
    final lat = double.tryParse(product['shop_latitude'].toString());
    final lng = double.tryParse(product['shop_longitude'].toString());
    final hasCoordinates =
        lat != null && lng != null && lat.isFinite && lng.isFinite;
    return _section(context, 'Location', [
      if (_distanceToShop case final distance?)
        if (distance.isFinite)
          Text(
            MarketplaceService.formatDistance(distance),
            style: const TextStyle(
              color: AppColors.primaryGreen,
              fontWeight: FontWeight.w700,
            ),
          ),
      if (_isLoadingAddress)
        const SmartReTranslator(
          text: 'Finding the address…',
          style: TextStyle(color: MarketplaceStyle.muted),
        )
      else if (displayAddress != null && displayAddress.trim().isNotEmpty)
        Text(displayAddress)
      else if (hasCoordinates)
        Text('${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}')
      else
        const SmartReTranslator(text: 'Location unavailable'),
      if (hasCoordinates)
        OutlinedButton(
          onPressed: _checkingContact ? null : _openMaps,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const SmartReTranslator(
            text: 'Open in Maps',
            textAlign: TextAlign.center,
          ),
        ),
    ]);
  }

  Widget _section(BuildContext context, String title, List<Widget> children) {
    return Material(
      color: Colors.white,
      shape: MarketplaceStyle.panelShape,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 9,
          children: [
            Semantics(
              header: true,
              child: SmartReTranslator(
                text: title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: MarketplaceStyle.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

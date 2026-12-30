import 'package:agrhi/views/shared/screen_state_notice.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/services/account_cache.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/user_safety_service.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:provider/provider.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/services/market_place_services.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/features/market_place/marketplace_product_card.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/features/market_place/marketplace_style.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/features/market_place/product_details_screen.dart';

class MarketplaceScreen extends StatefulWidget {
  const MarketplaceScreen({
    super.key,
    this.loadProducts = MarketplaceService.getMarketplaceProducts,
    this.locate,
  });

  final Future<Map<String, dynamic>> Function({
    required double latitude,
    required double longitude,
    String? search,
    double? maxDistance,
    String? productType,
  })
  loadProducts;
  final Future<Position?> Function()? locate;

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> {
  final _accountGeneration = SessionCoordinator.instance.generation;
  final _safety = UserSafetyService.instance;
  List<Map<String, dynamic>> _products = [];
  bool _isLoading = false;
  bool _locating = false;
  bool _showingSavedProducts = false;
  int _productsRequest = 0;
  int? _activeProductsRequest;
  String? _loadError;
  String? _locationIssue;

  String _searchQuery = '';
  String _selectedProductType = 'all';
  double _maxDistance = 10;

  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  Position? _currentPosition;

  static const String _locationCacheKey = AccountCache.marketplaceLocation;
  static const String _productsCacheKey = AccountCache.marketplaceProducts;
  static const String _lastSyncKey = AccountCache.marketplaceLastSync;

  @override
  void initState() {
    super.initState();
    _safety.changes.addListener(_onVisibilityChanged);
    _loadCachedDataThenSync();
  }

  @override
  void dispose() {
    _safety.changes.removeListener(_onVisibilityChanged);
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onVisibilityChanged() {
    if (!mounted) return;
    setState(() {
      _productsRequest++;
      _activeProductsRequest = null;
      _products = [];
      _showingSavedProducts = false;
    });
    _loadMarketplaceProducts();
  }

  Future<void> _loadCachedDataThenSync() async {
    setState(() => _isLoading = true);

    await _loadCachedLocation();
    if (mounted && context.read<ConnectivityController?>()?.isOnline == false) {
      await _loadCachedProducts(_productsRequest);
    }
    if (mounted) await _refreshLocationAndProducts();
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
              latitude: (data['latitude'] as num).toDouble(),
              longitude: (data['longitude'] as num).toDouble(),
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

  Future<void> _loadCachedProducts(int request) async {
    final revision = _safety.changes.value;
    try {
      final owner = await StorageHelper().getUserId();
      final prefs = await SharedPreferences.getInstance();
      final productsJson = prefs.getString(_productsCacheKey);

      if (productsJson != null) {
        final data = jsonDecode(productsJson) as Map<String, dynamic>;
        final cachedTime = DateTime.parse(data['timestamp']);
        final age = DateTime.now().difference(cachedTime);

        final position = _currentPosition;
        if (age.inMinutes < 30 &&
            mounted &&
            request == _productsRequest &&
            _safety.isCurrent(_accountGeneration) &&
            _safety.changes.value == revision &&
            owner != null &&
            data['owner'] == owner &&
            position != null &&
            data['latitude'] == position.latitude &&
            data['longitude'] == position.longitude) {
          setState(() {
            _products = List<Map<String, dynamic>>.from(
              data['products'] ?? [],
            ).where((product) => product['seller_user_id'] is String).toList();
            _showingSavedProducts = _products.isNotEmpty;
          });
        }
      }
    } catch (e) {
      debugPrint('❌ Error loading cached products: $e');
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

  Future<void> _cacheProducts(
    List<Map<String, dynamic>> products,
    Position position,
    int revision,
  ) async {
    try {
      final owner = await StorageHelper().getUserId();
      if (owner == null) return;
      final productsData = {
        'owner': owner,
        'products': [
          for (final product in products)
            if (product['seller_user_id'] is String)
              Map<String, dynamic>.of(product)..remove('seller_phone'),
        ],
        'latitude': position.latitude,
        'longitude': position.longitude,
        'timestamp': DateTime.now().toIso8601String(),
      };
      await AccountCache.write(
        _accountGeneration,
        {
          _productsCacheKey: jsonEncode(productsData),
          _lastSyncKey: DateTime.now().toIso8601String(),
        },
        isCurrent: () =>
            _safety.isCurrent(_accountGeneration) &&
            revision == _safety.changes.value &&
            _currentPosition?.latitude == position.latitude &&
            _currentPosition?.longitude == position.longitude,
      );
    } catch (e) {
      debugPrint('❌ Error caching products: $e');
    }
  }

  Future<void> _refreshLocationAndProducts() async {
    if (!mounted || _locating) return;
    setState(() {
      _locating = _isLoading = true;
      _locationIssue = null;
    });
    String? issue;
    try {
      final locate = widget.locate ?? _getCurrentLocation;
      final position = await locate();
      if (!mounted) return;
      if (position != null) {
        final previous = _currentPosition;
        setState(() {
          if (_showingSavedProducts &&
              (previous?.latitude != position.latitude ||
                  previous?.longitude != position.longitude)) {
            _products = [];
            _showingSavedProducts = false;
          }
          _currentPosition = position;
        });
        await _cacheLocation(position);
      } else {
        issue =
            'Turn on location and allow AGRHI to use it in your phone settings, then try again.';
      }
    } catch (error) {
      issue =
          'Could not find your location. Move to an open area or check that GPS is on, then try again.';
      debugPrint('Marketplace location unavailable: ${error.runtimeType}');
    } finally {
      if (mounted) {
        setState(() {
          _locating = false;
          _locationIssue = issue;
          if (_currentPosition == null) _isLoading = false;
        });
      }
    }
    if (!mounted || _currentPosition == null) return;
    _searchDebounce?.cancel();
    await _loadMarketplaceProducts();
  }

  Future<Position?> _getCurrentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled() || !mounted) return null;
    var permission = await Geolocator.checkPermission();
    if (!mounted) return null;
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (!mounted ||
        permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }

    final fallback =
        _currentPosition ?? await Geolocator.getLastKnownPosition();
    if (!mounted) return null;
    try {
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        // A first fix can be slow, and there is nothing to show without one.
        timeLimit: Duration(seconds: fallback == null ? 15 : 5),
      );
    } catch (_) {
      if (fallback == null) rethrow;
      return fallback;
    }
  }

  Future<void> _loadMarketplaceProducts() async {
    final position = _currentPosition;
    if (!mounted ||
        !_safety.isCurrent(_accountGeneration) ||
        _locating ||
        position == null ||
        _activeProductsRequest == _productsRequest) {
      return;
    }

    final request = ++_productsRequest;
    final revision = _safety.changes.value;
    _activeProductsRequest = request;
    final search = _searchQuery;
    final distance = _maxDistance;
    final type = _selectedProductType;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final result = await widget.loadProducts(
        latitude: position.latitude,
        longitude: position.longitude,
        search: search.isEmpty ? null : search,
        maxDistance: distance,
        productType: type,
      );
      if (!mounted ||
          !_safety.isCurrent(_accountGeneration) ||
          request != _productsRequest) {
        return;
      }
      if (result['success'] != true) {
        if (result['isOffline'] == true &&
            search.isEmpty &&
            type == 'all' &&
            distance == 10) {
          await _loadCachedProducts(request);
          if (!mounted || request != _productsRequest) return;
        }
        setState(
          () => _loadError = result['isOffline'] == true
              ? 'You are offline. Check your connection and try again.'
              : 'Could not load products. Please try again.',
        );
        return;
      }
      final products = List<Map<String, dynamic>>.from(
        result['products'] ?? [],
      );
      setState(() {
        _products = products;
        _showingSavedProducts = false;
      });
      if (search.isEmpty && type == 'all' && distance == 10) {
        unawaited(_cacheProducts(products, position, revision));
      }
    } catch (error) {
      if (!mounted || request != _productsRequest) return;
      setState(() => _loadError = AppFailure.from(error).message);
    } finally {
      if (mounted && request == _productsRequest) {
        setState(() {
          _activeProductsRequest = null;
          _isLoading = false;
        });
      }
    }
  }

  void _changeFilters(VoidCallback update, {bool debounce = false}) {
    _searchDebounce?.cancel();
    ++_productsRequest;
    setState(() {
      update();
      _loadError = null;
      _isLoading = _locating || _currentPosition != null;
    });
    if (debounce) {
      _searchDebounce = Timer(
        const Duration(milliseconds: 450),
        _loadMarketplaceProducts,
      );
    } else {
      _loadMarketplaceProducts();
    }
  }

  void _onSearchChanged(String value) {
    _changeFilters(() => _searchQuery = value.trim(), debounce: true);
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _makePhoneCall(Map<String, dynamic> listing) async {
    if (!_safety.isCurrent(_accountGeneration)) return;
    final revision = _safety.changes.value;
    try {
      final product = await MarketplaceService.getProductDetails(
        productId: listing['product_id'].toString(),
        productType: listing['product_type']?.toString() ?? 'farm',
      );
      if (!mounted ||
          !_safety.isCurrent(_accountGeneration) ||
          revision != _safety.changes.value) {
        return;
      }
      final phone = product?['seller_phone']?.toString() ?? '';
      if (phone.isEmpty) {
        _showSnackBar('Seller contact unavailable', isError: true);
        return;
      }
      final launchUri = Uri(scheme: 'tel', path: phone);
      if (!await launchUrl(launchUri) && mounted) {
        _showSnackBar('Could not launch phone dialer', isError: true);
      }
    } catch (e) {
      debugPrint('❌ Error launching dialer: $e');
      if (mounted) {
        _showSnackBar('Could not launch phone dialer', isError: true);
      }
    }
  }

  void _resetFilters() {
    _changeFilters(() {
      _searchController.clear();
      _searchQuery = '';
      _selectedProductType = 'all';
      _maxDistance = 10;
    });
  }

  Future<void> _showFilterBottomSheet() async {
    FocusScope.of(context).unfocus();
    var distance = _maxDistance;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: MarketplaceStyle.canvas,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                SmartReTranslator(
                  text: 'Search radius',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: MarketplaceStyle.ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${distance.round()} km',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Slider(
                  value: distance,
                  min: 5,
                  max: 100,
                  divisions: 19,
                  activeColor: AppColors.primaryGreen,
                  semanticFormatterCallback: (value) => '${value.round()} km',
                  onChanged: (value) => update(() => distance = value),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final km in [5.0, 10.0, 25.0, 50.0, 100.0])
                      ChoiceChip(
                        label: Text('${km.round()} km'),
                        selected: distance == km,
                        onSelected: (_) => update(() => distance = km),
                      ),
                  ],
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                  ),
                  child: const SmartReTranslator(text: 'Apply distance'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const SmartReTranslator(text: 'Reset all filters'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || !_safety.isCurrent(_accountGeneration) || applied == null) {
      return;
    }
    if (!applied) {
      _resetFilters();
    } else if (distance != _maxDistance) {
      _changeFilters(() => _maxDistance = distance);
    }
  }

  int _gridCount(BuildContext context, double width) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
    final cardWidth = largeText ? 250.0 : 162.0;
    return ((width - 28 + 10) / (cardWidth + 10)).floor().clamp(1, 4);
  }

  @override
  Widget build(BuildContext context) {
    final sameAccount = _safety.isCurrent(_accountGeneration);
    return Scaffold(
      backgroundColor: MarketplaceStyle.canvas,
      appBar: const CustomAppBar(
        title: 'Marketplace',
        showOnlineStatus: true,
        foregroundColor: MarketplaceStyle.ink,
      ),
      body: SafeArea(
        top: false,
        child: !sameAccount
            ? const Center(
                child: SmartReTranslator(
                  text: 'Sign in again to browse Marketplace.',
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: LayoutBuilder(
                    builder: (context, space) => RefreshIndicator(
                      color: AppColors.primaryGreen,
                      onRefresh: _currentPosition == null
                          ? _refreshLocationAndProducts
                          : _loadMarketplaceProducts,
                      child: CustomScrollView(
                        key: const PageStorageKey<String>(
                          'marketplace-results',
                        ),
                        physics: const AlwaysScrollableScrollPhysics(),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          SliverToBoxAdapter(child: _browseControls()),
                          if (_isLoading)
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 14),
                                child: LinearProgressIndicator(
                                  minHeight: 3,
                                  semanticsLabel: 'Loading listings',
                                ),
                              ),
                            ),
                          if (_loadError case final error?)
                            SliverToBoxAdapter(
                              child: LoadErrorNotice(
                                message: _products.isEmpty
                                    ? error
                                    : '$error Showing previous listings.',
                                onRetry: _loadMarketplaceProducts,
                              ),
                            )
                          else if (_showingSavedProducts)
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                                child: SmartReTranslator(
                                  text: 'Showing saved listings.',
                                ),
                              ),
                            ),
                          if (_products.isEmpty &&
                              !_isLoading &&
                              _loadError == null)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: _currentPosition == null
                                  ? ScreenStateNotice(
                                      icon: Icons.location_on_outlined,
                                      title: 'Find listings near you',
                                      message:
                                          _locationIssue ??
                                          'Use your location to see nearby farm and retail products.',
                                      actionLabel: 'Use location',
                                      onAction: _refreshLocationAndProducts,
                                    )
                                  : ScreenStateNotice(
                                      icon: Icons.shopping_bag_outlined,
                                      title: 'No products found',
                                      message:
                                          'Try a different search or a wider distance.',
                                      actionLabel: 'Reset filters',
                                      onAction: _resetFilters,
                                    ),
                            ),
                          if (_products.isNotEmpty) ...[
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  9,
                                  14,
                                  8,
                                ),
                                child: SmartReTranslator(
                                  text:
                                      '${_products.length} ${_products.length == 1 ? 'listing' : 'listings'}',
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(
                                        color: MarketplaceStyle.ink,
                                        fontWeight: FontWeight.w800,
                                      ),
                                ),
                              ),
                            ),
                            _buildListings(context, space.maxWidth),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildListings(BuildContext context, double width) {
    final columns = _gridCount(context, width);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
      sliver: SliverList.builder(
        itemCount: (_products.length + columns - 1) ~/ columns,
        itemBuilder: (context, row) {
          final first = row * columns;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                for (var index = first; index < first + columns; index++)
                  Expanded(
                    child: index < _products.length
                        ? _listingCard(context, _products[index])
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _listingCard(BuildContext context, Map<String, dynamic> product) {
    final productId = MarketplaceStyle.text(product['product_id']);
    final type = MarketplaceStyle.text(
      product['product_type'],
      fallback: 'farm',
    );
    return MarketplaceProductCard(
      key: ValueKey('$type:$productId'),
      product: product,
      onTap: () {
        if (!_safety.isCurrent(_accountGeneration) || productId.isEmpty) return;
        FocusScope.of(context).unfocus();
        Navigator.push(
          context,
          smoothPageRoute(
            ProductDetailsScreen(productId: productId, productType: type),
          ),
        );
      },
      onCallTap: MarketplaceStyle.text(product['seller_phone']).isEmpty
          ? null
          : () => _makePhoneCall(product),
    );
  }

  Widget _browseControls() {
    final text = Theme.of(context).textTheme;
    final editingSearch = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) {
                    if (_searchDebounce?.isActive != true) return;
                    _searchDebounce?.cancel();
                    _loadMarketplaceProducts();
                  },
                  decoration: InputDecoration(
                    hint: const SmartReTranslator(
                      text: 'Search products',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: AppColors.primaryGreen,
                    ),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchController.clear();
                              _changeFilters(() => _searchQuery = '');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                      borderSide: const BorderSide(
                        color: MarketplaceStyle.border,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Filter products',
                onPressed: _showFilterBottomSheet,
                style: IconButton.styleFrom(
                  backgroundColor: MarketplaceStyle.tint,
                  foregroundColor: MarketplaceStyle.ink,
                  minimumSize: const Size.square(48),
                ),
                icon: const Icon(Icons.tune_rounded),
              ),
            ],
          ),
          if (!editingSearch)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final entry in const [
                    ('all', 'All'),
                    ('farm', 'Farm'),
                    ('retail', 'Retail'),
                  ])
                    ChoiceChip(
                      selected: _selectedProductType == entry.$1,
                      selectedColor: AppColors.primaryGreen,
                      backgroundColor: Colors.white,
                      labelStyle: TextStyle(
                        color: _selectedProductType == entry.$1
                            ? Colors.white
                            : MarketplaceStyle.ink,
                      ),
                      checkmarkColor: Colors.white,
                      side: const BorderSide(color: MarketplaceStyle.border),
                      onSelected: (selected) {
                        if (selected && _selectedProductType != entry.$1) {
                          _changeFilters(() => _selectedProductType = entry.$1);
                        }
                      },
                      label: SmartReTranslator(text: entry.$2),
                    ),
                  ActionChip(
                    onPressed: _showFilterBottomSheet,
                    avatar: const Icon(
                      Icons.radar_rounded,
                      size: 16,
                      color: AppColors.primaryGreen,
                    ),
                    side: const BorderSide(color: MarketplaceStyle.border),
                    backgroundColor: MarketplaceStyle.tint,
                    label: Text(
                      '${_maxDistance.round()} km',
                      style: text.labelLarge?.copyWith(
                        color: MarketplaceStyle.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

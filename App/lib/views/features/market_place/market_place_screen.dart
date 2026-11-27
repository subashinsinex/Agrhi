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
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/services/market_place_services.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/features/market_place/marketplace_product_card.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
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
  bool get _isSyncing => _isLoading && _products.isNotEmpty;
  bool _locating = false;
  bool _showingSavedProducts = false;
  int _productsRequest = 0;
  int? _activeProductsRequest;
  String? _loadError;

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
    setState(() => _locating = _isLoading = true);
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
      }
    } catch (error) {
      debugPrint('Marketplace location unavailable: ${error.runtimeType}');
    } finally {
      if (mounted) {
        setState(() {
          _locating = false;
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
        timeLimit: const Duration(seconds: 5),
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
      await launchUrl(launchUri);
    } catch (e) {
      debugPrint('❌ Error launching dialer: $e');
      if (mounted) {
        _showSnackBar('Could not launch phone dialer', isError: true);
      }
    }
  }

  void _showFilterBottomSheet() {
    double tempDistance = _maxDistance;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setBottomState) {
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SmartReTranslator(
                      text: 'Filter Marketplace',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.70),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SmartReTranslator(
                            text: 'Maximum Distance',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Slider(
                            value: tempDistance,
                            min: 5,
                            max: 100,
                            divisions: 19,
                            activeColor: AppColors.primaryGreen,
                            label: '${tempDistance.round()} km',
                            onChanged: (value) {
                              setBottomState(() {
                                tempDistance = value;
                              });
                            },
                          ),
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primaryGreen.withOpacity(0.10),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${tempDistance.round()} km',
                                style: const TextStyle(
                                  color: AppColors.primaryGreen,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              Navigator.pop(context);
                              _changeFilters(() {
                                _maxDistance = 10;
                                _selectedProductType = 'all';
                                _searchController.clear();
                                _searchQuery = '';
                              });
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              side: BorderSide(
                                color: AppColors.primaryGreen.withOpacity(0.3),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: const SmartReTranslator(
                              text: 'Reset',
                              style: TextStyle(
                                color: AppColors.primaryGreen,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              Navigator.pop(context);
                              if (_maxDistance != tempDistance) {
                                _changeFilters(
                                  () => _maxDistance = tempDistance,
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryGreen,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: const SmartReTranslator(
                              text: 'Apply',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  int _gridCount(BuildContext context, double width) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
    final minimumWidth = largeText ? 255.0 : 168.0;
    return ((width - 18) / (minimumWidth + 14)).floor().clamp(1, 4);
  }

  double _imageRatioForProduct(Map<String, dynamic> product, int index) {
    final name = (product['product_name'] ?? '').toString().trim();
    final variety = (product['variety'] ?? '').toString().trim();
    final seller = (product['seller_name'] ?? '').toString().trim();

    final textWeight = name.length + variety.length + seller.length;
    const ratios = [0.72, 0.84, 0.95, 1.08, 1.2, 1.34];

    if (textWeight > 45) return ratios[index % 3];
    if (textWeight > 28) return ratios[(index + 2) % ratios.length];
    return ratios[(index + 4) % ratios.length];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const CustomAppBar(showOnlineStatus: true, title: 'Marketplace'),
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: false,
      body: Column(
        children: [
          _buildTopHeader(),
          if (_products.isNotEmpty &&
              MediaQuery.viewInsetsOf(context).bottom == 0)
            if (_loadError case final error?)
              LoadErrorNotice(
                message: '$error Showing previous listings.',
                onRetry: _loadMarketplaceProducts,
              )
            else if (_showingSavedProducts || _isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: SmartReTranslator(text: 'Showing previous listings.'),
              ),
          Expanded(
            child: _isLoading && _products.isEmpty
                ? _buildLoadingGrid()
                : _products.isEmpty && _loadError != null
                ? Center(
                    child: LoadErrorNotice(
                      message: _loadError!,
                      onRetry: _loadMarketplaceProducts,
                    ),
                  )
                : _products.isEmpty && _currentPosition == null
                ? _buildLocationError()
                : _products.isEmpty
                ? _buildEmptyState()
                : RefreshIndicator(
                    onRefresh: _currentPosition == null
                        ? _refreshLocationAndProducts
                        : _loadMarketplaceProducts,
                    color: AppColors.primaryGreen,
                    backgroundColor: Colors.white,
                    child: Stack(
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final crossAxisCount = _gridCount(
                              context,
                              constraints.maxWidth,
                            );

                            return MasonryGridView.builder(
                              key: const PageStorageKey<String>(
                                'marketplace-results',
                              ),
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                              physics: const AlwaysScrollableScrollPhysics(),
                              gridDelegate:
                                  SliverSimpleGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: crossAxisCount,
                                  ),
                              mainAxisSpacing: 14,
                              crossAxisSpacing: 14,
                              itemCount: _products.length,
                              itemBuilder: (context, index) {
                                final product = _products[index];
                                return MarketplaceProductCard(
                                  product: product,
                                  imageAspectRatio: _imageRatioForProduct(
                                    product,
                                    index,
                                  ),
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      smoothPageRoute(
                                        ProductDetailsScreen(
                                          productId: product['product_id'],
                                          productType:
                                              product['product_type'] ?? 'farm',
                                        ),
                                      ),
                                    );
                                  },
                                  onCallTap: () {
                                    final phone = product['seller_phone'];
                                    if (phone != null) {
                                      _makePhoneCall(product);
                                    } else {
                                      _showSnackBar(
                                        'Phone number not available',
                                        isError: true,
                                      );
                                    }
                                  },
                                );
                              },
                            );
                          },
                        ),
                        if (_isSyncing)
                          const Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: LinearProgressIndicator(
                              color: AppColors.primaryGreen,
                              minHeight: 2,
                              backgroundColor: Colors.transparent,
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopHeader() {
    final editingSearch = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      color: Colors.transparent,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.88),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.search,
                  color: AppColors.textPrimary,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: (_) {
                      setState(() {});
                      _onSearchChanged(_searchController.text);
                    },
                    onSubmitted: (_) {
                      if (_searchDebounce?.isActive == true) {
                        _searchDebounce?.cancel();
                        _loadMarketplaceProducts();
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Search products',
                      hintStyle: TextStyle(
                        color: AppColors.textPrimary.withOpacity(0.55),
                        fontSize: 14,
                      ),
                      border: InputBorder.none,
                    ),
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (_searchController.text.isNotEmpty)
                  IconButton(
                    onPressed: () {
                      _searchController.clear();
                      _changeFilters(() => _searchQuery = '');
                    },
                    tooltip: "Clear search",
                    icon: const Icon(Icons.close, size: 18),
                  ),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: IconButton(
                    onPressed: _showFilterBottomSheet,
                    tooltip: "Filter products",
                    icon: const Icon(
                      Icons.tune_rounded,
                      color: AppColors.primaryGreen,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!editingSearch) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final type in MarketplaceService.getProductTypeOptions())
                    _buildProductTypeChip(type['value']!, type['label']!),
                ],
              ),
            ),
          ],
          if (!editingSearch && _products.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.88),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.primaryGreen.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.shopping_bag_outlined,
                      color: AppColors.primaryGreen,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SmartReTranslator(
                      text: '${_products.length} products found',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Text(
                    '${_maxDistance.round()} km',
                    style: TextStyle(
                      color: AppColors.textPrimary.withOpacity(0.65),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_isSyncing) ...[
                    const SizedBox(width: 8),
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primaryGreen,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProductTypeChip(String value, String label) {
    final isSelected = _selectedProductType == value;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: isSelected,
        label: SmartReTranslator(text: label),
        onSelected: (selected) {
          if (selected) _changeFilters(() => _selectedProductType = value);
        },
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
    );
  }

  Widget _buildLoadingGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = _gridCount(context, constraints.maxWidth);
        final ratios = [0.72, 1.15, 0.9, 1.28, 0.82, 1.05];

        return MasonryGridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          gridDelegate: SliverSimpleGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
          ),
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          itemCount: 6,
          itemBuilder: (context, index) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.82),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AspectRatio(
                    aspectRatio: ratios[index % ratios.length],
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.grey[300]?.withOpacity(0.8),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(22),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Container(
                          height: 14,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.grey[300]?.withOpacity(0.8),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 12,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.grey[300]?.withOpacity(0.8),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          height: 18,
                          width: 100,
                          decoration: BoxDecoration(
                            color: Colors.grey[300]?.withOpacity(0.8),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 12,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.grey[300]?.withOpacity(0.8),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLocationError() => ScreenStateNotice(
    icon: Icons.location_off_rounded,
    title: 'Location required',
    message: 'Enable location services to browse nearby products.',
    actionLabel: 'Retry',
    onAction: _locating ? null : _refreshLocationAndProducts,
  );

  Widget _buildEmptyState() => ScreenStateNotice(
    icon: Icons.shopping_bag_outlined,
    title: 'No products found',
    message: 'Try changing search text, type, or distance filter.',
    actionLabel: 'Reset filters',
    onAction: () {
      _changeFilters(() {
        _searchController.clear();
        _searchQuery = '';
        _selectedProductType = 'all';
        _maxDistance = 10;
      });
    },
  );
}

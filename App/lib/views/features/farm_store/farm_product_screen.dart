import 'package:agrhi/views/shared/publishing_terms_dialog.dart';
import 'package:agrhi/views/shared/screen_state_notice.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/services/farm_store_service.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/views/features/farm_store/add_edit_farm_product_screen.dart';
import 'package:agrhi/core/utils/constants.dart';

class FarmProductsScreen extends StatefulWidget {
  const FarmProductsScreen({
    super.key,
    this.loadProducts = FarmStoreService.getAllFarmProducts,
  });

  final Future<List<Map<String, dynamic>>> Function(String) loadProducts;

  @override
  State<FarmProductsScreen> createState() => _FarmProductsScreenState();
}

class _FarmProductsScreenState extends State<FarmProductsScreen> {
  List<Map<String, dynamic>> _products = [];
  bool _isLoading = false;
  String? _farmerId;
  AppFailure? _loadError;
  final Set<String> _updatingProducts = {};
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final Map<String, String> _translatedProductNames = {};
  final Map<String, String> _translatedVarieties = {};

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    if (!mounted || _isLoading) return;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final storage = StorageHelper();
      final farmerId =
          _farmerId ??
          await storage.read('user_id') ??
          await storage.getUserId();
      if (!mounted) return;
      if (farmerId == null) {
        throw const AppFailure(
          'Profile unavailable',
          'Sign in again to load your products.',
        );
      }
      _farmerId = farmerId;
      final products = await widget.loadProducts(farmerId);
      if (!mounted) return;
      setState(() => _products = products);
      _preloadProductTranslations();
    } catch (error) {
      if (mounted) setState(() => _loadError = AppFailure.from(error));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _preloadProductTranslations() async {
    final languageService = Provider.of<LanguageController>(
      context,
      listen: false,
    );

    if (languageService.currentLocale.languageCode == 'en') {
      return;
    }

    _translatedProductNames.clear();
    _translatedVarieties.clear();

    for (var product in _products) {
      final productName = product['product_name'] ?? '';
      final variety = product['variety'] ?? '';

      if (productName.isNotEmpty &&
          !_translatedProductNames.containsKey(productName)) {
        try {
          final translated = await languageService.translate(productName);
          _translatedProductNames[productName] = translated;
        } catch (e) {
          debugPrint('Translation error for $productName: $e');
        }
      }

      if (variety.isNotEmpty && !_translatedVarieties.containsKey(variety)) {
        try {
          final translated = await languageService.translate(variety);
          _translatedVarieties[variety] = translated;
        } catch (e) {
          debugPrint('Translation error for $variety: $e');
        }
      }
    }

    if (mounted) setState(() {});
  }

  Future<void> _toggleProductStatus(
    String productId,
    bool currentStatus,
  ) async {
    if (!_updatingProducts.add(productId)) return;
    try {
      final result = await withPublishingTerms(
        context,
        () => FarmStoreService.toggleFarmProductStatus(productId),
      );

      if (result['success'] == true && mounted) {
        setState(() {
          final productIndex = _products.indexWhere(
            (p) => p['product_id'] == productId,
          );
          if (productIndex != -1) {
            _products[productIndex]['is_available'] = result['is_available'];
          }
        });

        _showSnackBar(
          result['message'] ?? 'Status updated successfully',
          isError: false,
        );
      } else {
        throw result['message'] ?? 'Failed to update status';
      }
    } catch (e) {
      debugPrint('❌ Error toggling product status: $e');
      if (mounted) {
        _showSnackBar(AppFailure.from(e).message, isError: true);
      }
    } finally {
      _updatingProducts.remove(productId);
    }
  }

  List<Map<String, dynamic>> get _filteredProducts {
    if (_searchQuery.isEmpty) return _products;

    final query = _searchQuery.toLowerCase().trim();

    return _products.where((product) {
      final productName = (product['product_name'] ?? '').toLowerCase();
      final variety = (product['variety'] ?? '').toLowerCase();

      final translatedProductName =
          (_translatedProductNames[product['product_name']] ?? '')
              .toLowerCase();
      final translatedVariety = (_translatedVarieties[product['variety']] ?? '')
          .toLowerCase();

      return productName.contains(query) ||
          variety.contains(query) ||
          translatedProductName.contains(query) ||
          translatedVariety.contains(query);
    }).toList();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const CustomAppBar(
        showOnlineStatus: true,
        title: 'My Farm Products',
      ),
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          // Header section
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.primaryGreen.withOpacity(0.05),
                  Colors.transparent,
                ],
              ),
            ),
            child: Column(
              children: [
                // Count and Add button row
                Row(
                  children: [
                    // Product count
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primaryGreen.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.agriculture,
                              color: AppColors.primaryGreen,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SmartReTranslator(
                                text: 'Products',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                '${_filteredProducts.length} ${_filteredProducts.length == 1 ? 'item' : 'items'}',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Add button
                    Material(
                      color: AppColors.primaryGreen,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        onTap: () async {
                          final result = await Navigator.push(
                            context,
                            smoothPageRoute(
                              AddEditFarmProductScreen(farmerId: _farmerId!),
                            ),
                          );

                          if (result == true) {
                            _loadProducts();
                          }
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add_circle_outline,
                                color: Colors.white,
                                size: 20,
                              ),
                              SizedBox(width: 6),
                              SmartReTranslator(
                                text: 'Add',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Search bar
                ListenableBuilder(
                  listenable: _searchController,
                  builder: (context, _) {
                    return Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.05),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (value) {
                          setState(() {
                            _searchQuery = value;
                          });
                        },
                        decoration: InputDecoration(
                          labelText: 'Search products',
                          hintText: 'Product name',
                          hintStyle: TextStyle(
                            color: Colors.grey[400],
                            fontSize: 14,
                          ),
                          prefixIcon: const Icon(
                            Icons.search,
                            color: AppColors.primaryGreen,
                            size: 22,
                          ),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear product search',
                                  icon: Icon(
                                    Icons.clear,
                                    color: Colors.grey[400],
                                    size: 20,
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _searchQuery = '';
                                    });
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          if (_products.isNotEmpty && _isLoading)
            const LinearProgressIndicator(),
          if (_products.isNotEmpty && _loadError != null)
            _loadNotice(previouslyLoaded: true),

          // Products list
          Expanded(
            child: _isLoading && _products.isEmpty
                ? const Center(
                    child: CircularProgressIndicator(
                      color: AppColors.primaryGreen,
                    ),
                  )
                : _products.isEmpty && _loadError != null
                ? Center(child: _loadNotice())
                : _products.isEmpty
                ? _buildEmptyState()
                : _filteredProducts.isEmpty
                ? _buildNoResults()
                : RefreshIndicator(
                    onRefresh: _loadProducts,
                    color: AppColors.primaryGreen,
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      itemCount: _filteredProducts.length,
                      itemBuilder: (context, index) {
                        return _buildProductCard(_filteredProducts[index]);
                      },
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: _products.isEmpty && _farmerId != null
          ? FloatingActionButton.extended(
              onPressed: () async {
                final result = await Navigator.push(
                  context,
                  smoothPageRoute(
                    AddEditFarmProductScreen(farmerId: _farmerId!),
                  ),
                );

                if (result == true) {
                  _loadProducts();
                }
              },
              backgroundColor: AppColors.primaryGreen,
              icon: const Icon(Icons.add, color: Colors.white),
              label: const SmartReTranslator(
                text: 'Add Product',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            )
          : null,
    );
  }

  Widget _loadNotice({bool previouslyLoaded = false}) {
    final failure = _loadError!;
    final message = identical(failure, AppFailure.offline)
        ? 'You are offline. Check your connection and try again.'
        : failure.message;
    return LoadErrorNotice(
      message: previouslyLoaded
          ? '$message Showing previous products.'
          : message,
      onRetry: _loadProducts,
    );
  }

  Widget _buildEmptyState() => const ScreenStateNotice(
    icon: Icons.agriculture,
    title: 'No products yet',
    message: 'Start selling by adding your farm products',
  );

  Widget _buildNoResults() => const ScreenStateNotice(
    icon: Icons.search_off,
    title: 'No products found',
    message: 'Try searching with different keywords',
  );

  Widget _buildProductCard(Map<String, dynamic> product) {
    final stockQtyRaw = product['quantity_available'];
    final stockQty = stockQtyRaw is String
        ? double.tryParse(stockQtyRaw)?.toInt() ?? 0
        : (stockQtyRaw is num ? stockQtyRaw.toInt() : 0);

    final isLowStock = stockQty < 10;
    final isAvailable = product['is_available'] ?? true;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isAvailable
              ? AppColors.primaryGreen.withOpacity(0.2)
              : Colors.grey.withOpacity(0.3),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () async {
            final result = await Navigator.push(
              context,
              smoothPageRoute(
                AddEditFarmProductScreen(
                  farmerId: _farmerId!,
                  product: product,
                ),
              ),
            );

            if (result == true) {
              _loadProducts();
            }
          },
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                // Product Image
                Container(
                  width: 65,
                  height: 65,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: product['image_url'] != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            '${AppConstants.baseUrl.replaceAll('/api', '')}${product['image_url']}',
                            cacheWidth:
                                (65 * MediaQuery.devicePixelRatioOf(context))
                                    .ceil(),
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return Icon(
                                Icons.image_not_supported_outlined,
                                color: Colors.grey.shade400,
                                size: 24,
                              );
                            },
                          ),
                        )
                      : Icon(
                          Icons.agriculture,
                          color: Colors.grey.shade400,
                          size: 28,
                        ),
                ),
                const SizedBox(width: 12),

                // Product Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Product Name
                      SmartReTranslator(
                        text: product['product_name'] ?? 'Unknown Product',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),

                      // Variety
                      if (product['variety'] != null &&
                          product['variety'].toString().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        SmartReTranslator(
                          text: product['variety'],
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],

                      const SizedBox(height: 8),

                      // Price
                      Row(
                        children: [
                          const Icon(
                            Icons.currency_rupee,
                            size: 14,
                            color: AppColors.primaryGreen,
                          ),
                          Text(
                            '${product['price_per_unit']}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primaryGreen,
                            ),
                          ),
                          Text(
                            '/${product['unit']}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 8),

                // Switch & Stock Column
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // Toggle Switch
                    Switch(
                      value: isAvailable,
                      onChanged: (value) {
                        _toggleProductStatus(
                          product['product_id'],
                          isAvailable,
                        );
                      },
                      activeColor: AppColors.primaryGreen,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),

                    const SizedBox(height: 4),

                    // Stock Badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isLowStock
                            ? Colors.orange.shade100
                            : Colors.blue.shade100,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$stockQty ${product['unit']}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isLowStock
                              ? Colors.orange.shade900
                              : Colors.blue.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

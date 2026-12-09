import 'dart:async';

import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/market_place/marketplace_style.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/publishing_terms_dialog.dart';
import 'package:agrhi/views/shared/screen_state_notice.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

enum StoreInventoryKind {
  farm(
    secondaryKey: 'variety',
    priceKey: 'price_per_unit',
    quantityKey: 'quantity_available',
    imageKey: 'image_url',
    visibilityKey: 'is_available',
    icon: Icons.agriculture_outlined,
  ),
  retail(
    secondaryKey: 'brand',
    priceKey: 'price',
    quantityKey: 'stock_qty',
    imageKey: 'product_image_url',
    visibilityKey: 'is_active',
    icon: Icons.inventory_2_outlined,
  );

  const StoreInventoryKind({
    required this.secondaryKey,
    required this.priceKey,
    required this.quantityKey,
    required this.imageKey,
    required this.visibilityKey,
    required this.icon,
  });

  final String secondaryKey, priceKey, quantityKey, imageKey, visibilityKey;
  final IconData icon;
}

class StoreInventoryScreen extends StatefulWidget {
  const StoreInventoryScreen({
    super.key,
    required this.title,
    required this.kind,
    required this.resolveOwnerId,
    required this.loadProducts,
    required this.toggleStatus,
    required this.buildEditor,
  });

  final String title;
  final StoreInventoryKind kind;
  final Future<String?> Function() resolveOwnerId;
  final Future<List<Map<String, dynamic>>> Function(String) loadProducts;
  final Future<bool> Function(String) toggleStatus;
  final Widget Function(String ownerId, Map<String, dynamic>? product)
  buildEditor;

  @override
  State<StoreInventoryScreen> createState() => _StoreInventoryScreenState();
}

enum _ListingFilter { all, listed, hidden }

bool _listed(Object? value) => value == null || value == true || value == 1;

class _StoreInventoryScreenState extends State<StoreInventoryScreen> {
  final _session = SessionCoordinator.instance;
  late final _account = _session.generation;
  final _search = TextEditingController();
  String? _updatingProductId;
  var _products = <Map<String, dynamic>>[];
  var _translatedNames = <String, String>{};
  var _filter = _ListingFilter.all;
  bool _loading = false;
  AppFailure? _error;
  String? _ownerId;

  bool get _sameAccount => _account == _session.generation;
  bool get _active => mounted && _sameAccount && !_session.isClosing;

  @override
  void initState() {
    super.initState();
    _session.accountChanges.addListener(_onAccountChange);
    _load();
  }

  @override
  void dispose() {
    _session.accountChanges.removeListener(_onAccountChange);
    _search.dispose();
    super.dispose();
  }

  void _onAccountChange() {
    if (_sameAccount) return;
    _search.clear();
    setState(() {
      _ownerId = null;
      _products = [];
      _translatedNames = {};
    });
  }

  Future<void> _load() async {
    if (!_active || _loading || _updatingProductId != null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final id = _ownerId ?? await widget.resolveOwnerId();
      if (!_active) return;
      if (id == null || id.isEmpty) {
        throw const AppFailure(
          'Profile unavailable',
          'Sign in again to load your products.',
        );
      }
      _ownerId = id;
      final products = await widget.loadProducts(id);
      if (!_active) return;
      final records = products.map(Map<String, dynamic>.of).toList();
      setState(() {
        _products = records;
        _translatedNames = {};
      });
      unawaited(_preloadTranslations(records));
    } catch (error) {
      if (_active) setState(() => _error = AppFailure.from(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _preloadTranslations(List<Map<String, dynamic>> records) async {
    final language = context.read<LanguageController>();
    final locale = language.currentLocale;
    if (locale.languageCode == 'en') return;
    final terms = <String>{
      for (final product in records) ...[
        MarketplaceStyle.text(product['product_name']),
        MarketplaceStyle.text(product[widget.kind.secondaryKey]),
      ],
    }..remove('');
    final translations = <String, String>{};
    for (final term in terms) {
      if (!_active || !identical(_products, records)) return;
      try {
        translations[term] = await language.translate(term);
      } catch (_) {
        // The original product name remains searchable.
      }
    }
    if (_active &&
        identical(_products, records) &&
        language.currentLocale == locale) {
      setState(() => _translatedNames = translations);
    }
  }

  Future<void> _openEditor([Map<String, dynamic>? product]) async {
    final id = _ownerId;
    if (!_active || id == null || _updatingProductId != null) return;
    FocusScope.of(context).unfocus();
    final saved = await Navigator.push<bool>(
      context,
      smoothPageRoute(widget.buildEditor(id, product)),
    );
    if (saved == true && _active) await _load();
  }

  Future<void> _toggle(Map<String, dynamic> product) async {
    final id = MarketplaceStyle.text(product['product_id']);
    if (!_active || _loading || id.isEmpty || _updatingProductId != null) {
      return;
    }
    setState(() => _updatingProductId = id);
    try {
      final listed = await withPublishingTerms(
        context,
        () => widget.toggleStatus(id),
      );
      if (!_active) return;
      setState(() => product[widget.kind.visibilityKey] = listed);
      _showNotice(listed ? 'Product listed' : 'Product hidden');
    } catch (error) {
      if (_active) _showNotice(AppFailure.from(error).message, failed: true);
    } finally {
      if (mounted) setState(() => _updatingProductId = null);
    }
  }

  void _showNotice(String message, {bool failed = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: SmartReTranslator(
          text: message,
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: failed ? AppColors.errorColor : AppColors.primaryGreen,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _resetFilters() {
    _search.clear();
    setState(() => _filter = _ListingFilter.all);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MarketplaceStyle.canvas,
      appBar: CustomAppBar(
        title: widget.title,
        showOnlineStatus: true,
        foregroundColor: MarketplaceStyle.ink,
        actions:
            !_active ||
                _ownerId == null ||
                (_products.isEmpty && _error == null)
            ? null
            : [
                IconButton(
                  tooltip: 'Add product',
                  onPressed: _updatingProductId == null ? _openEditor : null,
                  icon: const Icon(
                    Icons.add_rounded,
                    color: AppColors.primaryGreen,
                  ),
                ),
              ],
      ),
      body: SafeArea(
        top: false,
        child: !_sameAccount
            ? Center(
                child: SmartReTranslator(
                  text: widget.kind == StoreInventoryKind.farm
                      ? 'Sign in again to see your Farm Store.'
                      : 'Sign in again to see your shop products.',
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: _buildInventory(),
                ),
              ),
      ),
    );
  }

  Widget _buildInventory() {
    final read = MarketplaceStyle.text;
    final query = _search.text.trim().toLowerCase();
    var listed = 0;
    final visible = <Map<String, dynamic>>[];
    for (final product in _products) {
      final isListed = _listed(product[widget.kind.visibilityKey]);
      if (isListed) listed++;
      if (_filter == _ListingFilter.listed && !isListed ||
          _filter == _ListingFilter.hidden && isListed) {
        continue;
      }
      final name = read(product['product_name']);
      final secondaryName = read(product[widget.kind.secondaryKey]);
      if (query.isEmpty ||
          [
            name,
            secondaryName,
            _translatedNames[name],
            _translatedNames[secondaryName],
          ].any((value) => value?.toLowerCase().contains(query) == true)) {
        visible.add(product);
      }
    }
    return RefreshIndicator(
      color: AppColors.primaryGreen,
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (_products.isNotEmpty)
            SliverToBoxAdapter(child: _buildFilters(listed)),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  semanticsLabel: 'Loading products',
                ),
              ),
            ),
          if (_error case final error?)
            SliverToBoxAdapter(
              child: LoadErrorNotice(
                message: _products.isEmpty
                    ? error.message
                    : '${error.message} Showing previous products.',
                onRetry: _load,
              ),
            ),
          if (!_loading && _error == null && visible.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _products.isEmpty
                  ? ScreenStateNotice(
                      icon: widget.kind.icon,
                      title: 'No products yet',
                      message: widget.kind == StoreInventoryKind.farm
                          ? 'Add your first farm product to start selling.'
                          : 'Add your first shop product to start selling.',
                      actionLabel: 'Add product',
                      onAction: _ownerId == null ? null : _openEditor,
                    )
                  : ScreenStateNotice(
                      icon: Icons.search_off_rounded,
                      title: 'No matching products',
                      message: widget.kind == StoreInventoryKind.farm
                          ? 'Try a different product name, variety, or listing status.'
                          : 'Try a different product name, brand, or listing status.',
                      actionLabel: 'Clear filters',
                      onAction: _resetFilters,
                    ),
            ),
          if (visible.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
              sliver: SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (_, index) {
                  final product = visible[index];
                  final id = read(product['product_id']);
                  return Padding(
                    key: ValueKey(id),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _InventoryProductCard(
                      kind: widget.kind,
                      product: product,
                      updating: _updatingProductId == id,
                      onEdit: id.isEmpty || _updatingProductId != null
                          ? null
                          : () => _openEditor(product),
                      onToggle:
                          id.isEmpty || _loading || _updatingProductId != null
                          ? null
                          : () => _toggle(product),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFilters(int listed) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 3, 14, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hint: SmartReTranslator(
              text: widget.kind == StoreInventoryKind.farm
                  ? 'Search products or varieties'
                  : 'Search products or brands',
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
                    tooltip: 'Clear product search',
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: MarketplaceStyle.border),
            ),
          ),
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final (filter, label, count) in [
              (_ListingFilter.all, 'All', _products.length),
              (_ListingFilter.listed, 'Listed', listed),
              (_ListingFilter.hidden, 'Hidden', _products.length - listed),
            ])
              ChoiceChip(
                selected: _filter == filter,
                selectedColor: AppColors.primaryGreen,
                backgroundColor: Colors.white,
                checkmarkColor: Colors.white,
                labelStyle: TextStyle(
                  color: _filter == filter
                      ? Colors.white
                      : MarketplaceStyle.ink,
                ),
                side: const BorderSide(color: MarketplaceStyle.border),
                label: SmartReTranslator(text: '$label ($count)'),
                onSelected: (_) => setState(() => _filter = filter),
              ),
          ],
        ),
      ],
    ),
  );
}

class _InventoryProductCard extends StatelessWidget {
  const _InventoryProductCard({
    required this.kind,
    required this.product,
    required this.updating,
    required this.onEdit,
    required this.onToggle,
  });

  final StoreInventoryKind kind;
  final Map<String, dynamic> product;
  final bool updating;
  final VoidCallback? onEdit, onToggle;

  @override
  Widget build(BuildContext context) {
    final read = MarketplaceStyle.text;
    final text = Theme.of(context).textTheme;
    final name = read(product['product_name'], fallback: 'Unknown product');
    final secondaryName = read(product[kind.secondaryKey]);
    final price = read(product[kind.priceKey]);
    final quantity = read(product[kind.quantityKey]);
    final stock = double.tryParse(quantity);
    final unit = read(product['unit']);
    final listed = _listed(product[kind.visibilityKey]);

    return Material(
      color: Colors.white,
      shape: MarketplaceStyle.panelShape,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onEdit,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox.square(
                      dimension: 56,
                      child: MarketplacePhoto(
                        path: product[kind.imageKey],
                        fallbackIcon: kind.icon,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        SmartReTranslator(
                          text: name,
                          style: text.titleMedium?.copyWith(
                            color: MarketplaceStyle.ink,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (secondaryName.isNotEmpty)
                          SmartReTranslator(
                            text: secondaryName,
                            style: text.bodySmall?.copyWith(
                              color: MarketplaceStyle.muted,
                            ),
                          ),
                        Wrap(
                          spacing: 12,
                          runSpacing: 5,
                          children: [
                            if (price.isNotEmpty)
                              Text(
                                '₹$price${unit.isEmpty ? '' : ' / $unit'}',
                                style: text.titleSmall?.copyWith(
                                  color: AppColors.primaryGreen,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            if (quantity.isNotEmpty)
                              SmartReTranslator(
                                text:
                                    '${unit.isEmpty ? quantity : '$quantity $unit'} in stock',
                                style: text.bodySmall?.copyWith(
                                  color: MarketplaceStyle.muted,
                                ),
                              ),
                            if (stock != null && stock > 0 && stock < 10)
                              SmartReTranslator(
                                text: 'Low stock',
                                style: text.bodySmall?.copyWith(
                                  color: const Color(0xFF805000),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 22,
                    color: MarketplaceStyle.ink,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: MarketplaceStyle.border),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            activeThumbColor: AppColors.primaryGreen,
            value: listed,
            onChanged: onToggle == null ? null : (_) => onToggle!(),
            title: SmartReTranslator(
              text: updating
                  ? 'Updating listing…'
                  : listed
                  ? 'Listed'
                  : 'Hidden',
              style: text.titleSmall?.copyWith(color: MarketplaceStyle.ink),
            ),
            subtitle: SmartReTranslator(
              text: 'Marketplace visibility',
              style: text.bodySmall?.copyWith(color: MarketplaceStyle.muted),
            ),
          ),
        ],
      ),
    );
  }
}

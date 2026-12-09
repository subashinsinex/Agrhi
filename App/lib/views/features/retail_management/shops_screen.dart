import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/services/retail_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/features/feedback_screen.dart';
import 'package:agrhi/views/features/market_place/marketplace_style.dart';
import 'package:agrhi/views/features/retail_management/add_edit_shop_screen.dart';
import 'package:agrhi/views/features/retail_management/products_screen.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/screen_state_notice.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

class ShopsListScreen extends StatefulWidget {
  const ShopsListScreen({
    super.key,
    this.loadShops = RetailService.getAllShops,
  });

  final Future<List<Map<String, dynamic>>> Function() loadShops;

  @override
  State<ShopsListScreen> createState() => _ShopsListScreenState();
}

enum _ShopFilter { all, verified, pending }

enum _ShopAction { details, editRequest, deleteRequest }

class _ShopsListScreenState extends State<ShopsListScreen> {
  final _session = SessionCoordinator.instance;
  late final int _account = _session.generation;
  final _search = TextEditingController();
  var _shops = <_Shop>[];
  var _filter = _ShopFilter.all;
  bool _loading = false;
  AppFailure? _error;

  bool get _sameAccount => _session.generation == _account;
  bool get _active => mounted && _sameAccount && !_session.isClosing;

  @override
  void initState() {
    super.initState();
    _session.accountChanges.addListener(_accountChanged);
    _loadShops();
  }

  @override
  void dispose() {
    _session.accountChanges.removeListener(_accountChanged);
    _search.dispose();
    super.dispose();
  }

  void _accountChanged() {
    if (_sameAccount) return;
    _search.clear();
    setState(() => _shops = []);
  }

  Future<void> _loadShops() async {
    if (!_active || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.loadShops();
      if (_active) setState(() => _shops = rows.map(_Shop.new).toList());
    } catch (error) {
      if (_active) setState(() => _error = AppFailure.from(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addOrEdit([_Shop? shop]) async {
    if (!_active) return;
    final result = await Navigator.push<bool>(
      context,
      smoothPageRoute(ManageShopScreen(retailerId: shop?.id)),
    );
    if (result == true && _active) await _loadShops();
  }

  Future<void> _manageProducts(_Shop shop) async {
    if (!_active || !shop.verified || shop.id.isEmpty) return;
    final result = await Navigator.push<bool>(
      context,
      smoothPageRoute(
        ManageProductsScreen(retailerId: shop.id, shopName: shop.name),
      ),
    );
    if (result == true && _active) await _loadShops();
  }

  Future<void> _requestChange(_Shop shop, {required bool deleting}) async {
    if (!_active || !shop.verified || shop.id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        backgroundColor: MarketplaceStyle.canvas,
        title: SmartReTranslator(
          text: deleting ? 'Request shop deletion?' : 'Request shop changes?',
        ),
        content: SmartReTranslator(
          text: deleting
              ? 'AGRHI support reviews deletion requests for verified shops. Tell us why you want to remove this shop.'
              : 'AGRHI support reviews changes to verified shops. Tell us what you want to update.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const SmartReTranslator(text: 'Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const SmartReTranslator(text: 'Continue'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || !_active) return;
    final result = await Navigator.push<bool>(
      context,
      smoothPageRoute(
        FeedbackScreen(
          shopReference: {
            'retailer_id': shop.id,
            'shop_name': shop.name,
            'request_type': deleting ? 'delete_shop' : 'edit_shop',
          },
        ),
      ),
    );
    if (result == true && _active) await _loadShops();
  }

  void _openDetails(_Shop shop) {
    if (!_active) return;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MarketplaceStyle.canvas,
      builder: (context) => ValueListenableBuilder<int>(
        valueListenable: _session.accountChanges,
        builder: (context, account, _) => account == _account
            ? _ShopDetails(shop: shop)
            : const SafeArea(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: SmartReTranslator(
                    text: 'Sign in again to see shop details.',
                  ),
                ),
              ),
      ),
    );
  }

  void _shopAction(_Shop shop, _ShopAction action) {
    switch (action) {
      case _ShopAction.details:
        _openDetails(shop);
      case _ShopAction.editRequest:
        _requestChange(shop, deleting: false);
      case _ShopAction.deleteRequest:
        _requestChange(shop, deleting: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MarketplaceStyle.canvas,
      appBar: CustomAppBar(
        title: 'My Shops',
        foregroundColor: MarketplaceStyle.ink,
        showOnlineStatus: true,
        actions: _sameAccount && (_shops.isNotEmpty || _error != null)
            ? [
                IconButton(
                  tooltip: 'Add shop',
                  onPressed: _addOrEdit,
                  icon: const Icon(
                    Icons.add_business_outlined,
                    color: AppColors.primaryGreen,
                  ),
                ),
              ]
            : null,
      ),
      body: SafeArea(
        top: false,
        child: !_sameAccount
            ? const Center(
                child: SmartReTranslator(
                  text: 'Sign in again to see your shops.',
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: _buildShops(),
                ),
              ),
      ),
    );
  }

  Widget _buildShops() {
    final search = _search.text.trim().toLowerCase();
    final verified = _shops.where((shop) => shop.verified).length;
    final visible = _shops.where((shop) {
      final matchesStatus = switch (_filter) {
        _ShopFilter.all => true,
        _ShopFilter.verified => shop.verified,
        _ShopFilter.pending => !shop.verified,
      };
      return matchesStatus && shop.matches(search);
    }).toList();
    return RefreshIndicator(
      color: AppColors.primaryGreen,
      onRefresh: _loadShops,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (_shops.isNotEmpty)
            SliverToBoxAdapter(child: _shopFilters(verified)),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  semanticsLabel: 'Loading shops',
                ),
              ),
            ),
          if (_error case final error?)
            SliverToBoxAdapter(
              child: LoadErrorNotice(
                message: _shops.isNotEmpty
                    ? '${error.message} Showing previous shops.'
                    : error.message,
                onRetry: _loadShops,
              ),
            ),
          if (!_loading && _error == null && visible.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _shops.isEmpty
                  ? ScreenStateNotice(
                      icon: Icons.storefront_outlined,
                      title: 'No shops yet',
                      message:
                          'Add a shop for verification so you can manage its products.',
                      actionLabel: 'Add shop',
                      onAction: _addOrEdit,
                    )
                  : ScreenStateNotice(
                      icon: Icons.search_off_rounded,
                      title: 'No matching shops',
                      message: 'Try another shop name or verification filter.',
                      actionLabel: 'Clear filters',
                      onAction: _clearFilters,
                    ),
            ),
          if (visible.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
              sliver: SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (context, index) {
                  final shop = visible[index];
                  return Padding(
                    key: ValueKey(shop.id),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ShopCard(
                      shop: shop,
                      onAction: (action) => _shopAction(shop, action),
                      onMainAction: shop.id.isEmpty
                          ? null
                          : () => shop.verified
                                ? _manageProducts(shop)
                                : _addOrEdit(shop),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  void _clearFilters() {
    _search.clear();
    setState(() => _filter = _ShopFilter.all);
  }

  Widget _shopFilters(int verified) => Padding(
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
            hint: const SmartReTranslator(
              text: 'Search shops',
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
                    tooltip: 'Clear shop search',
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            fillColor: Colors.white,
            filled: true,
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
              (_ShopFilter.all, 'All', _shops.length),
              (_ShopFilter.verified, 'Verified', verified),
              (_ShopFilter.pending, 'Pending', _shops.length - verified),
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

class _Shop {
  _Shop(Map<String, dynamic> data)
    : id = MarketplaceStyle.text(data['retailer_id']),
      name = MarketplaceStyle.text(data['shop_name'], fallback: 'Unknown shop'),
      business = MarketplaceStyle.text(data['business_type']),
      address = MarketplaceStyle.text(data['shop_address']),
      phone = MarketplaceStyle.text(data['shop_number']),
      photo = MarketplaceStyle.text(data['shop_image_url']),
      license = MarketplaceStyle.text(data['license_number']),
      gst = MarketplaceStyle.text(data['gst_number']),
      verified = data['is_verified'] == true;

  final String id, name, business, address, phone, photo, license, gst;
  final bool verified;

  bool matches(String search) => [
    name,
    business,
    address,
  ].any((value) => value.toLowerCase().contains(search));
}

class _ShopCard extends StatelessWidget {
  const _ShopCard({
    required this.shop,
    required this.onAction,
    required this.onMainAction,
  });

  final _Shop shop;
  final ValueChanged<_ShopAction> onAction;
  final VoidCallback? onMainAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: Colors.white,
      shape: MarketplaceStyle.panelShape,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: SizedBox.square(
                      dimension: 56,
                      child: MarketplacePhoto(
                        path: shop.photo,
                        fallbackIcon: Icons.storefront_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            shop.name,
                            style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: MarketplaceStyle.ink,
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 9,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _ShopStatus(verified: shop.verified),
                            if (shop.business.isNotEmpty)
                              SmartReTranslator(
                                text: shop.business,
                                style: text.bodySmall?.copyWith(
                                  color: MarketplaceStyle.muted,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                PopupMenuButton<_ShopAction>(
                  tooltip: 'Shop options',
                  color: Colors.white,
                  surfaceTintColor: Colors.transparent,
                  iconColor: MarketplaceStyle.ink,
                  onSelected: onAction,
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: _ShopAction.details,
                      child: SmartReTranslator(text: 'Shop details'),
                    ),
                    if (shop.verified && shop.id.isNotEmpty) ...[
                      const PopupMenuItem(
                        value: _ShopAction.editRequest,
                        child: SmartReTranslator(text: 'Request changes'),
                      ),
                      const PopupMenuItem(
                        value: _ShopAction.deleteRequest,
                        child: SmartReTranslator(text: 'Request deletion'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            if (shop.address.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  const Icon(
                    Icons.place_outlined,
                    size: 17,
                    color: MarketplaceStyle.muted,
                  ),
                  Expanded(
                    child: Text(
                      shop.address,
                      style: text.bodySmall?.copyWith(
                        color: MarketplaceStyle.muted,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            const Divider(height: 1, color: MarketplaceStyle.border),
            if (!shop.verified)
              SmartReTranslator(
                text: 'Products unlock after verification.',
                style: text.bodySmall?.copyWith(color: MarketplaceStyle.muted),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: shop.verified
                  ? FilledButton(
                      onPressed: onMainAction,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primaryGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 48),
                      ),
                      child: const SmartReTranslator(text: 'Manage products'),
                    )
                  : OutlinedButton(
                      onPressed: onMainAction,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      child: const SmartReTranslator(text: 'Edit shop'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShopStatus extends StatelessWidget {
  const _ShopStatus({required this.verified});

  final bool verified;

  @override
  Widget build(BuildContext context) => SmartReTranslator(
    text: verified ? 'Verified' : 'Pending verification',
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: verified ? AppColors.primaryGreen : const Color(0xFF805000),
      fontWeight: FontWeight.w800,
    ),
  );
}

class _ShopDetails extends StatelessWidget {
  const _ShopDetails({required this.shop});

  final _Shop shop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    shop.name,
                    style: theme.headlineSmall?.copyWith(
                      color: MarketplaceStyle.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close shop details',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            _ShopStatus(verified: shop.verified),
            Material(
              color: Colors.white,
              shape: MarketplaceStyle.panelShape,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    for (final (label, value) in [
                      ('Business type', shop.business),
                      ('Address', shop.address),
                      ('Phone number', shop.phone),
                      ('GST number', shop.gst),
                      ('License number', shop.license),
                    ])
                      if (value.isNotEmpty)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 3,
                          children: [
                            SmartReTranslator(
                              text: label,
                              style: theme.bodySmall?.copyWith(
                                color: MarketplaceStyle.muted,
                              ),
                            ),
                            SelectableText(value),
                          ],
                        ),
                    if ([
                      shop.business,
                      shop.address,
                      shop.phone,
                      shop.gst,
                      shop.license,
                    ].every((value) => value.isEmpty))
                      const SmartReTranslator(
                        text: 'No shop details are recorded.',
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

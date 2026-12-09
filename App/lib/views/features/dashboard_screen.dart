import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:agrhi/app/navigation/navigation_service.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/models/auth_result.dart';
import 'package:agrhi/services/auth_service.dart';
import 'package:agrhi/services/farm_store_service.dart';
import 'package:agrhi/services/notification_service.dart';
import 'package:agrhi/services/profile_edits.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/session_data_service.dart';
import 'package:agrhi/views/components/dashboard_hero_header.dart';
import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/components/feature_grid.dart';
import 'package:agrhi/views/components/profile_card.dart';
import 'package:agrhi/views/components/upcoming_notification_card.dart';
import 'package:agrhi/views/components/weather_card.dart';
import 'package:agrhi/views/features/feedback_screen.dart';
import 'package:agrhi/views/features/notification_settings_screen.dart';
import 'package:agrhi/views/shared/language_switcher.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/features/about_screen.dart';
import 'package:agrhi/views/features/ai_chat/ai_chat_screen.dart';
import 'package:agrhi/views/features/map.dart';
import 'package:agrhi/views/features/profile_screen.dart';
import 'package:agrhi/views/features/retail_management/shops_screen.dart';
import 'package:agrhi/views/features/crop_care/crop_care_screen.dart';
import 'package:agrhi/views/features/crop_care/crop_history_screen.dart';
import 'package:agrhi/views/features/disease_detection/disease_detection_screen.dart';
import 'package:agrhi/views/features/disease_detection/disease_history_screen.dart';
import 'package:agrhi/views/features/disease_detection/model_manager_screen.dart';
import 'package:agrhi/views/features/farm_store/farm_product_screen.dart';
import 'package:agrhi/views/features/farm_store/setup_screen.dart';
import 'package:agrhi/views/features/market_place/market_place_screen.dart';
import 'package:agrhi/views/features/community/community_screen.dart';
import 'package:agrhi/views/features/subsidy_screen.dart';
import 'package:agrhi/views/features/moderation/my_reported_content_screen.dart';

import 'package:agrhi/core/utils/page_transitions.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.profileRefresh});

  final Future<void>? profileRefresh;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

typedef _DashboardProfile = ({
  String? name,
  String? category,
  String? imagePath,
  bool emailVerified,
});

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  final _session = SessionCoordinator.instance;
  final _storage = StorageHelper();
  final _weatherKey = GlobalKey<WeatherCardState>();
  final _harvestKey = GlobalKey<UpcomingNotificationCardState>();
  late final int _accountGeneration;
  _DashboardProfile? _profile;
  bool _hasSession = false;
  bool _profileLoadFailed = false;
  bool _loggingOut = false;
  bool _openingFarmStore = false;
  ConnectivityController? _connectivity;
  bool _wasSyncing = false;
  Future<void>? _dashboardRefresh;
  int _profileRead = 0;

  bool get _sameAccount => mounted && _accountGeneration == _session.generation;
  bool get _canInteract =>
      _sameAccount && _hasSession && !_session.isClosing && !_loggingOut;

  @override
  void initState() {
    super.initState();
    _accountGeneration = _session.generation;
    _session.accountChanges.addListener(_onAccountChanged);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final connectivity = context.read<ConnectivityController>();
      _connectivity = connectivity;
      _wasSyncing = connectivity.isSyncing;
      connectivity.addListener(_onSyncChanged);
      unawaited(_loadProfile());
      unawaited(_afterProfileRefresh());
    });
  }

  Future<void> _afterProfileRefresh() async {
    final refresh = widget.profileRefresh;
    if (refresh == null) return;
    try {
      await refresh;
      if (_sameAccount) await _loadProfile();
    } catch (_) {
      // The dashboard can still display the locally available profile.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.accountChanges.removeListener(_onAccountChanged);
    _connectivity?.removeListener(_onSyncChanged);
    super.dispose();
  }

  void _onSyncChanged() {
    final syncing = _connectivity?.isSyncing ?? false;
    final finished = _wasSyncing && !syncing;
    _wasSyncing = syncing;
    if (finished && _canInteract) unawaited(_refreshDashboard());
  }

  void _onAccountChanged() {
    setState(() {
      _hasSession = false;
      _profile = null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_loggingOut) {
      unawaited(_refreshDashboard());
      if (_canInteract) {
        unawaited(
          NotificationService.ensureGeneralEngagementNotificationsScheduled(),
        );
      }
    }
  }

  Future<void> _refreshDashboard({bool forceWeatherRefresh = false}) {
    if (!_sameAccount || _session.isClosing) return Future.value();

    return _dashboardRefresh ??= _refreshSections(
      forceWeatherRefresh: forceWeatherRefresh,
    ).whenComplete(() => _dashboardRefresh = null);
  }

  Future<void> _refreshSections({required bool forceWeatherRefresh}) async {
    await _loadProfile();
    if (!_canInteract) return;
    await Future.wait([
      if (_harvestKey.currentState case final harvest?) harvest.refresh(),
      if (_weatherKey.currentState case final weather?)
        weather.refreshWeather(forceRefresh: forceWeatherRefresh),
    ]);
  }

  Future<void> _loadProfile() async {
    if (!_sameAccount || _session.isClosing) return;
    final request = ++_profileRead;
    bool isCurrent() => _sameAccount && request == _profileRead;

    try {
      final profile = await _session.run(() async {
        if (await AuthService().cachedStatus() == AuthStatus.unauthenticated) {
          return null;
        }
        return _readProfile();
      });
      if (!mounted || !isCurrent() || _session.isClosing) return;

      if (profile == null) {
        setState(() {
          _hasSession = false;
          _profile = null;
        });
        NavigationService.navigateToLogin(context);
        return;
      }

      final firstSessionLoad = !_hasSession;
      setState(() {
        _hasSession = true;
        _profile = profile;
        _profileLoadFailed = false;
      });
      if (firstSessionLoad) {
        unawaited(
          NotificationService.ensureGeneralEngagementNotificationsScheduled(),
        );
      }
    } catch (_) {
      if (isCurrent() && !_session.isClosing) {
        setState(() => _profileLoadFailed = true);
      }
    }
  }

  Future<String?> _readFirst(List<String> keys) async {
    for (final key in keys) {
      final value = (await _storage.read(key, maxRetries: 1))?.trim();
      if (value != null && value.isNotEmpty && value.toLowerCase() != 'null') {
        return value;
      }
    }
    return null;
  }

  String? _profileField(Map<String, dynamic> profile, List<String> keys) {
    for (final key in keys) {
      final value = profile[key]?.toString().trim();
      if (value != null && value.isNotEmpty && value.toLowerCase() != 'null') {
        return value;
      }
    }
    return null;
  }

  Future<_DashboardProfile> _readProfile() async {
    final secureAccountId = await _readFirst(['user_id', 'local_data_user_id']);
    var profile = <String, dynamic>{};
    for (final key in [
      ProfileEdits.profile,
      'userprofile',
      'userProfile',
      'profile',
      'userdata',
      'userData',
    ]) {
      final raw = await _storage.read(key, maxRetries: 1);
      if (raw == null) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
          profile = decoded;
          break;
        }
      } on FormatException {
        // Older cached profiles may have used a different key.
      }
    }

    final cachedAccountId = _profileField(profile, ['user_id', 'userid']);
    if (secureAccountId != null &&
        cachedAccountId != null &&
        secureAccountId != cachedAccountId) {
      return (
        name: null,
        category: null,
        imagePath: null,
        emailVerified: false,
      );
    }

    final values = await Future.wait([
      _readFirst([ProfileEdits.photoPath, 'profileimagelocalpath']),
      _readFirst(['name', 'username']),
      _readFirst(['usercategory', 'category', 'user_category']),
      _readFirst(['emailverified', 'email_verified']),
    ]);
    final verified =
        _profileField(profile, ['email_verified', 'emailverified']) ??
        values[3];

    return (
      name: _profileField(profile, ['name', 'username']) ?? values[1],
      category:
          (_profileField(profile, [
                    'user_category',
                    'usercategory',
                    'category',
                  ]) ??
                  values[2])
              ?.trim(),
      imagePath: values[0],
      emailVerified: const {
        'true',
        '1',
        'yes',
      }.contains(verified?.toLowerCase()),
    );
  }

  Future<void> _openPage(Widget screen, {bool requiresOnline = false}) async {
    if (!_canInteract) return;
    if (requiresOnline && !context.read<ConnectivityController>().isOnline) {
      _showNotice(
        'This feature requires internet connection',
        AppColors.errorColor,
      );
      return;
    }
    await Navigator.push(context, smoothPageRoute(screen));
  }

  Future<void> navigateToFarmStore() async {
    if (!_canInteract || _openingFarmStore) return;
    if (!context.read<ConnectivityController>().isOnline) {
      _showNotice(
        'This feature requires internet connection',
        AppColors.errorColor,
      );
      return;
    }

    setState(() => _openingFarmStore = true);
    try {
      final result = await _session.run(FarmStoreService.getMyShopPlace);
      if (!mounted ||
          !_canInteract ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (result['success'] != true || result['hasLocation'] is! bool) {
        _showNotice(
          'Could not check your shop setup. Please try again.',
          AppColors.errorColor,
        );
        return;
      }
      setState(() => _openingFarmStore = false);
      await _openPage(
        result['hasLocation'] == true
            ? const FarmProductsScreen()
            : const SetupScreen(),
      );
    } catch (_) {
      if (_canInteract) {
        _showNotice(
          'Could not check your shop setup. Please try again.',
          AppColors.errorColor,
        );
      }
    } finally {
      if (_sameAccount && _openingFarmStore) {
        setState(() => _openingFarmStore = false);
      }
    }
  }

  List<FeatureItem> buildFeatures() {
    final category = _profile?.category?.toLowerCase() ?? '';
    final isRetailer = category == 'retailer';
    final isAdmin = category == 'admin';
    final isFarmer = category == 'farmer';
    final isConsumer = category == 'consumer';

    return [
      if (!isConsumer)
        FeatureItem(
          title: 'Crop Care',
          icon: Icons.agriculture_rounded,
          onTap: _openCropCare,
          backgroundColor: const Color(0xFFF8FAF4),
          iconColor: const Color(0xFF497F2C),
        ),
      FeatureItem(
        title: 'Plant Doctor',
        icon: Icons.biotech_rounded,
        onTap: () => _openPage(const DetectDiseaseScreen()),
        backgroundColor: const Color(0xFFF8FAF4),
        iconColor: const Color(0xFF2E6B2E),
      ),
      FeatureItem(
        title: 'Marketplace',
        icon: Icons.shopping_cart_rounded,
        onTap: () => _openPage(const MarketplaceScreen()),
        backgroundColor: const Color(0xFFFDF8F1),
        iconColor: const Color(0xFFB6641B),
      ),
      FeatureItem(
        title: 'Community',
        icon: Icons.forum_rounded,
        onTap: () => _openPage(const CommunityScreen()),
        backgroundColor: const Color(0xFFF2F8F3),
        iconColor: const Color(0xFF287A45),
      ),
      FeatureItem(
        title: 'AI Chatbot',
        icon: Icons.auto_awesome_outlined,
        onTap: () => _openPage(const AiChatScreen()),
        backgroundColor: const Color(0xFFE8F1DB),
        iconColor: AppColors.primaryGreen,
      ),
      FeatureItem(
        title: 'Detection History',
        icon: Icons.history_rounded,
        onTap: () => _openPage(const DiseaseHistoryScreen()),
        backgroundColor: const Color(0xFFF8FAF4),
        iconColor: const Color(0xFF2D7A22),
      ),
      FeatureItem(
        title: 'Model Library',
        icon: Icons.cloud_download_rounded,
        onTap: () => _openPage(const ModelManagerScreen()),
        backgroundColor: const Color(0xFFF4F8FC),
        iconColor: const Color(0xFF236C9E),
      ),
      if (!isConsumer)
        FeatureItem(
          title: 'Crop History',
          icon: Icons.menu_book_rounded,
          onTap: () => _openPage(const CropHistoryScreen()),
          backgroundColor: const Color(0xFFF9FAF2),
          iconColor: const Color(0xFF7C6A00),
        ),
      FeatureItem(
        title: 'Map',
        icon: Icons.location_on_rounded,
        onTap: () => _openPage(const MapScreen(), requiresOnline: true),
        backgroundColor: const Color(0xFFF9FBF6),
        iconColor: const Color(0xFF146A35),
      ),
      if (isRetailer || isAdmin)
        FeatureItem(
          title: 'My Shops',
          icon: Icons.storefront_rounded,
          onTap: () => _openPage(const ShopsListScreen(), requiresOnline: true),
          backgroundColor: const Color(0xFFF5F8FC),
          iconColor: const Color(0xFF23689E),
        ),
      if (isFarmer || isAdmin)
        FeatureItem(
          title: 'Farm Store',
          icon: Icons.inventory_2_rounded,
          onTap: _openingFarmStore ? null : navigateToFarmStore,
          busy: _openingFarmStore,
          backgroundColor: const Color(0xFFF7FAF5),
          iconColor: const Color(0xFF356F31),
        ),
      FeatureItem(
        title: 'Subsidy',
        icon: Icons.account_balance_wallet_rounded,
        onTap: () => _openPage(const SubsidyScreen()),
        backgroundColor: const Color(0xFFF9F7FC),
        iconColor: const Color(0xFF6B4594),
      ),
    ];
  }

  Future<void> _performManualSync() async {
    if (!_canInteract) return;
    final connectivity = context.read<ConnectivityController>();
    if (!connectivity.isOnline) {
      _showNotice('No internet connection', AppColors.errorColor);
      return;
    }
    if (connectivity.isSyncing) return;

    try {
      final result = await connectivity.performManualSync();
      if (!_canInteract) return;
      if (result['success'] == true) {
        _showNotice('Full sync completed', AppColors.primaryGreen);
      } else if (result['partial_success'] == true) {
        _showNotice(
          'Sync finished with some issues. Try again.',
          const Color(0xFF795016),
        );
      } else {
        final message = result['error'] == 'Not authenticated'
            ? 'Session expired. Please log in again.'
            : 'Sync failed. Please try again.';
        _showNotice(message, AppColors.errorColor);
      }
    } catch (_) {
      if (_canInteract) {
        _showNotice('Sync failed. Please try again.', AppColors.errorColor);
      }
    }
  }

  void _showNotice(String message, Color color) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: SmartReTranslator(
            text: message,
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: color,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _confirmLogout() async {
    if (!_canInteract) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final text = Theme.of(context).textTheme;
        return AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          constraints: const BoxConstraints(maxWidth: 400),
          backgroundColor: const Color(0xFFF8FAF5),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              const ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xFFE9F0E5),
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  child: SizedBox.square(
                    dimension: 44,
                    child: Icon(
                      Icons.logout_rounded,
                      color: AppColors.primaryGreen,
                    ),
                  ),
                ),
              ),
              SmartReTranslator(
                text: 'Log out of AGRHI?',
                style: text.headlineSmall?.copyWith(
                  color: const Color(0xFF183B2B),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          content: SmartReTranslator(
            text: 'You’ll need to log in again to access your dashboard.',
            style: text.bodyMedium?.copyWith(color: const Color(0xFF465649)),
          ),
          actions: [
            OutlinedButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                foregroundColor: AppColors.primaryGreen,
                side: const BorderSide(color: Color(0xFFB7C8B5)),
              ),
              child: const SmartReTranslator(text: 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: AppColors.primaryGreen,
                foregroundColor: AppColors.primaryWhite,
              ),
              child: const SmartReTranslator(text: 'Log out'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !_canInteract) return;

    setState(() => _loggingOut = true);
    try {
      await SessionDataService.instance.signOut();
      if (mounted) NavigationService.navigateToLogin(context);
    } catch (error) {
      if (mounted) {
        if (!_sameAccount) {
          NavigationService.navigateToLogin(context);
        }
        _showNotice(
          error is AppFailure
              ? error.message
              : 'Logout could not finish. Please try again.',
          AppColors.errorColor,
        );
      }
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  void _onMenuSelected(String value) {
    if (!_canInteract) return;
    switch (value) {
      case 'sync':
        unawaited(_performManualSync());
      case 'language':
        LanguageSwitcher.showBottomSheet(context);
      case 'notifications':
        unawaited(_openPage(const NotificationSettingsScreen()));
      case 'feedback':
        unawaited(_openPage(const FeedbackScreen()));
      case 'about':
        unawaited(_openPage(const AboutScreen()));
      case 'my_reported_content':
        unawaited(_openPage(const MyReportedContentScreen()));
      case 'logout':
        unawaited(_confirmLogout());
    }
  }

  Future<void> _openProfile() async {
    await _openPage(const ProfileScreen());
    if (_canInteract) await _loadProfile();
  }

  Future<void> _openCropCare() async {
    await _openPage(const CropCareScreen());
    if (_canInteract) await _harvestKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final category = profile?.category?.toLowerCase();
    final features = _hasSession ? buildFeatures() : const <FeatureItem>[];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppSystemUi.overlayStyle,
      child: PopScope(
        canPop: !_loggingOut,
        child: Scaffold(
          backgroundColor: const Color(0xFFF3F5EF),
          appBar: AppBar(
            automaticallyImplyLeading: false,
            backgroundColor: const Color(0xFFF3F5EF),
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            title: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: DashboardHeroHeader(
                  onMenuSelected: _canInteract ? _onMenuSelected : null,
                  profile: ProfileCard(
                    name: profile?.name ?? '',
                    emailVerified: profile?.emailVerified ?? false,
                    profileImagePath: profile?.imagePath,
                    onTap: _canInteract ? _openProfile : null,
                  ),
                ),
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            child: _loggingOut
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        SmartReTranslator(
                          text: 'Finishing active work before logout...',
                        ),
                      ],
                    ),
                  )
                : !_hasSession
                ? Center(
                    child: _profileLoadFailed
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: LoadErrorNotice(
                              message: 'Could not open your dashboard.',
                              onRetry: _loadProfile,
                            ),
                          )
                        : const CircularProgressIndicator(
                            semanticsLabel: 'Loading dashboard',
                          ),
                  )
                : RefreshIndicator(
                    onRefresh: () =>
                        _refreshDashboard(forceWeatherRefresh: true),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 740),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                DashboardWelcome(
                                  name: profile?.name,
                                  category: profile?.category,
                                ),
                                if (_profileLoadFailed) ...[
                                  const SizedBox(height: 8),
                                  LoadErrorNotice(
                                    message: 'Could not refresh your profile.',
                                    onRetry: _loadProfile,
                                  ),
                                ],
                                const SizedBox(height: 10),
                                WeatherCard(key: _weatherKey),
                                const SizedBox(height: 20),
                                _sectionHeading(context, 'Quick actions'),
                                const SizedBox(height: 8),
                                FeatureGrid(
                                  features: features.take(3).toList(),
                                  primary: true,
                                ),
                                if (category != 'consumer') ...[
                                  const SizedBox(height: 20),
                                  UpcomingNotificationCard(key: _harvestKey),
                                ],
                                const SizedBox(height: 20),
                                _sectionHeading(context, 'More tools'),
                                const SizedBox(height: 8),
                                FeatureGrid(
                                  features: features.skip(3).toList(),
                                ),
                                const SizedBox(height: 12),
                                _DashboardSyncTile(onSync: _performManualSync),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeading(BuildContext context, String title) => Semantics(
    header: true,
    child: SmartReTranslator(
      text: title,
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
        color: const Color(0xFF183B2B),
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _DashboardSyncTile extends StatelessWidget {
  const _DashboardSyncTile({required this.onSync});

  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final (online, syncing, status) = context
        .select<ConnectivityController, (bool, bool, String)>(
          (controller) => (
            controller.isOnline,
            controller.isSyncing,
            controller.syncStatusMessage,
          ),
        );
    return Material(
      color: const Color(0xFFE6EDE2),
      borderRadius: BorderRadius.circular(14),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: Icon(
          online ? Icons.cloud_sync_outlined : Icons.cloud_off_outlined,
          color: AppColors.primaryGreen,
        ),
        title: const SmartReTranslator(text: 'Data sync'),
        subtitle: Semantics(
          liveRegion: true,
          child: SmartReTranslator(text: status),
        ),
        trailing: syncing
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : online
            ? IconButton(
                tooltip: 'Sync now',
                onPressed: onSync,
                icon: const Icon(
                  Icons.sync_rounded,
                  color: AppColors.primaryGreen,
                ),
              )
            : null,
      ),
    );
  }
}

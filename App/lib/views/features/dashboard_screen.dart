import 'package:agrhi/views/components/dashboard_hero_header.dart';
import 'dart:async';
import 'package:agrhi/services/farm_store_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'dart:convert';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/services/session_data_service.dart';
import 'package:agrhi/core/errors/app_failure.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';

import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/auth/login_screen.dart';
import 'package:agrhi/views/components/feature_grid.dart';
import 'package:agrhi/views/components/profile_card.dart';
import 'package:agrhi/views/components/upcoming_notification_card.dart';
import 'package:agrhi/views/components/weather_card.dart';
import 'package:agrhi/views/features/feedback_screen.dart';
import 'package:agrhi/views/shared/language_switcher.dart';
import 'package:agrhi/views/features/moderation/account_safety_screen.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/features/about_screen.dart';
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

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  Map<String, dynamic>? userData;

  bool isLoadingProfile = true;
  bool isRefreshingDashboard = false;
  bool _loggingOut = false;
  bool _openingFarmStore = false;
  bool _checkedShopStatus = false;
  int _profileRead = 0;

  final GlobalKey<WeatherCardState> weatherCardKey =
      GlobalKey<WeatherCardState>();

  int notificationRefreshKey = 0;

  static const storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
      synchronizable: false,
    ),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.profileRefresh?.then((_) {
      if (mounted) unawaited(loadUserData());
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(loadUserData());
      preloadDashboardPhrases();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refreshDashboard();
    }
  }

  Future<void> refreshDashboard({bool forceWeatherRefresh = false}) async {
    if (!mounted || isRefreshingDashboard) return;

    isRefreshingDashboard = true;

    try {
      final weather = weatherCardKey.currentState;
      setState(() => notificationRefreshKey++);
      await Future.wait([
        loadUserData(),
        if (weather != null)
          weather.refreshWeather(forceRefresh: forceWeatherRefresh),
      ]);
    } catch (e, stackTrace) {
      debugPrint('DASHBOARD_REFRESH_ERROR: $e');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      isRefreshingDashboard = false;
    }
  }

  Future<void> preloadDashboardPhrases() async {
    try {
      final languageService = Provider.of<LanguageController>(
        context,
        listen: false,
      );

      await languageService.preloadTexts([
        'Profile',
        'Guest User',
        'Features',
        'Crop Care',
        'Plant Doctor',
        'Subsidy',
        'Crop History',
        'Help & Support',
        'Model Library',
        'Detection History',
        'Sync',
        'Syncing',
        'Sync in progress...',
        'Sync complete!',
        'Sync complete',
        'Sync finished with some issues',
        'Sync failed. Please try again.',
        'Session expired. Please log in again.',
        'Authentication required. Please log in.',
        'Syncing data...',
        'Upload',
        'Downloaded',
        'Images',
        'analyses',
        'Catalogs',
        'updated',
        'Farms',
        'Crops',
        'History',
        'Settings',
        'Logout',
        'Confirm Logout',
        'Are you sure you want to log out?',
        'Cancel',
        'No internet connection',
        'My Shops',
        'My Produce',
        'Map',
        'About Us',
        'This feature requires internet connection',
        'Language',
        'Upcoming Notifications',
        'Good morning',
        'Good afternoon',
        'Good evening',
        'Welcome',
        'Grow Smart, Grow Better',
        'Full sync completed',
      ], highPriority: true);
    } catch (e) {
      debugPrint('Phrase preload failed: $e');
    }
  }

  String? _pickFirstNonEmpty(Map<String, dynamic>? source, List<String> keys) {
    if (source == null) return null;

    for (final key in keys) {
      final value = source[key];
      if (value == null) continue;

      final text = value.toString().trim();
      if (text.isNotEmpty && text.toLowerCase() != 'null') {
        return text;
      }
    }
    return null;
  }

  bool _pickBool(Map<String, dynamic>? source, List<String> keys) {
    if (source == null) return false;

    for (final key in keys) {
      final value = source[key];
      if (value == null) continue;

      if (value is bool) return value;

      final text = value.toString().trim().toLowerCase();
      if (text == 'true' || text == '1' || text == 'yes') return true;
      if (text == 'false' || text == '0' || text == 'no') return false;
    }

    return false;
  }

  Future<void> loadUserData() async {
    if (!mounted) return;
    final request = ++_profileRead;

    if (userData == null) {
      setState(() => isLoadingProfile = true);
    }

    try {
      final allValues = await storage.readAll();

      final profileImagePath =
          allValues['profileimagelocalpath'] ??
          allValues['profile_image_local_path'];

      final profileJson =
          allValues['userprofile'] ??
          allValues['userProfile'] ??
          allValues['profile'] ??
          allValues['userdata'] ??
          allValues['userData'] ??
          allValues['user_profile'];

      Map<String, dynamic> profile = {};

      if (profileJson != null && profileJson.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(profileJson);
          if (decoded is Map<String, dynamic>) {
            profile = decoded;
          }
        } catch (e) {
          debugPrint('Profile JSON decode failed: $e');
        }
      }

      final normalizedProfile = {
        'name':
            _pickFirstNonEmpty(profile, ['name', 'username']) ??
            _pickFirstNonEmpty(allValues, ['name', 'username']),
        'email':
            _pickFirstNonEmpty(profile, ['email']) ??
            _pickFirstNonEmpty(allValues, ['email']),
        'phone':
            _pickFirstNonEmpty(profile, [
              'phonenumber',
              'phone',
              'phone_number',
            ]) ??
            _pickFirstNonEmpty(allValues, [
              'phonenumber',
              'phone',
              'phone_number',
            ]),
        'category':
            _pickFirstNonEmpty(profile, [
              'usercategory',
              'category',
              'user_category',
            ]) ??
            _pickFirstNonEmpty(allValues, [
              'usercategory',
              'category',
              'user_category',
            ]),
        'address':
            _pickFirstNonEmpty(profile, ['address']) ??
            _pickFirstNonEmpty(allValues, ['address']),
        'emailverified':
            _pickBool(profile, ['emailverified', 'email_verified']) ||
            _pickBool(allValues, ['emailverified', 'email_verified']),
      };

      final hasUsefulData =
          (normalizedProfile['name']?.toString().trim().isNotEmpty ?? false) ||
          (normalizedProfile['email']?.toString().trim().isNotEmpty ?? false) ||
          (normalizedProfile['category']?.toString().trim().isNotEmpty ??
              false);

      if (!mounted || request != _profileRead) return;

      setState(() {
        userData = hasUsefulData
            ? {
                'name': normalizedProfile['name'] ?? 'Guest User',
                'email': normalizedProfile['email'],
                'phone': normalizedProfile['phone'],
                'category': normalizedProfile['category'],
                'address': normalizedProfile['address'],
                'emailverified': normalizedProfile['emailverified'] ?? false,
                'profileimagepath': profileImagePath,
              }
            : {
                'name': 'Guest User',
                'email': null,
                'phone': null,
                'category': null,
                'address': null,
                'emailverified': false,
                'profileimagepath': profileImagePath,
              };

        isLoadingProfile = false;
      });
    } catch (e, stackTrace) {
      debugPrint('Error loading user data: $e');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted || request != _profileRead) return;

      setState(() {
        userData = {
          'name': 'Guest User',
          'email': null,
          'phone': null,
          'category': null,
          'address': null,
          'emailverified': false,
          'profileimagepath': null,
        };
        isLoadingProfile = false;
      });
    }
  }

  void showOfflineWarning() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const SmartReTranslator(
          text: 'This feature requires internet connection',
          style: TextStyle(color: Colors.white),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.errorColor,
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  void navigateWithOnlineCheck(Widget screen) {
    final connectivityManager = context.read<ConnectivityController>();
    if (connectivityManager.isOnline) {
      Navigator.push(context, smoothPageRoute(screen));
    } else {
      showOfflineWarning();
    }
  }

  Future<void> navigateToFarmStore() async {
    final connectivityManager = context.read<ConnectivityController>();
    if (!connectivityManager.isOnline) {
      showOfflineWarning();
      return;
    }

    if (_openingFarmStore) return;
    _openingFarmStore = true;
    try {
      final hasShopPlace = await SessionCoordinator.instance.run(() async {
        if (!_checkedShopStatus) {
          final result = await FarmStoreService.getMyShopPlace();
          if (result['success'] == true) {
            final hasLocation = result['hasLocation'] == true;
            await storage.write(
              key: 'has_shop_place',
              value: hasLocation.toString(),
            );
            if (hasLocation) {
              await storage.write(
                key: 'shop_place_data',
                value: jsonEncode(result['shopPlace']),
              );
            } else {
              await storage.delete(key: 'shop_place_data');
            }
            _checkedShopStatus = true;
            return hasLocation;
          }
        }
        final stored =
            await storage.read(key: 'has_shop_place') ??
            await storage.read(key: 'hasshopplace');
        if (stored == null) {
          throw const AppFailure(
            'Farm Store unavailable',
            'Could not check your shop setup. Please try again.',
          );
        }
        return stored == 'true';
      });
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

      Navigator.push(
        context,
        smoothPageRoute(
          hasShopPlace ? const FarmProductsScreen() : const SetupScreen(),
        ),
      );
    } catch (error) {
      if (mounted) {
        showSnackBar(AppFailure.from(error).message, AppColors.errorColor);
      }
    } finally {
      _openingFarmStore = false;
    }
  }

  List<FeatureItem> buildFeatures() {
    final category = userData?['category']?.toString().toLowerCase() ?? '';
    final isRetailer = category == 'retailer';
    final isAdmin = category == 'admin';
    final isFarmer = category == 'farmer';
    final isConsumer = category == 'consumer';

    return [
      if (!isConsumer)
        FeatureItem(
          title: 'Crop Care',
          icon: Icons.agriculture_rounded,
          onTap: () =>
              Navigator.push(context, smoothPageRoute(const CropCareScreen())),
          backgroundColor: const Color(0xFFF8FAF4),
          iconColor: const Color(0xFF497F2C),
        ),
      FeatureItem(
        title: 'Plant Doctor',
        icon: Icons.biotech_rounded,
        onTap: () => Navigator.push(
          context,
          smoothPageRoute(const DetectDiseaseScreen()),
        ),
        backgroundColor: const Color(0xFFF8FAF4),
        iconColor: const Color(0xFF2E6B2E),
      ),
      FeatureItem(
        title: 'Marketplace',
        icon: Icons.shopping_cart_rounded,
        onTap: () =>
            Navigator.push(context, smoothPageRoute(const MarketplaceScreen())),
        backgroundColor: const Color(0xFFFDF8F1),
        iconColor: const Color(0xFFB6641B),
      ),
      FeatureItem(
        title: 'Detection History',
        icon: Icons.history_rounded,
        onTap: () => Navigator.push(
          context,
          smoothPageRoute(const DiseaseHistoryScreen()),
        ),
        backgroundColor: const Color(0xFFF8FAF4),
        iconColor: const Color(0xFF2D7A22),
      ),
      FeatureItem(
        title: 'Model Library',
        icon: Icons.cloud_download_rounded,
        onTap: () => Navigator.push(
          context,
          smoothPageRoute(const ModelManagerScreen()),
        ),
        backgroundColor: const Color(0xFFF4F8FC),
        iconColor: const Color(0xFF236C9E),
      ),
      FeatureItem(
        title: 'Community',
        icon: Icons.forum_rounded,
        onTap: () =>
            Navigator.push(context, smoothPageRoute(const CommunityScreen())),
        backgroundColor: const Color(0xFFF2F8F3),
        iconColor: const Color(0xFF287A45),
      ),
      if (!isConsumer)
        FeatureItem(
          title: 'Crop History',
          icon: Icons.menu_book_rounded,
          onTap: () => Navigator.push(
            context,
            smoothPageRoute(const CropHistoryScreen()),
          ),
          backgroundColor: const Color(0xFFF9FAF2),
          iconColor: const Color(0xFF7C6A00),
        ),
      FeatureItem(
        title: 'Map',
        icon: Icons.location_on_rounded,
        onTap: () => navigateWithOnlineCheck(const MapScreen()),
        backgroundColor: const Color(0xFFF9FBF6),
        iconColor: const Color(0xFF146A35),
      ),
      if (isRetailer || isAdmin)
        FeatureItem(
          title: 'My Shops',
          icon: Icons.storefront_rounded,
          onTap: () => navigateWithOnlineCheck(const ShopsListScreen()),
          backgroundColor: const Color(0xFFF5F8FC),
          iconColor: const Color(0xFF23689E),
        ),
      if (isFarmer || isAdmin)
        FeatureItem(
          title: 'Farm Store',
          icon: Icons.inventory_2_rounded,
          onTap: navigateToFarmStore,
          backgroundColor: const Color(0xFFF7FAF5),
          iconColor: const Color(0xFF356F31),
        ),
      FeatureItem(
        title: 'My reported content',
        icon: Icons.flag_outlined,
        onTap: () => Navigator.push(
          context,
          smoothPageRoute(const MyReportedContentScreen()),
        ),
        backgroundColor: const Color(0xFFFFF8F2),
        iconColor: const Color(0xFFB6641B),
      ),
      FeatureItem(
        title: 'Subsidy',
        icon: Icons.account_balance_wallet_rounded,
        onTap: () =>
            Navigator.push(context, smoothPageRoute(const SubsidyScreen())),
        backgroundColor: const Color(0xFFF9F7FC),
        iconColor: const Color(0xFF6B4594),
      ),
    ];
  }

  Future<void> performManualSync() async {
    final connectivityManager = context.read<ConnectivityController>();

    if (!connectivityManager.isOnline) {
      showSnackBar('No internet connection', AppColors.errorColor, duration: 3);
      return;
    }

    if (connectivityManager.isSyncing) {
      showSnackBar('Sync in progress...', AppColors.infoColor, duration: 2);
      return;
    }

    showSnackBar(
      'Syncing data...',
      AppColors.infoColor,
      duration: 2,
      showProgress: true,
    );

    final result = await connectivityManager.performManualSync();
    if (!mounted) return;

    if (result['success'] == true) {
      showSyncSuccessSnackBar();
      await refreshDashboard();
    } else {
      showSnackBar(
        result['error'] ?? 'Sync failed. Please try again.',
        AppColors.errorColor,
        duration: 3,
      );
    }
  }

  void showSnackBar(
    String message,
    Color backgroundColor, {
    int duration = 3,
    bool showProgress = false,
  }) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            if (showProgress)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
            if (showProgress) const SizedBox(width: 10),
            Expanded(
              child: SmartReTranslator(
                text: message,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: backgroundColor,
        duration: Duration(seconds: duration),
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  void showSyncSuccessSnackBar() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: SmartReTranslator(
          text: 'Full sync completed',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.green,
        duration: Duration(seconds: 3),
        margin: EdgeInsets.all(16),
      ),
    );
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    setState(() => _loggingOut = true);
    try {
      showSnackBar(
        'Finishing active work before logout...',
        AppColors.infoColor,
      );
      await SessionDataService.instance.signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        smoothPageRoute(const LoginScreen()),
        (route) => false,
      );
    } catch (e) {
      if (mounted) {
        showSnackBar(
          e is AppFailure
              ? e.message
              : 'Logout could not finish. Please try again.',
          AppColors.errorColor,
        );
      }
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  void showLogoutConfirmation() {
    final languageService = Provider.of<LanguageController>(
      context,
      listen: false,
    );

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return FutureBuilder<List<String>>(
          future: Future.wait([
            languageService.translate('Confirm Logout'),
            languageService.translate('Are you sure you want to log out?'),
            languageService.translate('Cancel'),
            languageService.translate('Logout'),
          ]),
          builder: (context, snapshot) {
            final translations =
                snapshot.data ??
                [
                  'Confirm Logout',
                  'Are you sure you want to log out?',
                  'Cancel',
                  'Logout',
                ];

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              backgroundColor: Colors.white,
              icon: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.errorColor.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.logout_rounded,
                  color: AppColors.errorColor,
                  size: 32,
                ),
              ),
              title: Text(
                translations[0],
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              content: Text(
                translations[1],
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              actions: [
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: Colors.grey.shade300),
                          ),
                        ),
                        child: Text(
                          translations[2],
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          final navigator = Navigator.of(
                            context,
                            rootNavigator: true,
                          );
                          navigator.pop();

                          await _logout();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.errorColor,
                          foregroundColor: AppColors.textWhite,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 2,
                        ),
                        child: Text(
                          translations[3],
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  void showLanguageSelectionDialog() {
    LanguageSwitcher.showBottomSheet(context);
  }

  void onMenuSelected(String value) {
    switch (value) {
      case 'language':
        showLanguageSelectionDialog();
        break;
      case 'sync':
        performManualSync();
        break;
      case 'feedback':
        Navigator.push(context, smoothPageRoute(const FeedbackScreen()));
        break;
      case 'about':
        Navigator.push(context, smoothPageRoute(const AboutScreen()));
        break;
      case 'blocked_users':
        Navigator.push(context, smoothPageRoute(const AccountSafetyScreen()));
        break;
      case 'account_notices':
        Navigator.push(
          context,
          smoothPageRoute(const AccountSafetyScreen(notices: true)),
        );
        break;
      case 'logout':
        showLogoutConfirmation();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentLanguageCode = Provider.of<LanguageController>(
      context,
    ).currentLocale.languageCode;

    final category = userData?['category']?.toString().toLowerCase() ?? '';
    final isConsumer = category == 'consumer';

    final bool showDashboardSkeleton = isLoadingProfile && userData == null;
    final features = showDashboardSkeleton
        ? const <FeatureItem>[]
        : buildFeatures();

    return AbsorbPointer(
      absorbing: _loggingOut,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppSystemUi.overlayStyle,
        child: Scaffold(
          extendBodyBehindAppBar: true,
          backgroundColor: Colors.transparent,
          body: RefreshIndicator(
            onRefresh: () => refreshDashboard(forceWeatherRefresh: true),
            color: AppColors.primaryGreen,
            backgroundColor: Colors.white,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      DashboardHeroHeader(onMenuSelected: onMenuSelected),
                      const SizedBox(height: 12),
                      if (!isConsumer) ...[
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          child: showDashboardSkeleton
                              ? buildUpcomingNotificationSkeleton()
                              : UpcomingNotificationCard(
                                  key: ValueKey(
                                    'notificationcard$notificationRefreshKey',
                                  ),
                                ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        child: showDashboardSkeleton
                            ? buildFeaturesSkeleton()
                            : buildModernFeatureBoard(
                                features.take(3).toList(),
                                ValueKey(
                                  'primary-$currentLanguageCode-$category',
                                ),
                              ),
                      ),
                      const SizedBox(height: 12),
                      WeatherCard(key: weatherCardKey, useDeviceLocation: true),
                      const SizedBox(height: 10),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        child: showDashboardSkeleton
                            ? buildProfileSkeleton()
                            : ProfileCard(
                                key: const ValueKey('profilecard'),
                                name: userData?['name'] ?? 'Guest User',
                                email: userData?['email'],
                                category: userData?['category'],
                                emailVerified:
                                    userData?['emailverified'] ?? false,
                                profileImagePath: userData?['profileimagepath'],
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    smoothPageRoute(const ProfileScreen()),
                                  ).then((_) => refreshDashboard());
                                },
                              ),
                      ),
                      if (features.length > 3) ...[
                        const SizedBox(height: 16),
                        buildModernFeatureBoard(
                          features.skip(3).toList(),
                          ValueKey('other-$currentLanguageCode-$category'),
                        ),
                      ],
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget buildModernFeatureBoard(List<FeatureItem> features, Key key) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: FeatureGrid(key: key, features: features, spacing: 10),
    );
  }

  Widget buildUpcomingNotificationSkeleton() {
    return Container(
      key: const ValueKey('notificationskeleton'),
      margin: const EdgeInsets.symmetric(horizontal: 14),
      height: 118,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0B3920), Color(0xFF005D2F)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.green.withOpacity(0.14),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFB7D36E), width: 4),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  skeletonLine(width: 100, height: 15, dark: true),
                  const SizedBox(height: 8),
                  skeletonLine(width: 80, height: 12, dark: true),
                  const SizedBox(height: 8),
                  skeletonLine(width: 150, height: 10, dark: true),
                ],
              ),
            ),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white30),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildProfileSkeleton() {
    return Container(
      key: const ValueKey('profileskeleton'),
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFD6DFC7)),
        boxShadow: [
          BoxShadow(
            color: Colors.white,
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: const Color(0xFFE7ECD8),
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                skeletonLine(width: 120, height: 15),
                const SizedBox(height: 8),
                skeletonLine(width: 100, height: 12),
                const SizedBox(height: 8),
                skeletonLine(width: 150, height: 14),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: Color(0xFFF0F5E4),
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildFeaturesSkeleton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(
        key: const ValueKey('featuresskeleton'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFFAFBF5),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFD5DEC5)),
        ),
        child: GridView.builder(
          itemCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.02,
          ),
          itemBuilder: (_, __) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFDCE3CF)),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget skeletonLine({
    required double width,
    required double height,
    bool dark = false,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withOpacity(0.22)
            : AppColors.primaryGreen.withOpacity(0.10),
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

import 'package:agrhi/app/navigation/navigation_service.dart';
import 'package:agrhi/services/boot_sync_service.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/session_data_service.dart';
import 'package:agrhi/services/profile_edits.dart';
import 'package:agrhi/services/profile_sync_service.dart';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:agrhi/views/shared/language_switcher.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/validators.dart';
import 'package:agrhi/core/utils/phone_number_input.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/views/auth/forgot_password_screen.dart';

import 'package:agrhi/core/utils/page_transitions.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.backgroundSync = BootSyncService.run});

  final Future<void> Function({bool profileAlreadyFetched}) backgroundSync;

  static Route<void> route() => smoothPageRoute(const LoginScreen());

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _isLoading = false;
  String _loadingMessage = 'Connecting to AGRHI...';
  Timer? _loginRequestProgressTimer;
  int _loginRequestProgressIndex = 0;
  bool _obscurePassword = true;

  static const List<String> _loginRequestProgressMessages = [
    'Connecting to AGRHI...',
    'Checking your sign-in details...',
    'Waiting for the server response...',
    'Still working. Please keep the app open...',
  ];

  static const Color primaryTextColor = Color(0xFF14332A);
  static const Color secondaryTextColor = Color(0xB214332A);
  static const Color hintTextColor = Color(0x8014332A);

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
      synchronizable: false,
    ),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _preloadTranslations();
    });
  }

  Future<void> _preloadTranslations() async {
    final languageService = Provider.of<LanguageController>(
      context,
      listen: false,
    );

    await languageService.preloadTexts([
      'Sign In',
      'Login Successful',
      'Phone Number',
      'Password',
      "Don't have an account?",
      'Sign Up',
      'Smart Farm Assistant',
      'Invalid phone number or password',
      'Server error. Please try again later',
      'Login failed',
      'No internet connection',
      'Request timeout. Please try again',
      'Enter a valid phone number',
      'Password must be at least 6 characters',
      'Forgot Password?',
      'Welcome back. Please enter your details.',
      'Password is required',
      ..._loginRequestProgressMessages,
      'Preparing your secure sign-in...',
      'Loading your profile...',
    ], highPriority: true);
  }

  @override
  void dispose() {
    _loginRequestProgressTimer?.cancel();
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _fetchUserProfile(String userId) async {
    try {
      final response = await ApiService.instance.get(
        '/profile/getUserDetails/$userId',
        requiresAuth: true,
        timeout: const Duration(seconds: 15),
      );

      if (response.isSuccess) {
        return response.data;
      }
      return null;
    } catch (e) {
      debugPrint('❌ Error fetching profile (${e.runtimeType})');
      return null;
    }
  }

  Future<void> _storeUserProfile(Map<String, dynamic> profileData) async {
    await _storage.write(key: 'user_profile', value: jsonEncode(profileData));
    debugPrint('💾 Profile data stored in secure storage');
  }

  Future<void> _handleLogin() async {
    if (!mounted || _isLoading) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    _loginRequestProgressTimer?.cancel();
    _loginRequestProgressIndex = 0;
    setState(() {
      _isLoading = true;
      _loadingMessage = _loginRequestProgressMessages.first;
    });

    try {
      final phone = normalizePhoneNumber(_phoneController.text);
      final password = _passwordController.text;

      _loginRequestProgressTimer = Timer.periodic(const Duration(seconds: 4), (
        _,
      ) {
        if (!mounted || !_isLoading) return;
        if (_loginRequestProgressIndex <
            _loginRequestProgressMessages.length - 1) {
          _loginRequestProgressIndex++;
        }
        setState(() {
          _loadingMessage =
              _loginRequestProgressMessages[_loginRequestProgressIndex];
        });
      });

      final response = await ApiService.instance.post(
        '/login',
        body: {
          'phone_number': phone,
          'password': password,
          'platform': 'mobile',
        },
        requiresAuth: false,
        timeout: const Duration(seconds: 30),
      );
      _loginRequestProgressTimer?.cancel();
      _loginRequestProgressTimer = null;

      if (!mounted) return;
      if (response.isSuccess) {
        _setLoadingMessage('Preparing your secure sign-in...');
        final responseData = response.data;
        if (responseData is! Map<String, dynamic> ||
            responseData['access_token'] is! String ||
            responseData['refresh_token'] is! String) {
          throw const FormatException('Invalid sign-in response');
        }
        final accessToken = responseData['access_token'] as String;
        final refreshToken = responseData['refresh_token'] as String;

        final decodedToken = JwtDecoder.decode(accessToken);
        final newUser = decodedToken['user_id']?.toString();
        if (newUser == null || newUser.isEmpty) {
          throw StateError('Login response has no user ID');
        }
        await SessionDataService.instance.signIn(
          userId: newUser,
          accessToken: accessToken,
          refreshToken: refreshToken,
        );

        try {
          await _storage.write(
            key: 'phone_number',
            value: decodedToken['phone_number']?.toString(),
          );
          await _storage.write(
            key: 'email',
            value: decodedToken['email']?.toString(),
          );
        } catch (e) {
          debugPrint('❌ Token decode error (${e.runtimeType})');
        }

        try {
          final expiryDate = JwtDecoder.getExpirationDate(accessToken);
          await _storage.write(
            key: 'token_expiry',
            value: expiryDate.toIso8601String(),
          );
        } catch (e) {
          debugPrint('❌ Token expiry decode error (${e.runtimeType})');
        }

        _setLoadingMessage('Loading your profile...');
        final profileData = await _fetchUserProfile(newUser);
        if (!mounted) return;

        if (profileData != null) {
          await ProfileEdits.withStorage(() async {
            if (!await ProfileEdits.hasPendingData() &&
                !await ProfileEdits.hasPendingPhoto()) {
              await _storeUserProfile(profileData);
            }
          });
        }
        if (!mounted) return;

        final picUrl = profileData?['pic_url'];
        // Schedule optional work after navigation has been requested. These
        // futures are observed by the dashboard and owned by the session.
        final hasPhoto =
            picUrl is String && picUrl.isNotEmpty && picUrl != 'no-image';
        final profileRefresh = hasPhoto || profileData == null
            ? Completer<void>()
            : null;
        _showSuccessSnackBar('Login Successful');
        NavigationService.navigateToDashboard(
          context,
          profileRefresh: profileRefresh?.future,
        );

        final sync = widget.backgroundSync(
          profileAlreadyFetched: profileData != null,
        );
        if (hasPhoto) {
          profileRefresh!.complete(
            ProfileSyncService.instance.cacheSignInPhoto(picUrl),
          );
        } else if (profileData == null) {
          profileRefresh!.complete(sync);
        }
        unawaited(sync);
      } else if (response.isUnauthorized) {
        throw const AppFailure(
          'Sign-in failed',
          'Invalid phone number or password',
        );
      } else if (response.statusCode != null && response.statusCode! >= 500) {
        throw const AppFailure(
          'Sign-in unavailable',
          'Server error. Please try again later',
        );
      } else if (response.isOffline) {
        throw const AppFailure(
          'Connection unavailable',
          'Check your internet connection and try again.',
        );
      } else if (response.isTimeout) {
        throw const AppFailure(
          'Taking longer than expected',
          'Request timeout. Please try again',
        );
      } else {
        throw const AppFailure(
          'Sign-in failed',
          'Check your details and try again.',
        );
      }
    } catch (e) {
      if (!mounted) return;

      final errorMessage = AppFailure.from(e).message;

      _showErrorSnackBar(errorMessage);
    } finally {
      _loginRequestProgressTimer?.cancel();
      _loginRequestProgressTimer = null;
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadingMessage = 'Connecting to AGRHI...';
        });
      }
    }
  }

  void _setLoadingMessage(String message) {
    if (!mounted || !_isLoading) return;
    setState(() => _loadingMessage = message);
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: SmartReTranslator(
                text: message,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.successColor,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: SmartReTranslator(
                text: message,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.errorColor,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  InputDecoration _modernInputDecoration({
    required String hintText,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(
        color: hintTextColor,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      prefixIcon: Icon(icon, color: secondaryTextColor, size: 20),
      filled: true,
      fillColor: Colors.white.withOpacity(0.22),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: Colors.white.withOpacity(0.30), width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: AppColors.errorColor, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: AppColors.errorColor, width: 1.5),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: Colors.white.withOpacity(0.18), width: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 24,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.28),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: AutofillGroup(
                      child: Form(
                        key: _formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Center(
                              child: Column(
                                children: [
                                  Container(
                                    width: 92,
                                    height: 92,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.24),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white.withOpacity(0.28),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: ClipOval(
                                        child: Image.asset(
                                          'assets/images/logo.png',
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  const Text(
                                    'AGRHI',
                                    style: TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w800,
                                      color: primaryTextColor,
                                      letterSpacing: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  const SmartReTranslator(
                                    text: 'Smart Farm Assistant',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: secondaryTextColor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 28),
                            const SmartReTranslator(
                              text: 'Sign In',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                color: primaryTextColor,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const SmartReTranslator(
                              text: 'Welcome back. Please enter your details.',
                              style: TextStyle(
                                fontSize: 14,
                                color: secondaryTextColor,
                              ),
                            ),
                            const SizedBox(height: 24),
                            _PhoneNumberField(
                              controller: _phoneController,
                              enabled: !_isLoading,
                              decoration: _modernInputDecoration(
                                hintText: 'Phone Number',
                                icon: Icons.phone_rounded,
                              ),
                            ),
                            const SizedBox(height: 16),
                            _PasswordField(
                              controller: _passwordController,
                              obscurePassword: _obscurePassword,
                              enabled: !_isLoading,
                              onToggleVisibility: () {
                                setState(() {
                                  _obscurePassword = !_obscurePassword;
                                });
                              },
                              decoration: _modernInputDecoration(
                                hintText: 'Password',
                                icon: Icons.lock_rounded,
                              ),
                              onSubmit: _handleLogin,
                            ),
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _isLoading
                                    ? null
                                    : () => Navigator.of(context).push(
                                        ForgotPasswordScreen.route(
                                          loginRoute: LoginScreen.route,
                                        ),
                                      ),
                                style: TextButton.styleFrom(
                                  foregroundColor: primaryTextColor,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 6,
                                  ),
                                ),
                                child: const SmartReTranslator(
                                  text: 'Forgot Password?',
                                  style: TextStyle(
                                    color: primaryTextColor,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _isLoading ? null : _handleLogin,
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 56),
                                  backgroundColor: AppColors.primaryGreen,
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor: AppColors
                                      .primaryGreen
                                      .withOpacity(0.55),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                child: _isLoading
                                    ? Semantics(
                                        liveRegion: true,
                                        child: SmartReTranslator(
                                          text: _loadingMessage,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      )
                                    : const SmartReTranslator(
                                        text: 'Sign In',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 22),
                            Center(
                              child: TextButton(
                                onPressed: _isLoading
                                    ? null
                                    : () => NavigationService.navigateToSignup(
                                        context,
                                      ),
                                child: const SmartReTranslator(
                                  text: 'Create an account',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            Positioned(
              top: 16,
              right: 16,
              child: Material(
                color: Colors.transparent,
                elevation: 8,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.30),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white.withOpacity(0.28)),
                  ),
                  child: const LanguageSwitcher(showAsIcon: true),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhoneNumberField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final InputDecoration decoration;

  const _PhoneNumberField({
    required this.controller,
    required this.enabled,
    required this.decoration,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.phone,
      autofillHints: const [AutofillHints.telephoneNumberNational],
      inputFormatters: [phoneNumberInputFormatter],
      textInputAction: TextInputAction.next,
      validator: Validators.validatePhone,
      enabled: enabled,
      style: const TextStyle(
        color: _LoginScreenState.primaryTextColor,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      decoration: decoration,
    );
  }
}

class _PasswordField extends StatelessWidget {
  final TextEditingController controller;
  final bool obscurePassword;
  final bool enabled;
  final VoidCallback onToggleVisibility;
  final InputDecoration decoration;
  final Future<void> Function() onSubmit;

  const _PasswordField({
    required this.controller,
    required this.obscurePassword,
    required this.enabled,
    required this.onToggleVisibility,
    required this.decoration,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscurePassword,
      autofillHints: const [AutofillHints.password],
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) {
        if (enabled) {
          onSubmit();
        }
      },
      enabled: enabled,
      style: const TextStyle(
        color: _LoginScreenState.primaryTextColor,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      validator: Validators.validateLoginPassword,
      decoration: decoration.copyWith(
        suffixIcon: IconButton(
          tooltip: obscurePassword ? 'Show password' : 'Hide password',
          onPressed: enabled ? onToggleVisibility : null,
          icon: Icon(
            obscurePassword
                ? Icons.visibility_rounded
                : Icons.visibility_off_rounded,
            color: _LoginScreenState.secondaryTextColor,
            size: 20,
          ),
        ),
      ),
    );
  }
}

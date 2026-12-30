import 'package:agrhi/app/navigation/navigation_service.dart';
import 'package:agrhi/services/boot_sync_service.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/services/session_data_service.dart';
import 'package:agrhi/services/profile_edits.dart';
import 'package:agrhi/services/profile_sync_service.dart';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:agrhi/views/auth/auth_page.dart';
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
  String? _errorMessage;

  static const List<String> _loginRequestProgressMessages = [
    'Connecting to AGRHI...',
    'Checking your sign-in details...',
    'Waiting for the server response...',
    'Still working. Please keep the app open...',
  ];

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
      if (mounted) unawaited(_preloadTranslations());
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
      'Sign in to AGRHI',
      'Use the phone number linked to your account.',
      'Create an account',
      'Invalid phone number or password',
      'Server error. Please try again later',
      'Login failed',
      'No internet connection',
      'Request timeout. Please try again',
      'Enter a valid phone number',
      'Password must be at least 6 characters',
      'Forgot Password?',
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
    if (!validateAuthForm(_formKey)) return;

    _loginRequestProgressTimer?.cancel();
    _loginRequestProgressIndex = 0;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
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

        // Schedule optional work after navigation has been requested. These
        // futures are observed by the dashboard and owned by the session.
        final hasPhotoStatus = profileData?.containsKey('pic_url') ?? false;
        final profileRefresh = hasPhotoStatus || profileData == null
            ? Completer<void>()
            : null;
        TextInput.finishAutofillContext();
        _passwordController.clear();
        _showSuccessSnackBar('Login Successful');
        NavigationService.navigateToDashboard(
          context,
          profileRefresh: profileRefresh?.future,
        );

        final sync = widget.backgroundSync(
          profileAlreadyFetched: profileData != null,
        );
        if (hasPhotoStatus) {
          profileRefresh!.complete(
            ProfileSyncService.instance.syncCachedProfilePhoto(),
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
      } else if (response.statusCode == 429) {
        throw const AppFailure(
          'Too many attempts',
          'Too many sign-in attempts. Try again in 15 minutes.',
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

      setState(() => _errorMessage = AppFailure.from(e).message);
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
        backgroundColor: AppColors.primaryGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Sign in to AGRHI',
      intro: 'Use the phone number linked to your account.',
      busy: _isLoading,
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
          key: _formKey,
          onChanged: () {
            if (_errorMessage != null) setState(() => _errorMessage = null);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthFormSection(
                children: [
                  TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    autofillHints: const [
                      AutofillHints.telephoneNumberNational,
                    ],
                    inputFormatters: [phoneNumberInputFormatter],
                    textInputAction: TextInputAction.next,
                    validator: Validators.validatePhone,
                    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                    enabled: !_isLoading,
                    decoration: authInput('Phone Number', Icons.phone_outlined),
                  ),
                  AuthPasswordField(
                    controller: _passwordController,
                    enabled: !_isLoading,
                    validator: Validators.validateLoginPassword,
                    label: 'Password',
                    autofillHint: AutofillHints.password,
                    onSubmitted: _handleLogin,
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: _isLoading
                          ? null
                          : () {
                              FocusManager.instance.primaryFocus?.unfocus();
                              Navigator.of(context).push(
                                ForgotPasswordScreen.route(
                                  loginRoute: LoginScreen.route,
                                ),
                              );
                            },
                      child: const SmartReTranslator(text: 'Forgot Password?'),
                    ),
                  ),
                  if (_errorMessage case final message?)
                    AuthFormError(message: message),
                  AuthSubmitButton(
                    label: 'Sign In',
                    progressMessage: _isLoading ? _loadingMessage : null,
                    onPressed: _handleLogin,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _isLoading
                    ? null
                    : () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        NavigationService.navigateToSignup(context);
                      },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  foregroundColor: AppColors.primaryGreen,
                  side: const BorderSide(color: Color(0xFF9DB69E)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                child: const SmartReTranslator(
                  text: 'Create an account',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

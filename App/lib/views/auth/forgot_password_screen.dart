import 'package:agrhi/core/utils/phone_number_input.dart';
import 'package:agrhi/core/utils/validators.dart';
// lib/views/auth/forgot_password_screen.dart

import 'package:flutter/material.dart';

import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/services/api_service.dart';

import 'package:agrhi/core/utils/page_transitions.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.loginRoute});

  final Route<void> Function() loginRoute;

  static Route<void> route({required Route<void> Function() loginRoute}) =>
      smoothPageRoute(ForgotPasswordScreen(loginRoute: loginRoute));

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final TextEditingController _mobileController = TextEditingController();

  bool _isLoading = false;
  bool _requestSent = false;
  @override
  void dispose() {
    _mobileController.dispose();
    super.dispose();
  }

  Future<void> _sendResetRequest() async {
    if (_isLoading) return;
    final mobile = normalizePhoneNumber(_mobileController.text);

    if (Validators.validateResetPhone(mobile) != null) {
      _showError('Please enter a valid 10-digit mobile number');
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final response = await ApiService.instance.post(
        '/forgot-password/request',
        body: {'mobile': mobile},
        requiresAuth: false,
        timeout: const Duration(seconds: 30),
      );

      if (!mounted) return;

      final data = response.data;

      if (response.isSuccess && data is Map && data['success'] == true) {
        setState(() => _requestSent = true);
      } else if (response.statusCode == 429) {
        _showError('Too many requests. Try again later.');
      } else {
        _showError('Could not request a reset link. Please try again.');
      }
    } catch (e) {
      debugPrint('❌ Reset request error (${e.runtimeType})');

      if (mounted) {
        _showError('Connection error. Please try again.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Colors.white,
              size: 21,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SmartReTranslator(
                text: message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.errorColor,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Widget _buildHeaderIcon() {
    final bool success = _requestSent;

    return Container(
      width: 92,
      height: 92,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: success
            ? AppColors.successColor.withOpacity(0.10)
            : AppColors.primaryGreen.withOpacity(0.10),
      ),
      child: Center(
        child: Container(
          width: 70,
          height: 70,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: success
                ? AppColors.successColor.withOpacity(0.15)
                : AppColors.primaryGreen.withOpacity(0.15),
          ),
          child: Icon(
            success ? Icons.mark_email_read_rounded : Icons.lock_reset_rounded,
            size: 38,
            color: success ? AppColors.successColor : AppColors.primaryGreen,
          ),
        ),
      ),
    );
  }

  Widget _buildMobileField() {
    return TextFormField(
      controller: _mobileController,
      keyboardType: TextInputType.phone,
      inputFormatters: [phoneNumberInputFormatter],
      enabled: !_isLoading,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(
        counterText: '',
        label: const SmartReTranslator(
          text: 'Mobile Number',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        prefixIcon: const Icon(
          Icons.phone_outlined,
          color: AppColors.primaryGreen,
        ),
        filled: true,
        fillColor: AppColors.primaryGreen.withOpacity(0.025),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: AppColors.primaryGreen.withOpacity(0.20),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: AppColors.primaryGreen.withOpacity(0.20),
          ),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          borderSide: BorderSide(color: AppColors.primaryGreen, width: 1.8),
        ),
      ),
    );
  }

  Widget _buildPrimaryButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _sendResetRequest,
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 54),
          backgroundColor: AppColors.primaryGreen,
          disabledBackgroundColor: AppColors.primaryGreen.withOpacity(0.45),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.email_outlined, size: 20),
            SizedBox(width: 9),
            Flexible(
              child: SmartReTranslator(
                text: 'Send Reset Link',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuccessContent() {
    return Column(
      children: [
        const SmartReTranslator(
          text:
              'If this number is registered, a reset link will be sent to the associated email address.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textSecondary,
            height: 1.4,
          ),
          textAlign: TextAlign.center,
        ),

        const SizedBox(height: 18),

        const SmartReTranslator(
          text:
              'Check your inbox and spam folder for password reset instructions.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textSecondary,
            height: 1.5,
          ),
          textAlign: TextAlign.center,
        ),

        const SizedBox(height: 28),

        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () {
              Navigator.of(
                context,
              ).pushAndRemoveUntil(widget.loginRoute(), (route) => false);
            },
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 54),
              backgroundColor: AppColors.successColor,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.login_rounded, size: 20),
                SizedBox(width: 9),
                Flexible(
                  child: SmartReTranslator(
                    text: 'Back to Login',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRequestContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SmartReTranslator(
          text:
              'Enter your registered mobile number to receive a password reset link via email.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textSecondary,
            height: 1.5,
          ),
          textAlign: TextAlign.center,
        ),

        const SizedBox(height: 28),

        _buildMobileField(),

        const SizedBox(height: 22),

        _buildPrimaryButton(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: BackAppBar(
        title: 'Forgot Password',
        onBackPressed: () {
          Navigator.of(context).pop();
        },
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 30,
                      height: 30,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.8,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          AppColors.primaryGreen,
                        ),
                      ),
                    ),
                    SizedBox(height: 16),
                    SmartReTranslator(
                      text: 'Processing...',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              )
            : SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 36, 24, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: Column(
                      children: [
                        _buildHeaderIcon(),

                        const SizedBox(height: 24),

                        SmartReTranslator(
                          text: _requestSent
                              ? 'Check Your Email'
                              : 'Reset Your Password',
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 9),

                        if (_requestSent)
                          _buildSuccessContent()
                        else
                          _buildRequestContent(),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

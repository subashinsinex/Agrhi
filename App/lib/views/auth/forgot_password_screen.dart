import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/core/utils/phone_number_input.dart';
import 'package:agrhi/core/utils/validators.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/views/auth/auth_page.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.loginRoute, this.api});

  final Route<void> Function() loginRoute;
  final ApiService? api;

  static Route<void> route({required Route<void> Function() loginRoute}) =>
      smoothPageRoute(ForgotPasswordScreen(loginRoute: loginRoute));

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _mobileController = TextEditingController();
  bool _busy = false;
  bool _requestSent = false;
  String? _error;

  @override
  void dispose() {
    _mobileController.dispose();
    super.dispose();
  }

  Future<void> _sendResetRequest() async {
    if (_busy || !validateAuthForm(_formKey)) return;
    final mobile = normalizePhoneNumber(_mobileController.text);
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final response = await (widget.api ?? ApiService.instance).post(
        '/forgot-password/request',
        body: {'mobile': mobile},
        requiresAuth: false,
        timeout: const Duration(seconds: 30),
      );
      if (!mounted) return;

      final data = response.data;
      if (response.isSuccess && data is Map && data['success'] == true) {
        setState(() => _requestSent = true);
        return;
      }

      final message = switch (response) {
        _ when response.statusCode == 429 =>
          'Too many requests. Try again later.',
        _ when response.isOffline =>
          'Check your internet connection and try again.',
        _ when response.isTimeout => 'The request timed out. Please try again.',
        _ => 'Could not request a reset link. Please try again.',
      };
      setState(() => _error = message);
    } catch (error) {
      if (mounted) setState(() => _error = AppFailure.from(error).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _returnToSignIn() {
    FocusManager.instance.primaryFocus?.unfocus();
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacement(widget.loginRoute());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: _requestSent ? 'Check your email' : 'Reset your password',
      intro: _requestSent
          ? null
          : 'Enter the mobile number linked to your AGRHI account.',
      busy: _busy,
      onBack: _returnToSignIn,
      child: _requestSent ? _receipt(context) : _form(),
    );
  }

  Widget _form() => Form(
    key: _formKey,
    child: AuthFormSection(
      children: [
        TextFormField(
          controller: _mobileController,
          enabled: !_busy,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.telephoneNumberNational],
          inputFormatters: [phoneNumberInputFormatter],
          validator: Validators.validateResetPhone,
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onFieldSubmitted: (_) => _sendResetRequest(),
          decoration: authInput('Mobile number', Icons.phone_outlined),
        ),
        if (_error case final error?) AuthFormError(message: error),
        AuthSubmitButton(
          label: 'Send reset link',
          progressMessage: _busy ? 'Requesting reset link...' : null,
          onPressed: _sendResetRequest,
        ),
        TextButton(
          onPressed: _busy ? null : _returnToSignIn,
          child: const SmartReTranslator(text: 'Back to sign in'),
        ),
      ],
    ),
  );

  Widget _receipt(BuildContext context) => AuthFormSection(
    children: [
      const Align(
        alignment: AlignmentDirectional.centerStart,
        child: Icon(
          Icons.mark_email_read_outlined,
          color: AppColors.primaryGreen,
          size: 28,
        ),
      ),
      Semantics(
        liveRegion: true,
        child: SmartReTranslator(
          text:
              'If this number is registered, we’ll send a reset link to the email on the account.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
      const SmartReTranslator(
        text: 'Check your inbox and spam folder for the link.',
      ),
      AuthSubmitButton(label: 'Back to sign in', onPressed: _returnToSignIn),
      TextButton(
        onPressed: () {
          _mobileController.clear();
          setState(() => _requestSent = false);
        },
        child: const SmartReTranslator(text: 'Use a different number'),
      ),
    ],
  );
}

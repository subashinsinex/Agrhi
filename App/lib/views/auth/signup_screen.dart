import 'dart:async';

import 'package:agrhi/app/navigation/navigation_service.dart';
import 'package:agrhi/core/utils/text_input.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:agrhi/views/auth/auth_page.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/views/features/about_screen.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/validators.dart';
import 'package:agrhi/core/utils/phone_number_input.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/publishing_terms.dart';
import 'package:agrhi/views/shared/publishing_terms_dialog.dart';

import 'package:agrhi/core/utils/page_transitions.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  static Route<void> route() => smoothPageRoute(const SignupScreen());

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  final TextEditingController _dobController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _pincodeController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;
  String _progressMessage = 'Checking registration terms...';
  DateTime? _selectedDate;
  String? _selectedCategoryId;

  static const _categories = [
    (id: '582d0c0c-8bf2-4753-8c6c-1a398930b0e7', name: 'Farmer'),
    (id: 'c944ecb8-524d-483f-9610-ed9e2e985e49', name: 'Expert'),
    (id: 'c7f2d8e1-9a54-4a6c-8e37-5d2b1f8c4e12', name: 'Retailer'),
    (id: 'a3e9a9b4-4c2d-4b1f-9b3b-23f5c4a7d901', name: 'Consumer'),
  ];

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
      'Create Account',
      'Full Name',
      'Phone Number',
      'Email Address',
      'Password',
      'Confirm Password',
      'Date of Birth',
      'Address',
      'Postal Code',
      'Account type',
      'Personal details',
      'Location',
      'Account security',
      'Use at least 8 characters, including an uppercase letter, a lowercase letter and a number.',
      'Checking registration terms...',
      'Creating your account...',
      'Account created successfully!',
      'Already have an account?',
      'Sign In',
      'Sign Up',
      'Farmer',
      'Expert',
      'Retailer',
      'Consumer',
      'Please select a category',
      'Please enter your email',
      'Enter a valid email address',
      'Please select your date of birth',
      'Please enter your address',
      'Address must be at least 10 characters',
      'Please enter Postal Code',
      'Postal Code must be 6 digits',
      'User already exists with this phone number or email',
      'Server error. Please try again later',
      'No internet connection',
      'Request timeout. Please try again',
      'Please accept the Terms & Conditions',
      'I agree to the AGRHI Terms & Conditions',
      'Terms & Conditions',
      'Privacy Policy',
    ], highPriority: true);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _dobController.dispose();
    _addressController.dispose();
    _pincodeController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? DateTime(2000),
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primaryGreen,
              onPrimary: Colors.white,
              onSurface: AppColors.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );

    if (!mounted || picked == null || picked == _selectedDate) return;
    _selectedDate = picked;
    _dobController.text = MaterialLocalizations.of(
      context,
    ).formatMediumDate(picked);
  }

  Future<void> _handleSignup() async {
    if (!mounted || _isLoading) return;
    if (!validateAuthForm(_formKey)) return;
    final dob = _selectedDate;
    final category = _selectedCategoryId;
    if (dob == null || category == null) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _progressMessage = 'Checking registration terms...';
    });

    try {
      final current = await ApiService.instance.get(
        '/terms/current',
        requiresAuth: false,
        timeout: const Duration(seconds: 5),
      );
      if (!mounted) return;
      final data = current.data;
      final policy = current.isSuccess && data is Map
          ? PublishingPolicy.parse(data['policy'])
          : null;
      if (policy != null) {
        final accepted = await showPublishingTerms(
          context,
          policy,
          signup: true,
        );
        if (!mounted) return;
        if (!accepted) return;
      }

      setState(() => _progressMessage = 'Creating your account...');
      final response = await ApiService.instance.post(
        '/profile/createUser',
        body: {
          'name': normalizeTextInput(_nameController.text),
          'dob': DateFormat('yyyy-MM-dd', 'en').format(dob),
          'address': normalizeTextInput(_addressController.text),
          'pincode': normalizePhoneNumber(_pincodeController.text),
          'phone_number': normalizePhoneNumber(_phoneController.text),
          'email': normalizeTextInput(_emailController.text),
          'password': _passwordController.text,
          'category_id': category,
          if (policy != null) 'termsAcceptance': policy.acceptance,
        },
        requiresAuth: false,
        timeout: const Duration(seconds: 30),
      );

      if (response.isSuccess || response.statusCode == 201) {
        if (!mounted) return;

        TextInput.finishAutofillContext();
        _passwordController.clear();
        _confirmPasswordController.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: SmartReTranslator(
                    text: 'Account created successfully!',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
            backgroundColor: AppColors.primaryGreen,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            duration: const Duration(seconds: 2),
          ),
        );

        if (mounted) {
          NavigationService.navigateToLogin(context);
        }
      } else {
        String errorMessage;

        if (response.statusCode == 409) {
          errorMessage = 'User already exists with this phone number or email';
        } else if (response.statusCode != null && response.statusCode! >= 500) {
          errorMessage = 'Server error. Please try again later';
        } else if (response.isOffline) {
          errorMessage = 'No internet connection';
        } else if (response.isTimeout) {
          errorMessage = 'Request timeout. Please try again';
        } else {
          errorMessage = 'Check your details and try again.';
        }

        throw AppFailure('Unable to create account', errorMessage);
      }
    } catch (e) {
      if (!mounted) return;

      setState(() => _errorMessage = AppFailure.from(e).message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _returnToLogin() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      NavigationService.navigateToLogin(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Create Account',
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
            spacing: 12,
            children: [
              AuthFormSection(
                title: 'Personal details',
                children: [
                  _input(
                    controller: _nameController,
                    label: 'Full Name',
                    icon: Icons.person_outline_rounded,
                    keyboardType: TextInputType.name,
                    capitalization: TextCapitalization.words,
                    autofillHint: AutofillHints.name,
                    validator: Validators.validateName,
                  ),
                  _input(
                    controller: _phoneController,
                    label: 'Phone Number',
                    icon: Icons.phone_outlined,
                    keyboardType: TextInputType.phone,
                    autofillHint: AutofillHints.telephoneNumberNational,
                    inputFormatters: [phoneNumberInputFormatter],
                    validator: Validators.validatePhone,
                  ),
                  _input(
                    controller: _emailController,
                    label: 'Email Address',
                    icon: Icons.mail_outline_rounded,
                    keyboardType: TextInputType.emailAddress,
                    autofillHint: AutofillHints.email,
                    validator: Validators.validateEmail,
                  ),
                  TextFormField(
                    controller: _dobController,
                    enabled: !_isLoading,
                    readOnly: true,
                    enableInteractiveSelection: false,
                    onTap: _isLoading ? null : _selectDate,
                    validator: (_) => _selectedDate == null
                        ? 'Please select your date of birth'
                        : null,
                    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                    decoration:
                        authInput(
                          'Date of Birth',
                          Icons.calendar_today_outlined,
                        ).copyWith(
                          suffixIcon: const Icon(Icons.expand_more_rounded),
                        ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCategoryId,
                    isExpanded: true,
                    borderRadius: BorderRadius.circular(12),
                    icon: const Icon(Icons.expand_more_rounded),
                    dropdownColor: Colors.white,
                    decoration: authInput('Account type', Icons.badge_outlined),
                    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                    validator: (value) =>
                        value == null ? 'Please select a category' : null,
                    onChanged: _isLoading
                        ? null
                        : (value) => _selectedCategoryId = value,
                    items: [
                      for (final category in _categories)
                        DropdownMenuItem(
                          value: category.id,
                          child: SmartReTranslator(text: category.name),
                        ),
                    ],
                  ),
                ],
              ),
              AuthFormSection(
                title: 'Location',
                children: [
                  _input(
                    controller: _addressController,
                    label: 'Address',
                    icon: Icons.home_outlined,
                    keyboardType: TextInputType.multiline,
                    capitalization: TextCapitalization.sentences,
                    autofillHint: AutofillHints.fullStreetAddress,
                    validator: Validators.validateAddress,
                    maxLines: 2,
                  ),
                  _input(
                    controller: _pincodeController,
                    label: 'Postal Code',
                    icon: Icons.location_on_outlined,
                    keyboardType: TextInputType.number,
                    autofillHint: AutofillHints.postalCode,
                    inputFormatters: [phoneNumberInputFormatter],
                    validator: Validators.validatePincode,
                  ),
                ],
              ),
              AuthFormSection(
                title: 'Account security',
                children: [
                  AuthPasswordField(
                    controller: _passwordController,
                    enabled: !_isLoading,
                    validator: Validators.validatePassword,
                    label: 'Password',
                    autofillHint: AutofillHints.newPassword,
                  ),
                  SmartReTranslator(
                    text:
                        'Use at least 8 characters, including an uppercase letter, a lowercase letter and a number.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  AuthPasswordField(
                    controller: _confirmPasswordController,
                    enabled: !_isLoading,
                    validator: (value) => Validators.validateConfirmPassword(
                      value,
                      _passwordController.text,
                    ),
                    label: 'Confirm Password',
                    autofillHint: AutofillHints.newPassword,
                    confirmation: true,
                    onSubmitted: _handleSignup,
                  ),
                ],
              ),
              AuthFormSection(children: [_buildTerms()]),
              if (_errorMessage case final message?)
                AuthFormError(message: message),
              AuthSubmitButton(
                label: 'Sign Up',
                progressMessage: _isLoading ? _progressMessage : null,
                onPressed: _handleSignup,
              ),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const SmartReTranslator(text: 'Already have an account?'),
                  TextButton(
                    onPressed: _isLoading ? null : _returnToLogin,
                    child: const SmartReTranslator(text: 'Sign In'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _input({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required TextInputType keyboardType,
    required String autofillHint,
    required FormFieldValidator<String> validator,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    int maxLines = 1,
  }) {
    return TextFormField(
      controller: controller,
      enabled: !_isLoading,
      keyboardType: keyboardType,
      textCapitalization: capitalization,
      autofillHints: [autofillHint],
      inputFormatters: inputFormatters,
      textInputAction: maxLines == 1
          ? TextInputAction.next
          : TextInputAction.newline,
      validator: validator,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      decoration: authInput(label, icon),
      minLines: maxLines > 1 ? 1 : null,
      maxLines: maxLines,
    );
  }

  Widget _buildTerms() {
    return FormField<bool>(
      initialValue: false,
      enabled: !_isLoading,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      validator: (accepted) =>
          accepted == true ? null : 'Please accept the Terms & Conditions',
      builder: (field) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: field.value ?? false,
              onChanged: _isLoading ? null : field.didChange,
              title: const SmartReTranslator(
                text: 'I agree to the AGRHI Terms & Conditions',
              ),
            ),
            if (field.errorText case final error?)
              AuthFormError(message: error),
            Wrap(
              spacing: 5,
              children: [
                TextButton(
                  onPressed: _isLoading
                      ? null
                      : () => AboutScreen.showTermsSheet(context),
                  child: const SmartReTranslator(text: 'Terms & Conditions'),
                ),
                TextButton(
                  onPressed: _isLoading
                      ? null
                      : () => AboutScreen.showPrivacySheet(context),
                  child: const SmartReTranslator(text: 'Privacy Policy'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

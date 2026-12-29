import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/pending_work_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
// lib/views/features/delete_account.dart

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/views/auth/email_verify_screen.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';

class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key}) : api = null, hasPendingWork = null;

  @visibleForTesting
  const DeleteAccountScreen.withServices({
    super.key,
    required this.api,
    required this.hasPendingWork,
  });

  final ApiService? api;
  final Future<bool> Function()? hasPendingWork;

  static Route<bool> route() =>
      smoothPageRoute<bool>(const DeleteAccountScreen());

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  ApiService get _api => widget.api ?? ApiService.instance;
  Future<bool> _hasPendingWork() =>
      (widget.hasPendingWork ?? PendingWorkService.hasPendingWork)();

  static const _receiptKey = 'account_deletion_receipt';
  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
      synchronizable: false,
    ),
  );

  final List<TextEditingController> _otpControllers = List.generate(
    6,
    (_) => TextEditingController(),
  );

  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());

  bool _isInitializing = true;
  bool _isSendingOTP = false;
  bool _isVerifyingOTP = false;
  bool _isSubmittingRequest = false;

  bool _emailVerified = false;
  bool _otpSent = false;
  bool _otpVerified = false;
  bool _requestSubmitted = false;

  String? _fullEmail;
  String? _emailHint;
  String? _deletionVerificationToken;
  String? _receipt;
  String _deletionState = 'queued';
  bool _canCancel = false;
  DateTime? _cancelUntil;
  bool _checkingRequest = false;
  Timer? _requestTimer;
  final _accountGeneration = SessionCoordinator.instance.generation;

  int _attemptsRemaining = 5;
  int _cooldownSeconds = 0;
  int _expiresIn = 0;

  Timer? _cooldownTimer;
  Timer? _expiryTimer;

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _expiryTimer?.cancel();
    _requestTimer?.cancel();

    for (final controller in _otpControllers) {
      controller.dispose();
    }

    for (final node in _otpFocusNodes) {
      node.dispose();
    }

    super.dispose();
  }

  Future<void> _loadAccount() async {
    try {
      final profileJson = await _storage.read(key: 'user_profile');

      if (profileJson == null || profileJson.isEmpty) {
        if (mounted) {
          _showError('Account information could not be loaded.');
        }
        return;
      }

      final profileData = jsonDecode(profileJson) as Map<String, dynamic>;
      final storedReceipt = await _storage.read(key: _receiptKey);
      if (!mounted ||
          _accountGeneration != SessionCoordinator.instance.generation) {
        return;
      }

      setState(() {
        _fullEmail = profileData['email']?.toString();
        _emailVerified =
            profileData['email_verified'] == true ||
            profileData['emailverified'] == true;
        if (storedReceipt != null) {
          _receipt = storedReceipt;
          _requestSubmitted = true;
        }
      });
      if (storedReceipt != null) _startRequestMonitoring();
    } catch (e) {
      debugPrint('DELETE_ACCOUNT_PROFILE_ERROR (${e.runtimeType})');

      if (mounted) {
        _showError('Unable to load your account information.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isInitializing = false;
        });
      }
    }
  }

  Future<String?> _readToken() async {
    try {
      final token = await _storage.read(key: 'access_token');
      if (_accountGeneration != SessionCoordinator.instance.generation) {
        return null;
      }

      if (token == null || token.isEmpty) {
        _showError('Please log in again.');
        return null;
      }

      return token;
    } catch (e) {
      debugPrint('DELETE_ACCOUNT_TOKEN_ERROR (${e.runtimeType})');
      _showError('Unable to access your login session.');
      return null;
    }
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map<String, dynamic>) {
        if (response.statusCode == 410 &&
            decoded['code'] == 'ACCOUNT_REMOVAL') {
          SessionCoordinator.instance.signalAccountRemoval(_accountGeneration);
        }
        return decoded;
      }
    } catch (_) {}

    return <String, dynamic>{};
  }

  Future<void> _sendOTP() async {
    if (_isSendingOTP || !_emailVerified) return;

    setState(() {
      _isSendingOTP = true;
    });

    try {
      final token = await _readToken();
      if (token == null) return;

      final response = await _api.sendAccountRequest(
        'POST',
        '/account-deletion/send-otp',
        token,
      );

      final data = _decodeResponse(response);

      if (response.statusCode == 200 && data['success'] == true) {
        if (!mounted) return;

        setState(() {
          _emailHint = data['emailHint']?.toString();
          _expiresIn = _readInt(data['expiresIn'], 600);
          _cooldownSeconds = _readInt(data['cooldownSeconds'], 60);
          _attemptsRemaining = _readInt(data['attemptsRemaining'], 5);
          _otpSent = true;
          _otpVerified = false;
          _deletionVerificationToken = null;
        });

        _clearOTP();
        _startCooldownTimer();
        _startExpiryTimer();

        _showSuccess('Verification code sent to $_displayEmail.');

        await Future.delayed(const Duration(milliseconds: 250));

        if (mounted) {
          _otpFocusNodes.first.requestFocus();
        }
      } else {
        _showError('Unable to send the verification code.');
      }
    } on TimeoutException {
      _showError('The request timed out. Please try again.');
    } catch (e) {
      debugPrint('DELETE_ACCOUNT_SEND_OTP_ERROR (${e.runtimeType})');
      _showError('Connection error. Please try again.');
    } finally {
      if (mounted) {
        setState(() {
          _isSendingOTP = false;
        });
      }
    }
  }

  Future<void> _resendOTP() async {
    if (_isSendingOTP || _cooldownSeconds > 0 || _otpVerified) return;

    setState(() {
      _isSendingOTP = true;
    });

    try {
      final token = await _readToken();
      if (token == null) return;

      final response = await _api.sendAccountRequest(
        'POST',
        '/account-deletion/resend-otp',
        token,
      );

      final data = _decodeResponse(response);

      if (response.statusCode == 200 && data['success'] == true) {
        if (!mounted) return;

        setState(() {
          _emailHint = data['emailHint']?.toString() ?? _emailHint;
          _expiresIn = _readInt(data['expiresIn'], 600);
          _cooldownSeconds = _readInt(data['cooldownSeconds'], 60);
          _attemptsRemaining = _readInt(data['attemptsRemaining'], 5);
          _otpSent = true;
          _otpVerified = false;
          _deletionVerificationToken = null;
        });

        _clearOTP();
        _startCooldownTimer();
        _startExpiryTimer();

        _showSuccess('A new verification code was sent to $_displayEmail.');

        await Future.delayed(const Duration(milliseconds: 200));

        if (mounted) {
          _otpFocusNodes.first.requestFocus();
        }
      } else {
        _showError('Unable to resend the verification code.');
      }
    } on TimeoutException {
      _showError('The request timed out. Please try again.');
    } catch (e) {
      debugPrint('DELETE_ACCOUNT_RESEND_OTP_ERROR (${e.runtimeType})');
      _showError('Connection error. Please try again.');
    } finally {
      if (mounted) {
        setState(() {
          _isSendingOTP = false;
        });
      }
    }
  }

  Future<void> _verifyOTP() async {
    if (_isVerifyingOTP || _otpVerified || _expiresIn <= 0) return;

    final otp = _otpControllers.map((controller) => controller.text).join();

    if (otp.length != 6) {
      _showError('Please enter all 6 digits.');
      return;
    }

    setState(() {
      _isVerifyingOTP = true;
    });

    try {
      final token = await _readToken();
      if (token == null) return;

      final response = await _api.sendAccountRequest(
        'POST',
        '/account-deletion/verify-otp',
        token,
        body: {'otp': otp},
      );

      final data = _decodeResponse(response);

      if (response.statusCode == 200 && data['success'] == true) {
        if (!mounted) return;

        _cooldownTimer?.cancel();
        _expiryTimer?.cancel();

        setState(() {
          _otpVerified = true;
          _attemptsRemaining = _readInt(
            data['attemptsRemaining'],
            _attemptsRemaining,
          );
          _deletionVerificationToken =
              data['verificationToken']?.toString() ??
              data['deletionToken']?.toString();
        });

        FocusScope.of(context).unfocus();
        _showSuccess('Identity verified successfully.');
      } else {
        if (!mounted) return;

        setState(() {
          _attemptsRemaining = _readInt(
            data['attemptsRemaining'],
            (_attemptsRemaining - 1).clamp(0, 5),
          );
        });

        _clearOTP();
        _showError('Invalid verification code.');

        if (_attemptsRemaining > 0) {
          _otpFocusNodes.first.requestFocus();
        }
      }
    } on TimeoutException {
      _showError('The request timed out. Please try again.');
    } catch (e) {
      debugPrint('DELETE_ACCOUNT_VERIFY_OTP_ERROR (${e.runtimeType})');
      _showError('Connection error. Please try again.');
    } finally {
      if (mounted) {
        setState(() {
          _isVerifyingOTP = false;
        });
      }
    }
  }

  Future<void> _confirmAndSubmitRequest() async {
    if (!_otpVerified || _isSubmittingRequest) return;

    try {
      if (await _hasPendingWork()) {
        _showError(
          'Sync your saved changes and retry pending uploads before requesting deletion.',
        );
        return;
      }
    } catch (_) {
      _showError(
        'Could not check saved work. Try again before requesting deletion.',
      );
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          scrollable: true,
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: AppColors.errorColor,
                size: 25,
              ),
              SizedBox(width: 10),
              Expanded(
                child: SmartReTranslator(
                  text: 'Confirm Account Deletion',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: const SmartReTranslator(
            text:
                'Your account and associated data will be permanently deleted. '
                'You can cancel within seven days of confirming. '
                'Account access ends when processing starts.',
            style: TextStyle(
              fontSize: 13,
              height: 1.55,
              color: AppColors.textSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const SmartReTranslator(
                text: 'Keep Account',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.errorColor,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const SmartReTranslator(
                text: 'Submit Request',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      await _submitDeletionRequest();
    }
  }

  Future<void> _submitDeletionRequest() async {
    if (!_otpVerified || _isSubmittingRequest) return;

    setState(() {
      _isSubmittingRequest = true;
    });

    try {
      final token = await _readToken();
      if (token == null) return;

      if (await _hasPendingWork()) {
        _showError('Sync your saved changes before requesting deletion.');
        return;
      }
      if (_accountGeneration != SessionCoordinator.instance.generation) return;
      final body = <String, dynamic>{'confirmed': true};

      if (_deletionVerificationToken != null &&
          _deletionVerificationToken!.isNotEmpty) {
        body['verificationToken'] = _deletionVerificationToken;
      }

      final response = await _api.sendAccountRequest(
        'POST',
        '/account-deletion/request',
        token,
        body: body,
      );
      if (!mounted ||
          _accountGeneration != SessionCoordinator.instance.generation) {
        return;
      }

      final data = _decodeResponse(response);

      if (response.statusCode == 202 &&
          data['success'] == true &&
          data['receipt'] is String) {
        if (!mounted) return;

        _cooldownTimer?.cancel();
        _expiryTimer?.cancel();
        FocusScope.of(context).unfocus();

        setState(() {
          _requestSubmitted = true;
          _receipt = data['receipt'] as String;
          _deletionState = data['state']?.toString() ?? 'queued';
          _canCancel = data['canCancel'] == true;
          _cancelUntil = DateTime.tryParse(
            data['cancelUntil']?.toString() ?? '',
          );
          _deletionVerificationToken = null;
        });

        _clearOTP();

        _showSuccess('Your account deletion request has been submitted.');
        await SessionCoordinator.instance
            .run(() async {
              if (_accountGeneration ==
                  SessionCoordinator.instance.generation) {
                await _storage.write(
                  key: _receiptKey,
                  value: data['receipt'] as String,
                );
              }
            })
            .catchError((Object _) {});
        if (mounted) _startRequestMonitoring();
      } else {
        _showError(
          'Unable to submit your account deletion request right now. Please try again later.',
        );
      }
    } on TimeoutException {
      _showError('The request timed out. Please try again.');
    } catch (e) {
      debugPrint('DELETE_ACCOUNT_REQUEST_ERROR (${e.runtimeType})');
      _showError(
        'Unable to submit your account deletion request right now. Please try again later.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSubmittingRequest = false;
        });
      }
    }
  }

  void _startRequestMonitoring() {
    _requestTimer?.cancel();
    _requestTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _updateRequest(quiet: true),
    );
    unawaited(_updateRequest(quiet: true));
  }

  Future<void> _updateRequest({bool cancel = false, bool quiet = false}) async {
    final receipt = _receipt;
    if (receipt == null ||
        _checkingRequest ||
        _accountGeneration != SessionCoordinator.instance.generation) {
      return;
    }
    setState(() => _checkingRequest = true);
    try {
      final result = await _api.post(
        'account-deletion/${cancel ? 'cancel' : 'status'}',
        body: {'receipt': receipt},
        requiresAuth: false,
      );
      if (!mounted ||
          _accountGeneration != SessionCoordinator.instance.generation) {
        return;
      }
      final data = result.data;
      if (!result.isSuccess || data is! Map || data['state'] is! String) {
        if (!quiet) {
          _showError(
            'Could not update this request. Refresh its status and try again.',
          );
        }
        return;
      }
      final state = data['state'] as String;
      setState(() {
        _deletionState = state;
        _canCancel = data['canCancel'] == true;
        _cancelUntil = DateTime.tryParse(data['cancelUntil']?.toString() ?? '');
      });
      if (state != 'queued') _requestTimer?.cancel();
      if (state == 'canceled') {
        await SessionCoordinator.instance
            .run(() async {
              if (_accountGeneration ==
                  SessionCoordinator.instance.generation) {
                await _storage.delete(key: _receiptKey);
              }
            })
            .catchError((Object _) {});
      }
      if (state == 'processing' || state == 'cleanup' || state == 'completed') {
        SessionCoordinator.instance.signalAccountRemoval(_accountGeneration);
      }
    } finally {
      if (mounted) setState(() => _checkingRequest = false);
    }
  }

  Future<void> _openEmailVerification() async {
    final verified = await Navigator.of(
      context,
    ).push(EmailVerifyScreen.route());

    if (verified == true && mounted) {
      setState(() {
        _emailVerified = true;
      });

      await _loadAccount();
    }
  }

  void _clearOTP() {
    for (final controller in _otpControllers) {
      controller.clear();
    }
  }

  void _onOTPChanged(int index, String value) {
    if (value.isNotEmpty && index < 5) {
      _otpFocusNodes[index + 1].requestFocus();
      return;
    }

    if (value.isEmpty && index > 0) {
      _otpFocusNodes[index - 1].requestFocus();
      return;
    }

    if (index == 5 && value.isNotEmpty) {
      FocusScope.of(context).unfocus();
    }
  }

  void _startCooldownTimer() {
    _cooldownTimer?.cancel();
    if (_cooldownSeconds <= 0) return;

    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_cooldownSeconds > 0) {
        setState(() {
          _cooldownSeconds--;
        });
      } else {
        timer.cancel();
      }
    });
  }

  void _startExpiryTimer() {
    _expiryTimer?.cancel();
    if (_expiresIn <= 0) return;

    _expiryTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_expiresIn > 0) {
        setState(() {
          _expiresIn--;
        });
      } else {
        timer.cancel();
        setState(() {
          _otpVerified = false;
          _deletionVerificationToken = null;
        });
        _clearOTP();
      }
    });
  }

  int _readInt(dynamic value, int fallback) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  String get _displayEmail {
    if (_emailHint != null && _emailHint!.trim().isNotEmpty) {
      return _emailHint!.trim();
    }

    if (_fullEmail == null || _fullEmail!.trim().isEmpty) {
      return 'your verified email';
    }

    return _maskEmail(_fullEmail!.trim());
  }

  String _maskEmail(String email) {
    final parts = email.split('@');
    if (parts.length != 2 || parts[0].isEmpty) return email;

    final name = parts[0];
    final domain = parts[1];

    if (name.length <= 2) {
      return '${name[0]}***@$domain';
    }

    return '${name.substring(0, 2)}***@$domain';
  }

  String _formatTime(int seconds) {
    final safeSeconds = seconds < 0 ? 0 : seconds;
    final minutes = safeSeconds ~/ 60;
    final remaining = safeSeconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${remaining.toString().padLeft(2, '0')}';
  }

  void _showSuccess(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SmartReTranslator(
                text: message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.successColor,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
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
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SmartReTranslator(
                text: message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.errorColor,
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: CustomAppBar(
        title: 'Delete Account',
        backgroundColor: Colors.transparent,
        elevation: 0,
        showOnlineStatus: true,
        onBackPressed: () => Navigator.of(context).pop(_requestSubmitted),
      ),
      body: _isInitializing
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primaryGreen),
            )
          : SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
              child: Column(
                children: [
                  _buildHeader(),
                  const SizedBox(height: 18),
                  _buildAccountCard(),
                  const SizedBox(height: 12),
                  _buildProcessCard(),
                  const SizedBox(height: 12),
                  if (_requestSubmitted)
                    _buildSubmittedSection()
                  else if (!_emailVerified)
                    _buildEmailRequiredSection()
                  else if (_otpVerified)
                    _buildVerifiedSection()
                  else if (_otpSent)
                    _buildOTPSection()
                  else
                    _buildSendSection(),
                ],
              ),
            ),
    );
  }

  Widget _buildHeader() {
    final Color iconColor;
    final IconData icon;
    final String title;
    final String subtitle;

    if (_requestSubmitted) {
      iconColor = AppColors.successColor;
      icon = Icons.schedule_rounded;
      title = 'Deletion Request Submitted';
      subtitle = 'Check the status of your account deletion request.';
    } else if (_otpVerified) {
      iconColor = AppColors.successColor;
      icon = Icons.verified_user_rounded;
      title = 'Identity Verified';
      subtitle =
          'Review the deletion information before submitting your request.';
    } else if (_otpSent) {
      iconColor = AppColors.primaryGreen;
      icon = Icons.mark_email_read_rounded;
      title = 'Verify Your Identity';
      subtitle =
          'Enter the 6-digit code sent to your registered email address.';
    } else {
      iconColor = AppColors.errorColor;
      icon = Icons.delete_forever_outlined;
      title = 'Delete Your Account';
      subtitle =
          'Verify your identity before requesting permanent account deletion.';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Column(
        children: [
          Container(
            width: 86,
            height: 86,
            decoration: BoxDecoration(
              color: Colors.grey.withOpacity(0.25),
              shape: BoxShape.circle,
              border: Border.all(
                color: iconColor.withOpacity(0.20),
                width: 1.5,
              ),
            ),
            child: Icon(icon, size: 42, color: iconColor),
          ),
          const SizedBox(height: 14),
          SmartReTranslator(
            text: title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          SmartReTranslator(
            text: subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountCard() {
    return _SectionCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primaryGreen.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.email_outlined,
              color: AppColors.primaryGreen,
              size: 21,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SmartReTranslator(
                  text: 'Registered Email',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _fullEmail?.isNotEmpty == true
                      ? _fullEmail!
                      : 'Email not available',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: _emailVerified
                  ? AppColors.successColor.withOpacity(0.10)
                  : AppColors.errorColor.withOpacity(0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _emailVerified
                  ? Icons.verified_rounded
                  : Icons.error_outline_rounded,
              color: _emailVerified
                  ? AppColors.successColor
                  : AppColors.errorColor,
              size: 17,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProcessCard() {
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: AppColors.primaryGreen,
                size: 21,
              ),
              SizedBox(width: 9),
              Expanded(
                child: SmartReTranslator(
                  text: 'How account deletion works',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildProcessStep(
            number: '1',
            title: 'Verify your identity',
            description:
                'A one-time verification code is sent to your verified email.',
          ),
          _processDivider(),
          _buildProcessStep(
            number: '2',
            title: 'Submit deletion request',
            description:
                'After verification, confirm that you want to delete your account.',
          ),
          _processDivider(),
          _buildProcessStep(
            number: '3',
            title: 'Seven-day cancellation window',
            description:
                'You can cancel within seven days of confirming your request.',
          ),
          _processDivider(),
          _buildProcessStep(
            number: '4',
            title: 'Permanent deletion',
            description:
                'If the request is not cancelled, your account and applicable data are permanently deleted.',
            danger: true,
          ),
        ],
      ),
    );
  }

  Widget _buildProcessStep({
    required String number,
    required String title,
    required String description,
    bool danger = false,
  }) {
    final color = danger ? AppColors.errorColor : AppColors.primaryGreen;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color.withOpacity(0.10),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            number,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SmartReTranslator(
                text: title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: danger ? AppColors.errorColor : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              SmartReTranslator(
                text: description,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _processDivider() {
    return Container(
      margin: const EdgeInsets.only(left: 14),
      width: 1,
      height: 14,
      color: Colors.black.withOpacity(0.08),
    );
  }

  Widget _buildEmailRequiredSection() {
    return _SectionCard(
      child: Column(
        children: [
          _buildInfoRow(
            icon: Icons.mark_email_unread_outlined,
            iconColor: Colors.orange.shade700,
            title: 'Verified email required',
            description:
                'Your registered email must be verified before an account deletion request can be created.',
          ),
          const SizedBox(height: 16),
          _PrimaryActionButton(
            icon: Icons.verified_outlined,
            text: 'Verify Email',
            backgroundColor: AppColors.primaryGreen,
            loading: false,
            onPressed: _openEmailVerification,
          ),
        ],
      ),
    );
  }

  Widget _buildSendSection() {
    return _SectionCard(
      child: Column(
        children: [
          _buildWarningBox(
            icon: Icons.security_rounded,
            title: 'Security verification',
            message:
                'For your protection, we will send a new verification code to $_displayEmail. This code is only for confirming this account deletion request.',
            color: AppColors.primaryGreen,
          ),
          const SizedBox(height: 16),
          _PrimaryActionButton(
            icon: Icons.mark_email_read_outlined,
            text: 'Send Verification Code',
            backgroundColor: AppColors.primaryGreen,
            loading: _isSendingOTP,
            onPressed: _isSendingOTP ? null : _sendOTP,
          ),
          const SizedBox(height: 10),
          const SmartReTranslator(
            text: 'The verification code will be valid for 10 minutes.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildOTPSection() {
    final otpExpired = _expiresIn <= 0;

    return _SectionCard(
      child: Column(
        children: [
          _buildInfoRow(
            icon: Icons.lock_outline_rounded,
            iconColor: AppColors.primaryGreen,
            title: 'Enter verification code',
            description: 'Enter the 6-digit code sent to $_displayEmail.',
          ),
          const SizedBox(height: 20),
          _buildOTPFields(),
          const SizedBox(height: 16),
          _buildOTPStatus(),
          if (otpExpired) ...[
            const SizedBox(height: 12),
            _buildWarningBox(
              icon: Icons.timer_off_outlined,
              title: 'Verification code expired',
              message: 'Request a new verification code to continue.',
              color: AppColors.errorColor,
            ),
          ],
          const SizedBox(height: 16),
          _PrimaryActionButton(
            icon: Icons.verified_user_outlined,
            text: 'Verify Identity',
            backgroundColor: AppColors.primaryGreen,
            loading: _isVerifyingOTP,
            onPressed: _isVerifyingOTP || otpExpired || _attemptsRemaining <= 0
                ? null
                : _verifyOTP,
          ),
          const SizedBox(height: 6),
          _buildResendButton(),
        ],
      ),
    );
  }

  Widget _buildOTPFields() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = constraints.maxWidth < 340 ? 3.0 : 5.0;
        final availableWidth = constraints.maxWidth - (spacing * 12);
        final fieldWidth = (availableWidth / 6).clamp(38.0, 50.0);

        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(6, (index) {
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: spacing),
              child: SizedBox(
                width: fieldWidth,
                height: 54,
                child: TextFormField(
                  controller: _otpControllers[index],
                  focusNode: _otpFocusNodes[index],
                  enabled: !_isVerifyingOTP,
                  keyboardType: TextInputType.number,
                  textInputAction: index == 5
                      ? TextInputAction.done
                      : TextInputAction.next,
                  textAlign: TextAlign.center,
                  maxLength: 1,
                  cursorColor: AppColors.primaryGreen,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    filled: true,
                    fillColor: const Color(0xFFF8FAF7),
                    contentPadding: EdgeInsets.zero,
                    border: _otpBorder(),
                    enabledBorder: _otpBorder(),
                    focusedBorder: _otpFocusedBorder(),
                  ),
                  onChanged: (value) => _onOTPChanged(index, value),
                  onFieldSubmitted: (_) {
                    if (index == 5) _verifyOTP();
                  },
                ),
              ),
            );
          }),
        );
      },
    );
  }

  OutlineInputBorder _otpBorder() {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: Colors.black.withOpacity(0.08), width: 1),
    );
  }

  OutlineInputBorder _otpFocusedBorder() {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
    );
  }

  Widget _buildOTPStatus() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAF7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black.withOpacity(0.05)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _StatusItem(
              icon: Icons.timer_outlined,
              value: _formatTime(_expiresIn),
              label: 'Expires',
              danger: _expiresIn < 60,
            ),
          ),
          Container(
            width: 1,
            height: 30,
            color: Colors.black.withOpacity(0.08),
          ),
          Expanded(
            child: _StatusItem(
              icon: Icons.lock_outline_rounded,
              value: '$_attemptsRemaining',
              label: 'Attempts',
              danger: _attemptsRemaining < 2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResendButton() {
    final canResend = _cooldownSeconds <= 0 && !_isSendingOTP && !_otpVerified;

    return TextButton(
      onPressed: canResend ? _resendOTP : null,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primaryGreen,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _cooldownSeconds > 0 ? Icons.timer_outlined : Icons.refresh_rounded,
            size: 17,
          ),
          const SizedBox(width: 6),
          SmartReTranslator(
            text: _cooldownSeconds > 0
                ? 'Resend in ${_cooldownSeconds}s'
                : 'Resend Code',
            style: TextStyle(
              color: canResend
                  ? AppColors.primaryGreen
                  : AppColors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerifiedSection() {
    return _SectionCard(
      child: Column(
        children: [
          _buildWarningBox(
            icon: Icons.verified_user_rounded,
            title: 'Identity verified',
            message:
                'Your identity has been confirmed using your registered email address.',
            color: AppColors.successColor,
          ),
          const SizedBox(height: 12),
          _buildWarningBox(
            icon: Icons.schedule_rounded,
            title: 'Seven-day cancellation window',
            message:
                'You can cancel within seven days of confirming. Your account access ends when processing starts.',
            color: Colors.orange.shade800,
          ),
          const SizedBox(height: 16),
          _PrimaryActionButton(
            icon: Icons.delete_forever_rounded,
            text: 'Submit Account Deletion Request',
            backgroundColor: AppColors.errorColor,
            loading: _isSubmittingRequest,
            onPressed: _isSubmittingRequest ? null : _confirmAndSubmitRequest,
          ),
          const SizedBox(height: 10),
          const SmartReTranslator(
            text:
                'Submitting the request does not immediately delete your account.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubmittedSection() {
    final cancelUntil = _cancelUntil?.toLocal();
    final cancellationDate = cancelUntil == null
        ? null
        : '${MaterialLocalizations.of(context).formatMediumDate(cancelUntil)}, '
              '${TimeOfDay.fromDateTime(cancelUntil).format(context)}';
    return _SectionCard(
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: AppColors.successColor.withOpacity(0.10),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_circle_rounded,
              color: AppColors.successColor,
              size: 34,
            ),
          ),
          const SizedBox(height: 14),
          const SmartReTranslator(
            text: 'Request Submitted Successfully',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          const SmartReTranslator(
            text: 'Your account deletion request was accepted.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAF7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black.withOpacity(0.05)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.event_rounded,
                  color: AppColors.primaryGreen,
                  size: 21,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SmartReTranslator(
                        text: 'Request status',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SmartReTranslator(
                        text: switch (_deletionState) {
                          'canceled' => 'Canceled',
                          'completed' => 'Completed',
                          'processing' || 'cleanup' => 'Processing',
                          _ => 'Queued',
                        },
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_deletionState == 'queued' && cancellationDate != null)
            SmartReTranslator(
              text: _canCancel
                  ? 'You can cancel until $cancellationDate.'
                  : 'The cancellation window has ended.',
              textAlign: TextAlign.center,
            ),
          if (_canCancel)
            TextButton(
              onPressed: _checkingRequest
                  ? null
                  : () => _updateRequest(cancel: true),
              child: const SmartReTranslator(text: 'Cancel deletion request'),
            ),
          TextButton(
            onPressed: _checkingRequest ? null : () => _updateRequest(),
            child: const SmartReTranslator(text: 'Refresh request status'),
          ),
          if (_receipt != null)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _receipt!));
                if (mounted) _showSuccess('Private request receipt copied.');
              },
              child: const SmartReTranslator(text: 'Copy private receipt'),
            ),
          _PrimaryActionButton(
            icon: Icons.check_rounded,
            text: 'Done',
            backgroundColor: AppColors.primaryGreen,
            loading: false,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String description,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: iconColor.withOpacity(0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SmartReTranslator(
                text: title,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              SmartReTranslator(
                text: description,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWarningBox({
    required IconData icon,
    required String title,
    required String message,
    required Color color,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 21),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SmartReTranslator(
                  text: title,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                SmartReTranslator(
                  text: message,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _SectionCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withOpacity(0.05)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _PrimaryActionButton extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color backgroundColor;
  final bool loading;
  final VoidCallback? onPressed;

  const _PrimaryActionButton({
    required this.icon,
    required this.text,
    required this.backgroundColor,
    required this.loading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: backgroundColor,
          foregroundColor: Colors.white,
          disabledBackgroundColor: backgroundColor.withOpacity(0.50),
          disabledForegroundColor: Colors.white70,
          elevation: 2,
          shadowColor: backgroundColor.withOpacity(0.20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: loading
            ? const SizedBox(
                width: 21,
                height: 21,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 19),
                  const SizedBox(width: 9),
                  Flexible(
                    child: SmartReTranslator(
                      text: text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _StatusItem extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final bool danger;

  const _StatusItem({
    required this.icon,
    required this.value,
    required this.label,
    required this.danger,
  });

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.errorColor : AppColors.primaryGreen;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 7),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                color: danger ? AppColors.errorColor : AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

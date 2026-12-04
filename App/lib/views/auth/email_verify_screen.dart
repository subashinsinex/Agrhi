import 'dart:async';
import 'dart:convert';

import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/core/utils/storage_helper.dart';
import 'package:agrhi/services/api_service.dart';
import 'package:agrhi/services/profile_edits.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/views/auth/auth_page.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class EmailVerifyScreen extends StatefulWidget {
  const EmailVerifyScreen({super.key, this.api});

  final ApiService? api;

  static Route<bool> route() =>
      smoothPageRoute<bool>(const EmailVerifyScreen());

  @override
  State<EmailVerifyScreen> createState() => _EmailVerifyScreenState();
}

enum _EmailAction { status, send, resend, verify }

class _EmailVerifyScreenState extends State<EmailVerifyScreen> {
  final _session = SessionCoordinator.instance;
  final _storage = StorageHelper();
  final _code = TextEditingController();
  final _codeFocus = FocusNode();
  late final int _generation;
  _EmailAction? _action;
  bool _statusLoaded = false;
  bool _hasEmail = true;
  bool _hasCode = false;
  bool _verified = false;
  int _attemptsRemaining = 5;
  DateTime? _expiresAt;
  DateTime? _canResendAt;
  Timer? _timer;
  String? _emailHint;
  String? _error;
  String? _codeError;
  bool _codeJustSent = false;

  bool get _sameAccount => mounted && _session.generation == _generation;
  bool get _activeAccount => _sameAccount && !_session.isClosing;
  bool get _busy => _action != null;
  int get _expirySeconds => _secondsRemaining(_expiresAt);
  int get _resendSeconds => _secondsRemaining(_canResendAt);
  bool get _codeExpired =>
      _hasCode && _expiresAt != null && _expirySeconds == 0;
  bool get _canVerify => _hasCode && !_codeExpired && _attemptsRemaining > 0;

  @override
  void initState() {
    super.initState();
    _generation = _session.generation;
    _session.accountChanges.addListener(_onAccountChanged);
    unawaited(_checkStatus());
  }

  @override
  void dispose() {
    _session.accountChanges.removeListener(_onAccountChanged);
    _timer?.cancel();
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _onAccountChanged() {
    _timer?.cancel();
    _code.clear();
    _codeFocus.unfocus();
    setState(() {
      _action = null;
      _verified = false;
      _emailHint = null;
      _hasCode = false;
    });
  }

  Future<void> _run(_EmailAction action, Future<void> Function() work) async {
    if (!_activeAccount || _busy) return;
    setState(() {
      _action = action;
      _error = null;
    });
    try {
      await work();
    } catch (error) {
      if (_activeAccount) {
        setState(() => _error = AppFailure.from(error).message);
      }
    } finally {
      if (_sameAccount) setState(() => _action = null);
    }
  }

  Future<({int status, Map<String, dynamic> data})> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final response = await _session.run(() async {
      final token = await _storage.getAccessToken();
      if (token == null || !_activeAccount) {
        throw const AppFailure(
          'Sign-in required',
          'Sign in again to verify your email.',
        );
      }
      return (widget.api ?? ApiService.instance).sendAccountRequest(
        method,
        '/email-verification/$path',
        token,
        body: body,
      );
    });
    if (!_activeAccount) {
      throw const AppFailure(
        'Session closed',
        'Sign in again to verify your email.',
      );
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const AppFailure(
        'Sign-in required',
        'Sign in again to verify your email.',
      );
    }
    if (response.statusCode == 429) {
      throw const AppFailure(
        'Request limit reached',
        'Too many requests. Try again later.',
      );
    }
    if (response.statusCode >= 500) {
      throw const AppFailure(
        'Verification unavailable',
        'The verification service is unavailable. Try again.',
      );
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode == 410 && data['code'] == 'ACCOUNT_REMOVAL') {
      _session.signalAccountRemoval(_generation);
      throw const AppFailure(
        'Account access ended',
        'Account access has ended.',
      );
    }
    return (status: response.statusCode, data: data);
  }

  Future<void> _checkStatus() => _run(_EmailAction.status, _loadStatus);

  Future<void> _loadStatus() async {
    final result = await _request('GET', 'status');
    if (!_activeAccount) return;
    final data = result.data;
    if (result.status != 200 || data['success'] == false) {
      throw const AppFailure(
        'Status unavailable',
        'Could not check email verification status. Try again.',
      );
    }
    setState(() {
      _statusLoaded = true;
      _hasEmail = data['hasEmail'] != false;
      _emailHint = data['emailHint'] as String?;
      _hasCode = data['hasPendingOTP'] == true;
      _attemptsRemaining = _readInt(data['attemptsRemaining']) ?? 5;
      _expiresAt = DateTime.tryParse(data['otpExpiresAt']?.toString() ?? '');
      _canResendAt = _deadline(_readInt(data['cooldownSeconds']) ?? 0);
      _codeJustSent = false;
    });
    _scheduleClock();
    if (data['emailVerified'] == true) await _completeVerification();
  }

  Future<void> _sendCode({required bool resend}) async {
    if (!_hasEmail || _resendSeconds > 0) return;
    await _run(resend ? _EmailAction.resend : _EmailAction.send, () async {
      final result = await _request('POST', resend ? 'resend-otp' : 'send-otp');
      if (!_activeAccount) return;
      final data = result.data;
      if (result.status == 200 && data['success'] == true) {
        _code.clear();
        setState(() {
          _hasCode = true;
          _emailHint = data['emailHint'] as String? ?? _emailHint;
          _expiresAt = _deadline(_readInt(data['expiresIn']) ?? 600);
          _canResendAt = _deadline(60);
          _attemptsRemaining = 5;
          _codeError = null;
          _codeJustSent = true;
        });
        _scheduleClock();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_activeAccount && !_busy && _canVerify) _codeFocus.requestFocus();
        });
        return;
      }

      final seconds = _readInt(data['secondsRemaining']);
      if (seconds != null && seconds > 0) {
        setState(() => _canResendAt = _deadline(seconds));
        _scheduleClock();
        return;
      }
      switch (data['message']) {
        case 'Email is already verified':
          await _loadStatus();
        case 'No email address found for this account':
          setState(() => _hasEmail = false);
        case 'Too many OTP requests. Please try again in 1 hour.':
          setState(
            () => _error = 'Too many code requests. Try again in an hour.',
          );
        default:
          setState(
            () => _error = 'Could not send a verification code. Try again.',
          );
      }
    });
  }

  Future<void> _verifyCode() async {
    if (!_activeAccount || _busy || !_canVerify) return;
    final value = _code.text;
    if (!RegExp(r'^[0-9]{6}$').hasMatch(value)) {
      setState(() => _codeError = 'Enter all 6 digits.');
      _codeFocus.requestFocus();
      return;
    }

    _codeFocus.unfocus();
    setState(() => _codeError = null);
    await _run(_EmailAction.verify, () async {
      final result = await _request('POST', 'verify-otp', body: {'otp': value});
      if (!_activeAccount) return;
      if (result.status == 200 && result.data['success'] == true) {
        await _completeVerification();
        return;
      }

      switch (result.data['message']) {
        case 'Invalid OTP' when result.status == 400:
          _code.clear();
          setState(() {
            _attemptsRemaining =
                _readInt(result.data['attemptsRemaining']) ??
                (_attemptsRemaining - 1).clamp(0, 5);
            _codeError = _attemptsRemaining > 0
                ? 'That code is incorrect. Try again.'
                : null;
          });
        case 'OTP has expired. Please request a new one.'
            when result.status == 400:
          setState(() => _expiresAt = DateTime.now());
        case 'Maximum verification attempts exceeded. Please request a new OTP.'
            when result.status == 400:
          setState(() => _attemptsRemaining = 0);
        case 'This OTP has already been used' when result.status == 400:
          await _loadStatus();
        default:
          setState(() => _error = 'Could not verify the code. Try again.');
      }
    });
  }

  Future<void> _completeVerification() async {
    _timer?.cancel();
    _code.clear();
    try {
      await _session.run(
        () => ProfileEdits.withStorage(() async {
          if (!_activeAccount) return;
          final raw = await _storage.getUserProfile();
          if (raw == null) return;
          final profile = jsonDecode(raw) as Map<String, dynamic>;
          profile['email_verified'] = true;
          await _storage.write(ProfileEdits.profile, jsonEncode(profile));
        }),
      );
    } catch (_) {
      // Verification has completed on the server even if the local cache is unavailable.
    }
    if (_activeAccount) setState(() => _verified = true);
  }

  int? _readInt(Object? value) => int.tryParse(value?.toString() ?? '');

  DateTime _deadline(int seconds) =>
      DateTime.now().add(Duration(seconds: seconds));

  int _secondsRemaining(DateTime? deadline) {
    if (deadline == null) return 0;
    final remaining = deadline.difference(DateTime.now()).inMilliseconds;
    return remaining <= 0 ? 0 : (remaining / 1000).ceil();
  }

  void _scheduleClock() {
    _timer?.cancel();
    if (_expirySeconds == 0 && _resendSeconds == 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_sameAccount) {
        timer.cancel();
        return;
      }
      setState(() {});
      if (_expirySeconds == 0 && _resendSeconds == 0) timer.cancel();
    });
  }

  void _back() {
    if (!_busy && Navigator.canPop(context)) {
      Navigator.pop(context, _sameAccount && _verified);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _verified
        ? 'Email verified'
        : _hasCode
        ? 'Check your email'
        : 'Verify your email';
    final intro = !_sameAccount || _verified
        ? null
        : _hasCode
        ? 'Enter the 6-digit code from your AGRHI email.'
        : 'Confirm the email address linked to your AGRHI account.';

    return PopScope<bool>(
      canPop: !_verified,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _verified) _back();
      },
      child: AuthPage(
        title: title,
        intro: intro,
        busy: _busy,
        onBack: _back,
        child: _content(context),
      ),
    );
  }

  Widget _content(BuildContext context) {
    if (!_sameAccount) {
      return const AuthFormSection(
        children: [
          AuthFormError(message: 'Sign in again to verify your email.'),
        ],
      );
    }
    if (_verified) {
      return AuthFormSection(
        children: [
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: Icon(
              Icons.verified_outlined,
              size: 29,
              color: AppColors.primaryGreen,
            ),
          ),
          Semantics(
            liveRegion: true,
            child: const SmartReTranslator(
              text: 'Your email address is verified.',
            ),
          ),
          AuthSubmitButton(label: 'Done', onPressed: _back),
        ],
      );
    }
    if (!_statusLoaded) {
      return AuthFormSection(
        children: [
          if (_busy)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                const LinearProgressIndicator(minHeight: 3),
                Semantics(
                  liveRegion: true,
                  child: const SmartReTranslator(
                    text: 'Checking verification status...',
                  ),
                ),
              ],
            )
          else ...[
            AuthFormError(
              message: _error ?? 'Could not check email verification status.',
            ),
            AuthSubmitButton(label: 'Try again', onPressed: _checkStatus),
          ],
        ],
      );
    }
    if (!_hasEmail) {
      return AuthFormSection(
        title: 'Add an email address',
        children: [
          const SmartReTranslator(
            text:
                'Add an email address in your profile before requesting a code.',
          ),
          AuthSubmitButton(label: 'Go back', onPressed: _back),
        ],
      );
    }

    final hint = _emailHint;
    final cooldown = _resendSeconds;
    return AuthFormSection(
      title: _hasCode ? 'Verification code' : null,
      children: [
        if (hint != null && hint.isNotEmpty)
          Row(
            children: [
              const Icon(
                Icons.mail_outline_rounded,
                color: AppColors.primaryGreen,
                size: 21,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  hint,
                  textDirection: TextDirection.ltr,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        if (_hasCode) ..._codeFields(context),
        if (_error case final error?) AuthFormError(message: error),
        if (!_hasCode)
          AuthSubmitButton(
            label: 'Send verification code',
            progressMessage: _action == _EmailAction.send
                ? 'Sending code...'
                : null,
            onPressed: _busy || cooldown > 0
                ? null
                : () => _sendCode(resend: false),
          )
        else ...[
          AuthSubmitButton(
            label: 'Verify email',
            progressMessage: _action == _EmailAction.verify
                ? 'Verifying code...'
                : null,
            onPressed: _busy || !_canVerify ? null : _verifyCode,
          ),
          TextButton.icon(
            onPressed: _busy || cooldown > 0
                ? null
                : () => _sendCode(resend: true),
            icon: const Icon(Icons.refresh_rounded, size: 19),
            label: SmartReTranslator(
              text: _action == _EmailAction.resend
                  ? 'Sending a new code...'
                  : 'Resend code',
              textAlign: TextAlign.center,
            ),
          ),
        ],
        if (cooldown > 0)
          _stat(context, 'New code available in', _formatTime(cooldown)),
      ],
    );
  }

  List<Widget> _codeFields(BuildContext context) {
    return [
      if (_codeJustSent && _canVerify)
        Semantics(
          liveRegion: true,
          child: const SmartReTranslator(text: 'Verification code sent.'),
        ),
      if (_canVerify)
        TextField(
          controller: _code,
          focusNode: _codeFocus,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          textDirection: TextDirection.ltr,
          autofillHints: const [AutofillHints.oneTimeCode],
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          onSubmitted: (_) => _verifyCode(),
          onChanged: (_) {
            if (_codeError != null) setState(() => _codeError = null);
          },
          decoration: authInput('6-digit code', Icons.pin_outlined).copyWith(
            error: _codeError == null
                ? null
                : SmartReTranslator(text: _codeError!),
          ),
        )
      else
        AuthFormError(
          message: _codeExpired
              ? 'This code has expired. Request a new code.'
              : 'No attempts left. Request a new code.',
        ),
      if (_canVerify)
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            if (_expiresAt != null)
              _stat(context, 'Expires in', _formatTime(_expirySeconds)),
            _stat(context, 'Attempts left', _attemptsRemaining.toString()),
          ],
        ),
    ];
  }

  Widget _stat(BuildContext context, String label, String value) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Wrap(
      spacing: 5,
      runSpacing: 3,
      children: [
        SmartReTranslator(text: label, style: style),
        Text(
          value,
          textDirection: TextDirection.ltr,
          style: style?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primaryGreen,
          ),
        ),
      ],
    );
  }

  String _formatTime(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remaining = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$remaining';
  }
}

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/views/shared/language_switcher.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

const _pageColor = Color(0xFFF3F5EF);
const _ink = Color(0xFF183B2B);
const _line = Color(0xFFDCE4D8);
const _pagePadding = EdgeInsets.fromLTRB(16, 6, 16, 24);

class AuthPage extends StatelessWidget {
  const AuthPage({
    super.key,
    required this.title,
    required this.busy,
    required this.child,
    this.intro,
    this.onBack,
  });

  final String title;
  final String? intro;
  final bool busy;
  final Widget child;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: _pageColor,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: onBack == null
              ? null
              : IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: busy ? null : onBack,
                  icon: const BackButtonIcon(),
                ),
          backgroundColor: _pageColor,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          systemOverlayStyle: AppSystemUi.overlayStyle,
          title: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: 36,
                      height: 36,
                      cacheWidth: 108,
                      excludeFromSemantics: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'AGRHI',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: _ink,
                        letterSpacing: 2.4,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Language',
                    style: IconButton.styleFrom(foregroundColor: _ink),
                    onPressed: busy
                        ? null
                        : () => LanguageSwitcher.showBottomSheet(context),
                    icon: const Icon(Icons.language_outlined),
                  ),
                ],
              ),
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, viewport) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: _pagePadding,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (viewport.maxHeight - _pagePadding.vertical).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: Align(
                  alignment: const Alignment(0, -0.35),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _AuthWelcome(title: title, intro: intro),
                        const SizedBox(height: 14),
                        child,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthWelcome extends StatelessWidget {
  const _AuthWelcome({required this.title, this.intro});

  final String title;
  final String? intro;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: _ink,
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/dashboard_bg.jpg',
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                cacheWidth: 1200,
                excludeFromSemantics: true,
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.centerStart,
                    end: AlignmentDirectional.centerEnd,
                    colors: [Color(0xF7142F23), Color(0xA6142F23)],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 19, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: SmartReTranslator(
                      text: title,
                      style: text.headlineMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        height: 1.14,
                      ),
                    ),
                  ),
                  if (intro case final message?) ...[
                    const SizedBox(height: 5),
                    SmartReTranslator(
                      text: message,
                      style: text.bodyMedium?.copyWith(
                        color: const Color(0xFFEAF2E3),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AuthFormSection extends StatelessWidget {
  const AuthFormSection({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: _line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (title case final heading?)
              Semantics(
                header: true,
                child: SmartReTranslator(
                  text: heading,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: _ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

InputDecoration authInput(String label, IconData icon) {
  OutlineInputBorder border(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    label: SmartReTranslator(
      text: label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    prefixIcon: Icon(icon, size: 20),
    prefixIconColor: const Color(0xFF476254),
    floatingLabelStyle: const TextStyle(
      color: AppColors.primaryGreen,
      fontWeight: FontWeight.w700,
    ),
    filled: true,
    fillColor: const Color(0xFFF7F9F5),
    contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 16, 12, 16),
    border: border(_line),
    enabledBorder: border(_line),
    disabledBorder: border(_line),
    focusedBorder: border(AppColors.primaryGreen, width: 1.6),
    errorBorder: border(const Color(0xFFB3261E)),
    focusedErrorBorder: border(const Color(0xFFB3261E), width: 1.6),
    errorMaxLines: 4,
  );
}

class AuthPasswordField extends StatefulWidget {
  const AuthPasswordField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.validator,
    required this.label,
    required this.autofillHint,
    this.confirmation = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final bool enabled;
  final FormFieldValidator<String> validator;
  final String label;
  final String autofillHint;
  final bool confirmation;
  final VoidCallback? onSubmitted;

  @override
  State<AuthPasswordField> createState() => _AuthPasswordFieldState();
}

class _AuthPasswordFieldState extends State<AuthPasswordField> {
  bool _obscured = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _obscured = true;
  }

  @override
  void didUpdateWidget(covariant AuthPasswordField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _obscured = true;
  }

  @override
  Widget build(BuildContext context) {
    final visibility = widget.confirmation
        ? (_obscured
              ? 'Show password confirmation'
              : 'Hide password confirmation')
        : (_obscured ? 'Show password' : 'Hide password');
    return TextFormField(
      controller: widget.controller,
      obscureText: _obscured,
      autofillHints: [widget.autofillHint],
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      textInputAction: widget.onSubmitted == null
          ? TextInputAction.next
          : TextInputAction.done,
      onFieldSubmitted: (_) {
        if (widget.enabled) widget.onSubmitted?.call();
      },
      enabled: widget.enabled,
      validator: widget.validator,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      decoration: authInput(widget.label, Icons.lock_outline_rounded).copyWith(
        suffixIcon: IconButton(
          tooltip: visibility,
          onPressed: widget.enabled
              ? () => setState(() => _obscured = !_obscured)
              : null,
          icon: Icon(
            _obscured
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class AuthSubmitButton extends StatelessWidget {
  const AuthSubmitButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.progressMessage,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? progressMessage;

  @override
  Widget build(BuildContext context) {
    final progress = progressMessage;
    return FilledButton(
      onPressed: progress == null ? onPressed : null,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        backgroundColor: AppColors.primaryGreen,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFFDEE8DB),
        disabledForegroundColor: _ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (progress != null) ...[
            const SizedBox.square(
              dimension: 17,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primaryGreen,
              ),
            ),
            const SizedBox(width: 9),
          ],
          Flexible(
            child: Semantics(
              liveRegion: progress != null,
              child: SmartReTranslator(
                text: progress ?? label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (progress == null) ...[
            const SizedBox(width: 9),
            const Icon(Icons.arrow_forward_rounded, size: 19),
          ],
        ],
      ),
    );
  }
}

class AuthFormError extends StatelessWidget {
  const AuthFormError({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline,
                size: 19,
                color: colors.onErrorContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SmartReTranslator(
                  text: message,
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool validateAuthForm(GlobalKey<FormState> key) {
  FocusManager.instance.primaryFocus?.unfocus();
  final invalid = key.currentState?.validateGranularly();
  if (invalid == null) return false;
  if (invalid.isEmpty) return true;

  final target = invalid.first.context;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!target.mounted) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.2,
      duration: MediaQuery.disableAnimationsOf(target)
          ? Duration.zero
          : const Duration(milliseconds: 200),
    );
  });
  return false;
}

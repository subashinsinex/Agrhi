import 'dart:math' as math;

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/system_ui.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class DashboardHeroHeader extends StatelessWidget {
  final ValueChanged<String> onMenuSelected;

  const DashboardHeroHeader({super.key, required this.onMenuSelected});

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final titleHeight = MediaQuery.textScalerOf(context).scale(27);
    final height = topInset + 114 + titleHeight;
    // For BoxFit.cover the scaled source must fill both axes.
    const sourceWidth = 2041;
    const sourceAspectRatio = sourceWidth / 771;
    final decodeWidth =
        (math.max(
                  MediaQuery.sizeOf(context).width,
                  height * sourceAspectRatio,
                ) *
                MediaQuery.devicePixelRatioOf(context))
            .ceil();
    final background = ResizeImage.resizeIfNeeded(
      decodeWidth < sourceWidth ? decodeWidth : null,
      null,
      const AssetImage('assets/images/dashboard_bg.jpg'),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppSystemUi.overlayStyle.copyWith(
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Container(
        width: double.infinity,
        constraints: BoxConstraints(minHeight: height),
        decoration: BoxDecoration(
          color: const Color(0xFF173B29),
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(22),
          ),
          image: DecorationImage(
            image: background,
            fit: BoxFit.cover,
            colorFilter: const ColorFilter.mode(
              Color(0x66092413),
              BlendMode.darken,
            ),
          ),
        ),
        padding: EdgeInsets.fromLTRB(18, topInset + 8, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _DashboardSettingsButton(onSelected: onMenuSelected),
            ),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: const Text(
                'AGRHI',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SmartReTranslator(
              text: 'Farm dashboard',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardSettingsButton extends StatelessWidget {
  final ValueChanged<String> onSelected;

  const _DashboardSettingsButton({required this.onSelected});

  static const _actions = [
    ('language', 'Language', Icons.language_outlined),
    ('sync', 'Sync', Icons.sync_rounded),
    ('feedback', 'Feedback', Icons.feedback_outlined),
    ('about', 'About Us', Icons.info_outline_rounded),
    ('blocked_users', 'Blocked users', Icons.block_outlined),
    ('account_notices', 'Account notices', Icons.shield_outlined),
    ('logout', 'Logout', Icons.logout_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Open dashboard menu',
      color: Theme.of(context).colorScheme.surface,
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      position: PopupMenuPosition.under,
      onSelected: onSelected,
      icon: const Icon(Icons.settings_outlined, color: Colors.white),
      style: IconButton.styleFrom(
        backgroundColor: AppColors.primaryGreen,
        minimumSize: const Size.square(48),
      ),
      itemBuilder: (context) => [
        for (final (value, title, icon) in _actions)
          PopupMenuItem(
            value: value,
            child: Row(
              children: [
                Icon(icon, color: AppColors.primaryGreen),
                const SizedBox(width: 12),
                Expanded(child: SmartReTranslator(text: title)),
              ],
            ),
          ),
      ],
    );
  }
}

import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/constants.dart';
import 'package:agrhi/core/utils/page_transitions.dart';
import 'package:agrhi/views/components/data_sync_tile.dart';
import 'package:agrhi/views/features/about_screen.dart';
import 'package:agrhi/views/features/delete_account.dart';
import 'package:agrhi/views/features/disease_detection/model_manager_screen.dart';
import 'package:agrhi/views/features/feedback_screen.dart';
import 'package:agrhi/views/features/moderation/my_reported_content_screen.dart';
import 'package:agrhi/views/features/notification_settings_screen.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/language_switcher.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Account, preferences, data and help in one place. The dashboard owns the
/// session, so profile, sync and log out are handed in from there.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.onOpenProfile,
    required this.onSync,
    required this.onLogout,
  });

  final VoidCallback onOpenProfile;
  final VoidCallback onSync;
  final VoidCallback onLogout;

  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, smoothPageRoute<void>(page));

  @override
  Widget build(BuildContext context) {
    final language = context.select<LanguageController, String>(
      (controller) => controller.currentLocale.languageCode,
    );

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const CustomAppBar(title: 'Settings', showOnlineStatus: false),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              _SettingsGroup(
                title: 'Account',
                children: [
                  _SettingsRow(
                    icon: Icons.person_outline_rounded,
                    title: 'Profile',
                    subtitle: 'Your photo and personal details',
                    onTap: onOpenProfile,
                  ),
                  _SettingsRow(
                    icon: Icons.flag_outlined,
                    title: 'My reported content',
                    onTap: () =>
                        _open(context, const MyReportedContentScreen()),
                  ),
                ],
              ),
              _SettingsGroup(
                title: 'Preferences',
                children: [
                  _SettingsRow(
                    icon: Icons.language_rounded,
                    title: 'Language',
                    subtitle: LanguageController.languageNames[language],
                    translateSubtitle: false,
                    onTap: () => LanguageSwitcher.showBottomSheet(context),
                  ),
                  _SettingsRow(
                    icon: Icons.notifications_outlined,
                    title: 'Notifications',
                    onTap: () =>
                        _open(context, const NotificationSettingsScreen()),
                  ),
                ],
              ),
              _SettingsGroup(
                title: 'Data and storage',
                children: [
                  DataSyncTile(onSync: onSync, color: Colors.transparent),
                  _SettingsRow(
                    icon: Icons.cloud_download_outlined,
                    title: 'Model Library',
                    subtitle: 'Crop models saved on this phone',
                    onTap: () => _open(context, const ModelManagerScreen()),
                  ),
                ],
              ),
              _SettingsGroup(
                title: 'Help and about',
                children: [
                  _SettingsRow(
                    icon: Icons.feedback_outlined,
                    title: 'Help & Support',
                    subtitle: 'Send feedback or report a problem',
                    onTap: () => _open(context, const FeedbackScreen()),
                  ),
                  _SettingsRow(
                    icon: Icons.gavel_rounded,
                    title: 'Terms & Conditions',
                    onTap: () => AboutScreen.showTermsSheet(context),
                  ),
                  _SettingsRow(
                    icon: Icons.privacy_tip_outlined,
                    title: 'Privacy Policy',
                    onTap: () => AboutScreen.showPrivacySheet(context),
                  ),
                  _SettingsRow(
                    icon: Icons.info_outline_rounded,
                    title: 'About Us',
                    subtitle: 'Version ${AppConstants.appVersion}',
                    onTap: () => _open(context, const AboutScreen()),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _SettingsCard(
                children: [
                  _SettingsRow(
                    icon: Icons.logout_rounded,
                    title: 'Log out',
                    opensPage: false,
                    onTap: onLogout,
                  ),
                  _SettingsRow(
                    icon: Icons.delete_outline_rounded,
                    title: 'Delete Account',
                    color: AppColors.errorText,
                    onTap: () =>
                        Navigator.push(context, DeleteAccountScreen.route()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Semantics(
            header: true,
            child: SmartReTranslator(
              text: title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        _SettingsCard(children: children),
      ],
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.outline),
      ),
      child: Column(
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0)
              const Divider(height: 1, indent: 56, color: AppColors.outline),
            child,
          ],
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.translateSubtitle = true,
    this.opensPage = true,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool translateSubtitle;
  final bool opensPage;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: color ?? AppColors.primaryGreen),
      title: SmartReTranslator(
        text: title,
        style: color == null ? null : TextStyle(color: color),
      ),
      subtitle: subtitle == null
          ? null
          : translateSubtitle
          ? SmartReTranslator(text: subtitle)
          : Text(subtitle),
      trailing: opensPage
          ? const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted)
          : null,
    );
  }
}

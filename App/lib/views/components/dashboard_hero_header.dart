import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

class DashboardHeroHeader extends StatelessWidget {
  const DashboardHeroHeader({
    super.key,
    required this.onMenuSelected,
    required this.profile,
  });

  final ValueChanged<String>? onMenuSelected;
  final Widget profile;

  @override
  Widget build(BuildContext context) {
    return Row(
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
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            'AGRHI',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: const Color(0xFF183B2B),
              letterSpacing: 2.4,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        profile,
        _DashboardSettingsButton(onSelected: onMenuSelected),
      ],
    );
  }
}

class _DashboardSettingsButton extends StatelessWidget {
  final ValueChanged<String>? onSelected;

  const _DashboardSettingsButton({required this.onSelected});

  static const _actions = [
    ('language', 'Language', Icons.language_outlined),
    ('notifications', 'Notifications', Icons.notifications_outlined),
    ('sync', 'Sync', Icons.sync_rounded),
    ('feedback', 'Feedback', Icons.feedback_outlined),
    ('about', 'About Us', Icons.info_outline_rounded),
    ('my_reported_content', 'My reported content', Icons.flag_outlined),
    ('logout', 'Logout', Icons.logout_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Open dashboard menu',
      color: Theme.of(context).colorScheme.surface,
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      position: PopupMenuPosition.under,
      enabled: onSelected != null,
      onSelected: onSelected,
      icon: const Icon(Icons.more_vert_rounded),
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

class DashboardWelcome extends StatelessWidget {
  const DashboardWelcome({super.key, this.name, this.category});

  final String? name;
  final String? category;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final greeting = switch (now.hour) {
      < 12 => 'Good morning',
      < 18 => 'Good afternoon',
      _ => 'Good evening',
    };
    final displayName = name?.trim() ?? '';
    final role = category?.trim() ?? '';
    final language = Theme.of(context).textTheme;
    const dateStyle = TextStyle(
      color: Color(0xFFE1EBD9),
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );
    final nameStyle = language.headlineMedium?.copyWith(
      color: Colors.white,
      fontWeight: FontWeight.w800,
      height: 1.12,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: const Color(0xFF173B29),
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/dashboard_bg.jpg',
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                cacheWidth: 1600,
                excludeFromSemantics: true,
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.centerStart,
                    end: AlignmentDirectional.centerEnd,
                    colors: [Color(0xFC142F23), Color(0x9E142F23)],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 19),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    MaterialLocalizations.of(context).formatMediumDate(now),
                    style: dateStyle,
                  ),
                  const SizedBox(height: 12),
                  SmartReTranslator(
                    text: greeting,
                    style: language.titleSmall?.copyWith(
                      color: const Color(0xFFE0F1BD),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Semantics(
                    header: true,
                    child: displayName.isEmpty || displayName == 'Guest User'
                        ? SmartReTranslator(
                            text: 'Your dashboard',
                            style: nameStyle,
                          )
                        : Text(
                            displayName,
                            style: nameStyle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                  ),
                  if (role.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    SmartReTranslator(
                      text:
                          '${role[0].toUpperCase()}${role.substring(1).toLowerCase()}',
                      style: dateStyle,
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

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:agrhi/core/utils/colors.dart';

class ProfileCard extends StatelessWidget {
  const ProfileCard({
    super.key,
    required this.name,
    this.emailVerified = false,
    this.profileImagePath,
    required this.onTap,
  });

  final String name;
  final bool emailVerified;
  final String? profileImagePath;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final path = profileImagePath?.trim();
    final initial = name.trim().characters.firstOrNull?.toUpperCase();
    final fallback = initial == null
        ? const Icon(Icons.person_outline_rounded, size: 20)
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              initial,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          );

    return IconButton(
      onPressed: onTap,
      tooltip: emailVerified ? 'Profile, verified email' : 'Profile',
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: const Color(0xFFE6EFDB),
            foregroundColor: AppColors.primaryGreen,
            child: kIsWeb || path == null || path.isEmpty
                ? fallback
                : ClipOval(
                    child: Image.file(
                      File(path),
                      width: 38,
                      height: 38,
                      cacheWidth: (38 * MediaQuery.devicePixelRatioOf(context))
                          .ceil(),
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          Center(child: fallback),
                    ),
                  ),
          ),
          if (emailVerified)
            const PositionedDirectional(
              end: -3,
              bottom: -3,
              child: CircleAvatar(
                radius: 8,
                backgroundColor: Colors.white,
                child: Icon(
                  Icons.verified_rounded,
                  size: 13,
                  color: AppColors.primaryGreen,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

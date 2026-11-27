import 'package:flutter/material.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';

class FeatureGrid extends StatelessWidget {
  final List<FeatureItem> features;
  final double spacing;

  const FeatureGrid({super.key, required this.features, this.spacing = 10.0});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelSize = MediaQuery.textScalerOf(context).scale(13);
        final tileWidth = labelSize > 19 ? 170.0 : 104.0;
        final crossAxisCount =
            ((constraints.maxWidth + spacing) / (tileWidth + spacing))
                .floor()
                .clamp(1, 5);

        return GridView.builder(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: features.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
            mainAxisExtent: (crossAxisCount == 1 ? 24 : 56) + labelSize * 2.4,
          ),
          itemBuilder: (context, index) {
            final feature = features[index];

            return FeatureCard(
              title: feature.title,
              icon: feature.icon,
              onTap: feature.onTap,
              backgroundColor: feature.backgroundColor,
              iconColor: feature.iconColor,
              horizontal: crossAxisCount == 1,
            );
          },
        );
      },
    );
  }
}

class FeatureCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final Color? backgroundColor;
  final Color? iconColor;
  final bool horizontal;

  const FeatureCard({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.backgroundColor,
    this.iconColor,
    this.horizontal = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color tileColor = backgroundColor ?? Colors.white;
    final Color tileIconColor = iconColor ?? AppColors.primaryGreen;

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: Color(0xFFD7DEC9)),
    );
    final symbol = Icon(icon, size: 28, color: tileIconColor);
    final label = SmartReTranslator(
      text: title,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Color(0xFF1E2C1C),
        height: 1.2,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: horizontal ? TextAlign.start : TextAlign.center,
    );
    return Material(
      color: tileColor,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontal ? 14 : 8,
            vertical: 8,
          ),
          child: horizontal
              ? Row(
                  children: [
                    symbol,
                    const SizedBox(width: 12),
                    Expanded(child: label),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [symbol, const SizedBox(height: 8), label],
                ),
        ),
      ),
    );
  }
}

class FeatureItem {
  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final Color? backgroundColor;
  final Color? iconColor;

  const FeatureItem({
    required this.title,
    required this.icon,
    required this.onTap,
    this.backgroundColor,
    this.iconColor,
  });
}

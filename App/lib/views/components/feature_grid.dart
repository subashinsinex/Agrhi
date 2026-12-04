import 'package:flutter/material.dart';

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';

class FeatureGrid extends StatelessWidget {
  const FeatureGrid({super.key, required this.features, this.primary = false});

  final List<FeatureItem> features;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    const gap = 9.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelSize = MediaQuery.textScalerOf(context).scale(13);
        final minTileWidth = primary ? 94.0 : 152.0;
        final tileWidth = minTileWidth * (labelSize / 13).clamp(1.0, 1.8);
        final columns = ((constraints.maxWidth + gap) / (tileWidth + gap))
            .floor()
            .clamp(1, primary ? 3 : 4);
        final stacked = primary && columns > 1;

        return GridView.builder(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: features.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: gap,
            mainAxisExtent: stacked
                ? 62 + labelSize * 2.55
                : 18 + (labelSize * 2.65).clamp(36, double.infinity),
          ),
          itemBuilder: (context, index) => _FeatureTile(
            feature: features[index],
            stacked: stacked,
            emphasized: primary && index == 0,
          ),
        );
      },
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.feature,
    required this.stacked,
    required this.emphasized,
  });

  final FeatureItem feature;
  final bool stacked;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(stacked ? 16 : 12),
      side: BorderSide(
        color: emphasized ? const Color(0xFF24543B) : const Color(0xFFDCE4D8),
      ),
    );
    final icon = DecoratedBox(
      decoration: BoxDecoration(
        color: emphasized
            ? const Color(0xFF315842)
            : feature.backgroundColor ?? const Color(0xFFEDF3E6),
        borderRadius: BorderRadius.circular(9),
      ),
      child: SizedBox.square(
        dimension: stacked ? 35 : 30,
        child: feature.busy
            ? const Center(
                child: SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : Icon(
                feature.icon,
                size: stacked ? 21 : 18,
                color: emphasized
                    ? const Color(0xFFDEF2B3)
                    : feature.iconColor ?? AppColors.primaryGreen,
              ),
      ),
    );
    final label = SmartReTranslator(
      text: feature.title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        height: 1.2,
        color: emphasized ? Colors.white : const Color(0xFF223328),
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );

    return Material(
      color: emphasized ? const Color(0xFF24543B) : Colors.white,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: feature.onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: stacked ? 11 : 9,
            vertical: 8,
          ),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [icon, const SizedBox(height: 7), label],
                )
              : Row(
                  children: [
                    icon,
                    const SizedBox(width: 8),
                    Expanded(child: label),
                  ],
                ),
        ),
      ),
    );
  }
}

class FeatureItem {
  final String title;
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;
  final Color? backgroundColor;
  final Color? iconColor;

  const FeatureItem({
    required this.title,
    required this.icon,
    required this.onTap,
    this.busy = false,
    this.backgroundColor,
    this.iconColor,
  });
}

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/constants.dart';
import 'package:flutter/material.dart';

abstract final class MarketplaceStyle {
  static const canvas = AppColors.canvas;
  static const ink = Color(0xFF183B2B);
  static const muted = AppColors.textMuted;
  static const border = AppColors.outline;
  static const tint = Color(0xFFE9F0E5);

  static const panelShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(15)),
    side: BorderSide(color: border),
  );

  static String text(Object? value, {String fallback = ''}) {
    final result = value?.toString().trim() ?? '';
    return result.isEmpty ? fallback : result;
  }
}

class MarketplacePhoto extends StatelessWidget {
  const MarketplacePhoto({
    super.key,
    required this.path,
    required this.fallbackIcon,
    this.fit = BoxFit.cover,
  });

  final Object? path;
  final IconData fallbackIcon;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final relative = MarketplaceStyle.text(path);
    final placeholder = ColoredBox(
      color: MarketplaceStyle.tint,
      child: Center(
        child: Icon(fallbackIcon, size: 30, color: AppColors.primaryGreen),
      ),
    );
    if (relative.isEmpty || relative == 'no-image') return placeholder;
    final base = AppConstants.baseUrl.replaceFirst(RegExp(r'/api$'), '');
    final url = '$base${relative.startsWith('/') ? relative : '/$relative'}';
    return LayoutBuilder(
      builder: (context, space) => Image.network(
        url,
        fit: fit,
        cacheWidth: space.hasBoundedWidth && space.maxWidth > 0
            ? (space.maxWidth * MediaQuery.devicePixelRatioOf(context)).ceil()
            : null,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

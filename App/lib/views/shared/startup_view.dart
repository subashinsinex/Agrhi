import 'package:agrhi/core/utils/colors.dart';
import 'package:flutter/material.dart';

class StartupView extends StatelessWidget {
  const StartupView({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F5EF),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) {
            final compact = viewport.maxHeight < 480;
            final logoSize = compact ? 72.0 : 112.0;
            final theme = Theme.of(context).textTheme;
            final reduceMotion = MediaQuery.disableAnimationsOf(context);
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: viewport.maxWidth,
                  minHeight: viewport.maxHeight,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: compact ? 16 : 40,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const SizedBox.shrink(),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(logoSize / 4),
                            child: Image.asset(
                              'assets/images/logo.png',
                              width: logoSize,
                              height: logoSize,
                              cacheWidth: 448,
                              excludeFromSemantics: true,
                            ),
                          ),
                          SizedBox(height: compact ? 12 : 22),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'AGRHI',
                              style: theme.displayLarge?.copyWith(
                                fontSize: compact ? 30 : 40,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 4,
                                color: const Color(0xFF183B2B),
                                height: 1.1,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Smart Farm Assistant',
                            textAlign: TextAlign.center,
                            style: theme.bodyLarge?.copyWith(
                              color: const Color(0xFF465649),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: EdgeInsets.only(top: compact ? 24 : 40),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!reduceMotion) ...[
                              const SizedBox(
                                width: 144,
                                child: LinearProgressIndicator(
                                  minHeight: 3,
                                  color: AppColors.primaryGreen,
                                  backgroundColor: Color(0xFFDCE4D8),
                                  borderRadius: BorderRadius.all(
                                    Radius.circular(3),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                message,
                                textAlign: TextAlign.center,
                                style: theme.bodySmall?.copyWith(
                                  color: const Color(0xFF465649),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

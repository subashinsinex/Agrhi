import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

class LoadErrorNotice extends StatelessWidget {
  const LoadErrorNotice({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Semantics(
              liveRegion: true,
              child: SmartReTranslator(
                text: message,
                textAlign: TextAlign.center,
              ),
            ),
            if (onRetry != null)
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primaryGreen,
                  minimumSize: const Size(48, 48),
                ),
                child: const SmartReTranslator(text: 'Retry'),
              ),
          ],
        ),
      ),
    ),
  );
}

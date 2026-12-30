import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

typedef CropCareStat = ({IconData icon, String label, String value});

/// Summary figures above the crop and farm lists. Uses fewer columns as the
/// reader's text size grows, so no figure or label is cut short.
class CropCareStatsPanel extends StatelessWidget {
  const CropCareStatsPanel({super.key, required this.stats});

  final List<CropCareStat> stats;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(18) / 18;
    final columns = scale > 1.3 ? 2 : 3;
    final divider = Colors.white.withOpacity(0.3);

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF082E1B), Color(0xFF005A2B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var row = 0; row < stats.length; row += columns) ...[
            if (row > 0) Divider(height: 33, thickness: 1, color: divider),
            Row(
              children: [
                for (final (index, stat)
                    in stats.skip(row).take(columns).indexed) ...[
                  if (index > 0)
                    Container(
                      width: 1,
                      height: 60,
                      color: divider,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  Expanded(child: _StatItem(stat: stat)),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({required this.stat});

  final CropCareStat stat;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(stat.icon, color: Colors.white, size: 28),
        const SizedBox(height: 8),
        Text(
          stat.value,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppColors.textWhite,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        SmartReTranslator(
          text: stat.label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.white.withOpacity(0.9),
            fontWeight: FontWeight.w500,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

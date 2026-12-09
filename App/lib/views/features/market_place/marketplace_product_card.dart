import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/services/market_place_services.dart';
import 'package:agrhi/views/features/market_place/marketplace_style.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/material.dart';

class MarketplaceProductCard extends StatelessWidget {
  const MarketplaceProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.onCallTap,
  });

  final Map<String, dynamic> product;
  final VoidCallback onTap;
  final VoidCallback? onCallTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final read = MarketplaceStyle.text;
    final farm = product['product_type'] != 'retail';
    final available = MarketplaceService.isProductAvailable(product);
    final name = read(product['product_name'], fallback: 'Unknown product');
    final seller = read(product['seller_name'], fallback: 'Unknown seller');
    final variety = read(product['variety']);
    final price = read(product['price_per_unit']);
    final unit = read(product['unit']);
    final distance = double.tryParse(read(product['distance_km']));

    return Material(
      color: Colors.white,
      shape: MarketplaceStyle.panelShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1.4,
              child: MarketplacePhoto(
                path: product['image_url'],
                fallbackIcon: farm
                    ? Icons.agriculture_outlined
                    : Icons.storefront_outlined,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Wrap(
                    spacing: 7,
                    runSpacing: 3,
                    children: [
                      SmartReTranslator(
                        text: farm ? 'Farm' : 'Retail',
                        style: text.labelSmall?.copyWith(
                          color: AppColors.primaryGreen,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (!available)
                        SmartReTranslator(
                          text: 'Out of stock',
                          style: text.labelSmall?.copyWith(
                            color: const Color(0xFF984620),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleSmall?.copyWith(
                      color: MarketplaceStyle.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (variety.isNotEmpty)
                    Text(
                      variety,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                  if (price.isNotEmpty)
                    Text.rich(
                      TextSpan(
                        text: '₹$price',
                        style: text.titleMedium?.copyWith(
                          color: AppColors.primaryGreen,
                          fontWeight: FontWeight.w800,
                        ),
                        children: [
                          if (unit.isNotEmpty)
                            TextSpan(
                              text: ' / $unit',
                              style: text.bodySmall?.copyWith(
                                color: MarketplaceStyle.muted,
                              ),
                            ),
                        ],
                      ),
                    )
                  else
                    const SmartReTranslator(text: 'Price unavailable'),
                ],
              ),
            ),
            const Divider(height: 1, color: MarketplaceStyle.border),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(11, 3, 3, 3),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            seller,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: MarketplaceStyle.ink,
                            ),
                          ),
                          if (distance != null &&
                              distance.isFinite &&
                              distance >= 0)
                            Text(
                              MarketplaceService.formatDistance(distance),
                              style: text.bodySmall?.copyWith(
                                color: MarketplaceStyle.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (onCallTap != null)
                    IconButton(
                      tooltip: 'Call seller',
                      onPressed: onCallTap,
                      icon: const Icon(
                        Icons.call_outlined,
                        color: AppColors.primaryGreen,
                        size: 19,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/constants.dart';
import 'package:agrhi/services/market_place_services.dart';
import 'package:flutter/material.dart';

class MarketplaceProductCard extends StatelessWidget {
  final Map<String, dynamic> product;
  final double imageAspectRatio;
  final VoidCallback onTap;
  final VoidCallback onCallTap;

  const MarketplaceProductCard({
    super.key,
    required this.product,
    required this.imageAspectRatio,
    required this.onTap,
    required this.onCallTap,
  });

  String _safeText(dynamic value, {String fallback = ''}) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = product['image_url'];
    final productType = _safeText(product['product_type'], fallback: 'farm');
    final distanceKm = (product['distance_km'] as num?)?.toDouble() ?? 0;
    final isAvailable = product['is_available'] == true;
    final productName = _safeText(
      product['product_name'],
      fallback: 'Unknown Product',
    );
    final sellerName = _safeText(
      product['seller_name'],
      fallback: 'Unknown Seller',
    );
    final variety = _safeText(product['variety']);
    final unit = _safeText(product['unit'], fallback: 'unit');
    final price = _safeText(product['price_per_unit'], fallback: '--');

    final hasValidImage =
        imageUrl != null &&
        imageUrl.toString().trim().isNotEmpty &&
        imageUrl.toString().trim() != 'no-image';

    final typeColor = productType == 'farm'
        ? AppColors.primaryGreen
        : Colors.blue;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.14),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.06),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: imageAspectRatio,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(22),
                        ),
                        child: hasValidImage
                            ? LayoutBuilder(
                                builder: (context, constraints) => Image.network(
                                  '${AppConstants.baseUrl.replaceAll('/api', '')}$imageUrl',
                                  cacheWidth:
                                      (constraints.maxWidth *
                                              MediaQuery.devicePixelRatioOf(
                                                context,
                                              ))
                                          .ceil(),
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) {
                                    return Container(
                                      color: const Color(
                                        0xFFF0F3F4,
                                      ).withOpacity(0.82),
                                      child: const Center(
                                        child: Icon(
                                          Icons.image_not_supported_outlined,
                                          color: AppColors.primaryGreen,
                                          size: 30,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              )
                            : Container(
                                color: const Color(
                                  0xFFF0F3F4,
                                ).withOpacity(0.82),
                                child: const Center(
                                  child: Icon(
                                    Icons.agriculture_rounded,
                                    color: AppColors.primaryGreen,
                                    size: 30,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 90),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: typeColor,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          productType == 'farm' ? 'Farm' : 'Retail',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Material(
                        color: Colors.white.withOpacity(0.94),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: onCallTap,
                          borderRadius: BorderRadius.circular(12),
                          child: const SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(
                              Icons.call_rounded,
                              size: 17,
                              color: AppColors.primaryGreen,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 10,
                      left: 10,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 100),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: isAvailable
                              ? Colors.green.withOpacity(0.95)
                              : Colors.red.withOpacity(0.95),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          isAvailable ? 'In Stock' : 'Out of Stock',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      productName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                        height: 1.2,
                      ),
                    ),
                    if (variety.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        variety,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppColors.textPrimary.withOpacity(0.70),
                          fontWeight: FontWeight.w500,
                          height: 1.2,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(bottom: 3),
                          child: Text(
                            '₹',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryGreen,
                              height: 1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: RichText(
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            text: TextSpan(
                              children: [
                                TextSpan(
                                  text: price,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primaryGreen,
                                    height: 1,
                                  ),
                                ),
                                TextSpan(
                                  text: '/$unit',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.textPrimary.withOpacity(
                                      0.65,
                                    ),
                                    fontWeight: FontWeight.w600,
                                    height: 1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.store_mall_directory_outlined,
                          size: 12,
                          color: Colors.grey,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            sellerName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: AppColors.textPrimary.withOpacity(0.75),
                              fontWeight: FontWeight.w600,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: 12,
                          color: Colors.orange,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            MarketplaceService.formatDistance(distanceKm),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Colors.orange,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

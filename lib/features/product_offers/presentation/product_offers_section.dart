import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/product_offers/models/product_offer.dart';
import 'package:smartclothes/features/product_offers/repositories/product_offer_repository.dart';
import 'package:smartclothes/features/shopping/services/shopping_budget_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_link_service.dart';
import 'package:smartclothes/features/shopping/services/shopping_safety_service.dart';

/// "Bu parçayı bul": up to five real store products for a Style Box
/// suggestion, each from a different brand. Tapping a card opens the
/// product page on the store's own site.
///
/// Shows nothing at all while loading, on errors, or when no offer was
/// entered for this suggestion, so the screen stays as it was.
class ProductOffersSection extends StatefulWidget {
  const ProductOffersSection({
    super.key,
    required this.templateId,
    this.repository,
    this.opener = openInExternalBrowser,
    this.safety = const ShoppingSafetyService(),
    this.clock = DateTime.now,
    this.imageBuilder,
  });

  final String templateId;

  /// Defaults to [ProductOfferRepositoryFactory.forCurrentSession].
  final ProductOfferRepository? repository;
  final UrlOpener opener;
  final ShoppingSafetyService safety;
  final DateTime Function() clock;

  /// Replaces network images (screenshots and tests).
  final Widget Function(BuildContext context, ProductOffer offer)? imageBuilder;

  /// Used when [imageBuilder] is not given (screenshots of whole flows).
  @visibleForTesting
  static Widget Function(BuildContext context, ProductOffer offer)?
      debugImageBuilder;

  @override
  State<ProductOffersSection> createState() => _ProductOffersSectionState();
}

class _ProductOffersSectionState extends State<ProductOffersSection> {
  late Future<List<ProductOffer>> _offers;

  @override
  void initState() {
    super.initState();
    _offers = _load();
  }

  @override
  void didUpdateWidget(covariant ProductOffersSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.templateId != widget.templateId ||
        oldWidget.repository != widget.repository) {
      _offers = _load();
    }
  }

  Future<List<ProductOffer>> _load() async {
    try {
      final repository = widget.repository ??
          ProductOfferRepositoryFactory.forCurrentSession();
      return await repository.offersFor(widget.templateId);
    } catch (_) {
      // Product cards are extra; the rest of the screen works without them.
      return const [];
    }
  }

  Future<void> _open(ProductOffer offer) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    if (widget.safety.isSafeRetailerUri(offer.productUrl)) {
      try {
        opened = await widget.opener(offer.productUrl);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && mounted) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Mağaza sayfası açılamadı. Daha sonra tekrar dene.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ProductOffer>>(
      future: _offers,
      builder: (context, snapshot) {
        final offers = snapshot.data ?? const <ProductOffer>[];
        if (offers.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final now = widget.clock();
        final anyAffiliate = offers.any((offer) => offer.isAffiliate);
        return Padding(
          key: const ValueKey('product-offers'),
          padding: const EdgeInsets.only(top: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Bu parçayı bul', style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(
                'Mağazalardan seçilmiş ürünler',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              SizedBox(
                // Photo plus up to six text lines, growing with text size.
                height: _OfferCard.imageHeight +
                    MediaQuery.textScalerOf(context).scale(20) * 4.5 +
                    20,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: offers.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(width: AppSpacing.sm),
                  itemBuilder: (context, index) => _OfferCard(
                    offer: offers[index],
                    now: now,
                    image: (widget.imageBuilder ??
                            ProductOffersSection.debugImageBuilder)
                        ?.call(context, offers[index]),
                    onTap: () => _open(offers[index]),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Kartlar mağazanın kendi sitesini açar. Fiyat ve stok '
                'mağazada değişebilir.'
                '${anyAffiliate ? ' Bu bağlantıların bazılarından komisyon '
                    'alabiliriz.' : ''}',
                key: const ValueKey('product-offers-note'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.offer,
    required this.now,
    required this.onTap,
    this.image,
  });

  final ProductOffer offer;
  final DateTime now;
  final VoidCallback onTap;
  final Widget? image;

  static const double width = 160;
  static const double imageHeight = 176;

  static const _months = [
    'Oca',
    'Şub',
    'Mar',
    'Nis',
    'May',
    'Haz',
    'Tem',
    'Ağu',
    'Eyl',
    'Eki',
    'Kas',
    'Ara',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final price = offer.priceAt(now);
    final checked = offer.priceCheckedAt?.toLocal();
    final priceText = price == null
        ? 'Fiyat mağazada'
        : ShoppingBudgetService.format(price, currencyCode: offer.currency);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;

    Widget placeholder() => ColoredBox(
          color: colors.surfaceContainerHighest,
          child: Center(
            child: Icon(Icons.storefront_outlined,
                color: colors.onSurfaceVariant, size: 36),
          ),
        );

    final picture = image ??
        (offer.imageUrl == null
            ? placeholder()
            : Image.network(
                offer.imageUrl.toString(),
                fit: BoxFit.cover,
                cacheWidth: (width * dpr).round(),
                errorBuilder: (_, __, ___) => placeholder(),
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : placeholder(),
              ));

    return Semantics(
      button: true,
      label: '${offer.brand}, ${offer.title}, $priceText. '
          '${offer.retailer.displayName} sitesinde aç'
          '${offer.isSponsored ? '. Sponsorlu' : ''}',
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: Card(
          key: ValueKey('product-offer-${offer.id}'),
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: imageHeight,
                  width: width,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      picture,
                      if (offer.isSponsored)
                        Positioned(
                          left: 6,
                          top: 6,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surface.withOpacity(0.92),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              child: Text('Sponsorlu',
                                  style: theme.textTheme.labelSmall),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  // Very large text is cut off instead of overflowing.
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          offer.brand,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          offer.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          priceText,
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          price != null && checked != null
                              ? '${offer.retailer.displayName} · '
                                  '${checked.day} ${_months[checked.month - 1]}'
                              : offer.retailer.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

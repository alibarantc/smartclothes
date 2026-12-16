import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/product_offers/models/product_offer.dart';
import 'package:smartclothes/features/product_offers/presentation/product_offers_section.dart';
import 'package:smartclothes/features/product_offers/repositories/product_offer_repository.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/presentation/retailer_selection_screen.dart';
import 'package:smartclothes/features/shopping/services/shopping_link_service.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/data/clothing_template_catalog.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_actions.dart';
import 'package:smartclothes/features/style_box/presentation/widgets/style_box_widgets.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';

/// One suggestion: what, why, how many outfits, examples with the user's
/// own garments, similar owned pieces and the user's choices.
class StyleBoxDetailScreen extends StatefulWidget {
  const StyleBoxDetailScreen({
    super.key,
    required this.controller,
    required this.templateId,
    this.images,
    this.wardrobeRepository,
    this.shoppingController,
    this.linkService = const ShoppingLinkService(),
    this.productOffers,
    this.productImageBuilder,
  });

  /// Store products for "Bu parçayı bul"; defaults to the session's.
  final ProductOfferRepository? productOffers;

  /// Replaces network product photos (screenshots and tests).
  final Widget Function(BuildContext context, ProductOffer offer)?
      productImageBuilder;

  /// Defaults to [ShoppingController.instance].
  final ShoppingController? shoppingController;
  final ShoppingLinkService linkService;

  final StyleBoxController controller;
  final String templateId;
  final WardrobeImageStore? images;
  final WardrobeRepository? wardrobeRepository;

  @override
  State<StyleBoxDetailScreen> createState() => _StyleBoxDetailScreenState();
}

class _StyleBoxDetailScreenState extends State<StyleBoxDetailScreen> {
  bool _busy = false;

  StyleBoxController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _searchStores(String templateId) {
    final shopping = widget.shoppingController ?? ShoppingController.instance;
    // Loads favourites, budget and target price; screen works meanwhile.
    shopping.initialize(_controller.ownerId);
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RetailerSelectionScreen(
        controller: shopping,
        templateId: templateId,
        linkService: widget.linkService,
      ),
    ));
  }

  Future<void> _run(Future<void> Function() action, String success,
      {bool close = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await runStyleBoxAction(context, action, success: success);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok && close) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final template = clothingTemplatesById[widget.templateId];
    if (template == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Bu öneri artık mevcut değil.')),
      );
    }
    final recommendation = _controller.result?.byTemplate(template.id);
    final wishlisted = _controller.isWishlisted(template.id);
    final preferred = _controller.preferences.preferredStyles;

    Widget section(String title, List<Widget> children) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              ...children,
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title:
            Text(template.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const ValueKey('style-box-detail-wish'),
            tooltip:
                wishlisted ? 'İstek listesinden çıkar' : 'İstek listesine ekle',
            onPressed: _busy
                ? null
                : () => _run(
                      () => _controller.toggleWishlist(template.id),
                      wishlisted
                          ? 'İstek listesinden çıkarıldı.'
                          : 'İstek listesine eklendi.',
                    ),
            icon:
                Icon(wishlisted ? Icons.bookmark : Icons.bookmark_add_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          key: const ValueKey('style-box-detail'),
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            if (_busy) const LinearProgressIndicator(),
            Row(
              children: [
                TemplateTile(template: template, size: 72),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(template.name, style: theme.textTheme.titleLarge),
                      Row(
                        children: [
                          ColorDot(template: template),
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Text(
                              '${template.category.label} · ${template.color}',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                      if (recommendation != null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: PriorityChip(recommendation: recommendation),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(template.description),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Bu genel bir parça önerisidir; belirli bir ürün, marka veya '
              'fiyat değildir. Puan bir satın alma zorunluluğu anlamına '
              'gelmez.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            section('Stil uyumu', [
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final style in ClothingStyle.values)
                    if (template.styles.contains(style))
                      Chip(
                        label: Text(style.label),
                        avatar: preferred.contains(style)
                            ? const Icon(Icons.check, size: 16)
                            : null,
                      ),
                ],
              ),
            ]),
            if (recommendation == null)
              section('Durum', [
                Text(
                  _controller.result == null
                      ? 'Analiz hazırlanıyor…'
                      : 'Bu parça şu an önerilenler arasında değil '
                          '(gizlenmiş, sahip olduğun veya dolabında çok '
                          'benzeri bulunan bir parça olabilir).',
                  key: const ValueKey('style-box-detail-not-ranked'),
                ),
              ])
            else ...[
              section('Neden önerildi?', [
                for (final reason in recommendation.reasons)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('• '),
                        Expanded(child: Text(reason)),
                      ],
                    ),
                  ),
              ]),
              section('Kombin potansiyeli', [
                Text(recommendation.potentialLabel,
                    key: const ValueKey('style-box-detail-potential'),
                    style: theme.textTheme.bodyLarge),
                if (recommendation.potential.newOutfits > 0)
                  Text(
                    'Şu an temiz olan parçalarla: '
                    '${recommendation.potential.newOutfitsToday} kombin.',
                    style: theme.textTheme.bodySmall,
                  ),
              ]),
              if (recommendation.potential.previews.isNotEmpty)
                section('Örnek kombinler', [
                  for (final preview in recommendation.potential.previews)
                    OutfitPreviewRow(
                      preview: preview,
                      template: template,
                      images: widget.images,
                    ),
                ]),
              if (recommendation.compatibleItems.isNotEmpty)
                section('Uyumlu kıyafetlerin', [
                  SizedBox(
                    height: 96,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final item in recommendation.compatibleItems)
                          Padding(
                            padding:
                                const EdgeInsets.only(right: AppSpacing.sm),
                            child: SizedBox(
                              width: 72,
                              child: Column(
                                children: [
                                  GarmentPhoto(
                                      item: item,
                                      images: widget.images,
                                      size: 64),
                                  Text(item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ]),
              if (recommendation.similar.isNotEmpty)
                section('Benzer mevcut parçaların', [
                  for (final match in recommendation.similar)
                    ListTile(
                      key: ValueKey('style-box-similar-${match.item.id}'),
                      contentPadding: EdgeInsets.zero,
                      leading: GarmentPhoto(
                          item: match.item, images: widget.images, size: 44),
                      title: Text(match.item.name),
                      subtitle: Text(
                        '%${(match.score * 100).round()} benzer'
                        '${match.lowConfidence ? ' (bilgiler eksik)' : ''}',
                      ),
                    ),
                ]),
            ],
            ProductOffersSection(
              templateId: template.id,
              repository: widget.productOffers,
              opener: widget.linkService.opener,
              imageBuilder: widget.productImageBuilder,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.tonalIcon(
              key: const ValueKey('style-box-detail-shop'),
              onPressed: () => _searchStores(template.id),
              icon: const Icon(Icons.storefront_outlined),
              label: const Text('Mağazalarda Ara'),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                'Mağazanın kendi sitesi açılır; fiyat ve stok orada görünür.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            FilledButton.icon(
              key: const ValueKey('style-box-detail-add-garment'),
              onPressed: _busy
                  ? null
                  : () => addTemplateAsGarment(
                        context,
                        controller: _controller,
                        template: template,
                        images: widget.images,
                        wardrobeRepository: widget.wardrobeRepository,
                      ),
              icon: const Icon(Icons.add),
              label: const Text('Kıyafet olarak ekle'),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('style-box-detail-owned'),
                    onPressed: _busy
                        ? null
                        : () => markTemplateOwned(
                              context,
                              controller: _controller,
                              template: template,
                              images: widget.images,
                              wardrobeRepository: widget.wardrobeRepository,
                            ),
                    child: const FittedBox(child: Text('Zaten sahibim')),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('style-box-detail-hide'),
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => _controller.hide(template.id),
                              'Öneri gizlendi. Stil Kutusu\'ndaki "Gizlenen '
                              'öneriler" bölümünden geri getirebilirsin.',
                              close: true,
                            ),
                    child: const FittedBox(child: Text('Bunu istemiyorum')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

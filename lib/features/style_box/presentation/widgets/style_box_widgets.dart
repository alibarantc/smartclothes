import 'package:flutter/material.dart';
import 'package:smartclothes/core/widgets/state_views.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/style_box/models/clothing_template.dart';
import 'package:smartclothes/features/style_box/models/outfit_potential.dart';
import 'package:smartclothes/features/style_box/models/style_box_recommendation.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';

/// Local representation of a suggested piece: category icon on its color.
/// Never a photo, so it cannot be mistaken for an owned garment.
class TemplateTile extends StatelessWidget {
  const TemplateTile({super.key, required this.template, this.size = 56});

  final ClothingTemplate template;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Color(template.colorValue);
    final onColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
            ? Colors.white
            : Colors.black87;
    return Semantics(
      label: 'Önerilen parça: ${template.name}',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          borderRadius: AppRadius.roundedSm,
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Icon(categoryIcon(template.category),
            color: onColor, size: size * 0.5),
      ),
    );
  }
}

/// Color dot with an accessible label.
class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.template, this.size = 14});

  final ClothingTemplate template;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Renk: ${template.color}',
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Color(template.colorValue),
            shape: BoxShape.circle,
            border: Border.all(
                color: Theme.of(context).colorScheme.outline, width: 1),
          ),
        ),
      );
}

class PriorityChip extends StatelessWidget {
  const PriorityChip({super.key, required this.recommendation});

  final StyleBoxRecommendation recommendation;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (bg, fg) = switch (recommendation.priority) {
      StyleBoxPriority.high => (
          colors.primaryContainer,
          colors.onPrimaryContainer
        ),
      StyleBoxPriority.useful => (
          colors.secondaryContainer,
          colors.onSecondaryContainer
        ),
      _ => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
    };
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.roundedSm),
      child: Text(
        '${recommendation.priority.label} · ${recommendation.score}',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }
}

/// A suggestion card.
class StyleBoxRecommendationCard extends StatelessWidget {
  const StyleBoxRecommendationCard({
    super.key,
    required this.recommendation,
    required this.wishlisted,
    required this.onToggleWishlist,
    required this.onOpen,
  });

  final StyleBoxRecommendation recommendation;
  final bool wishlisted;
  final VoidCallback? onToggleWishlist;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final template = recommendation.template;
    final id = template.id;
    return Card(
      key: ValueKey('style-box-card-$id'),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TemplateTile(template: template),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(template.name,
                            style: theme.textTheme.titleMedium,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            ColorDot(template: template),
                            const SizedBox(width: AppSpacing.xs),
                            Flexible(
                              child: Text(
                                '${template.category.label} · ${template.color}',
                                style: theme.textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        PriorityChip(recommendation: recommendation),
                      ],
                    ),
                  ),
                  IconButton(
                    key: ValueKey('style-box-wish-$id'),
                    tooltip: wishlisted
                        ? 'İstek listesinden çıkar'
                        : 'İstek listesine ekle',
                    onPressed: onToggleWishlist,
                    icon: Icon(wishlisted
                        ? Icons.bookmark
                        : Icons.bookmark_add_outlined),
                    color: wishlisted ? theme.colorScheme.primary : null,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              // Outfit potential: own icon and accent colour, so it is not
              // confused with the wishlist or shop actions.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.auto_awesome_rounded,
                      size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      recommendation.potentialLabel,
                      key: ValueKey('style-box-potential-$id'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
              if (recommendation.reasons.length > 1 ||
                  (recommendation.reasons.isNotEmpty &&
                      recommendation.potential.newOutfits == 0 &&
                      recommendation.potential.completableOutfits == 0))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    recommendation.reasons.firstWhere(
                        (r) =>
                            !r.contains('yeni kombin') &&
                            !r.contains('mevcut kombinini'),
                        orElse: () => recommendation.reasons.first),
                    style: theme.textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              Row(
                children: [
                  if (wishlisted)
                    const SmartTag(
                        label: 'İstek listende', icon: Icons.bookmark_rounded),
                  const Spacer(),
                  TextButton(
                    key: ValueKey('style-box-open-$id'),
                    onPressed: onOpen,
                    child: const Text('Detayları Gör'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An example outfit: the user's real garments (photos) and the suggested
/// piece, which is labelled "Önerilen parça".
class OutfitPreviewRow extends StatelessWidget {
  const OutfitPreviewRow({
    super.key,
    required this.preview,
    required this.template,
    this.images,
  });

  final OutfitPreview preview;
  final ClothingTemplate template;
  final WardrobeImageStore? images;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: ValueKey('style-box-preview-${preview.id}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final garment in preview.garments)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: SizedBox(
                    width: 72,
                    child: Column(
                      children: [
                        if (ClothingTemplate.isVirtualId(garment.id))
                          TemplateTile(template: template, size: 64)
                        else
                          GarmentPhoto(item: garment, images: images, size: 64),
                        const SizedBox(height: 2),
                        Text(
                          ClothingTemplate.isVirtualId(garment.id)
                              ? 'Önerilen parça'
                              : garment.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: ClothingTemplate.isVirtualId(garment.id)
                                ? FontWeight.bold
                                : null,
                            color: ClothingTemplate.isVirtualId(garment.id)
                                ? theme.colorScheme.primary
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

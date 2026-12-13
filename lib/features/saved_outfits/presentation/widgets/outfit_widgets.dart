import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/saved_outfits/services/outfit_availability_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';

/// Up to four garment photos in a 2×2 grid; `null` entries are deleted
/// garments and show a "missing" placeholder.
class OutfitCollage extends StatelessWidget {
  const OutfitCollage({
    super.key,
    required this.items,
    this.images,
    this.size = 64,
  });

  final List<ClothingItem?> items;
  final WardrobeImageStore? images;
  final double size;

  @override
  Widget build(BuildContext context) {
    final shown = items.take(4).toList();
    final cell = (size - 2) / 2;
    if (shown.length == 1) {
      return GarmentPhoto(item: shown.first, images: images, size: size);
    }
    return SizedBox(
      width: size,
      height: size,
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final item in shown)
            GarmentPhoto(item: item, images: images, size: cell, radius: 4),
        ],
      ),
    );
  }
}

/// Compact availability label ("Giyilmeye hazır", "Kirli parça içeriyor"…).
class AvailabilityBadge extends StatelessWidget {
  const AvailabilityBadge({super.key, required this.status});

  final OutfitAvailability status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = switch (status) {
      OutfitAvailability.ready => colors.primary,
      OutfitAvailability.dirty => colors.tertiary,
      OutfitAvailability.missing => colors.error,
      OutfitAvailability.unknown => colors.onSurfaceVariant,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(status.icon, size: 16, color: color),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            status.label,
            key: ValueKey('availability-${status.name}'),
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// `13.12.2026` in local time.
String formatSavedDate(DateTime date) {
  final local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(local.day)}.${two(local.month)}.${local.year}';
}

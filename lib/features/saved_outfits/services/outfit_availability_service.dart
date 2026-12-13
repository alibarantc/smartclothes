import 'package:flutter/material.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Whether a saved outfit can be worn right now.
enum OutfitAvailability {
  /// Every garment exists and is clean.
  ready,

  /// At least one garment is in the laundry.
  dirty,

  /// At least one garment was deleted from the wardrobe.
  missing,

  /// The wardrobe could not be read, so nothing can be concluded.
  unknown;

  String get label => switch (this) {
        OutfitAvailability.ready => 'Giyilmeye hazır',
        OutfitAvailability.dirty => 'Kirli parça içeriyor',
        OutfitAvailability.missing => 'Eksik parça içeriyor',
        OutfitAvailability.unknown => 'Doğrulanamadı',
      };

  IconData get icon => switch (this) {
        OutfitAvailability.ready => Icons.check_circle_outline,
        OutfitAvailability.dirty => Icons.local_laundry_service_outlined,
        OutfitAvailability.missing => Icons.report_problem_outlined,
        OutfitAvailability.unknown => Icons.help_outline,
      };
}

class OutfitAvailabilityReport {
  const OutfitAvailabilityReport({
    required this.status,
    this.items = const <ClothingItem>[],
    this.missingIds = const <String>[],
    this.dirtyItems = const <ClothingItem>[],
  });

  final OutfitAvailability status;

  /// Garments that still exist, in the outfit's order, with their current
  /// name, photo and laundry state.
  final List<ClothingItem> items;
  final List<String> missingIds;
  final List<ClothingItem> dirtyItems;

  bool get isReady => status == OutfitAvailability.ready;
}

/// Computes availability from the current wardrobe. The wardrobe is read
/// once in bulk and passed in as a map, so no per-outfit queries are made.
class OutfitAvailabilityService {
  const OutfitAvailabilityService();

  /// Builds the lookup map used by [evaluate].
  static Map<String, ClothingItem> index(Iterable<ClothingItem> wardrobe) => {
        for (final item in wardrobe) item.id: item,
      };

  /// [wardrobeById] is `null` when the wardrobe could not be read; that is
  /// reported as [OutfitAvailability.unknown], never as missing garments.
  OutfitAvailabilityReport evaluate(
    SavedOutfit outfit,
    Map<String, ClothingItem>? wardrobeById,
  ) {
    if (wardrobeById == null) {
      return const OutfitAvailabilityReport(status: OutfitAvailability.unknown);
    }
    final items = <ClothingItem>[];
    final missing = <String>[];
    for (final id in outfit.clothingItemIds) {
      final item = wardrobeById[id];
      if (item == null || item.ownerId != outfit.ownerId) {
        missing.add(id);
      } else {
        items.add(item);
      }
    }
    final dirty = items
        .where((item) => item.laundryStatus == LaundryStatus.dirty)
        .toList();
    final status = missing.isNotEmpty
        ? OutfitAvailability.missing
        : dirty.isNotEmpty
            ? OutfitAvailability.dirty
            : OutfitAvailability.ready;
    return OutfitAvailabilityReport(
      status: status,
      items: List<ClothingItem>.unmodifiable(items),
      missingIds: List<String>.unmodifiable(missing),
      dirtyItems: List<ClothingItem>.unmodifiable(dirty),
    );
  }
}

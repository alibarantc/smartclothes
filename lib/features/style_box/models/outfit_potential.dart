import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// One example outfit: real garments plus the suggested (virtual) piece.
class OutfitPreview {
  const OutfitPreview({
    required this.id,
    required this.garments,
    required this.score,
  });

  /// Deterministic: sorted garment IDs joined with `|` (the virtual piece
  /// keeps its `stylebox-candidate:` prefix).
  final String id;

  /// Real garments and the candidate, in outfit order.
  final List<ClothingItem> garments;
  final int score;
}

/// What a candidate would add to the wardrobe. All numbers are exact counts
/// computed from the user's garments, never estimates.
class OutfitPotential {
  const OutfitPotential({
    required this.templateId,
    required this.newOutfits,
    required this.newOutfitsToday,
    required this.completableOutfits,
    required this.previews,
  });

  static const OutfitPotential none = OutfitPotential(
    templateId: '',
    newOutfits: 0,
    newOutfitsToday: 0,
    completableOutfits: 0,
    previews: <OutfitPreview>[],
  );

  final String templateId;

  /// New unique base outfits (top+bottom+shoes or dress+shoes) that include
  /// the candidate, using every owned garment (clean or dirty).
  final int newOutfits;

  /// The same, using only garments that are clean right now.
  final int newOutfitsToday;

  /// Outerwear / accessories: existing base outfits it can complete
  /// (season-compatible, harmonious colors). 0 for base garments.
  final int completableOutfits;

  /// Up to 3 best example outfits.
  final List<OutfitPreview> previews;
}

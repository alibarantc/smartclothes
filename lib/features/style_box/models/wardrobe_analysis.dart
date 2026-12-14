import 'package:smartclothes/features/style_box/models/wardrobe_gap.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// How much the analysis can say about this wardrobe.
enum WardrobeDataLevel {
  /// No garments: only "add clothes" guidance.
  empty,

  /// Fewer than [WardrobeAnalysis.sufficientItems] garments or no complete
  /// outfit: basic gaps only, no confident scores.
  limited,

  sufficient,
}

/// On-device snapshot of the real wardrobe (never stored).
class WardrobeAnalysis {
  const WardrobeAnalysis({
    required this.totalItems,
    required this.cleanItems,
    required this.categoryCounts,
    required this.baseOutfits,
    required this.baseOutfitsToday,
    required this.gaps,
    required this.laundryGaps,
    required this.underusedItems,
    required this.dataLevel,
  });

  static const int sufficientItems = 8;

  final int totalItems;
  final int cleanItems;
  final Map<ClothingCategory, int> categoryCounts;

  /// Unique base outfits with every owned garment.
  final int baseOutfits;

  /// Unique base outfits with clean garments only.
  final int baseOutfitsToday;
  final List<WardrobeGap> gaps;
  final List<LaundryGap> laundryGaps;

  /// Garments not worn for 30+ days (or never) that still combine well.
  final List<ClothingItem> underusedItems;
  final WardrobeDataLevel dataLevel;

  bool get isEmpty => totalItems == 0;
  bool get allDirty => totalItems > 0 && cleanItems == 0;
  bool get hasCriticalGap =>
      gaps.any((gap) => gap.severity == GapSeverity.critical);
}

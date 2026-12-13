import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Why a manual garment selection is not (yet) a valid outfit.
enum OutfitCompositionIssue {
  /// Neither top + bottom + shoes nor dress + shoes is complete.
  incompleteBase,

  /// A dress was combined with a top or a bottom.
  conflictingBase,

  /// More than one piece of a single-slot category (e.g. two shoes).
  duplicateSlot,

  /// More than [SavedOutfitLimits.maxItems] pieces.
  tooManyItems,
}

class OutfitCompositionResult {
  const OutfitCompositionResult(this.issues);

  final Set<OutfitCompositionIssue> issues;

  bool get isValid => issues.isEmpty;

  /// First problem as a Turkish sentence, or `null` when valid.
  String? get message {
    if (issues.contains(OutfitCompositionIssue.conflictingBase)) {
      return 'Elbise, üst veya alt giyimle birlikte seçilemez.';
    }
    if (issues.contains(OutfitCompositionIssue.duplicateSlot)) {
      return 'Üst, alt, elbise, ayakkabı ve dış giyimden yalnızca birer '
          'parça seçebilirsin.';
    }
    if (issues.contains(OutfitCompositionIssue.tooManyItems)) {
      return 'Bir kombinde en fazla ${SavedOutfitLimits.maxItems} parça '
          'olabilir.';
    }
    if (issues.contains(OutfitCompositionIssue.incompleteBase)) {
      return 'Üst + alt + ayakkabı veya elbise + ayakkabı seçmelisin.';
    }
    return null;
  }
}

/// Rules for manually built outfits. Base outfits are top + bottom + shoes
/// or dress + shoes; outerwear and accessories are optional extras.
class OutfitComposition {
  const OutfitComposition();

  /// Categories that may appear at most once in an outfit.
  static const Set<ClothingCategory> singleSlot = {
    ClothingCategory.tops,
    ClothingCategory.bottoms,
    ClothingCategory.dresses,
    ClothingCategory.shoes,
    ClothingCategory.outerwear,
  };

  /// Dress and top/bottom are mutually exclusive bases.
  static bool conflicts(ClothingCategory a, ClothingCategory b) {
    bool pair(ClothingCategory x, ClothingCategory y) =>
        (a == x && b == y) || (a == y && b == x);
    return pair(ClothingCategory.dresses, ClothingCategory.tops) ||
        pair(ClothingCategory.dresses, ClothingCategory.bottoms);
  }

  OutfitCompositionResult check(List<ClothingItem> items) {
    final issues = <OutfitCompositionIssue>{};
    final counts = <ClothingCategory, int>{};
    for (final item in items) {
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }
    int count(ClothingCategory category) => counts[category] ?? 0;

    if (items.length > SavedOutfitLimits.maxItems) {
      issues.add(OutfitCompositionIssue.tooManyItems);
    }
    for (final category in singleSlot) {
      if (count(category) > 1) issues.add(OutfitCompositionIssue.duplicateSlot);
    }
    final hasDress = count(ClothingCategory.dresses) > 0;
    if (hasDress &&
        (count(ClothingCategory.tops) > 0 ||
            count(ClothingCategory.bottoms) > 0)) {
      issues.add(OutfitCompositionIssue.conflictingBase);
    }
    final hasShoes = count(ClothingCategory.shoes) > 0;
    final separates =
        count(ClothingCategory.tops) > 0 && count(ClothingCategory.bottoms) > 0;
    if (!hasShoes || !(separates || hasDress)) {
      issues.add(OutfitCompositionIssue.incompleteBase);
    }
    return OutfitCompositionResult(issues);
  }

  /// Adds [item] to [current], replacing a piece it cannot coexist with
  /// (the same single-slot category, or a conflicting base). Never adds the
  /// same garment twice. Returns the new list.
  List<ClothingItem> select(List<ClothingItem> current, ClothingItem item) {
    if (current.any((existing) => existing.id == item.id)) return current;
    final kept = current.where((existing) {
      if (singleSlot.contains(item.category) &&
          existing.category == item.category) {
        return false;
      }
      return !conflicts(existing.category, item.category);
    }).toList();
    return [...kept, item];
  }
}

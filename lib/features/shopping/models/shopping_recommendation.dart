import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/style_box/models/style_box_recommendation.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Purchase value hints (information only).
class ShoppingValue {
  const ShoppingValue({
    this.costPerNewOutfitMinor,
    this.newOutfits,
    this.costPerWearMinor,
    this.wearCount,
  });

  /// Target price / new base outfits (only when both are known and > 0).
  final int? costPerNewOutfitMinor;
  final int? newOutfits;

  /// Purchase price / real wears of the linked garment (only when worn).
  final int? costPerWearMinor;

  /// Real wears of the linked garment (0 = not worn yet).
  final int? wearCount;
}

/// A list item with its personalized priority and the reasons for it.
class ShoppingRecommendation {
  const ShoppingRecommendation({
    required this.item,
    required this.score,
    required this.reasons,
    required this.value,
    this.styleBox,
    this.similarOwned = const <ClothingItem>[],
    this.lowConfidence = false,
  });

  final ShoppingListItem item;

  /// 0..100.
  final int score;
  final List<String> reasons;
  final ShoppingValue value;

  /// Stil Kutusu analysis of the template, when there is one.
  final StyleBoxRecommendation? styleBox;
  final List<ClothingItem> similarOwned;
  final bool lowConfidence;
}

import 'package:smartclothes/features/shopping/models/shopping_budget.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/models/shopping_recommendation.dart';
import 'package:smartclothes/features/shopping/services/shopping_budget_service.dart';
import 'package:smartclothes/features/style_box/models/style_box_recommendation.dart';
import 'package:smartclothes/features/style_box/models/wardrobe_analysis.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';

/// Central shopping priority weights (sum 100).
abstract final class ShoppingPriorityWeights {
  static const int potential = 30;
  static const int gap = 25;
  static const int style = 15;
  static const int seasonWeather = 10;
  static const int budget = 10;
  static const int userPriority = 10;

  /// A similar owned piece multiplies the score by this.
  static const double similarPenalty = 0.6;

  static const Map<String, int> all = {
    'potential': potential,
    'gap': gap,
    'style': style,
    'seasonWeather': seasonWeather,
    'budget': budget,
    'userPriority': userPriority,
  };
}

enum ShoppingSort {
  smart,
  manualPriority,
  priceLowToHigh,
  priceHighToLow,
  newest
}

/// Orders the shopping list. Wardrobe signals come straight from the Stil
/// Kutusu result (not scored again); missing signals are left out and the
/// rest re-normalized; an unknown price is never treated as affordable.
class ShoppingPriorityService {
  const ShoppingPriorityService();

  ShoppingRecommendation evaluate(
    ShoppingListItem item, {
    StyleBoxRecommendation? styleBox,
    required BudgetSummary budget,
    int? maxItemPriceMinor,
    Map<String, ClothingItem> wardrobe = const {},
    WardrobeAnalysis? analysis,
  }) {
    final components = <String, double>{};
    final reasons = <String>[];
    final sb = styleBox;
    if (sb != null) {
      // Same values the Stil Kutusu score used (0..1).
      for (final key in const ['potential', 'gap', 'style', 'seasonWeather']) {
        final value = sb.components[key];
        if (value != null) components[key] = value;
      }
      final p = sb.potential;
      if (p.newOutfits > 0) {
        reasons.add('${p.newOutfits} yeni kombin oluşturmanı sağlayabilir.');
      } else if (p.completableOutfits > 0) {
        reasons.add('${p.completableOutfits} mevcut kombinini '
            'tamamlayabilir.');
      }
      if ((sb.components['seasonWeather'] ?? 0) >= 0.7 &&
          sb.template.seasons.contains(ClothingSeason.winter) &&
          (sb.template.warmthLevel ?? 0) >= 4) {
        reasons.add('Kışlık kombinlerin için faydalı olabilir.');
      }
    }
    final fits = ShoppingBudgetService.fitsBudget(item, budget,
        maxItemPriceMinor: maxItemPriceMinor);
    if (fits != null) {
      components['budget'] = fits ? 1 : 0;
      if (!fits) reasons.add('Bu ürün belirlediğin bütçeyi aşıyor.');
    }
    components['userPriority'] = switch (item.priority) {
      ShoppingPriority.high => 1.0,
      ShoppingPriority.normal => 0.5,
      ShoppingPriority.low => 0.0,
    };

    var earned = 0.0;
    var available = 0;
    for (final entry in components.entries) {
      final weight = ShoppingPriorityWeights.all[entry.key]!;
      earned += weight * entry.value;
      available += weight;
    }
    var score = available == 0 ? 0 : (100 * earned / available).round();

    final similar = [
      for (final match in sb?.similar ?? const <SimilarityMatch>[])
        if (wardrobe.isEmpty || wardrobe.containsKey(match.item.id)) match.item,
    ];
    if (similar.isNotEmpty) {
      score = (score * ShoppingPriorityWeights.similarPenalty).round();
      reasons.add('Gardırobunda benzer bir parçan bulunuyor: '
          '${similar.first.name}.');
    }
    // An owned but dirty garment of the same kind can cover the need.
    final laundry = analysis?.laundryGaps
        .where((gap) => similar.any((s) => s.id == gap.item.id))
        .toList();
    if (laundry != null && laundry.isNotEmpty) {
      reasons.add('Mevcut parçanı temizleyerek aynı ihtiyacı '
          'karşılayabilirsin.');
    }

    final value = valueOf(item,
        newOutfits: sb?.potential.newOutfits,
        linked: item.linkedClothingItemId == null
            ? null
            : wardrobe[item.linkedClothingItemId]);
    return ShoppingRecommendation(
      item: item,
      score: score.clamp(0, 100),
      reasons: List.unmodifiable(reasons),
      value: value,
      styleBox: sb,
      similarOwned: List.unmodifiable(similar),
      // Manual items without a template have only user signals.
      lowConfidence: components.length <= 2,
    );
  }

  /// Cost per new outfit (target price) and per real wear (purchase price
  /// of the linked garment). Nothing is estimated.
  static ShoppingValue valueOf(ShoppingListItem item,
      {int? newOutfits, ClothingItem? linked}) {
    final target = item.targetPriceMinor;
    final perOutfit = target != null && newOutfits != null && newOutfits > 0
        ? (target / newOutfits).round()
        : null;
    final actual = item.actualPriceMinor;
    final wears = linked?.wearCount;
    final perWear = actual != null && wears != null && wears > 0
        ? (actual / wears).round()
        : null;
    return ShoppingValue(
      costPerNewOutfitMinor: perOutfit,
      newOutfits: perOutfit == null ? null : newOutfits,
      costPerWearMinor: perWear,
      wearCount: linked == null ? null : wears,
    );
  }

  /// Sorts with a deterministic tie-break (ID).
  static List<ShoppingRecommendation> sort(
      List<ShoppingRecommendation> list, ShoppingSort sort) {
    int byId(ShoppingRecommendation a, ShoppingRecommendation b) =>
        a.item.id.compareTo(b.item.id);
    int price(ShoppingRecommendation r, {required bool high}) =>
        r.item.targetPriceMinor ?? (high ? -1 : 1 << 40);
    final sorted = [...list];
    sorted.sort((a, b) {
      final int result = switch (sort) {
        ShoppingSort.smart => b.score.compareTo(a.score),
        ShoppingSort.manualPriority =>
          a.item.priority.index.compareTo(b.item.priority.index),
        ShoppingSort.priceLowToHigh =>
          price(a, high: false).compareTo(price(b, high: false)),
        ShoppingSort.priceHighToLow =>
          price(b, high: true).compareTo(price(a, high: true)),
        ShoppingSort.newest => b.item.createdAt.compareTo(a.item.createdAt),
      };
      return result != 0 ? result : byId(a, b);
    });
    return sorted;
  }
}

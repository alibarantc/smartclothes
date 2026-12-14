import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/models/suggested_outfit.dart';
import 'package:smartclothes/features/outfits/services/usage_scoring_service.dart';
import 'package:smartclothes/features/outfits/services/weather_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/services/laundry_availability_service.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

/// Offline, explainable recommendations built only from actual clean garments.
///
/// There is no AI, web shopping data or external image source. Weather is an
/// optional, already-fetched [WeatherContext]: without it the results and
/// their order are exactly those of the #13 engine.
/// Recompute on each request rather than caching potentially dirty garments.
class OutfitRecommendationService {
  const OutfitRecommendationService();

  static const _laundry = LaundryAvailabilityService();
  static const _weatherScoring = WeatherScoringService();
  static const _usageScoring = UsageScoringService();

  /// Maximum number of results for an on-device preview.
  static const int defaultLimit = 5;

  List<SuggestedOutfit> recommend({
    required String ownerId,
    required Iterable<ClothingItem> wardrobe,
    ClothingSeason? season,
    ClothingOccasion? occasion,
    int limit = defaultLimit,
    OutfitPersonalization personalization = const OutfitPersonalization(),
    WeatherContext? weather,
    WearUsageContext? usage,
  }) {
    if (limit <= 0) return <SuggestedOutfit>[];
    return selectTop(
      buildAll(
        ownerId: ownerId,
        wardrobe: wardrobe,
        season: season,
        occasion: occasion,
        personalization: personalization,
        weather: weather,
        usage: usage,
      ),
      limit,
    );
  }

  /// Every valid, unique combination of the owner's clean garments, scored
  /// but not limited (top + bottom + shoes, or dress + shoes, with an
  /// optional layer). [recommend] takes the best [defaultLimit] of these.
  List<SuggestedOutfit> buildAll({
    required String ownerId,
    required Iterable<ClothingItem> wardrobe,
    ClothingSeason? season,
    ClothingOccasion? occasion,
    OutfitPersonalization personalization = const OutfitPersonalization(),
    WeatherContext? weather,
    WearUsageContext? usage,
  }) {
    final allowed = _laundry.eligibleForOutfits(wardrobe)
        .where((item) => item.ownerId == ownerId)
        .where((item) => season == null ||
            item.seasons.isEmpty || item.seasons.contains(season))
        .where((item) => occasion == null ||
            item.occasions.isEmpty || item.occasions.contains(occasion))
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));

    // Corrupted legacy inventories may contain duplicate ids; keep only one.
    final unique = <String, ClothingItem>{
      for (final item in allowed) item.id: item,
    };
    final items = unique.values.toList();
    List<ClothingItem> category(ClothingCategory category) =>
        items.where((item) => item.category == category).toList();

    final tops = category(ClothingCategory.tops);
    final bottoms = category(ClothingCategory.bottoms);
    final dresses = category(ClothingCategory.dresses);
    final shoes = category(ClothingCategory.shoes);
    final outerwear = category(ClothingCategory.outerwear);

    final suggestions = <SuggestedOutfit>[];
    final usedIds = <String>{};

    void addOutfit(List<ClothingItem> garments) {
      if (garments.map((item) => item.id).toSet().length != garments.length) {
        return;
      }
      final ids = garments.map((item) => item.id).toList()..sort();
      final key = ids.join('|');
      if (!usedIds.add(key)) return;
      final weatherScore = weather == null
          ? WeatherScore.neutral
          : _weatherScoring.score(garments, weather);
      final usageScore = usage == null
          ? UsageScore.neutral
          : _usageScoring.score(garments, usage);
      final score = _score(
        garments,
        season: season,
        occasion: occasion,
        personalization: personalization,
        weather: weather,
        usage: usage,
      );
      final reasons = <String>['Dolabındaki temiz kıyafetlerden'];
      if (garments.any((item) => item.isFavorite)) {
        reasons.add('Favori parçan kullanıldı');
      }
      if (_neutralOrMatching(garments)) {
        reasons.add('Uyumlu veya nötr renkler');
      }
      if (personalization.styleBonus(garments) > 0) {
        reasons.add('Tarz tercihlerinle uyumlu');
      }
      if (personalization.colorBonus(garments) > 0) {
        reasons.add('Sevdiğin renkler');
      }
      // Weather reasons only for signals the scoring actually found.
      for (final signal in WeatherSignal.values) {
        if (weatherScore.signals.contains(signal)) reasons.add(signal.reason);
      }
      // Usage reasons only for signals backed by the wear history.
      for (final signal in UsageSignal.values) {
        if (usageScore.signals.contains(signal)) reasons.add(signal.reason);
      }
      suggestions.add(SuggestedOutfit(
        id: key,
        items: List<ClothingItem>.unmodifiable(garments),
        score: score,
        reasons: List<String>.unmodifiable(reasons),
        weatherScore: weatherScore.points,
        weatherSignals: weatherScore.signals,
        usageScore: usageScore.points,
      ));
    }

    // For a cold season filter, or weather that calls for a layer (cold,
    // rain, snow, strong wind), optionally include an owned, clean coat or
    // jacket. Only garments that passed the filters above are candidates.
    final weatherWantsLayer =
        weather != null && _weatherScoring.needsOuterwear(weather);
    ClothingItem? layerFor(List<ClothingItem> base) {
      final seasonalLayer = season == ClothingSeason.winter ||
          season == ClothingSeason.autumn;
      if (!seasonalLayer && !weatherWantsLayer) return null;
      if (outerwear.isEmpty) return null;
      int scoreWith(List<ClothingItem> garments) => _score(
            garments,
            season: season,
            occasion: occasion,
            personalization: personalization,
            weather: weather,
            usage: usage,
          );
      final ranked = [...outerwear]..sort((a, b) {
          final compare =
              scoreWith([...base, b]).compareTo(scoreWith([...base, a]));
          return compare == 0 ? a.id.compareTo(b.id) : compare;
        });
      final best = ranked.first;
      // A weather-only layer is added only when it actually helps.
      if (!seasonalLayer && scoreWith([...base, best]) < scoreWith(base)) {
        return null;
      }
      return best;
    }

    for (final top in tops) {
      for (final bottom in bottoms) {
        for (final shoe in shoes) {
          final parts = <ClothingItem>[top, bottom, shoe];
          final layer = layerFor(parts);
          if (layer != null) parts.add(layer);
          addOutfit(parts);
        }
      }
    }

    // Dresses are an alternative to tops+bottoms, never worn as both.
    for (final dress in dresses) {
      for (final shoe in shoes) {
        final parts = <ClothingItem>[dress, shoe];
        final layer = layerFor(parts);
        if (layer != null) parts.add(layer);
        addOutfit(parts);
      }
    }

    return suggestions;
  }

  /// Highest score first; equal scores by ID, so the order is stable.
  static List<SuggestedOutfit> selectTop(
      List<SuggestedOutfit> suggestions, int limit) {
    final sorted = [...suggestions]..sort((a, b) {
        final result = b.score.compareTo(a.score);
        return result != 0 ? result : a.id.compareTo(b.id);
      });
    return List<SuggestedOutfit>.unmodifiable(sorted.take(limit));
  }

  /// The engine's base score for [items] (no season/occasion filter,
  /// weather or usage), used to rank outfit previews elsewhere.
  int scoreOutfit(
    List<ClothingItem> items, {
    OutfitPersonalization personalization = const OutfitPersonalization(),
  }) =>
      _score(items, personalization: personalization);

  /// Whether [color] is one of the engine's neutral colors.
  static bool isNeutralColor(String color) =>
      _neutralColors.contains(color.trim().toLowerCase());

  /// At most one non-neutral color among [items].
  static bool isNeutralOrMatching(List<ClothingItem> items) =>
      _neutralOrMatchingColors(items);

  int _score(
    List<ClothingItem> items, {
    ClothingSeason? season,
    ClothingOccasion? occasion,
    required OutfitPersonalization personalization,
    WeatherContext? weather,
    WearUsageContext? usage,
  }) {
    var score = 10;
    for (final item in items) {
      if (item.isFavorite) score += 5;
      if (season != null && item.seasons.contains(season)) score += 3;
      if (occasion != null && item.occasions.contains(occasion)) score += 3;
    }
    if (_neutralOrMatching(items)) score += 4;
    score += personalization.styleBonus(items);
    score += personalization.colorBonus(items);
    if (weather != null) score += _weatherScoring.score(items, weather).points;
    if (usage != null) score += _usageScoring.score(items, usage).points;
    return score;
  }

  /// Whether the weather calls for an outer layer.
  bool weatherNeedsOuterwear(WeatherContext weather) =>
      _weatherScoring.needsOuterwear(weather);

  static const _neutralColors = <String>{
    'siyah', 'beyaz', 'gri', 'bej', 'krem', 'ekru',
    'lacivert', 'kahverengi', 'antrasit', 'füme', 'taş',
  };

  bool _neutralOrMatching(List<ClothingItem> items) =>
      _neutralOrMatchingColors(items);

  static bool _neutralOrMatchingColors(List<ClothingItem> items) {
    final colors = items
        .map((item) => item.color.trim().toLowerCase())
        .where((color) => color.isNotEmpty)
        .toList();
    if (colors.isEmpty) return false;
    final accentColors =
        colors.where((color) => !_neutralColors.contains(color)).toSet();
    return accentColors.length <= 1;
  }
}

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/models/suggested_outfit.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/outfits/services/usage_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

/// Remembers the last [OutfitRecommendationService.recommend] result of one
/// screen, so a rebuild that changes none of the inputs (a saved outfit, a
/// tab switch, a reload that returned the same garments) does not rank every
/// combination of a large wardrobe again.
///
/// Inputs are compared by value: owner, filters and limit; every garment's
/// full stored record (so any edit, laundry change or wear is a new input);
/// the personalization signals; the weather fields used for scoring; and the
/// usage window. Any difference recomputes, so results always match a fresh
/// call.
class RecommendationMemo {
  RecommendationMemo([this.engine = const OutfitRecommendationService()]);

  final OutfitRecommendationService engine;

  /// How often the engine actually ran (performance regression tests).
  @visibleForTesting
  int computeCount = 0;

  String? _owner;
  ClothingSeason? _season;
  ClothingOccasion? _occasion;
  int? _limit;
  List<ClothingItem>? _wardrobe;
  List<String>? _wardrobeRecords;
  OutfitPersonalization? _personalization;
  WeatherContext? _weather;
  WearUsageContext? _usage;
  List<SuggestedOutfit>? _result;

  List<SuggestedOutfit> recommend({
    required String ownerId,
    required List<ClothingItem> wardrobe,
    ClothingSeason? season,
    ClothingOccasion? occasion,
    int limit = OutfitRecommendationService.defaultLimit,
    OutfitPersonalization personalization = const OutfitPersonalization(),
    WeatherContext? weather,
    WearUsageContext? usage,
  }) {
    final cached = _result;
    if (cached != null &&
        _owner == ownerId &&
        _season == season &&
        _occasion == occasion &&
        _limit == limit &&
        _sameWardrobe(wardrobe) &&
        _samePersonalization(_personalization, personalization) &&
        _sameWeather(_weather, weather) &&
        _sameUsage(_usage, usage)) {
      // Later comparisons can start with an identity check.
      _wardrobe = wardrobe;
      return cached;
    }
    computeCount++;
    final result = engine.recommend(
      ownerId: ownerId,
      wardrobe: wardrobe,
      season: season,
      occasion: occasion,
      limit: limit,
      personalization: personalization,
      weather: weather,
      usage: usage,
    );
    _owner = ownerId;
    _season = season;
    _occasion = occasion;
    _limit = limit;
    _wardrobe = wardrobe;
    _wardrobeRecords = null;
    _personalization = personalization;
    _weather = weather;
    _usage = usage;
    _result = result;
    return result;
  }

  /// Drops the remembered result (for example on an account change).
  void clear() {
    _result = null;
    _wardrobe = null;
    _wardrobeRecords = null;
  }

  static String _record(ClothingItem item) => jsonEncode(item.toJson());

  bool _sameWardrobe(List<ClothingItem> wardrobe) {
    final previous = _wardrobe;
    if (previous == null) return false;
    if (identical(previous, wardrobe)) return true;
    if (previous.length != wardrobe.length) return false;
    var allIdentical = true;
    for (var i = 0; i < wardrobe.length; i++) {
      if (!identical(previous[i], wardrobe[i])) {
        allIdentical = false;
        break;
      }
    }
    if (allIdentical) return true;
    final records = _wardrobeRecords ??= [
      for (final item in previous) _record(item),
    ];
    for (var i = 0; i < wardrobe.length; i++) {
      if (identical(previous[i], wardrobe[i])) continue;
      if (records[i] != _record(wardrobe[i])) return false;
    }
    return true;
  }

  static bool _samePersonalization(
      OutfitPersonalization? a, OutfitPersonalization b) {
    if (a == null) return false;
    if (identical(a, b)) return true;
    return setEquals(a.explicitStyles, b.explicitStyles) &&
        mapEquals(a.profileStyles, b.profileStyles) &&
        mapEquals(a.preferredColors, b.preferredColors);
  }

  static bool _sameWeather(WeatherContext? a, WeatherContext? b) {
    if (a == null || b == null) return a == null && b == null;
    return a.temperature == b.temperature &&
        a.isRainy == b.isRainy &&
        a.isSnowy == b.isSnowy &&
        a.windSpeedKmh == b.windSpeedKmh;
  }

  static bool _sameUsage(WearUsageContext? a, WearUsageContext? b) {
    if (a == null || b == null) return a == null && b == null;
    return a.today == b.today &&
        a.hasHistory == b.hasHistory &&
        mapEquals(a.lastWornDayByFingerprint, b.lastWornDayByFingerprint) &&
        mapEquals(a.wearsLast7DaysByItem, b.wearsLast7DaysByItem);
  }
}

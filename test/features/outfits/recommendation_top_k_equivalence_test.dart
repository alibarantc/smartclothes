// The fast top-k path in recommend() must return exactly what ranking every
// combination did (selectTop(buildAll(...))): same outfits, order, scores,
// reasons and signals, for every limit, filter, weather and usage input.
import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/outfits/models/suggested_outfit.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/outfits/services/usage_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

import '../../perf/perf_support.dart';

void main() {
  const engine = OutfitRecommendationService();

  List<Object> describe(List<SuggestedOutfit> outfits) => [
        for (final o in outfits)
          [
            o.id,
            o.score,
            o.items.map((i) => i.id).join(','),
            o.reasons.join(';'),
            o.weatherScore,
            o.weatherSignals.map((s) => s.name).join(','),
            o.usageScore,
          ],
      ];

  final usage = WearUsageContext(
    today: DateTime(2026, 3, 10),
    lastWornDayByFingerprint: const {},
    wearsLast7DaysByItem: const {'g3': 2, 'g40': 1},
    hasHistory: true,
  );
  final contexts = <String, (WeatherContext?, WearUsageContext?)>{
    'plain': (null, null),
    'cold rain': (const WeatherContext(temperature: 4, isRainy: true), null),
    'hot': (const WeatherContext(temperature: 31), usage),
    'usage': (null, usage),
  };
  const personalizations = [
    OutfitPersonalization(),
    OutfitPersonalization(
      explicitStyles: {ClothingStyle.casual},
      preferredColors: {'siyah': 1, 'lacivert': 0.5},
    ),
  ];

  for (final size in [0, 7, 20, 60]) {
    final wardrobe = syntheticWardrobe(size);
    // Favorites create many equal-score ties, which must break by ID.
    final withFavorites = [
      for (final item in wardrobe)
        int.parse(item.id.substring(1)) % 3 == 0
            ? item.copyWith(isFavorite: true)
            : item,
    ];
    for (final entry in contexts.entries) {
      for (final season in [
        null,
        ClothingSeason.winter,
        ClothingSeason.summer
      ]) {
        for (final personalization in personalizations) {
          for (final limit in [
            1,
            3,
            OutfitRecommendationService.defaultLimit,
            50
          ]) {
            test(
                'size $size, ${entry.key}, $season, limit $limit, '
                'personalized ${personalization.hasSignals}', () {
              final (weather, usageContext) = entry.value;
              final reference = OutfitRecommendationService.selectTop(
                engine.buildAll(
                  ownerId: 'demo',
                  wardrobe: withFavorites,
                  season: season,
                  personalization: personalization,
                  weather: weather,
                  usage: usageContext,
                ),
                limit,
              );
              final fast = engine.recommend(
                ownerId: 'demo',
                wardrobe: withFavorites,
                season: season,
                limit: limit,
                personalization: personalization,
                weather: weather,
                usage: usageContext,
              );
              expect(describe(fast), describe(reference));
            });
          }
        }
      }
    }
  }

  test('another owner\'s garments never enter the fast path', () {
    final mine = syntheticWardrobe(20);
    final theirs = syntheticWardrobe(20, owner: 'other')
        .map((i) => i.copyWith(isFavorite: true))
        .toList();
    final result = engine.recommend(
        ownerId: 'demo', wardrobe: [...mine, ...theirs], limit: 50);
    expect(result, isNotEmpty);
    expect(result.expand((o) => o.items).every((i) => i.ownerId == 'demo'),
        isTrue);
  });
}

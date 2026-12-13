import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/outfits/services/outfit_recommendation_service.dart';
import 'package:smartclothes/features/outfits/services/usage_scoring_service.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

import '../saved_outfits/saved_outfit_fakes.dart';
import '../wear_history/wear_fakes.dart';

void main() {
  const scoring = UsageScoringService();
  final base = basicWardrobe();
  ClothingItem byId(String id) => base.firstWhere((item) => item.id == id);
  final outfit = [byId('top1'), byId('bottom1'), byId('shoe1')];

  WearUsageContext context(List entries) =>
      WearUsageContext.fromEntries(entries.cast(),
          now: wearNow, hasHistory: true);

  test('same outfit: today -20, yesterday -12, within 3 days -6', () {
    int pointsFor(DateTime? day) => scoring
        .score(
            outfit
                .map((i) => i.copyWith(wearCount: 1, lastWornAt: wearNow))
                .toList(),
            context([wearEntry('w', outfit, day: day)]))
        .points;
    // The single most recent step only (pieces' own adjustments are 0 here).
    expect(pointsFor(null), UsageScoreWeights.wornToday);
    expect(pointsFor(DateTime(2026, 12, 12)), UsageScoreWeights.wornYesterday);
    expect(
        pointsFor(DateTime(2026, 12, 10)), UsageScoreWeights.wornWithin3Days);
    expect(pointsFor(DateTime(2026, 12, 8)), 0);
  });

  test('frequently worn pieces get a small, capped penalty', () {
    final entries = [
      for (var d = 9; d <= 12; d++)
        wearEntry('w$d', outfit, day: DateTime(2026, 12, d)),
    ];
    final other = [byId('top1'), byId('bottom1'), byId('shoe1'), byId('acc1')]
        .map((i) => i.copyWith(wearCount: 4, lastWornAt: wearNow))
        .toList();
    final score = scoring.score(other, context(entries));
    expect(score.points, UsageScoreWeights.maxPiecePenalty);
  });

  test('unused and never worn pieces get a capped bonus with reasons', () {
    final old = DateTime(2026, 10, 1, 12);
    final pieces = [
      byId('top2').copyWith(wearCount: 2, lastWornAt: old),
      byId('dress1'), // never worn
      byId('coat1'), // never worn
      byId('acc1'), // never worn
    ];
    final score = scoring.score(pieces, context([wearEntry('w', outfit)]));
    expect(score.points, UsageScoreWeights.maxPieceBonus);
    expect(
        score.signals,
        containsAll([
          UsageSignal.longUnworn,
          UsageSignal.neverWorn,
          UsageSignal.lessUsedRecently
        ]));
  });

  test('without history nothing changes', () {
    final none =
        WearUsageContext.fromEntries(const [], now: wearNow, hasHistory: false);
    expect(scoring.score(outfit, none), same(UsageScore.neutral));
  });

  group('recommendation engine', () {
    const engine = OutfitRecommendationService();
    final wardrobe = [
      ...base,
      garment('top3', ClothingCategory.tops, name: 'Mavi tişört'),
      garment('bottom2', ClothingCategory.bottoms, name: 'Siyah pantolon'),
      garment('dirty1', ClothingCategory.tops,
          name: 'Kirli üst', status: LaundryStatus.dirty),
    ];

    test('no usage context → identical to the #15 results', () {
      final plain = engine.recommend(ownerId: 'demo', wardrobe: wardrobe);
      final empty = engine.recommend(
          ownerId: 'demo',
          wardrobe: wardrobe,
          usage: WearUsageContext.fromEntries(const [],
              now: wearNow, hasHistory: false));
      expect(empty.map((s) => s.items.map((i) => i.id).toList()).toList(),
          plain.map((s) => s.items.map((i) => i.id).toList()).toList());
      expect(empty.map((s) => s.score), plain.map((s) => s.score));
    });

    test('today\'s outfit drops; dirty excluded; at most 5', () {
      final plain = engine.recommend(ownerId: 'demo', wardrobe: wardrobe);
      final top = plain.first.items;
      final worn = [
        for (final item in wardrobe)
          top.any((t) => t.id == item.id)
              ? item.copyWith(wearCount: 1, lastWornAt: wearNow)
              : item,
      ];
      final ranked = engine.recommend(
        ownerId: 'demo',
        wardrobe: worn,
        usage: WearUsageContext.fromEntries([wearEntry('w', top)],
            now: wearNow, hasHistory: true),
      );
      expect(ranked, isNotEmpty);
      expect(ranked.length, lessThanOrEqualTo(5));
      final fingerprints =
          ranked.map((s) => (s.items.map((i) => i.id).toList()..sort()).join());
      expect(fingerprints.first,
          isNot((top.map((i) => i.id).toList()..sort()).join()));
      expect(
          ranked.expand((s) => s.items).any((i) => i.id == 'dirty1'), isFalse);
      expect(ranked.any((s) => s.usageScore != 0), isTrue);
    });

    test('weather and style scoring are kept alongside usage', () {
      const weather = WeatherContext(temperature: 5);
      const style =
          OutfitPersonalization(explicitStyles: {ClothingStyle.minimal});
      final usage = WearUsageContext.fromEntries([wearEntry('w', outfit)],
          now: wearNow, hasHistory: true);
      final plain = engine.recommend(
          ownerId: 'demo',
          wardrobe: wardrobe,
          weather: weather,
          personalization: style);
      final ranked = engine.recommend(
          ownerId: 'demo',
          wardrobe: wardrobe,
          weather: weather,
          personalization: style,
          usage: usage);
      final plainWeather = {
        for (final s in plain)
          (s.items.map((i) => i.id).toList()..sort()).join(): s.weatherScore,
      };
      for (final suggestion in ranked) {
        final key = (suggestion.items.map((i) => i.id).toList()..sort()).join();
        if (plainWeather.containsKey(key)) {
          expect(suggestion.weatherScore, plainWeather[key]);
        }
      }
    });

    test('usage reasons only come from real data', () {
      final ranked = engine.recommend(
        ownerId: 'demo',
        wardrobe: wardrobe,
        usage: WearUsageContext.fromEntries([wearEntry('w', outfit)],
            now: wearNow, hasHistory: true),
      );
      final reasons = ranked.expand((s) => s.reasons).toSet();
      expect(reasons, contains('Gardırobundan yeni bir alternatif'));
      // Nothing was worn 30+ days ago.
      expect(reasons, isNot(contains('Uzun süredir giymediğin parçalar')));
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:smartclothes/features/onboarding/models/user_preferences.dart';
import 'package:smartclothes/features/outfits/models/outfit_personalization.dart';
import 'package:smartclothes/features/saved_outfits/models/saved_outfit.dart';
import 'package:smartclothes/features/style_box/models/style_box_preferences.dart';
import 'package:smartclothes/features/style_box/models/style_box_recommendation.dart';
import 'package:smartclothes/features/style_box/services/style_box_scoring_service.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/weather/models/weather_context.dart';

import 'style_box_fakes.dart';

void main() {
  const service = StyleBoxScoringService();
  StyleBoxResult run(
    List<ClothingItem> wardrobe, {
    StyleBoxPreferences prefs = const StyleBoxPreferences(),
    WeatherContext? weather,
    List<SavedOutfit> saved = const [],
    DateTime? now,
  }) =>
      service.run(StyleBoxInput(
        ownerId: 'demo',
        wardrobe: wardrobe,
        preferences: prefs,
        now: now ?? styleNow,
        weather: weather,
        savedOutfits: saved,
      ));

  test('weights add up to 100', () {
    expect(StyleBoxWeights.all.values.reduce((a, b) => a + b), 100);
  });

  test('scores stay within 0..100 and shown ones are ≥ 40', () {
    final result = run(fullWardrobe());
    expect(result.ranked, isNotEmpty);
    for (final r in result.ranked) {
      expect(r.score, inInclusiveRange(40, 100));
      for (final value in r.components.values) {
        expect(value, inInclusiveRange(0, 1));
      }
      expect(r.reasons, isNotEmpty);
    }
  });

  test('deterministic, also for a shuffled wardrobe', () {
    final a = run(fullWardrobe());
    final b = run(fullWardrobe().reversed.toList());
    expect(a.ranked.map((r) => '${r.template.id}:${r.score}'),
        b.ranked.map((r) => '${r.template.id}:${r.score}'));
    for (var i = 1; i < a.ranked.length; i++) {
      expect(
          StyleBoxScoringService.compareRecommendations(
              a.ranked[i - 1], a.ranked[i]),
          lessThanOrEqualTo(0));
    }
  });

  test('top list: ≤ 10, ≤ 3 per category, no repeated kind+color', () {
    final top = run(fullWardrobe()).top;
    expect(top.length, lessThanOrEqualTo(10));
    final perCategory = <ClothingCategory, int>{};
    final seen = <String>{};
    for (final r in top) {
      perCategory[r.template.category] =
          (perCategory[r.template.category] ?? 0) + 1;
      expect(seen.add('${r.template.kind}-${r.template.colorFamily}'), isTrue);
    }
    expect(perCategory.values.every((n) => n <= 3), isTrue);
  });

  test('very similar owned piece → not suggested; similar → lowered', () {
    final described = item('x', ClothingCategory.tops,
        name: 'Beyaz tişört',
        color: 'beyaz',
        subtype: ClothingSubtype.tshirt,
        seasons: {
          ClothingSeason.spring,
          ClothingSeason.summer,
          ClothingSeason.autumn
        },
        occasions: {
          ClothingOccasion.everyday,
          ClothingOccasion.travel
        },
        styles: {
          ClothingStyle.minimal,
          ClothingStyle.casual,
          ClothingStyle.streetwear
        });
    final wardrobe = [...fullWardrobe().where((i) => i.id != 't1'), described];
    final all = run(wardrobe);
    expect(all.byTemplate('top-white-basic-tee'), isNull);

    final base = run(fullWardrobe().where((i) => i.id != 't1').toList(),
            now: DateTime(2026, 5, 1))
        .byTemplate('top-white-basic-tee');
    final cream = item('c', ClothingCategory.tops,
        name: 'Krem tişört', color: 'krem', subtype: ClothingSubtype.tshirt);
    final lowered = run([...fullWardrobe().where((i) => i.id != 't1'), cream],
            now: DateTime(2026, 5, 1))
        .byTemplate('top-white-basic-tee');
    if (lowered != null && base != null) {
      expect(lowered.score, lessThan(base.score));
      expect(lowered.similar.first.item.id, 'c');
    }
  });

  test('hidden and "already owned" templates are not shown', () {
    final visible = run(fullWardrobe()).ranked.first.template.id;
    final hidden = run(fullWardrobe(),
        prefs: StyleBoxPreferences(hiddenTemplateIds: {visible}));
    expect(hidden.byTemplate(visible), isNull);
    final owned = run(fullWardrobe(),
        prefs: StyleBoxPreferences(ownedTemplateIds: {visible}));
    expect(owned.byTemplate(visible), isNull);
  });

  test('no wear history and no weather are not penalties', () {
    final result = run(fullWardrobe());
    for (final r in result.ranked) {
      expect(r.components.containsKey('usage'), isFalse);
      expect(r.components.containsKey('saved'), isFalse);
      expect(r.components.containsKey('style'), isFalse);
    }
  });

  test('usage history adds a signal', () {
    final worn = fullWardrobe()
        .map((i) => i.id == 'b1' || i.id == 's1'
            ? i.copyWith(wearCount: 5, lastWornAt: styleNow.toUtc())
            : i)
        .toList();
    final r = run(worn).ranked;
    expect(r.where((x) => x.components.containsKey('usage')), isNotEmpty);
  });

  test('style preferences raise matching templates', () {
    final noStyle = run(fullWardrobe()).byTemplate('outer-blazer');
    final classic = run(fullWardrobe(),
            prefs: const StyleBoxPreferences(
                personalization: OutfitPersonalization(
                    explicitStyles: {ClothingStyle.classic})))
        .byTemplate('outer-blazer');
    expect(classic, isNotNull);
    expect(classic!.components['style'], 1);
    expect(classic.reasons, contains('Klasik stil tercihlerinle eşleşiyor.'));
    if (noStyle != null) {
      expect(classic.components.length, noStyle.components.length + 1);
    }
  });

  test('rain makes a waterproof layer relevant', () {
    final noRainLayer =
        fullWardrobe().where((i) => i.id != 'o1' && i.id != 's2').toList();
    const rain = WeatherContext(temperature: 9, isRainy: true);
    final dry = run(noRainLayer).byTemplate('outer-raincoat');
    final wet = run(noRainLayer, weather: rain).byTemplate('outer-raincoat');
    expect(wet, isNotNull);
    expect(wet!.reasons,
        contains('Yağmurlu günlerde kullanabileceğin bir alternatif.'));
    if (dry != null) expect(wet.score, greaterThanOrEqualTo(dry.score));
  });

  test('saved favorite outfits can be completed by a layer', () {
    final outfit = SavedOutfit(
      id: 'o1',
      ownerId: 'demo',
      name: 'Ofis',
      clothingItemIds: const ['t2', 'b2', 's2'],
      isFavorite: true,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final r = run(fullWardrobe(), saved: [outfit]).byTemplate('acc-belt');
    expect(r, isNotNull);
    expect(r!.components['saved'], greaterThan(0));
    expect(r.reasons,
        contains('Favori kombinlerinden 1 tanesini tamamlayabilir.'));
  });

  test('critical gaps lead a small wardrobe, with low confidence', () {
    final small = [
      item('t1', ClothingCategory.tops, color: 'beyaz'),
      item('b1', ClothingCategory.bottoms, color: 'mavi'),
    ];
    final result = run(small);
    expect(result.analysis.hasCriticalGap, isTrue);
    final first = result.top.first;
    expect(first.template.category, ClothingCategory.shoes);
    expect(first.confidence, StyleBoxConfidence.low);
    expect(first.score, lessThanOrEqualTo(StyleBoxWeights.lowConfidenceCap));
    expect(first.priority, isNot(StyleBoxPriority.high));
  });

  test('empty wardrobe gives no suggestions', () {
    final result = run(const []);
    expect(result.analysis.isEmpty, isTrue);
    expect(result.ranked, isEmpty);
  });

  test('all dirty still analyzes the owned wardrobe', () {
    final result = run(fullWardrobe()
        .map((i) => i.copyWith(laundryStatus: LaundryStatus.dirty))
        .toList());
    expect(result.analysis.allDirty, isTrue);
    expect(result.analysis.baseOutfits, 24);
    expect(result.analysis.baseOutfitsToday, 0);
  });
}
